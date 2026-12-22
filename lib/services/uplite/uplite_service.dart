import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../../core/database/database_helper.dart';
import '../../core/models/course_model.dart';
import '../../core/models/document_model.dart';
import '../../core/models/note_model.dart';
import '../../core/models/study_log_model.dart';
import '../../core/models/uplite_models.dart';
import '../../core/p2p/background_service.dart';
import '../../core/p2p/device_identity.dart';
import '../../core/p2p/sync_engine.dart';
import '../../core/storage/vault_service.dart';
import '../focus_room/focus_room_models.dart';

/// UPLITE Proactive Study Messenger Engine:
/// "Like WhatsApp, except ONLY your notes, books, lists & progress talk to you."
/// - Runs lossless one-time migration of legacy Debts/Debtors into 2 GENERAL Notak notes
/// - Evaluates the 5 proactive triggers on a randomized organic schedule
/// - Sends real OS notifications (Linux notify-send / Android heads-up) + sleek in-app banner
/// - Powers instant 0ms Qlinker-style interactive buttons & unpredictable chat drops.
class UpliteService extends ChangeNotifier {
  static final UpliteService instance = UpliteService._();
  UpliteService._();

  static const String _prefSettingsKey = 'pref_uplite_settings_v1';
  static const String _prefNextDropMsKey = 'pref_uplite_next_drop_ms_v1';
  static const Uuid _uuid = Uuid();
  final Random _rng = Random();

  UpliteSettings _settings = const UpliteSettings();
  List<UpliteMessage> _messages = [];
  int _unreadCount = 0;
  UpliteMessage? _activeBanner;
  Timer? _ticker;
  Timer? _bannerDismissTimer;
  bool _initialized = false;
  bool _isViewingInbox = false;
  DateTime? _nextScheduledDropAt;

  UpliteSettings get settings => _settings;
  List<UpliteMessage> get messages => List.unmodifiable(_messages);
  int get unreadCount => _unreadCount;
  UpliteMessage? get latestIncoming =>
      _messages.where((m) => !m.isUser).lastOrNull;
  UpliteMessage? get activeBanner => _activeBanner;

