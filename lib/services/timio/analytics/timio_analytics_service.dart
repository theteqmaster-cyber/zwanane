import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/database/database_helper.dart';
import '../../../core/models/course_model.dart';
import '../../../core/models/document_model.dart';
import '../../../core/models/focusy_message.dart';
import '../../../core/models/note_model.dart';
import '../../../core/models/study_log_model.dart';
import '../../../core/models/task_model.dart';
import '../../../core/models/timio_model.dart';
import '../../../core/storage/app_storage.dart';
import '../timio_service.dart';
import 'timio_analytics_models.dart';

/// Manages the Capture → Snapshot → Zero-Rebuild Blueprint → P2P Sync pipeline
/// for Timio Curated Analytics (`~/Zwanane/timio_analytics/`).
class TimioAnalyticsService {
  static final TimioAnalyticsService instance = TimioAnalyticsService._internal();
  TimioAnalyticsService._internal();

  static const String _prefBlueprintHashKey = 'timio_analytics_blueprint_hash_v1';
  static const String _prefBlueprintTsKey = 'timio_analytics_blueprint_ts_v1';

  /// Fires whenever the curated blueprint changes locally (disk edit / reload)
  /// or remotely via P2P sync.
  final ValueNotifier<int> blueprintVersion = ValueNotifier<int>(0);

  /// Wired by SyncEngine at startup so disk blueprint updates trigger instant P2P push.
  VoidCallback? onLocalBlueprintMutated;

  /// Optional directory override for isolated unit/widget tests.
  @visibleForTesting
  Directory? testOverrideDir;

  String? _knownBlueprintHash;
  Timer? _snapshotDebounce;
  final Map<String, DateTime> _activityDebounce = {};

  @visibleForTesting
  void resetForTesting() {
    _snapshotDebounce?.cancel();
    _snapshotDebounce = null;
    _knownBlueprintHash = null;
    _activityDebounce.clear();
    testOverrideDir = null;
    onLocalBlueprintMutated = null;
  }

  Future<Directory> _baseDir() async {
    if (testOverrideDir != null) {
      if (!await testOverrideDir!.exists()) {
        await testOverrideDir!.create(recursive: true);
      }
      return testOverrideDir!;
    }
    return AppStorage.instance.timioAnalyticsDir;
  }

