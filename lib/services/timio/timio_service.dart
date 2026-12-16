import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../../core/database/database_helper.dart';
import '../../core/models/timio_model.dart';
import '../../core/p2p/background_service.dart';
import '../../core/p2p/device_identity.dart';
import '../../core/p2p/sync_engine.dart';
import 'analytics/timio_analytics_service.dart';

/// Core 48-hour timeline engine for Timio: enforces planning horizon, live block tracking,
/// intrusive app-takeover state, P2P sync, and Shein/Alibaba-style notifications.
class TimioService extends ChangeNotifier {
  static final TimioService instance = TimioService._internal();
  static const String _prefSettingsKey = 'pref_timio_settings_v1';
  static const Uuid _uuid = Uuid();

  TimioService._internal();

  List<TimioBlock> _blocks = [];
  TimioSettings _settings = const TimioSettings();
  bool _initialized = false;
  Timer? _ticker;
  final Set<String> _alertedStartIds = {};
  final Set<String> _alertedMadnessExpiredIds = {};
  DateTime? _lastNudgeAt;
  DateTime? _lastLowWarnAt;

  bool get isInitialized => _initialized;
  TimioSettings get settings => _settings;
  List<TimioBlock> get allBlocks => List.unmodifiable(_blocks);

  Future<void> init() async {
    if (_initialized) {
      await reload();
      return;
    }
    await _loadSettings();
    await _loadBlocks();
    _initialized = true;
    SyncEngine.instance.remoteChangeVersion.addListener(_onRemoteSync);
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(seconds: 20), (_) => _onTick());
    notifyListeners();
    await _pushScheduleToNative();
  }

  /// Resets in-memory state cleanly for isolated unit tests.
  @visibleForTesting
  void resetForTesting() {
    _ticker?.cancel();
    _ticker = null;
    SyncEngine.instance.remoteChangeVersion.removeListener(_onRemoteSync);
    _blocks = [];
    _settings = const TimioSettings();
    _initialized = false;
    _alertedStartIds.clear();
    _alertedMadnessExpiredIds.clear();
    _lastNudgeAt = null;
    _lastLowWarnAt = null;
  }

  void _onRemoteSync() {
    reload();
  }

  Future<void> reload() async {
    await _loadBlocks();
    notifyListeners();
    await _pushScheduleToNative();
  }

  Future<void> _loadSettings() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefSettingsKey);
      if (raw != null && raw.trim().isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map<String, dynamic>) {
          _settings = TimioSettings.fromJson(decoded);
        }
      }
    } catch (_) {}
  }

  Future<void> updateSettings(TimioSettings updated) async {
    _settings = updated;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefSettingsKey, jsonEncode(updated.toJson()));
    } catch (_) {}
    await _pushScheduleToNative();
  }

  Future<void> _loadBlocks() async {
    try {
      _blocks = await DatabaseHelper.instance.getAllTimioBlocks();
    } catch (_) {
      _blocks = [];
    }
  }

  /// Validates that [start]..[end] is positive and strictly within the configured <= 48h horizon.
  String? validateBlockRange(DateTime start, DateTime end, {DateTime? now}) {
    final ref = now ?? DateTime.now();
    if (!end.isAfter(start)) {
      return 'End time must be after start time.';
    }
    if (!end.isAfter(ref.subtract(const Duration(minutes: 1)))) {
      return 'Block must end in the future so Timio can guide you.';
    }
    final horizonEnd = ref.add(Duration(hours: _settings.clampedHorizonHours));
    if (end.isAfter(horizonEnd)) {
      return 'Timio timeline is capped at ${_settings.clampedHorizonHours} hours (max 48h / 2 days).';
    }
    return null;
  }

  /// Active block right now (if any).
  TimioBlock? currentBlockAt([DateTime? now]) {
    final ref = now ?? DateTime.now();
    for (final b in _blocks) {
      if (b.isActiveAt(ref)) return b;
    }
    return null;
  }

  /// Next scheduled block starting after [now].
  TimioBlock? nextBlockAt([DateTime? now]) {
    final ref = now ?? DateTime.now();
    for (final b in _blocks) {
      if (b.isUpcomingAt(ref)) return b;
    }
    return null;
  }

  /// All active or upcoming scheduled blocks within the 48h window.
  List<TimioBlock> activeAndUpcomingAt([DateTime? now]) {
    final ref = now ?? DateTime.now();
    final cap = ref.add(const Duration(hours: TimioBlock.hardMaxHorizonHours));
    return _blocks
        .where(
          (b) =>
              b.isScheduled &&
              !b.isDeleted &&
              b.endTime.isAfter(ref) &&
              b.startTime.isBefore(cap),
        )
        .toList();
  }

  /// Blocks visible in the rolling interactive 48-hour timeline (from 1h lookback
  /// before current hour through the configured <= 48h horizon cap).
  List<TimioBlock> interactiveTimelineBlocks([DateTime? now, int lookbackHours = 1]) {
    final ref = now ?? DateTime.now();
    final windowStart = DateTime(ref.year, ref.month, ref.day, ref.hour)
        .subtract(Duration(hours: lookbackHours.clamp(0, 4)));
    final cap = ref.add(Duration(hours: _settings.clampedHorizonHours));
    return _blocks
        .where(
          (b) =>
              !b.isDeleted &&
              b.endTime.isAfter(windowStart) &&
              b.startTime.isBefore(cap),
        )
        .toList();
  }

  /// Blocks visible in the 48-hour timeline (including today's completed blocks).
  List<TimioBlock> timelineBlocksFor48h([DateTime? now]) {
    final ref = now ?? DateTime.now();
    final dayStart = DateTime(ref.year, ref.month, ref.day);
    final cap = ref.add(Duration(hours: _settings.clampedHorizonHours));
    return _blocks
        .where(
          (b) =>
              !b.isDeleted &&
              b.endTime.isAfter(dayStart) &&
              b.startTime.isBefore(cap),
        )
        .toList();
  }

  /// True when Timio should take over the app shell until at least 1 block is scheduled.
  /// Per user preference: triggers whenever opening/using the app (even overnight),
  /// while push notifications respect quiet hours.
  bool get needsTakeover {
    if (!_initialized || !_settings.intrusiveTakeoverEnabled) return false;
    return activeAndUpcomingAt(DateTime.now()).isEmpty;
  }

  /// True when the user has scheduled blocks but is running low (<= threshold).
  bool isRunningLowAt([DateTime? now]) {
    final remaining = activeAndUpcomingAt(now).length;
    return remaining > 0 && remaining <= _settings.lowTimelineThresholdBlocks;
  }

  /// Smart default start time for the next new block (right after last block or now rounded to 5m).
  DateTime suggestedNextStartTime([DateTime? now]) {
    final ref = now ?? DateTime.now();
    final activeOrUpcoming = activeAndUpcomingAt(ref);
    if (activeOrUpcoming.isNotEmpty) {
      final latestEnd = activeOrUpcoming.last.endTime;
      if (latestEnd.isAfter(ref)) return latestEnd;
    }
    final rem = ref.minute % 5;
    final aligned = DateTime(ref.year, ref.month, ref.day, ref.hour, ref.minute - rem);
    return aligned;
  }

  Future<String?> addBlock({
    required String title,
    required DateTime startTime,
    required DateTime endTime,
    String category = 'study',
    String notes = '',
  }) async {
    final cleanTitle = title.trim();
    if (cleanTitle.isEmpty) return 'Enter what you must be doing.';
    final err = validateBlockRange(startTime, endTime);
    if (err != null) return err;

    final now = DateTime.now();
    final block = TimioBlock(
      id: _uuid.v4(),
      title: cleanTitle,
      category: category,
      notes: notes.trim(),
      startTime: startTime,
      endTime: endTime,
      status: 'scheduled',
      createdAt: now,
      updatedAt: now,
    );

    await DatabaseHelper.instance.upsertTimioBlock(
      block,
      DeviceIdentity.instance.deviceId,
    );
    await _loadBlocks();
    unawaited(
      TimioAnalyticsService.instance.logBlockEvent(
        eventType: block.isMomentOfMadness ? 'moment_of_madness' : 'created',
        block: block,
      ),
    );
    TimioAnalyticsService.instance.scheduleSnapshotRefresh();
    SyncEngine.instance.notifyLocalMutation();
    SyncEngine.instance.triggerQuickSync();
    notifyListeners();
    await _pushScheduleToNative();
    return null;
  }

  /// Triggers an honest 5-minute "Moment of Madness" bypass block (e.g. "I'm lazy",
  /// "I'm delaying", "Quick peek") that unlocks Zwanane immediately for 5 minutes,
  /// displays on the Timio timeline + notifications, and logs the lost time cleanly
  /// for Timio Analytics without polluting `study` metrics.
  Future<TimioBlock> triggerMomentOfMadness({
    required String reasonTag,
    int durationMinutes = TimioBlock.momentOfMadnessDefaultMinutes,
    String source = 'takeover_gate',
  }) async {
    final cleanReason = reasonTag.trim().isEmpty ? "I'm delaying" : reasonTag.trim();
    final mins = durationMinutes.clamp(1, 15);
    final now = DateTime.now();
    final block = TimioBlock(
      id: _uuid.v4(),
      title: 'Moment of Madness · $cleanReason',
      category: TimioBlock.momentOfMadnessCategoryId,
      notes: '#moment_of_madness #bypass reason=$cleanReason source=$source',
      startTime: now,
      endTime: now.add(Duration(minutes: mins)),
      status: 'scheduled',
      createdAt: now,
      updatedAt: now,
    );

    await DatabaseHelper.instance.upsertTimioBlock(
      block,
      DeviceIdentity.instance.deviceId,
    );
    await _loadBlocks();
    _alertedStartIds.add(block.id);

    unawaited(
      TimioAnalyticsService.instance.logBlockEvent(
        eventType: 'moment_of_madness',
        block: block,
        reasonTag: cleanReason,
        extra: {'source': source, 'bypass_minutes': mins},
      ),
    );
    TimioAnalyticsService.instance.scheduleSnapshotRefresh();
    SyncEngine.instance.notifyLocalMutation();
    SyncEngine.instance.triggerQuickSync();
    notifyListeners();
    await _pushScheduleToNative(now);

    if (!_settings.isQuietNow(now)) {
      await BackgroundService.instance.showTimioAlert(
        title: '⚡ Moment of Madness (${mins}m): $cleanReason',
        body: 'Quick ${mins}m bypass active on your timeline — lock back in when it ends!',
        notificationId: 41895,
      );
    }
    return block;
  }

  Future<String?> updateBlock(
    TimioBlock updated, {
    String? auditEventType,
    DateTime? previousStart,
    DateTime? previousEnd,
  }) async {
    final err = validateBlockRange(updated.startTime, updated.endTime);
    if (err != null && updated.isScheduled) return err;

    final existing = _blocks.where((b) => b.id == updated.id).firstOrNull;
    final prevS = previousStart ?? existing?.startTime;
    final prevE = previousEnd ?? existing?.endTime;

    final stamped = updated.copyWith(updatedAt: DateTime.now());
    await DatabaseHelper.instance.upsertTimioBlock(
      stamped,
      DeviceIdentity.instance.deviceId,
    );
    await _loadBlocks();
    unawaited(
      TimioAnalyticsService.instance.logBlockEvent(
        eventType: auditEventType ?? 'updated',
        block: stamped,
        previousStart: prevS,
        previousEnd: prevE,
      ),
    );
    TimioAnalyticsService.instance.scheduleSnapshotRefresh();
    SyncEngine.instance.notifyLocalMutation();
    SyncEngine.instance.triggerQuickSync();
    notifyListeners();
    await _pushScheduleToNative();
    return null;
  }

  /// Moves [block] to [newStartTime] while preserving its duration, persisting
  /// immediately to SQLite, P2P sync, and native Android notifications.
  Future<String?> moveBlock(TimioBlock block, DateTime newStartTime) {
    final newEndTime = newStartTime.add(block.duration);
    return updateBlock(
      block.copyWith(startTime: newStartTime, endTime: newEndTime),
      auditEventType: 'moved',
      previousStart: block.startTime,
      previousEnd: block.endTime,
    );
  }

  /// Resizes [block] by adjusting [newStartTime] and/or [newEndTime].
  Future<String?> resizeBlock(
    TimioBlock block, {
    DateTime? newStartTime,
    DateTime? newEndTime,
  }) {
    final targetStart = newStartTime ?? block.startTime;
    final targetEnd = newEndTime ?? block.endTime;
    final sameDur = targetEnd.difference(targetStart) == block.duration;
    return updateBlock(
      block.copyWith(
        startTime: targetStart,
        endTime: targetEnd,
      ),
      auditEventType: sameDur && targetStart != block.startTime ? 'moved' : 'resized',
      previousStart: block.startTime,
      previousEnd: block.endTime,
    );
  }

  Future<void> markBlockStatus(TimioBlock block, String status) async {
    final updated = block.copyWith(status: status, updatedAt: DateTime.now());
    await DatabaseHelper.instance.upsertTimioBlock(
      updated,
      DeviceIdentity.instance.deviceId,
    );
    await _loadBlocks();
    unawaited(
      TimioAnalyticsService.instance.logBlockEvent(
        eventType: 'status_$status',
        block: updated,
      ),
    );
    TimioAnalyticsService.instance.scheduleSnapshotRefresh();
    SyncEngine.instance.notifyLocalMutation();
    SyncEngine.instance.triggerQuickSync();
    notifyListeners();
    await _pushScheduleToNative();
  }

  Future<void> deleteBlock(String id) async {
    final existing = _blocks.where((b) => b.id == id).firstOrNull;
    await DatabaseHelper.instance.softDeleteTimioBlock(
      id,
      DeviceIdentity.instance.deviceId,
    );
    await _loadBlocks();
    unawaited(
      TimioAnalyticsService.instance.logBlockEvent(
        eventType: 'deleted',
        block: existing,
        extra: existing == null ? {'block_id': id} : null,
      ),
    );
    TimioAnalyticsService.instance.scheduleSnapshotRefresh();
    SyncEngine.instance.notifyLocalMutation();
    SyncEngine.instance.triggerQuickSync();
    notifyListeners();
    await _pushScheduleToNative();
  }

  ({String title, String body}) buildAnchorCopy([DateTime? now]) {
    final ref = now ?? DateTime.now();
    final fmt = DateFormat('HH:mm');
    final active = currentBlockAt(ref);
    final next = nextBlockAt(ref);

    if (active != null) {
      final remMin = active.remainingAt(ref).inMinutes;
      final remLabel = remMin >= 60
          ? '${remMin ~/ 60}h ${remMin % 60}m left'
          : '${remMin.clamp(1, 59)}m left';
      if (active.isMomentOfMadness) {
        final reason = active.title
            .replaceFirst(RegExp(r'^Moment of Madness\s*·\s*', caseSensitive: false), '')
            .trim();
        return (
          title: '⚡ MOMENT OF MADNESS (${fmt.format(active.startTime)}–${fmt.format(active.endTime)}): ${reason.isEmpty ? active.title : reason}',
          body: '$remLabel • 5m quick bypass — lock back in when time is up!',
        );
      }
      final nextHint = next != null
          ? ' • Next ${fmt.format(next.startTime)}: ${next.title}'
          : ' • Last block on timeline!';
      return (
        title: '⏳ NOW (${fmt.format(active.startTime)}–${fmt.format(active.endTime)}): ${active.title}',
        body: '$remLabel$nextHint',
      );
    }

    if (next != null) {
      final untilMin = next.startTime.difference(ref).inMinutes;
      final untilLabel = untilMin >= 60
          ? 'in ${untilMin ~/ 60}h ${untilMin % 60}m'
          : 'in ${untilMin.clamp(1, 59)}m';
      return (
        title: '⏳ NEXT at ${fmt.format(next.startTime)}: ${next.title}',
        body: 'Starts $untilLabel • ${activeAndUpcomingAt(ref).length} block(s) lined up',
      );
    }

    return (
      title: '⏳ Timio: Nothing Scheduled!',
      body: 'Open Zwanane to claim your next 48h timeline.',
    );
  }

  Future<void> _onTick() async {
    final now = DateTime.now();
    notifyListeners();
    await _pushScheduleToNative(now);

    if (_settings.isQuietNow(now)) return;

    final active = currentBlockAt(now);
    final fmt = DateFormat('HH:mm');

    // 0. Moment of Madness 5-minute bypass expiry accountability alert
    if (active == null && activeAndUpcomingAt(now).isEmpty) {
      for (final b in _blocks) {
        if (b.isMomentOfMadness &&
            !b.isDeleted &&
            !_alertedMadnessExpiredIds.contains(b.id) &&
            now.isAfter(b.endTime) &&
            now.difference(b.endTime).inMinutes <= 3) {
          _alertedMadnessExpiredIds.add(b.id);
          await BackgroundService.instance.showTimioAlert(
            title: '⚡ Moment of Madness Ended — Reclaim Your Time',
            body: 'Your 5-minute bypass is up. Lock in your next real Timio block now!',
            notificationId: 41896,
          );
          break;
        }
      }
    }

    // 1. Exact block start heads-up alert
    if (_settings.startAlertsEnabled &&
        active != null &&
        !_alertedStartIds.contains(active.id) &&
        now.difference(active.startTime).inMinutes <= 2) {
      _alertedStartIds.add(active.id);
      await BackgroundService.instance.showTimioAlert(
        title: '⏰ Time Reached: ${active.title}',
        body: '${fmt.format(active.startTime)} – ${fmt.format(active.endTime)} • Start now!',
        notificationId: 41891,
      );
    }

    // 2. Recurring intrusive nudge (Shein/Alibaba-style cadence)
    final nudgeMin = _settings.nudgeIntervalMinutes;
    if (nudgeMin > 0) {
      final dueNudge = _lastNudgeAt == null ||
          now.difference(_lastNudgeAt!).inMinutes >= nudgeMin;
      if (dueNudge) {
        _lastNudgeAt = now;
        if (active != null) {
          final remMin = active.remainingAt(now).inMinutes.clamp(1, 2880);
          await BackgroundService.instance.showTimioAlert(
            title: '⏳ Timio Check: ${active.title}',
            body: 'You should be doing this right now ($remMin min left).',
            notificationId: 41892,
          );
        } else if (activeAndUpcomingAt(now).isEmpty) {
          await BackgroundService.instance.showTimioAlert(
            title: '⏳ Your Timio Timeline is Empty!',
            body: 'Set what you must be doing for the next 48 hours.',
            notificationId: 41893,
          );
        }
      }
    }

    // 3. Running-out-of-blocks warning
    if (isRunningLowAt(now)) {
      final dueLow = _lastLowWarnAt == null ||
          now.difference(_lastLowWarnAt!).inHours >= 2;
      if (dueLow) {
        _lastLowWarnAt = now;
        final remCount = activeAndUpcomingAt(now).length;
        await BackgroundService.instance.showTimioAlert(
          title: '⏳ Running Out of Timio Blocks!',
          body: 'Only $remCount scheduled block left — top up your 48h timeline.',
          notificationId: 41894,
        );
      }
    }
  }

  Future<void> _pushScheduleToNative([DateTime? now]) async {
    final ref = now ?? DateTime.now();
    final anchor = buildAnchorCopy(ref);
    final upcoming = activeAndUpcomingAt(ref);
    final payload = jsonEncode({
      'settings': _settings.toJson(),
      'blocks': upcoming
          .map(
            (b) => {
              'id': b.id,
              'title': b.title,
              'start_ms': b.startTime.millisecondsSinceEpoch,
              'end_ms': b.endTime.millisecondsSinceEpoch,
            },
          )
          .toList(),
    });
    await BackgroundService.instance.syncTimioSchedule(
      scheduleJson: payload,
      anchorTitle: anchor.title,
      anchorBody: anchor.body,
      showAnchor: _settings.persistentNotificationEnabled,
    );
  }
}