  Future<void> init() async {
    if (_initialized) {
      await reload();
      return;
    }
    await _loadSettings();

    // Lossless one-time Federal Reserve -> 2 GENERAL Notak notes migration
    try {
      final migrated = await DatabaseHelper.instance
          .migrateFederalReserveToNotakNotes(DeviceIdentity.instance.deviceId);
      if (migrated.migratedDebts || migrated.migratedDebtors) {
        SyncEngine.instance.notifyLocalMutation();
        SyncEngine.instance.triggerQuickSync();
      }
    } catch (e) {
      debugPrint('Uplite FR->Notak migration warning: $e');
    }

    await reload();

    // Seed welcoming opening drop + initial 3-day study pulse if inbox is brand new
    if (_messages.isEmpty) {
      await _seedFirstRunDrops();
    }

    _initialized = true;
    await _ensureNextDropScheduled();
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(minutes: 2), (_) => _onTick());
    notifyListeners();
  }

  @visibleForTesting
  void resetForTesting() {
    _ticker?.cancel();
    _bannerDismissTimer?.cancel();
    _ticker = null;
    _bannerDismissTimer = null;
    _messages = [];
    _unreadCount = 0;
    _activeBanner = null;
    _initialized = false;
    _isViewingInbox = false;
  }

  void setViewingInbox(bool viewing) {
    _isViewingInbox = viewing;
    if (viewing) {
      dismissBanner();
      markAllRead();
    }
  }

  void dismissBanner() {
    _bannerDismissTimer?.cancel();
    if (_activeBanner != null) {
      _activeBanner = null;
      notifyListeners();
    }
  }

  Future<void> reload() async {
    _messages = await DatabaseHelper.instance.getAllUpliteMessages();
    _unreadCount = await DatabaseHelper.instance.getUnreadUpliteCount();
    notifyListeners();
  }

  Future<void> markAllRead() async {
    if (_unreadCount == 0) return;
    await DatabaseHelper.instance.markAllUpliteRead();
    _unreadCount = 0;
    _messages = _messages.map((m) => m.copyWith(isRead: true)).toList();
    notifyListeners();
  }

  Future<void> clearInbox() async {
    await DatabaseHelper.instance.clearUpliteMessages();
    _messages = [];
    _unreadCount = 0;
    notifyListeners();
  }

  Future<void> _loadSettings() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefSettingsKey);
      if (raw != null && raw.trim().isNotEmpty) {
        final dec = jsonDecode(raw);
        if (dec is Map<String, dynamic>) {
          _settings = UpliteSettings.fromJson(dec);
        }
      }
      final nextMs = prefs.getInt(_prefNextDropMsKey);
      if (nextMs != null && nextMs > 0) {
        _nextScheduledDropAt = DateTime.fromMillisecondsSinceEpoch(nextMs);
      }
    } catch (_) {}
  }

  Future<void> updateSettings(UpliteSettings next) async {
    _settings = next;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefSettingsKey, jsonEncode(next.toJson()));
    } catch (_) {}
    await _scheduleNextOrganicDrop();
    notifyListeners();
  }

  Future<void> _ensureNextDropScheduled() async {
    if (_nextScheduledDropAt == null) {
      await _scheduleNextOrganicDrop();
    }
  }

  Future<void> _scheduleNextOrganicDrop() async {
    final baseMin = _settings.cadenceMinutes;
    final jitterSpan = max(12, (baseMin * 0.25).round());
    final offsetMin = baseMin + _rng.nextInt(jitterSpan * 2 + 1) - jitterSpan;
    _nextScheduledDropAt = DateTime.now().add(Duration(minutes: max(20, offsetMin)));
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_prefNextDropMsKey, _nextScheduledDropAt!.millisecondsSinceEpoch);
    } catch (_) {}
  }

  Future<void> _onTick() async {
    if (!_settings.notificationsEnabled && !_settings.inAppBannersEnabled) return;
    final now = DateTime.now();
    if (_settings.isQuietHour(now)) return;
    if (_nextScheduledDropAt != null && now.isBefore(_nextScheduledDropAt!)) return;

    await triggerProactiveNudge(fireOsNotification: _settings.notificationsEnabled);
    await _scheduleNextOrganicDrop();
  }

  Future<void> _seedFirstRunDrops() async {
    final welcome = UpliteMessage(
      id: _uuid.v4(),
      kind: UpliteMessageKind.systemInfo,
      senderLabel: 'Uplite · Study World',
      title: 'Welcome to Uplite — your study world now talks back',
      body:
          'Federal Reserve debts & debtors have been safely saved as two clean Notak notes under GENERAL ("Debts" & "Debtors").\n\n'
          'From now on, I will randomly drop neglected Focus Room courses, forgotten Ulwazi books, open lists, past Notak notes, and 3-day study graphs right into your inbox.',
      isRead: false,
      createdAt: DateTime.now().subtract(const Duration(seconds: 5)),
    );
    await DatabaseHelper.instance.insertUpliteMessage(welcome);
    await dropReadingGraph3d(fireOsNotification: false);
  }

  Future<UpliteMessage> _deliverDrop(
    UpliteMessage msg, {
    required bool fireOsNotification,
  }) async {
    final saved = _isViewingInbox ? msg.copyWith(isRead: true) : msg;
    await DatabaseHelper.instance.insertUpliteMessage(saved);
    _messages = [..._messages, saved];
    if (!saved.isRead && !saved.isUser) {
      _unreadCount++;
    }

    if (!_isViewingInbox && _settings.inAppBannersEnabled && !saved.isUser) {
      _activeBanner = saved;
      _bannerDismissTimer?.cancel();
      _bannerDismissTimer = Timer(const Duration(seconds: 7), dismissBanner);
    }

    if (fireOsNotification && !saved.isUser) {
      await BackgroundService.instance.showUpliteAlert(
        title: saved.title.isNotEmpty ? 'Uplite · ${saved.title}' : 'Uplite Study Nudge',
        body: saved.body,
        notificationId: 42890 + (saved.createdAt.millisecondsSinceEpoch % 500),
      );
    }

    notifyListeners();
    return saved;
  }

  /// Fires ONE unpredictable high-value nudge from the 5 core engines!
  Future<UpliteMessage> triggerProactiveNudge({
    bool fireOsNotification = true,
  }) async {
    // Prioritize 4-day neglected active Focus Room course if one exists (40% priority weight)
    final neglected = await _findNeglectedActiveCourses(minDays: 4);
    if (neglected.isNotEmpty && _rng.nextDouble() < 0.45) {
      return await dropNeglectCourseNudge(
        fireOsNotification: fireOsNotification,
        precomputedNeglected: neglected,
      );
    }

    final roll = _rng.nextInt(5);
    switch (roll) {
      case 0:
        return await dropRandomUlwaziDoc(fireOsNotification: fireOsNotification);
      case 1:
        return await dropRandomNotakNote(fireOsNotification: fireOsNotification);
      case 2:
        return await dropUnfinishedList(fireOsNotification: fireOsNotification);
      case 3:
        return await dropReadingGraph3d(fireOsNotification: fireOsNotification);
      default:
        return await dropNeglectCourseNudge(fireOsNotification: fireOsNotification);
    }
  }

  // ── SIGNAL 1: 4-DAY FOCUS ROOM COURSE NEGLECT DETECTOR ──
  Future<List<({CourseModel course, int daysSilent})>> _findNeglectedActiveCourses({
    int minDays = 4,
  }) async {
    final results = await Future.wait([
      DatabaseHelper.instance.getAllCourses(),
      DatabaseHelper.instance.getAllNotes(),
      DatabaseHelper.instance.getAllDocuments(),
      DatabaseHelper.instance.getAllStudyLogs(),
    ]);
    final courses = (results[0] as List<CourseModel>).where((c) => c.isActive).toList();
    final notes = results[1] as List<NoteModel>;
    final docs = results[2] as List<DocumentModel>;
    final sessions = results[3] as List<StudyLog>;

    final now = DateTime.now();
    final out = <({CourseModel course, int daysSilent})>[];

    for (final c in courses) {
      final norm = VaultService.normalizeCode(c.code);
      DateTime? lastTouch;

      for (final n in notes) {
        if (FocusCourseMatcher.noteMatchesCourse(n, c)) {
          if (lastTouch == null || n.updatedAt.isAfter(lastTouch)) lastTouch = n.updatedAt;
        }
      }
      for (final d in docs) {
        if (FocusCourseMatcher.documentMatchesCourse(d, c)) {
          if (lastTouch == null || d.updatedAt.isAfter(lastTouch)) lastTouch = d.updatedAt;
        }
      }
      for (final s in sessions) {
        if (VaultService.normalizeCode(s.courseCode) == norm) {
          if (lastTouch == null || s.timestamp.isAfter(lastTouch)) lastTouch = s.timestamp;
        }
      }

      final days = lastTouch == null ? 99 : now.difference(lastTouch).inDays;
      if (days >= minDays) {
        out.add((course: c, daysSilent: days));
      }
    }

    out.sort((a, b) => b.daysSilent.compareTo(a.daysSilent));
    return out;
  }

  Future<UpliteMessage> dropNeglectCourseNudge({
    bool fireOsNotification = false,
    List<({CourseModel course, int daysSilent})>? precomputedNeglected,
  }) async {
    final neglected = precomputedNeglected ?? await _findNeglectedActiveCourses(minDays: 4);

    if (neglected.isNotEmpty) {
      final pick = neglected[_rng.nextInt(neglected.length)];
      final daysLabel = pick.daysSilent >= 90 ? 'several days' : '${pick.daysSilent} days';
      return _deliverDrop(
        UpliteMessage(
          id: _uuid.v4(),
          kind: UpliteMessageKind.neglectCourse,
          senderLabel: 'Uplite · Focus Room',
          title: 'Check out ${pick.course.code}',
          body:
              'It\'s been $daysLabel since ${pick.course.code}'
              '${pick.course.name.isNotEmpty && pick.course.name != pick.course.code ? " (${pick.course.name})" : ""} '
              'had a note created, doc opened, or Focus Room visit. Even 10 minutes keeps momentum alive.',
          targetType: 'course',
          targetId: pick.course.id,
          courseCode: pick.course.code,
          payload: {
            'days_silent': pick.daysSilent,
            'course_name': pick.course.name,
            'color_value': pick.course.colorValue,
          },
          createdAt: DateTime.now(),
        ),
        fireOsNotification: fireOsNotification,
      );
    }

    // All active courses were touched in last 4 days — praise & pick stalest active course anyway!
    final allStale = await _findNeglectedActiveCourses(minDays: 0);
    if (allStale.isNotEmpty) {
      final top = allStale.first;
      return _deliverDrop(
        UpliteMessage(
          id: _uuid.v4(),
          kind: UpliteMessageKind.neglectCourse,
          senderLabel: 'Uplite · Focus Room',
          title: 'Active modules look warm — check ${top.course.code}',
          body:
              'Zero active modules neglected for 4+ days! ${top.course.code} is the quietest (${top.daysSilent}d ago) if you want a quick tune-up.',
          targetType: 'course',
          targetId: top.course.id,
          courseCode: top.course.code,
          payload: {
            'days_silent': top.daysSilent,
            'course_name': top.course.name,
            'color_value': top.course.colorValue,
          },
          createdAt: DateTime.now(),
        ),
        fireOsNotification: fireOsNotification,
      );
    }

    return _deliverDrop(
      UpliteMessage(
        id: _uuid.v4(),
        kind: UpliteMessageKind.systemInfo,
        senderLabel: 'Uplite · Focus Room',
        title: 'No Active Focus Room Modules Yet',
        body: 'Pin 3–4 modules in All Courses so Uplite can watch over your active study radar.',
        createdAt: DateTime.now(),
      ),
      fireOsNotification: fireOsNotification,
    );
  }

  // ── SIGNAL 2: RANDOM ULWAZI BOOK / DOC DROP ──
  Future<UpliteMessage> dropRandomUlwaziDoc({
    String? courseFilter,
    bool fireOsNotification = false,
  }) async {
    final docs = await DatabaseHelper.instance.getAllDocuments();
    final courses = await DatabaseHelper.instance.getAllCourses();
    final activeCodes = courses
        .where((c) => c.isActive)
        .map((c) => VaultService.normalizeCode(c.code))
        .toSet();

    List<DocumentModel> pool = docs;
    if (courseFilter != null && courseFilter.trim().isNotEmpty) {
      final norm = VaultService.normalizeCode(courseFilter);
      final matched = docs
          .where((d) => VaultService.normalizeCode(d.courseCode) == norm)
          .toList();
      if (matched.isNotEmpty) pool = matched;
    } else if (activeCodes.isNotEmpty && _rng.nextDouble() < 0.6) {
      final activeDocs = docs
          .where((d) => activeCodes.contains(VaultService.normalizeCode(d.courseCode)))
          .toList();
      if (activeDocs.isNotEmpty) pool = activeDocs;
    }

    if (pool.isEmpty) {
      return _deliverDrop(
        UpliteMessage(
          id: _uuid.v4(),
          kind: UpliteMessageKind.systemInfo,
          senderLabel: 'Uplite · Ulwazi Shelf',
          title: 'Ulwazi Shelf is Empty',
          body: 'Import a PDF or slide deck into Ulwazi Library and I\'ll pull surprise reads for you.',
          createdAt: DateTime.now(),
        ),
        fireOsNotification: fireOsNotification,
      );
    }

    final doc = pool[_rng.nextInt(pool.length)];
    final kb = (doc.fileSize / 1024);
    final sizeLabel = kb >= 1024
        ? '${(kb / 1024).toStringAsFixed(1)} MB'
        : '${kb.toStringAsFixed(0)} KB';

    return _deliverDrop(
      UpliteMessage(
        id: _uuid.v4(),
        kind: UpliteMessageKind.randomDoc,
        senderLabel: 'Uplite · Random Ulwazi Pull',
        title: 'Check out this doc',
        body:
            'No mission required — just skim 2 pages of "${doc.title}"'
            '${doc.courseCode.isNotEmpty ? " (${doc.courseCode})" : ""}.',
        targetType: 'document',
        targetId: doc.id,
        courseCode: doc.courseCode,
        payload: {
          'doc_title': doc.title,
          'category': doc.category,
          'size_label': sizeLabel,
          'file_hash': doc.fileHash,
        },
        createdAt: DateTime.now(),
      ),
      fireOsNotification: fireOsNotification,
    );
  }

  // ── SIGNAL 3: UNFINISHED LIST / TASK NUDGE ──
  Future<UpliteMessage> dropUnfinishedList({
    bool fireOsNotification = false,
  }) async {
    final tasks = await DatabaseHelper.instance.getAllTasks();
    final openLists = tasks.where((t) => !t.isCompleted && t.isList).toList();
    final openTasks = tasks.where((t) => !t.isCompleted && !t.isList).toList();

    if (openLists.isNotEmpty) {
      final pick = openLists[_rng.nextInt(openLists.length)];
      final totalItems = pick.checklistItems.length;
      final doneItems = pick.checklistItems.where((i) => i.isDone).length;
      final remaining = max(0, totalItems - doneItems);
      return _deliverDrop(
        UpliteMessage(
          id: _uuid.v4(),
          kind: UpliteMessageKind.unfinishedList,
          senderLabel: 'Uplite · Open Lists',
          title: 'Unfinished list waiting',
          body: totalItems > 0
              ? 'Check out "${pick.title}" — $doneItems/$totalItems done ($remaining item${remaining == 1 ? "" : "s"} left).'
              : 'Check out your open list "${pick.title}".',
          targetType: 'task',
          targetId: pick.id,
          payload: {
            'list_title': pick.title,
            'done_items': doneItems,
            'total_items': totalItems,
            'is_list': true,
          },
          createdAt: DateTime.now(),
        ),
        fireOsNotification: fireOsNotification,
      );
    }

    if (openTasks.isNotEmpty) {
      final pick = openTasks[_rng.nextInt(openTasks.length)];
      return _deliverDrop(
        UpliteMessage(
          id: _uuid.v4(),
          kind: UpliteMessageKind.unfinishedList,
          senderLabel: 'Uplite · Open Tasks',
          title: 'Pending task nudge',
          body: 'Still open on your board: "${pick.title}" (${pick.priority.toUpperCase()} priority).',
          targetType: 'task',
          targetId: pick.id,
          payload: {
            'list_title': pick.title,
            'done_items': 0,
            'total_items': 1,
            'is_list': false,
          },
          createdAt: DateTime.now(),
        ),
        fireOsNotification: fireOsNotification,
      );
    }

    return _deliverDrop(
      UpliteMessage(
        id: _uuid.v4(),
        kind: UpliteMessageKind.systemInfo,
        senderLabel: 'Uplite · Open Lists',
        title: 'All Lists & Tasks Clear ✓',
        body: 'Zero unfinished lists right now — clean slate!',
        createdAt: DateTime.now(),
      ),
      fireOsNotification: fireOsNotification,
    );
  }

  // ── SIGNAL 4: RANDOM NOTAK NOTE RESURFACE ──
  Future<UpliteMessage> dropRandomNotakNote({
    String? courseFilter,
    bool fireOsNotification = false,
  }) async {
    final notes = await DatabaseHelper.instance.getAllNotes();
    List<NoteModel> pool = notes.where((n) => n.content.trim().isNotEmpty).toList();
    if (pool.isEmpty) pool = notes;

    if (courseFilter != null && courseFilter.trim().isNotEmpty) {
      final norm = VaultService.normalizeCode(courseFilter);
      final matched = pool
          .where((n) => VaultService.normalizeCode(n.courseCode) == norm)
          .toList();
      if (matched.isNotEmpty) pool = matched;
    }

    if (pool.isEmpty) {
      return _deliverDrop(
        UpliteMessage(
          id: _uuid.v4(),
          kind: UpliteMessageKind.systemInfo,
          senderLabel: 'Uplite · Notak Memory',
          title: 'No Notak Notes Yet',
          body: 'Write your first note in Notak and I\'ll resurface ideas when you least expect it.',
          createdAt: DateTime.now(),
        ),
        fireOsNotification: fireOsNotification,
      );
    }

    final note = pool[_rng.nextInt(pool.length)];
    final cleanSnippet = note.content
        .replaceAll(RegExp(r'[#*`>|_]+'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    final preview = cleanSnippet.length > 180
        ? '${cleanSnippet.substring(0, 180)}…'
        : (cleanSnippet.isEmpty ? 'Tap to open and add notes.' : cleanSnippet);

    return _deliverDrop(
      UpliteMessage(
        id: _uuid.v4(),
        kind: UpliteMessageKind.randomNote,
        senderLabel: 'Uplite · Your Notes Talking',
        title: note.title,
        body: preview,
        targetType: 'note',
        targetId: note.id,
        courseCode: note.courseCode,
        payload: {
          'note_title': note.title,
          'topic': note.topic,
          'updated_label': DateFormat('d MMM').format(note.updatedAt),
        },
        createdAt: DateTime.now(),
      ),
      fireOsNotification: fireOsNotification,
    );
  }

  // ── SIGNAL 5: 3-DAY HD READING & STUDY GRAPH CARD ──
  Future<UpliteMessage> dropReadingGraph3d({
    bool fireOsNotification = false,
  }) async {
    final now = DateTime.now();
    final days = List.generate(3, (i) {
      final d = DateTime(now.year, now.month, now.day).subtract(Duration(days: 2 - i));
      return d;
    });

    final results = await Future.wait([
      DatabaseHelper.instance.getAllStudyLogs(),
      DatabaseHelper.instance.getAllNotes(),
      DatabaseHelper.instance.getAllDocuments(),
    ]);
    final sessions = results[0] as List<StudyLog>;
    final notes = results[1] as List<NoteModel>;
    final docs = results[2] as List<DocumentModel>;

    final series = <Map<String, dynamic>>[];
    int totalReads = 0;
    int totalNotes = 0;
    int totalFocus = 0;

    for (int i = 0; i < days.length; i++) {
      final dayStart = days[i];
      final dayEnd = dayStart.add(const Duration(days: 1));
      int reads = 0;
      int focusOpens = 0;
      int notesTouched = 0;

      for (final s in sessions) {
        final dt = s.timestamp;
        if (!dt.isBefore(dayStart) && dt.isBefore(dayEnd)) {
          if (s.sessionType == 'focus_room' || s.documentId.startsWith('focus_room:')) {
            focusOpens++;
          } else {
            reads++;
          }
        }
      }
      for (final n in notes) {
        if (!n.updatedAt.isBefore(dayStart) && n.updatedAt.isBefore(dayEnd)) {
          notesTouched++;
        }
      }
      // Also count freshly imported docs on that day as reading activity
      for (final d in docs) {
        if (!d.createdAt.isBefore(dayStart) && d.createdAt.isBefore(dayEnd)) {
          reads++;
        }
      }

      totalReads += reads;
      totalNotes += notesTouched;
      totalFocus += focusOpens;

      final label = i == 2
          ? 'Today'
          : (i == 1 ? 'Yesterday' : DateFormat('EEE d').format(dayStart));
      series.add({
        'label': label,
        'reads': reads,
        'notes': notesTouched,
        'focus': focusOpens,
      });
    }

    final totalAll = totalReads + totalNotes + totalFocus;
    final summary = totalAll > 0
        ? '3-Day Pulse: $totalReads doc read(s) · $totalNotes note update(s) · $totalFocus Focus Room visit(s).'
        : 'Quiet 3-day window — tap a random book or note right now to spark today\'s curve!';

    return _deliverDrop(
      UpliteMessage(
        id: _uuid.v4(),
        kind: UpliteMessageKind.readingGraph3d,
        senderLabel: 'Uplite · 3-Day Reading Pulse',
        title: 'Your 3-Day Study Graph',
        body: summary,
        targetType: 'graph',
        payload: {
          'days': series,
          'total_reads': totalReads,
          'total_notes': totalNotes,
          'total_focus': totalFocus,
        },
        createdAt: DateTime.now(),
      ),
      fireOsNotification: fireOsNotification,
    );
  }

  /// Combines a random Note + a random Ulwazi doc as a quick micro-study spark.
  Future<void> dropStudySpark() async {
    await dropRandomNotakNote(fireOsNotification: false);
    await dropRandomUlwaziDoc(fireOsNotification: false);
  }

  /// Instant 0ms offline Qlinker-style interactive chat inside Uplite!
  Future<void> sendUserCommand(String rawText) async {
    final text = rawText.trim();
    if (text.isEmpty) return;

    final userMsg = UpliteMessage(
      id: _uuid.v4(),
      isUser: true,
      kind: UpliteMessageKind.userChat,
      senderLabel: 'You',
      title: '',
      body: text,
      isRead: true,
      createdAt: DateTime.now(),
    );
    await DatabaseHelper.instance.insertUpliteMessage(userMsg);
    _messages = [..._messages, userMsg];
    notifyListeners();

    final lower = text.toLowerCase();

    // Check if user named a course code (e.g. "scs 2210" or "scs2209")
    final courses = await DatabaseHelper.instance.getAllCourses();
    String? matchedCourse;
    final normInput = VaultService.normalizeCode(text);
    for (final c in courses) {
      final nc = VaultService.normalizeCode(c.code);
      if (nc.length >= 4 && normInput.contains(nc)) {
        matchedCourse = c.code;
        break;
      }
    }

    if (lower.contains('graph') || lower.contains('3 day') || lower.contains('3-day') || lower.contains('progress') || lower.contains('pulse')) {
      await dropReadingGraph3d();
    } else if (lower.contains('neglect') || lower.contains('ignoring') || lower.contains('4 day') || lower.contains('focus')) {
      await dropNeglectCourseNudge();
    } else if (lower.contains('list') || lower.contains('task') || lower.contains('todo')) {
      await dropUnfinishedList();
    } else if (lower.contains('book') || lower.contains('doc') || lower.contains('pdf') || lower.contains('ulwazi') || lower.contains('read')) {
      await dropRandomUlwaziDoc(courseFilter: matchedCourse);
    } else if (lower.contains('note') || lower.contains('notak')) {
      await dropRandomNotakNote(courseFilter: matchedCourse);
    } else if (lower.contains('spark')) {
      await dropStudySpark();
    } else if (matchedCourse != null) {
      await dropRandomUlwaziDoc(courseFilter: matchedCourse);
      await dropRandomNotakNote(courseFilter: matchedCourse);
    } else {
      // Completely unpredictable serendipity drop!
      await triggerProactiveNudge(fireOsNotification: false);
    }
  }
}
