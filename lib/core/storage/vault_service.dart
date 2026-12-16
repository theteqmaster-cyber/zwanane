import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import '../database/database_helper.dart';
import '../models/course_vault_model.dart';
import 'app_storage.dart';

class GroundedContextResult {
  final String systemPrompt;
  final String summaryLabel;
  final int estimatedTokens;

  const GroundedContextResult({
    required this.systemPrompt,
    required this.summaryLabel,
    required this.estimatedTokens,
  });
}

/// Manages compiled `/zwanane_vault/{course_code}.json` knowledge vaults,
/// disk-to-sync-journal watching, remote P2P ingestion, and token-budgeted
/// context assembly for Focusy AI.
class VaultService {
  static final VaultService instance = VaultService._internal();
  VaultService._internal();

  /// Fires whenever any vault changes locally (disk edit, quiz mastery update)
  /// or remotely via P2P sync.
  final ValueNotifier<int> vaultsVersion = ValueNotifier<int>(0);

  /// Wired by SyncEngine at startup so saving mastery/vaults locally triggers an immediate P2P push.
  VoidCallback? onLocalVaultMutated;

  final Map<String, String> _knownDiskHashes = {};

  static String normalizeCode(String raw) =>
      raw.replaceAll(RegExp(r'[\s_\-]+'), '').toUpperCase();

  /// Loads all valid `*.json` CourseVaults sorted alphabetically by courseCode.
  Future<List<CourseVault>> loadAllVaults() async {
    final List<CourseVault> vaults = [];
    try {
      final dir = await AppStorage.instance.vaultDir;
      if (!await dir.exists()) return vaults;

      final entries = dir.listSync().whereType<File>().where(
            (f) => f.path.toLowerCase().endsWith('.json'),
          );

      for (final file in entries) {
        try {
          final raw = await file.readAsString();
          final decoded = jsonDecode(raw);
          if (decoded is Map<String, dynamic>) {
            vaults.add(CourseVault.fromJson(decoded));
          }
        } catch (e) {
          debugPrint('VaultService: Skipping malformed vault ${file.path}: $e');
        }
      }

      vaults.sort((a, b) => a.courseCode.compareTo(b.courseCode));
    } catch (e) {
      debugPrint('VaultService: Failed loading vaults: $e');
    }
    return vaults;
  }

  /// Finds a CourseVault matching [courseCode] (tolerant of spaces/underscores/casing).
  Future<CourseVault?> getVaultForCourse(String courseCode) async {
    final needle = normalizeCode(courseCode);
    if (needle.isEmpty) return null;
    final all = await loadAllVaults();
    for (final v in all) {
      if (normalizeCode(v.courseCode) == needle) return v;
    }
    return null;
  }

  /// Persists [vault] atomically to `zwanane_vault/{safeFileStem}.json`,
  /// records a `'course_vault'` sync event, and triggers quick P2P sync.
  Future<File> saveVault(
    CourseVault vault,
    String deviceId, {
    bool notifySync = true,
  }) async {
    final dir = await AppStorage.instance.vaultDir;
    final file = File(p.join(dir.path, '${vault.safeFileStem}.json'));
    final jsonContent = vault.toPrettyJson();

    final tempFile = File('${file.path}.tmp');
    await tempFile.writeAsString(jsonContent, flush: true);
    await tempFile.rename(file.path);

    final hash = sha256.convert(utf8.encode(jsonContent)).toString();
    _knownDiskHashes[file.path] = hash;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('vault_hash_${vault.safeFileStem}', hash);
    } catch (_) {}

    await DatabaseHelper.instance.recordCourseVaultSyncEvent(
      courseCode: vault.courseCode,
      jsonContent: jsonContent,
      updatedAtMs: vault.lastCompiled.millisecondsSinceEpoch,
      deviceId: deviceId,
    );

