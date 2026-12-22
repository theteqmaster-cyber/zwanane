import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart';
import 'package:path_provider/path_provider.dart';

import '../constants/constants.dart';
import '../models/note_model.dart';
import '../models/task_model.dart';

class AppStorage {
  static final AppStorage instance = AppStorage._internal();
  Directory? _rootDir;

  AppStorage._internal();

  /// Redirects all storage (database, blobs, updates, ...) to [dir].
  /// Intended for tests only, so they never touch the real `~/Zwanane` data.
  /// Pass `null` to restore default resolution.
  @visibleForTesting
  void overrideRootDirForTesting(Directory? dir) {
    _rootDir = dir;
  }

  /// Gets the dedicated user-visible Zwanane directory:
  /// On Linux: ~/Zwanane/
  /// On Android: /storage/emulated/0/Documents/Zwanane or app documents
  Future<Directory> get rootDir async {
    if (_rootDir != null) return _rootDir!;

    if (Platform.isLinux || Platform.isMacOS || Platform.isWindows) {
      final home = Platform.environment['HOME'] ?? Platform.environment['USERPROFILE'];
      if (home != null) {
        final dir = Directory(join(home, 'Zwanane'));
        if (!await dir.exists()) {
          await dir.create(recursive: true);
        }
        _rootDir = dir;
        return dir;
      }
    }

    final docDir = await getApplicationDocumentsDirectory();
    final dir = Directory(join(docDir.path, 'Zwanane'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    _rootDir = dir;
    return dir;
  }

  /// Path to zwanane.db
  Future<File> get dbFile async {
    final root = await rootDir;
    return File(join(root.path, AppConstants.dbName));
  }

  /// Folder for human-readable markdown notes: ~/Zwanane/notes/
  Future<Directory> get notesDir async {
    final root = await rootDir;
    final dir = Directory(join(root.path, 'notes'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  /// Folder for human-readable markdown tasks: ~/Zwanane/tasks/
  Future<Directory> get tasksDir async {
    final root = await rootDir;
    final dir = Directory(join(root.path, 'tasks'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  /// Folder for Ulwazi library books and slides: ~/Zwanane/library/
  Future<Directory> get libraryDir async {
    final root = await rootDir;
    final dir = Directory(join(root.path, 'library'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  /// Folder for content-addressable blobs (shared across Ulwazi & Federal Reserve): ~/Zwanane/blobs/
  Future<Directory> get blobsDir async {
    final root = await rootDir;
    final dir = Directory(join(root.path, 'blobs'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  /// Folder for MShare received files: ~/Zwanane/transfers/
  Future<Directory> get transfersDir async {
    final root = await rootDir;
    final dir = Directory(join(root.path, 'transfers'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  /// Folder for MFlix anime & movies: ~/Zwanane/mflix/
  Future<Directory> get mflixDir async {
    final root = await rootDir;
    final dir = Directory(join(root.path, AppConstants.mflixDirName));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  /// Folder for financial reports & exports: ~/Zwanane/reports/
  Future<Directory> get reportsDir async {
    final root = await rootDir;
    final dir = Directory(join(root.path, 'reports'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  /// Folder for self-hosted and received app update packages: ~/Zwanane/updates/
  Future<Directory> get updatesDir async {
    final root = await rootDir;
    final dir = Directory(join(root.path, 'updates'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  /// Folder for cached document thumbnails: ~/Zwanane/thumbnails/
  Future<Directory> get thumbnailsDir async {
    final root = await rootDir;
    final dir = Directory(join(root.path, 'thumbnails'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  /// Folder for compiled Focusy course knowledge vaults: ~/Zwanane/zwanane_vault/
  Future<Directory> get vaultDir async {
    final root = await rootDir;
    final dir = Directory(join(root.path, 'zwanane_vault'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  /// Cached 24-hour Morning Press edition: ~/Zwanane/morning_press.json
  Future<File> get morningPressFile async {
    final root = await rootDir;
    return File(join(root.path, 'morning_press.json'));
  }

  /// Append-only telemetry & poetic survey log: ~/Zwanane/telemetry_survey.jsonl
  Future<File> get telemetrySurveyFile async {
    final root = await rootDir;
    return File(join(root.path, 'telemetry_survey.jsonl'));
  }

  /// Folder for Timio Curated Analytics data, playbook, and zero-rebuild blueprints:
  /// ~/Zwanane/timio_analytics/
  Future<Directory> get timioAnalyticsDir async {
    final root = await rootDir;
    final dir = Directory(join(root.path, 'timio_analytics'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  /// Archived historical curated analytics editions: ~/Zwanane/timio_analytics/editions/
  Future<Directory> get timioAnalyticsEditionsDir async {
    final base = await timioAnalyticsDir;
    final dir = Directory(join(base.path, 'editions'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  /// Append-only Timio behavioral + Zwanane engagement event ledger:
  /// ~/Zwanane/timio_analytics/raw_events.jsonl
  Future<File> get timioRawEventsFile async {
    final dir = await timioAnalyticsDir;
    return File(join(dir.path, 'raw_events.jsonl'));
  }

  /// Latest auto-exported raw snapshot for curation passes:
  /// ~/Zwanane/timio_analytics/raw_snapshot.json
  Future<File> get timioRawSnapshotFile async {
    final dir = await timioAnalyticsDir;
    return File(join(dir.path, 'raw_snapshot.json'));
  }

  /// Active zero-rebuild curated dashboard blueprint rendered by Timio Analytics:
  /// ~/Zwanane/timio_analytics/analytics_blueprint.json
  Future<File> get timioBlueprintFile async {
    final dir = await timioAnalyticsDir;
    return File(join(dir.path, 'analytics_blueprint.json'));
  }

  /// Rules & curation playbook living alongside Timio analytics data:
  /// ~/Zwanane/timio_analytics/ANALYTICS_PLAYBOOK.md
  Future<File> get timioPlaybookFile async {
    final dir = await timioAnalyticsDir;
    return File(join(dir.path, 'ANALYTICS_PLAYBOOK.md'));
  }

  /// Folder for mReceipt Local Sanitization Workbench & Zero-Rebuild Spending Analytics:
  /// ~/Zwanane/mreceipt_analytics/
  Future<Directory> get mReceiptAnalyticsDir async {
    final root = await rootDir;
    final dir = Directory(join(root.path, 'mreceipt_analytics'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<File> get mReceiptRawExportFile async {
    final dir = await mReceiptAnalyticsDir;
    return File(join(dir.path, 'raw_export.json'));
  }

  Future<File> get mReceiptSanitizedCsvFile async {
    final dir = await mReceiptAnalyticsDir;
    return File(join(dir.path, 'sanitized_receipts.csv'));
  }

  Future<File> get mReceiptSanitizedJsonFile async {
    final dir = await mReceiptAnalyticsDir;
    return File(join(dir.path, 'sanitized_overrides.json'));
  }

  Future<File> get mReceiptBlueprintFile async {
    final dir = await mReceiptAnalyticsDir;
    return File(join(dir.path, 'spending_blueprint.json'));
  }

  Future<File> get mReceiptPlaybookFile async {
    final dir = await mReceiptAnalyticsDir;
    return File(join(dir.path, 'MRECEIPT_PLAYBOOK.md'));
  }

  /// Human-readable synced export of Zwanane App Reviews & Bug Reports:
  /// ~/Zwanane/zwanane_reviews.json
  Future<File> get reviewsExportFile async {
    final root = await rootDir;
    return File(join(root.path, 'zwanane_reviews.json'));
  }

  /// Saves a lecture note as a clean Markdown (.md) file inside ~/Zwanane/notes/
  Future<File?> exportNoteToMarkdown(NoteModel note) async {
    try {
      final dir = await notesDir;
      String safeTitle = note.title
          .replaceAll(RegExp(r'[\r\n\t]+'), ' ')
          .replaceAll(RegExp(r'[\\/:*?"<>|]'), '_')
          .trim();
      if (safeTitle.length > 60) {
        final shortId = note.id.length >= 8 ? note.id.substring(0, 8) : note.id;
        safeTitle = '${safeTitle.substring(0, 50).trim()}_$shortId';
      }
      final fileName = safeTitle.isNotEmpty ? '$safeTitle.md' : 'note_${note.id.substring(0, 8)}.md';
      final file = File(join(dir.path, fileName));

      final buffer = StringBuffer();
      buffer.writeln('# ${note.title}');
      buffer.writeln();
      if (note.courseCode.isNotEmpty) buffer.writeln('- **Course:** ${note.courseCode}');
      if (note.topic.isNotEmpty) buffer.writeln('- **Topic:** ${note.topic}');
      if (note.lecturer.isNotEmpty) buffer.writeln('- **Lecturer:** ${note.lecturer}');
      if (note.tags.isNotEmpty) buffer.writeln('- **Tags:** ${note.tags.join(', ')}');
      buffer.writeln('- **Last Updated:** ${note.updatedAt.toIso8601String()}');
      buffer.writeln();
      buffer.writeln('---');
      buffer.writeln();
      buffer.writeln(note.content);

      return await file.writeAsString(buffer.toString(), flush: true);
    } catch (e) {
      debugPrint('Warning: Could not export note ${note.id} to markdown: $e');
      return null;
    }
  }

  /// Creates a conflict copy file to prevent silent overwriting of simultaneous edits
  Future<File?> createConflictCopy(NoteModel note, String deviceSource) async {
    try {
      final dir = await notesDir;
      String safeTitle = note.title
          .replaceAll(RegExp(r'[\r\n\t]+'), ' ')
          .replaceAll(RegExp(r'[\\/:*?"<>|]'), '_')
          .trim();
      if (safeTitle.length > 50) {
        safeTitle = safeTitle.substring(0, 50).trim();
      }
      final safeDevice = deviceSource
          .replaceAll(RegExp(r'[\r\n\t]+'), ' ')
          .replaceAll(RegExp(r'[\\/:*?"<>|\s]'), '_');
      final dateStr = DateTime.now().toIso8601String().replaceAll(':', '-').split('.').first;
      final fileName = '${safeTitle}_(Conflict_${safeDevice}_$dateStr).md';
      final file = File(join(dir.path, fileName));

      final buffer = StringBuffer();
      buffer.writeln('# ${note.title} [CONFLICT COPY]');
      buffer.writeln();
      buffer.writeln('> [!WARNING]');
      buffer.writeln('> Conflict copy preserved from device: $deviceSource at ${DateTime.now().toIso8601String()}');
      buffer.writeln();
      if (note.courseCode.isNotEmpty) buffer.writeln('- **Course:** ${note.courseCode}');
      if (note.topic.isNotEmpty) buffer.writeln('- **Topic:** ${note.topic}');
      if (note.lecturer.isNotEmpty) buffer.writeln('- **Lecturer:** ${note.lecturer}');
      if (note.tags.isNotEmpty) buffer.writeln('- **Tags:** ${note.tags.join(', ')}');
      buffer.writeln('- **Last Updated:** ${note.updatedAt.toIso8601String()}');
      buffer.writeln();
      buffer.writeln('---');
      buffer.writeln();
      buffer.writeln(note.content);

      return await file.writeAsString(buffer.toString(), flush: true);
    } catch (e) {
      debugPrint('Warning: Could not create conflict copy for note ${note.id}: $e');
      return null;
    }
  }

  /// Saves an Okum task or quick note as a Markdown file inside ~/Zwanane/tasks/
  Future<File?> exportTaskToMarkdown(TaskModel task) async {
    try {
      final dir = await tasksDir;
      String safeTitle = task.title
          .replaceAll(RegExp(r'[\r\n\t]+'), ' ')
          .replaceAll(RegExp(r'[\\/:*?"<>|]'), '_')
          .trim();
      if (safeTitle.length > 60) {
        final shortId = task.id.length >= 8 ? task.id.substring(0, 8) : task.id;
        safeTitle = '${safeTitle.substring(0, 50).trim()}_$shortId';
      }
      final prefix = task.isQuickNote ? 'quick_' : 'task_';
      final fileName = '$prefix${safeTitle.isNotEmpty ? safeTitle : task.id.substring(0, 8)}.md';
      final file = File(join(dir.path, fileName));

      final buffer = StringBuffer();
      buffer.writeln('# ${task.title}');
      buffer.writeln('- **Category:** ${task.priority.toUpperCase()}');
      buffer.writeln('- **Status:** ${task.isCompleted ? "Completed" : "Pending"}');
      buffer.writeln('- **Updated:** ${task.updatedAt.toIso8601String()}');
      if (task.dueDate != null) buffer.writeln('- **Due Date:** ${task.dueDate!.toIso8601String()}');
      buffer.writeln();
      buffer.writeln(task.description);

      return await file.writeAsString(buffer.toString(), flush: true);
    } catch (e) {
      debugPrint('Warning: Could not export task ${task.id} to markdown: $e');
      return null;
    }
  }
}