  Future<Directory> _editionsDir() async {
    final base = await _baseDir();
    final dir = Directory(p.join(base.path, 'editions'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<File> get rawEventsFile async =>
      File(p.join((await _baseDir()).path, 'raw_events.jsonl'));

  Future<File> get rawSnapshotFile async =>
      File(p.join((await _baseDir()).path, 'raw_snapshot.json'));

  Future<File> get blueprintFile async =>
      File(p.join((await _baseDir()).path, 'analytics_blueprint.json'));

  Future<File> get playbookFile async =>
      File(p.join((await _baseDir()).path, 'ANALYTICS_PLAYBOOK.md'));

  // ============================================================================
  // 1. APPEND-ONLY BEHAVIORAL & ENGAGEMENT CAPTURE (`raw_events.jsonl`)
  // ============================================================================

  /// Appends a structured Timio block lifecycle event to `raw_events.jsonl`.
  Future<void> logBlockEvent({
    required String eventType,
    TimioBlock? block,
    DateTime? previousStart,
    DateTime? previousEnd,
    String? reasonTag,
    Map<String, dynamic>? extra,
  }) async {
    try {
      final now = DateTime.now();
      final payload = <String, dynamic>{
        'ts': now.toIso8601String(),
        'ts_ms': now.millisecondsSinceEpoch,
        'event': eventType,
        'hour_of_day': now.hour,
        'day_of_week': now.weekday, // 1=Mon..7=Sun
      };
      if (block != null) {
        payload['block_id'] = block.id;
        payload['title'] = block.title;
        payload['category'] = block.category;
        payload['status'] = block.status;
        payload['start'] = block.startTime.toIso8601String();
        payload['end'] = block.endTime.toIso8601String();
        payload['duration_minutes'] = block.duration.inMinutes;
        payload['is_madness'] = block.isMomentOfMadness;
      }
      if (previousStart != null && previousEnd != null && block != null) {
        payload['previous_start'] = previousStart.toIso8601String();
        payload['previous_end'] = previousEnd.toIso8601String();
        payload['shift_minutes'] =
            block.startTime.difference(previousStart).inMinutes;
        payload['duration_delta_minutes'] =
            block.duration.inMinutes - previousEnd.difference(previousStart).inMinutes;
      }
      if (reasonTag != null && reasonTag.isNotEmpty) {
        payload['reason_tag'] = reasonTag;
      }
      if (extra != null && extra.isNotEmpty) {
        payload.addAll(extra);
      }

      final file = await rawEventsFile;
      await file.writeAsString(
        '${jsonEncode(payload)}\n',
        mode: FileMode.append,
        flush: true,
      );
    } catch (e) {
      debugPrint('TimioAnalyticsService: logBlockEvent warning: $e');
    }
  }

  /// Records a debounced Zwanane tool engagement pulse (Focus Room, Notak,
  /// Ulwazi Docs, Focusy AI, Okum Tasks) stamped with the currently active Timio block
  /// so curation can measure real Focus × Zwanane follow-through vs Ghost Focus.
  Future<void> logAppActivity({
    required String tool, // 'focus_room', 'notak', 'ulwazi', 'focusy', 'okum'
    required String action, // 'open', 'course_enter', 'doc_open', 'note_write', 'prompt', 'task_add', 'task_done'
    String? courseCode,
    String? targetId,
    String? targetTitle,
    bool bypassDebounce = false,
  }) async {
    try {
      final now = DateTime.now();
      final debounceKey = '$tool:$action:${targetId ?? courseCode ?? ""}';
      if (!bypassDebounce) {
        final last = _activityDebounce[debounceKey];
        if (last != null && now.difference(last).inSeconds < 30) {
          return;
        }
      }
      _activityDebounce[debounceKey] = now;

      final activeBlock = TimioService.instance.isInitialized
          ? TimioService.instance.currentBlockAt(now)
          : null;

      final payload = <String, dynamic>{
        'ts': now.toIso8601String(),
        'ts_ms': now.millisecondsSinceEpoch,
        'event': 'zwanane_engagement',
        'tool': tool,
        'action': action,
        'hour_of_day': now.hour,
        'day_of_week': now.weekday,
        'during_timio_block': activeBlock != null,
        if (courseCode != null && courseCode.trim().isNotEmpty)
          'course_code': courseCode.trim().toUpperCase(),
        if (targetId != null && targetId.isNotEmpty) 'target_id': targetId,
        if (targetTitle != null && targetTitle.isNotEmpty)
          'target_title': targetTitle,
        if (activeBlock != null) ...{
          'active_block_id': activeBlock.id,
          'active_block_title': activeBlock.title,
          'active_block_category': activeBlock.category,
          'active_block_is_madness': activeBlock.isMomentOfMadness,
        },
      };

      final file = await rawEventsFile;
      await file.writeAsString(
        '${jsonEncode(payload)}\n',
        mode: FileMode.append,
        flush: true,
      );
    } catch (e) {
      debugPrint('TimioAnalyticsService: logAppActivity warning: $e');
    }
  }

  /// Coalesced background snapshot refresh triggered after Timio mutations.
  /// Skipped automatically during `flutter test` runs so background timers
  /// never leak into FakeAsync widget tests (direct [exportRawSnapshot] still runs).
  void scheduleSnapshotRefresh() {
    if (Platform.environment.containsKey('FLUTTER_TEST')) return;
    _snapshotDebounce?.cancel();
    _snapshotDebounce = Timer(const Duration(milliseconds: 600), () {
      exportRawSnapshot();
    });
  }

  // ============================================================================
  // 2. AUTO-EXPORTED CURATION SNAPSHOT (`raw_snapshot.json`)
  // ============================================================================

  /// Exports a rich, self-contained `raw_snapshot.json` combining ALL `timio_blocks`,
  /// active courses, per-block correlated Zwanane activity (`notes`, `documents`,
  /// `study_logs`, `focusy_messages`, `tasks`), overlap hints, and `raw_events.jsonl`
  /// summary so curation passes have 100% of the truth in one clean file.
  Future<File?> exportRawSnapshot() async {
    try {
      final db = DatabaseHelper.instance;
      final results = await Future.wait([
        db.getAllTimioBlocks(includeDeleted: true),
        db.getAllCourses(),
        db.getAllNotes(),
        db.getAllDocuments(),
        db.getAllStudyLogs(),
        db.getFocusyMessages(limit: 500),
        db.getAllTasks(),
      ]);

      final blocks = results[0] as List<TimioBlock>;
      final courses = results[1] as List<CourseModel>;
      final notes = results[2] as List<NoteModel>;
      final docs = results[3] as List<DocumentModel>;
      final studyLogs = results[4] as List<StudyLog>;
      final focusyMsgs = results[5] as List<FocusyMessage>;
      final tasks = results[6] as List<TaskModel>;

      // Sort chronologically ascending for clean overlap analysis
      final sortedBlocks = [...blocks]
        ..sort((a, b) => a.startTime.compareTo(b.startTime));

      final events = await readRecentRawEvents(limit: 1000);
      final liveEventsByBlockId = <String, List<Map<String, dynamic>>>{};
      int madnessEvents = 0;
      int movedEvents = 0;
      int resizedEvents = 0;
      int extendedEvents = 0;
      final Map<String, int> madnessReasonCounts = {};
      final Map<String, int> liveToolCounts = {};

      for (final ev in events) {
        final type = ev['event']?.toString() ?? '';
        if (type == 'moment_of_madness') {
          madnessEvents++;
          final reason = ev['reason_tag']?.toString() ?? 'Unspecified';
          madnessReasonCounts[reason] = (madnessReasonCounts[reason] ?? 0) + 1;
        } else if (type == 'moved') {
          movedEvents++;
        } else if (type == 'resized') {
          resizedEvents++;
        } else if (type == 'extended') {
          extendedEvents++;
        } else if (type == 'zwanane_engagement') {
          final tool = ev['tool']?.toString() ?? 'other';
          liveToolCounts[tool] = (liveToolCounts[tool] ?? 0) + 1;
          final bid = ev['active_block_id']?.toString();
          if (bid != null && bid.isNotEmpty) {
            liveEventsByBlockId.putIfAbsent(bid, () => []).add(ev);
          }
        }
      }

      // Build enriched per-block entries with overlap flags + Zwanane correlation
      final enrichedBlocks = <Map<String, dynamic>>[];
      double totalRawMins = 0;
      int blocksWithZwananeEngagement = 0;
      int madnessBlockCount = 0;
      double madnessBlockMins = 0;

      for (int i = 0; i < sortedBlocks.length; i++) {
        final b = sortedBlocks[i];
        final durMins = b.duration.inMinutes;
        if (!b.isDeleted) {
          totalRawMins += durMins;
          if (b.isMomentOfMadness) {
            madnessBlockCount++;
            madnessBlockMins += durMins;
          }
        }

        // Check overlap with previous non-deleted block
        bool overlapsPrev = false;
        if (!b.isDeleted && i > 0) {
          for (int j = i - 1; j >= 0; j--) {
            final prev = sortedBlocks[j];
            if (prev.isDeleted) continue;
            if (prev.endTime.isAfter(b.startTime)) {
              overlapsPrev = true;
            }
            break;
          }
        }

        // Cross-reference Zwanane database activity occurring inside [startTime, endTime]
        final startMs = b.startTime.millisecondsSinceEpoch;
        final endMs = b.endTime.millisecondsSinceEpoch;
        bool inWindow(DateTime dt) {
          final ms = dt.millisecondsSinceEpoch;
          return ms >= startMs && ms <= endMs;
        }

        final matchedNotes = notes.where((n) => inWindow(n.updatedAt)).length;
        final matchedDocs = docs.where((d) => inWindow(d.updatedAt) || inWindow(d.createdAt)).length;
        final matchedStudyLogs = studyLogs.where((s) => inWindow(s.timestamp)).toList();
        final matchedFocusRoom = matchedStudyLogs
            .where((s) => s.sessionType == StudyLog.focusRoomSessionType)
            .length;
        final matchedDocReads = matchedStudyLogs
            .where((s) => s.sessionType != StudyLog.focusRoomSessionType)
            .length;
        final matchedFocusy = focusyMsgs
            .where((m) => m.role == 'user' && inWindow(m.timestamp))
            .length;
        final matchedTasks = tasks.where((t) => inWindow(t.updatedAt)).length;
        final livePulses = liveEventsByBlockId[b.id] ?? const [];

        final totalSignals = matchedNotes +
            matchedDocs +
            matchedFocusRoom +
            matchedDocReads +
            matchedFocusy +
            matchedTasks +
            livePulses.length;
        if (!b.isDeleted && totalSignals > 0) {
          blocksWithZwananeEngagement++;
        }

        enrichedBlocks.add({
          'id': b.id,
          'title': b.title,
          'category': b.category,
          'notes': b.notes,
          'status': b.status,
          'is_deleted': b.isDeleted,
          'is_moment_of_madness': b.isMomentOfMadness,
          'start_iso': b.startTime.toIso8601String(),
          'end_iso': b.endTime.toIso8601String(),
          'start_ms': startMs,
          'end_ms': endMs,
          'duration_minutes': durMins,
          'start_hour': b.startTime.hour,
          'day_of_week': b.startTime.weekday,
          'overlaps_previous': overlapsPrev,
          'zwanane_engagement': {
            'has_activity': totalSignals > 0,
            'total_signals': totalSignals,
            'notak_notes': matchedNotes,
            'ulwazi_docs_added_or_updated': matchedDocs,
            'ulwazi_doc_reads': matchedDocReads,
            'focus_room_opens': matchedFocusRoom,
            'focusy_prompts': matchedFocusy,
            'okum_tasks': matchedTasks,
            'live_pulses': livePulses.length,
          },
        });
      }

      final activeBlocks = sortedBlocks.where((b) => !b.isDeleted).toList();
      final snapshot = {
        'snapshot_version': 1,
        'exported_at': DateTime.now().toIso8601String(),
        'summary': {
          'total_blocks_including_deleted': sortedBlocks.length,
          'active_blocks': activeBlocks.length,
          'deleted_blocks': sortedBlocks.length - activeBlocks.length,
          'raw_total_hours': double.parse((totalRawMins / 60.0).toStringAsFixed(2)),
          'date_from': activeBlocks.isNotEmpty
              ? activeBlocks.first.startTime.toIso8601String()
              : null,
          'date_to': activeBlocks.isNotEmpty
              ? activeBlocks.last.endTime.toIso8601String()
              : null,
          'blocks_with_zwanane_engagement': blocksWithZwananeEngagement,
          'moment_of_madness_blocks': madnessBlockCount,
          'moment_of_madness_minutes': madnessBlockMins,
        },
        'active_courses': courses
            .where((c) => c.isActive)
            .map((c) => {'code': c.code, 'name': c.name})
            .toList(),
        'telemetry_events_summary': {
          'total_logged_events': events.length,
          'moment_of_madness_triggers': madnessEvents,
          'moment_of_madness_reasons': madnessReasonCounts,
          'moved_count': movedEvents,
          'resized_count': resizedEvents,
          'extended_count': extendedEvents,
          'live_zwanane_tool_pulses': liveToolCounts,
        },
        'blocks': enrichedBlocks,
      };

      final file = await rawSnapshotFile;
      final tmp = File('${file.path}.tmp');
      await tmp.writeAsString(
        const JsonEncoder.withIndent('  ').convert(snapshot),
        flush: true,
      );
      await tmp.rename(file.path);
      return file;
    } catch (e) {
      debugPrint('TimioAnalyticsService: exportRawSnapshot warning: $e');
      return null;
    }
  }

  Future<List<Map<String, dynamic>>> readRecentRawEvents({int limit = 500}) async {
    try {
      final file = await rawEventsFile;
      if (!await file.exists()) return const [];
      final lines = await file.readAsLines();
      final slice = lines.length > limit
          ? lines.sublist(lines.length - limit)
          : lines;
      final parsed = <Map<String, dynamic>>[];
      for (final line in slice) {
        final trimmed = line.trim();
        if (trimmed.isEmpty) continue;
        try {
          final decoded = jsonDecode(trimmed);
          if (decoded is Map<String, dynamic>) parsed.add(decoded);
        } catch (_) {}
      }
      return parsed;
    } catch (_) {
      return const [];
    }
  }

  // ============================================================================
  // 3. ZERO-REBUILD BLUEPRINT LOADING, ARCHIVE & P2P SYNC
  // ============================================================================

  /// Loads the active curated blueprint from `analytics_blueprint.json`.
  Future<TimioAnalyticsBlueprint?> loadActiveBlueprint() async {
    try {
      final file = await blueprintFile;
      if (!await file.exists()) return null;
      final raw = await file.readAsString();
      return TimioAnalyticsBlueprint.tryParseString(raw);
    } catch (e) {
      debugPrint('TimioAnalyticsService: loadActiveBlueprint error: $e');
      return null;
    }
  }

  /// Loads all archived curated editions in `editions/*.json`, newest first.
  Future<List<TimioAnalyticsBlueprint>> loadArchivedEditions() async {
    final List<TimioAnalyticsBlueprint> editions = [];
    try {
      final dir = await _editionsDir();
      if (!await dir.exists()) return editions;
      final files = dir.listSync().whereType<File>().where(
            (f) => f.path.toLowerCase().endsWith('.json'),
          );
      for (final file in files) {
        try {
          final raw = await file.readAsString();
          final bp = TimioAnalyticsBlueprint.tryParseString(raw);
          if (bp != null) editions.add(bp);
        } catch (_) {}
      }
      editions.sort((a, b) => b.generatedAt.compareTo(a.generatedAt));
    } catch (_) {}
    return editions;
  }

  /// Writes a curated blueprint JSON atomically, optionally archives it in `editions/`,
  /// records a P2P sync event, and bumps [blueprintVersion].
  Future<TimioAnalyticsBlueprint?> saveBlueprintJson(
    String rawJson,
    String deviceId, {
    bool archiveEdition = true,
    bool notifySync = true,
  }) async {
    final parsed = TimioAnalyticsBlueprint.tryParseString(rawJson);
    if (parsed == null) return null;

    final file = await blueprintFile;
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(rawJson, flush: true);
    await tmp.rename(file.path);

    if (archiveEdition) {
      final edDir = await _editionsDir();
      final edFile = File(p.join(edDir.path, '${parsed.safeFileStem}.json'));
      final edTmp = File('${edFile.path}.tmp');
      await edTmp.writeAsString(rawJson, flush: true);
      await edTmp.rename(edFile.path);
    }

    final hash = sha256.convert(utf8.encode(rawJson)).toString();
    _knownBlueprintHash = hash;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefBlueprintHashKey, hash);
      await prefs.setInt(
        _prefBlueprintTsKey,
        parsed.generatedAt.millisecondsSinceEpoch,
      );
    } catch (_) {}

    await DatabaseHelper.instance.recordTimioBlueprintSyncEvent(
      editionId: parsed.editionId,
      jsonContent: rawJson,
      updatedAtMs: parsed.generatedAt.millisecondsSinceEpoch,
      deviceId: deviceId,
    );

    blueprintVersion.value++;
    if (notifySync) {
      onLocalBlueprintMutated?.call();
    }
    return parsed;
  }

  /// Scans `analytics_blueprint.json` on disk; if we updated the file externally
  /// without rebuilding Zwanane, hashes it and queues a P2P sync event automatically.
  Future<bool> scanDiskToJournal(String deviceId) async {
    try {
      final file = await blueprintFile;
      if (!await file.exists()) return false;
      final raw = await file.readAsString();
      final currentHash = sha256.convert(utf8.encode(raw)).toString();
      if (_knownBlueprintHash == currentHash) return false;

      final parsed = TimioAnalyticsBlueprint.tryParseString(raw);
      if (parsed == null) return false;

      final prefs = await SharedPreferences.getInstance();
      final savedHash = prefs.getString(_prefBlueprintHashKey);
      _knownBlueprintHash = currentHash;
      if (savedHash == currentHash) return false;

      await DatabaseHelper.instance.recordTimioBlueprintSyncEvent(
        editionId: parsed.editionId,
        jsonContent: raw,
        updatedAtMs: parsed.generatedAt.millisecondsSinceEpoch,
        deviceId: deviceId,
      );
      await prefs.setString(_prefBlueprintHashKey, currentHash);
      await prefs.setInt(
        _prefBlueprintTsKey,
        parsed.generatedAt.millisecondsSinceEpoch,
      );
      blueprintVersion.value++;
      return true;
    } catch (e) {
      debugPrint('TimioAnalyticsService: scanDiskToJournal warning: $e');
      return false;
    }
  }

  /// Applies an incoming P2P `'timio_analytics_blueprint'` payload using
  /// Last-Write-Wins on `updated_at` so Android receives updated dashboards seamlessly.
  Future<bool> applyRemoteBlueprintPayload(Map<String, dynamic> payload) async {
    final jsonContent = payload['json_content'] as String?;
    final remoteTs = payload['updated_at'] as int? ?? 0;
    if (jsonContent == null || jsonContent.isEmpty) return false;

    try {
      final remote = TimioAnalyticsBlueprint.tryParseString(jsonContent);
      if (remote == null) return false;

      final local = await loadActiveBlueprint();
      final localTs = local?.generatedAt.millisecondsSinceEpoch ?? 0;
      if (local != null && localTs > remoteTs) {
        return false;
      }

      final file = await blueprintFile;
      final tmp = File('${file.path}.tmp');
      await tmp.writeAsString(jsonContent, flush: true);
      await tmp.rename(file.path);

      // Also archive remote edition cleanly
      final edDir = await _editionsDir();
      final edFile = File(p.join(edDir.path, '${remote.safeFileStem}.json'));
      final edTmp = File('${edFile.path}.tmp');
      await edTmp.writeAsString(jsonContent, flush: true);
      await edTmp.rename(edFile.path);

      final hash = sha256.convert(utf8.encode(jsonContent)).toString();
      _knownBlueprintHash = hash;
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(_prefBlueprintHashKey, hash);
        await prefs.setInt(
          _prefBlueprintTsKey,
          remote.generatedAt.millisecondsSinceEpoch,
        );
      } catch (_) {}

      blueprintVersion.value++;
      return true;
    } catch (e) {
      debugPrint('TimioAnalyticsService: applyRemoteBlueprintPayload warning: $e');
      return false;
    }
  }

  /// Counts how many non-deleted Timio blocks have been captured since [blueprint]
  /// was generated (or total blocks if [blueprint] is null).
  Future<({int totalBlocks, int newSinceBlueprint, int totalEvents})>
      computeFreshness(TimioAnalyticsBlueprint? blueprint) async {
    try {
      final blocks = await DatabaseHelper.instance.getAllTimioBlocks();
      final events = await readRecentRawEvents(limit: 2000);
      if (blueprint == null) {
        return (
          totalBlocks: blocks.length,
          newSinceBlueprint: blocks.length,
          totalEvents: events.length,
        );
      }
      final newer = blocks
          .where((b) => b.createdAt.isAfter(blueprint.generatedAt))
          .length;
      return (
        totalBlocks: blocks.length,
        newSinceBlueprint: newer,
        totalEvents: events.length,
      );
    } catch (_) {
      return (totalBlocks: 0, newSinceBlueprint: 0, totalEvents: 0);
    }
  }
}