    vaultsVersion.value++;
    if (notifySync) {
      onLocalVaultMutated?.call();
    }
    return file;
  }

  /// Updates the `mastery_status` of a specific topic and auto-syncs across peers.
  Future<CourseVault?> updateTopicMastery({
    required String courseCode,
    required String topicId,
    required String masteryStatus,
    required String deviceId,
  }) async {
    final existing = await getVaultForCourse(courseCode);
    if (existing == null) return null;

    final updatedTopics = existing.topics.map((t) {
      if (t.topicId == topicId) {
        return t.copyWith(masteryStatus: masteryStatus);
      }
      return t;
    }).toList();

    final updated = existing.copyWith(
      lastCompiled: DateTime.now().toUtc(),
      topics: updatedTopics,
    );
    await saveVault(updated, deviceId);
    return updated;
  }

  /// Scans `zwanane_vault/*.json` on disk; if Antigravity wrote or updated any
  /// `.json` file outside the Flutter app, hashes it and queues a sync event.
  Future<int> scanDiskToJournal(String deviceId) async {
    int recorded = 0;
    try {
      final dir = await AppStorage.instance.vaultDir;
      if (!await dir.exists()) return 0;

      final prefs = await SharedPreferences.getInstance();
      final files = dir.listSync().whereType<File>().where(
            (f) => f.path.toLowerCase().endsWith('.json'),
          );

      for (final file in files) {
        try {
          final raw = await file.readAsString();
          final currentHash = sha256.convert(utf8.encode(raw)).toString();

          if (_knownDiskHashes[file.path] == currentHash) continue;

          final decoded = jsonDecode(raw);
          if (decoded is! Map<String, dynamic>) continue;
          final vault = CourseVault.fromJson(decoded);
          final prefKey = 'vault_hash_${vault.safeFileStem}';
          final savedHash = prefs.getString(prefKey);

          _knownDiskHashes[file.path] = currentHash;
          if (savedHash == currentHash) continue;

          await DatabaseHelper.instance.recordCourseVaultSyncEvent(
            courseCode: vault.courseCode,
            jsonContent: raw,
            updatedAtMs: vault.lastCompiled.millisecondsSinceEpoch,
            deviceId: deviceId,
          );
          await prefs.setString(prefKey, currentHash);
          recorded++;
        } catch (e) {
          debugPrint('VaultService scan skipped ${file.path}: $e');
        }
      }

      if (recorded > 0) {
        vaultsVersion.value++;
      }
    } catch (e) {
      debugPrint('VaultService scanDiskToJournal error: $e');
    }
    return recorded;
  }

  /// Applies an incoming remote `'course_vault'` payload using Last-Write-Wins on [remoteUpdatedAtMs].
  Future<bool> applyRemoteVaultPayload(Map<String, dynamic> payload) async {
    final jsonContent = payload['json_content'] as String?;
    final remoteTs = payload['updated_at'] as int? ?? 0;
    if (jsonContent == null || jsonContent.isEmpty) return false;

    try {
      final decoded = jsonDecode(jsonContent);
      if (decoded is! Map<String, dynamic>) return false;
      final remoteVault = CourseVault.fromJson(decoded);
      final localVault = await getVaultForCourse(remoteVault.courseCode);

      final localTs = localVault?.lastCompiled.millisecondsSinceEpoch ?? 0;
      if (localVault != null && localTs > remoteTs) {
        return false;
      }

      final dir = await AppStorage.instance.vaultDir;
      final file = File(p.join(dir.path, '${remoteVault.safeFileStem}.json'));
      final tempFile = File('${file.path}.tmp');
      await tempFile.writeAsString(jsonContent, flush: true);
      await tempFile.rename(file.path);

      final hash = sha256.convert(utf8.encode(jsonContent)).toString();
      _knownDiskHashes[file.path] = hash;
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('vault_hash_${remoteVault.safeFileStem}', hash);
      } catch (_) {}

      vaultsVersion.value++;
      return true;
    } catch (e) {
      debugPrint('VaultService applyRemoteVaultPayload error: $e');
      return false;
    }
  }

  /// Builds a token-efficient, structured grounded system prompt for Focusy AI.
  ///
  /// - Always includes a tiny (< 350 tokens) Workspace Index so Focusy knows what
  ///   files, courses, notes, tasks, and compiled vaults exist in Zwanane.
  /// - When [selectedCourseCode] is chosen OR the prompt mentions a known topic/course,
  ///   injects the relevant pre-parsed `CourseVault` JSON topics without exceeding
  ///   token limits.
  Future<GroundedContextResult> buildGroundedPromptContext({
    required String userPrompt,
    String? selectedCourseCode,
    bool socraticMode = false,
  }) async {
    final vaults = await loadAllVaults();
    final courses = await DatabaseHelper.instance.getAllCourses();
    final allNotes = await DatabaseHelper.instance.getAllNotes();
    final allDocs = await DatabaseHelper.instance.getAllDocuments();
    final allTasks = await DatabaseHelper.instance.getAllTasks();

    final buffer = StringBuffer();
    buffer.writeln(
      'You are Focusy AI inside Zwanane — sharp, clear, practical, and directly grounded in the user\'s compiled study vault and local workspace.',
    );

    if (socraticMode) {
      buffer.writeln(
        'MODE: Socratic Tutor. Guide the user step by step using ONE concise mini-problem or check at a time from the course vault. Highlight common exam traps only when relevant, and wait for their step before moving on.',
      );
    } else {
      buffer.writeln(
        'Deliver clean, exam-accurate answers grounded strictly in the provided Zwanane context first (~180-250 words unless solving step-by-step math). Use structured bullet points or formulas when helpful.',
      );
    }

    // Layer 1: Compact Workspace Index (low-token map of what Zwanane holds)
    buffer.writeln('\n[ZWANANE WORKSPACE INDEX]');
    if (courses.isNotEmpty) {
      final courseStr = courses
          .take(12)
          .map((c) => '${c.code}${c.name.isNotEmpty ? " (${c.name})" : ""}')
          .join(', ');
      buffer.writeln('Courses: $courseStr');
    }

    if (vaults.isNotEmpty) {
      buffer.writeln('Compiled Course Vaults:');
      for (final v in vaults) {
        final topicList = v.topics
            .take(10)
            .map((t) => '${t.title} [${t.masteryStatus}]')
            .join('; ');
        buffer.writeln('- ${v.courseCode} (${v.courseTitle}): $topicList');
      }
    }

    final pendingTasks = allTasks.where((t) => !t.isCompleted).take(6).toList();
    if (pendingTasks.isNotEmpty) {
      final taskStr = pendingTasks
          .map((t) => t.isList
              ? 'List:${t.title}(${t.checklistItems.length} items)'
              : t.title)
          .join(' | ');
      buffer.writeln('Active Tasks/Lists: $taskStr');
    }

    if (allNotes.isNotEmpty) {
      final recentNotes = allNotes.take(10).map((n) {
        final cc = n.courseCode.isEmpty ? 'GEN' : n.courseCode;
        final topic = n.topic.isNotEmpty ? ' - ${n.topic}' : '';
        return '[$cc] ${n.title}$topic';
      }).join(' | ');
      buffer.writeln('Recent Notak Titles: $recentNotes');
    }

    if (allDocs.isNotEmpty) {
      final docIndex = allDocs.take(12).map((d) {
        final cc = d.courseCode.isEmpty ? 'GEN' : d.courseCode;
        return '[$cc] ${d.title} (${d.category})';
      }).join(' | ');
      buffer.writeln('Ulwazi Library Index: $docIndex');
    }

    // Layer 2: Deep Structured Vault / Topic Injection (Token-Capped)
    String summaryLabel = 'Zwanane Index';
    CourseVault? targetVault;
    if (selectedCourseCode != null && selectedCourseCode.isNotEmpty) {
      final normTarget = normalizeCode(selectedCourseCode);
      for (final v in vaults) {
        if (normalizeCode(v.courseCode) == normTarget) {
          targetVault = v;
          break;
        }
      }
    } else if (userPrompt.trim().isNotEmpty && vaults.isNotEmpty) {
      // Auto-match course code or topic keyword from user's prompt
      final lowerPrompt = userPrompt.toLowerCase();
      for (final v in vaults) {
        if (lowerPrompt.contains(v.courseCode.toLowerCase()) ||
            lowerPrompt.contains(normalizeCode(v.courseCode).toLowerCase()) ||
            lowerPrompt.contains(v.courseTitle.toLowerCase())) {
          targetVault = v;
          break;
        }
        for (final t in v.topics) {
          final words = t.title
              .toLowerCase()
              .split(RegExp(r'[^a-z0-9]+'))
              .where((w) => w.length >= 4);
          if (words.any((w) => lowerPrompt.contains(w))) {
            targetVault = v;
            break;
          }
        }
        if (targetVault != null) break;
      }
    }

    if (targetVault != null) {
      final lowerPrompt = userPrompt.toLowerCase();
      // Score topics by keyword relevance so massive vaults never overflow tokens
      final scoredTopics = targetVault.topics.map((t) {
        int score = 0;
        final keywords = '${t.title} ${t.cleanedNotes}'
            .toLowerCase()
            .split(RegExp(r'[^a-z0-9]+'))
            .where((w) => w.length >= 3)
            .toSet();
        for (final word in lowerPrompt.split(RegExp(r'[^a-z0-9]+'))) {
          if (word.length >= 3 && keywords.contains(word)) score += 2;
        }
        if (t.masteryStatus == 'needs_review') score += 1;
        return (topic: t, score: score);
      }).toList()
        ..sort((a, b) => b.score.compareTo(a.score));

      // Keep top topics within ~11,000 chars (~2,800 tokens) budget
      const int charBudget = 11000;
      int usedChars = 0;
      final List<Map<String, dynamic>> compactTopics = [];

      for (final entry in scoredTopics) {
        final t = entry.topic;
        final compactMap = {
          'topic_id': t.topicId,
          'title': t.title,
          'mastery_status': t.masteryStatus,
          'cleaned_notes': t.cleanedNotes,
          if (t.formulas.isNotEmpty) 'formulas': t.formulas,
          if (t.commonTraps.isNotEmpty) 'common_traps': t.commonTraps,
        };
        final encoded = jsonEncode(compactMap);
        if (compactTopics.isNotEmpty && usedChars + encoded.length > charBudget) {
          break;
        }
        compactTopics.add(compactMap);
        usedChars += encoded.length;
      }

      buffer.writeln(
        '\n[COMPILED COURSE VAULT: ${targetVault.courseCode} - ${targetVault.courseTitle}]',
      );
      buffer.writeln(jsonEncode({
        'course_code': targetVault.courseCode,
        'course_title': targetVault.courseTitle,
        'topics': compactTopics,
      }));
      summaryLabel =
          '${targetVault.courseCode} (${compactTopics.length}/${targetVault.topics.length} topics)';
    }

    final promptText = buffer.toString();
    final approxTokens = (promptText.length / 4).ceil();
    return GroundedContextResult(
      systemPrompt: promptText,
      summaryLabel: summaryLabel,
      estimatedTokens: approxTokens,
    );
  }
}

