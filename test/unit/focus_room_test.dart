import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:zwanane/core/database/database_helper.dart';
import 'package:zwanane/core/models/course_model.dart';
import 'package:zwanane/core/models/document_model.dart';
import 'package:zwanane/core/models/note_model.dart';
import 'package:zwanane/core/models/study_log_model.dart';
import 'package:zwanane/core/models/task_model.dart';
import 'package:zwanane/core/models/timio_model.dart';
import 'package:zwanane/core/navigation/app_navigation.dart';
import 'package:zwanane/core/news/morning_press_service.dart';
import 'package:zwanane/core/storage/app_storage.dart';
import 'package:zwanane/services/focus_room/course_focus_workspace_screen.dart';
import 'package:zwanane/services/focus_room/dashboard_focus_stage.dart';
import 'package:zwanane/services/focus_room/focus_room_hub_screen.dart';
import 'package:zwanane/services/focus_room/focus_room_models.dart';
import 'package:zwanane/services/focus_room/focus_room_service.dart';
import 'package:zwanane/services/focus_room/widgets/focus_side_panels.dart';
import 'package:zwanane/services/notak/widgets/diary_paper_background.dart';
import 'package:zwanane/services/timio/timio_service.dart';
import 'package:zwanane/services/ulwazi/academic_tracker/widgets/study_graph_painter.dart';

import '../helpers/temp_storage.dart';

void main() {
  useTempStorage();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    TimioService.instance.resetForTesting();
    DatabaseHelper.instance.resetFocusRoomOpenDebounceForTesting();
    AppNavigation.currentTab.value = 0;
    AppNavigation.focusRoomOpen.value = false;
    final db = await DatabaseHelper.instance.database;
    await db.delete('courses');
    await db.delete('notes');
    await db.delete('documents');
    await db.delete('tasks');
    await db.delete('study_logs');
    await db.delete('timio_blocks');
    await db.delete('sync_events');
  });

  tearDown(() {
    TimioService.instance.resetForTesting();
  });

  group('FocusCourseMatcher unit tests', () {
    final now = DateTime(2026, 12, 4, 8, 0);
    final course = CourseModel(
      id: 'c_1',
      code: 'SCS 2203',
      name: 'Adv. Math Structures',
      colorValue: 0xFF10B981,
      isActive: true,
      createdAt: now,
      updatedAt: now,
    );

    test('normalizes course codes across spaces, hyphens, underscores & case', () {
      expect(FocusCourseMatcher.normalizeCode('SCS 2203'), 'SCS2203');
      expect(FocusCourseMatcher.normalizeCode('scs-2203'), 'SCS2203');
      expect(FocusCourseMatcher.normalizeCode('scs_2203'), 'SCS2203');
      expect(FocusCourseMatcher.canonicalHashtag('SCS 2203'), 'scs2203');
      expect(FocusCourseMatcher.displayHashtag('SCS 2203'), '#scs2203');
      expect(FocusCourseMatcher.codesMatch('SCS 2203', 'scs2203'), isTrue);
      expect(FocusCourseMatcher.codesMatch('SCS 2203', 'SCS 2204'), isFalse);
    });

    test('matches notes and documents by normalized courseCode', () {
      final matchingNote = NoteModel(
        id: 'n1',
        title: 'Graph Theory',
        content: 'Trees and paths',
        courseCode: 'scs2203',
        createdAt: now,
        updatedAt: now,
      );
      final otherNote = NoteModel(
        id: 'n2',
        title: 'OS Scheduling',
        content: 'Round robin',
        courseCode: 'SCS 2204',
        createdAt: now,
        updatedAt: now,
      );
      final matchingDoc = DocumentModel(
        id: 'd1',
        title: 'Week 3 Slides',
        fileName: 'week3.pdf',
        fileSize: 2048,
        mimeType: 'application/pdf',
        fileHash: 'hash1',
        courseCode: 'SCS 2203',
        createdAt: now,
        updatedAt: now,
      );

      expect(FocusCourseMatcher.noteMatchesCourse(matchingNote, course), isTrue);
      expect(FocusCourseMatcher.noteMatchesCourse(otherNote, course), isFalse);
      expect(FocusCourseMatcher.documentMatchesCourse(matchingDoc, course), isTrue);
    });

    test('matches Okum tasks strictly via #coursecode hashtags without schema changes', () {
      final taggedInTitle = TaskModel(
        id: 't1',
        title: 'Finish induction proof sheet #scs2203',
        createdAt: now,
        updatedAt: now,
      );
      final taggedWithUnderscore = TaskModel(
        id: 't2',
        title: 'Review past paper',
        description: 'Focus on Q4 #SCS_2203 #urgent',
        createdAt: now,
        updatedAt: now,
      );
      final untaggedPlainMention = TaskModel(
        id: 't3',
        title: 'Read SCS 2203 chapter without hashtag',
        createdAt: now,
        updatedAt: now,
      );
      final differentCourse = TaskModel(
        id: 't4',
        title: 'OS lab report #scs2204',
        createdAt: now,
        updatedAt: now,
      );

      expect(FocusCourseMatcher.taskMatchesCourse(taggedInTitle, course), isTrue);
      expect(FocusCourseMatcher.taskMatchesCourse(taggedWithUnderscore, course), isTrue);
      expect(FocusCourseMatcher.taskMatchesCourse(untaggedPlainMention, course), isFalse);
      expect(FocusCourseMatcher.taskMatchesCourse(differentCourse, course), isFalse);
    });

    test('appends canonical hashtag once and strips it cleanly for course-room display', () {
      expect(
        FocusCourseMatcher.appendCourseHashtag('Solve tutorial 5', 'SCS 2203'),
        'Solve tutorial 5 #scs2203',
      );
      expect(
        FocusCourseMatcher.appendCourseHashtag('Solve tutorial 5 #SCS_2203', 'SCS 2203'),
        'Solve tutorial 5 #SCS_2203',
      );
      expect(
        FocusCourseMatcher.stripCourseHashtagForDisplay(
          'Solve tutorial 5 #scs2203 #urgent',
          'SCS 2203',
        ),
        'Solve tutorial 5 #urgent',
      );
    });

    test('detects Timio blocks referencing a course', () {
      final block = TimioBlock(
        id: 'b1',
        title: 'Deep revision SCS 2203',
        startTime: now,
        endTime: now.add(const Duration(hours: 1)),
        createdAt: now,
        updatedAt: now,
      );
      expect(FocusCourseMatcher.timioBlockMentionsCourse(block, course), isTrue);
    });
  });

  group('FocusRoomService & AppNavigation tests', () {
    test('AppNavigation.toFocusRoom opens hidden Focus Room on tab 0 and toHome closes it', () {
      AppNavigation.toFocusRoom(null);
      expect(AppNavigation.currentTab.value, 0);
      expect(AppNavigation.focusRoomOpen.value, isTrue);

      AppNavigation.toHome(null);
      expect(AppNavigation.currentTab.value, 0);
      expect(AppNavigation.focusRoomOpen.value, isFalse);
    });

    test('recordFocusRoomOpen tracks Focus Room opens with 60s debounce without polluting doc study counts', () async {
      final first = await DatabaseHelper.instance.recordFocusRoomOpen(
        courseCode: 'SCS 2203',
        originDeviceId: 'dev_test',
      );
      expect(first, isTrue);

      // Immediate second call within 60s is debounced
      final debounced = await DatabaseHelper.instance.recordFocusRoomOpen(
        courseCode: 'SCS 2203',
        originDeviceId: 'dev_test',
      );
      expect(debounced, isFalse);

      // Explicit bypass logs another Focus Room session
      final second = await DatabaseHelper.instance.recordFocusRoomOpen(
        courseCode: 'SCS 2204',
        originDeviceId: 'dev_test',
        bypassDebounce: true,
      );
      expect(second, isTrue);

      final logs = await DatabaseHelper.instance.getAllStudyLogs();
      expect(logs.where((l) => l.isFocusRoomOpen).length, 2);
      expect(logs.first.sessionType, StudyLog.focusRoomSessionType);

      final analytics = await DatabaseHelper.instance.getStudyAnalytics();
      expect(analytics['focusRoomOpens'], 2);
      expect(analytics['totalOpens'], 0); // Does not inflate document open count
      expect((analytics['topMaterials'] as List), isEmpty);

      final daily = List<Map<String, dynamic>>.from(analytics['daily'] as List);
      expect(daily.last['focusRoom'], 2);
    });

    test('loadLobbySnapshot includes only active courses with honest scoped counts', () async {
      final now = DateTime.now();
      final activeA = CourseModel(
        id: 'c_a',
        code: 'SCS 2203',
        name: 'Discrete Structures',
        colorValue: 0xFF10B981,
        isActive: true,
        createdAt: now,
        updatedAt: now,
      );
      final activeB = CourseModel(
        id: 'c_b',
        code: 'SCS 2204',
        name: 'Operating Systems',
        colorValue: 0xFF0EA5E9,
        isActive: true,
        createdAt: now,
        updatedAt: now,
      );
      final inactiveC = CourseModel(
        id: 'c_c',
        code: 'SCS 1101',
        name: 'Archived Intro',
        colorValue: 0xFF6366F1,
        isActive: false,
        createdAt: now,
        updatedAt: now,
      );

      await DatabaseHelper.instance.insertCourse(activeA, 'dev_test');
      await DatabaseHelper.instance.insertCourse(activeB, 'dev_test');
      await DatabaseHelper.instance.insertCourse(inactiveC, 'dev_test');

      await DatabaseHelper.instance.upsertNote(
        NoteModel(
          id: 'n_a1',
          title: 'Recurrence Relations',
          content: 'Master theorem notes',
          courseCode: 'SCS 2203',
          createdAt: now,
          updatedAt: now,
        ),
        'dev_test',
      );
      await DatabaseHelper.instance.upsertDocument(
        DocumentModel(
          id: 'd_a1',
          title: 'Lecture 1 PDF',
          fileName: 'lec1.pdf',
          fileSize: 5000,
          mimeType: 'application/pdf',
          fileHash: 'h_a1',
          courseCode: 'SCS 2203',
          category: 'Slides',
          createdAt: now,
          updatedAt: now,
        ),
        'dev_test',
      );
      await DatabaseHelper.instance.upsertDocument(
        DocumentModel(
          id: 'd_old',
          title: 'Old Semester Book',
          fileName: 'old.pdf',
          fileSize: 9000,
          mimeType: 'application/pdf',
          fileHash: 'h_old',
          courseCode: 'SCS 1101',
          category: 'Books',
          createdAt: now,
          updatedAt: now,
        ),
        'dev_test',
      );
      await DatabaseHelper.instance.upsertTask(
        TaskModel(
          id: 't_a1',
          title: 'Complete Tutorial 2 #scs2203',
          createdAt: now,
          updatedAt: now,
        ),
        'dev_test',
      );
      await DatabaseHelper.instance.upsertTask(
        TaskModel(
          id: 't_noise',
          title: 'Buy groceries #home',
          createdAt: now,
          updatedAt: now,
        ),
        'dev_test',
      );

      final snap = await FocusRoomService.loadLobbySnapshot();
      expect(snap.totalCourses, 3);
      expect(snap.totalLibraryDocs, 2);
      expect(snap.bundles.length, 2);
      expect(snap.bundles.map((b) => b.course.code), ['SCS 2203', 'SCS 2204']);

      final scs2203 = snap.bundles.first;
      expect(scs2203.notes.length, 1);
      expect(scs2203.documents.length, 1);
      expect(scs2203.openTaskCount, 1);
    });
  });

  group('Focus Room Widget Tests (Desktop-First & Mobile Inclusion)', () {
    Future<CourseModel> seedCourseWithData() async {
      final now = DateTime.now();
      final active = CourseModel(
        id: 'c_active',
        code: 'SCS 2203',
        name: 'Adv. Math Structures',
        colorValue: 0xFF10B981,
        isActive: true,
        createdAt: now,
        updatedAt: now,
      );
      final inactive = CourseModel(
        id: 'c_inactive',
        code: 'SCS 1101',
        name: 'Old Module',
        colorValue: 0xFF6366F1,
        isActive: false,
        createdAt: now,
        updatedAt: now,
      );
      await DatabaseHelper.instance.insertCourse(active, 'dev_test');
      await DatabaseHelper.instance.insertCourse(inactive, 'dev_test');

      await DatabaseHelper.instance.upsertNote(
        NoteModel(
          id: 'note_1',
          title: 'Graph Isomorphism',
          content: 'Graph Isomorphism\nTwo graphs are isomorphic iff they preserve adjacency.',
          courseCode: 'SCS 2203',
          createdAt: now,
          updatedAt: now,
        ),
        'dev_test',
      );
      await DatabaseHelper.instance.upsertDocument(
        DocumentModel(
          id: 'doc_1',
          title: 'Past Paper 2025',
          fileName: 'past_paper.pdf',
          fileSize: 4096,
          mimeType: 'application/pdf',
          fileHash: 'hash_doc_1',
          courseCode: 'SCS 2203',
          category: 'Papers',
          createdAt: now,
          updatedAt: now,
        ),
        'dev_test',
      );
      await DatabaseHelper.instance.upsertTask(
        TaskModel(
          id: 'task_1',
          title: 'Practice induction proofs #scs2203',
          createdAt: now,
          updatedAt: now,
        ),
        'dev_test',
      );
      return active;
    }

    testWidgets('FocusRoomHubScreen shows active course cards and hides inactive modules',
        (tester) async {
      await tester.runAsync(() async {
        await seedCourseWithData();
      });

      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        const MaterialApp(home: FocusRoomHubScreen()),
      );
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 120)));
      await tester.pumpAndSettle();

      expect(find.text('Focus Room'), findsOneWidget);
      expect(find.text('SCS 2203'), findsOneWidget);
      expect(find.text('Adv. Math Structures'), findsOneWidget);
      expect(find.text('1 note'), findsOneWidget);
      expect(find.text('1 doc'), findsOneWidget);
      expect(find.text('1 task'), findsOneWidget);
      // Inactive module must not appear
      expect(find.text('SCS 1101'), findsNothing);
    });

    testWidgets('CourseFocusWorkspaceScreen supports Single/Split mode, draggable divider, and 3 expandable panels on Desktop',
        (tester) async {
      late CourseModel course;
      await tester.runAsync(() async {
        course = await seedCourseWithData();
      });

      tester.view.physicalSize = const Size(1360, 840);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          home: CourseFocusWorkspaceScreen(
            initialCourse: course,
            activeCourses: [course],
          ),
        ),
      );
      for (int i = 0; i < 20 && find.text('Notak Notes').evaluate().isEmpty; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
        await tester.pump();
      }
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
      await tester.pumpAndSettle();

      // Default desktop studio starts in Split mode with draggable divider + Left/Right panels
      expect(find.byKey(const Key('focus_split_divider')), findsOneWidget);
      expect(find.text('Notak Notes'), findsOneWidget);
      expect(find.text('Ulwazi Docs'), findsOneWidget);
      expect(find.text('Okum Tasks'), findsOneWidget);

      // Drag the split divider sideways cleanly
      await tester.drag(find.byKey(const Key('focus_split_divider')), const Offset(90, 0));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // Switch to Single pane mode -> split divider disappears
      await tester.tap(find.text('Single'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('focus_split_divider')), findsNothing);

      // Switch back to Split mode
      await tester.tap(find.text('Split'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('focus_split_divider')), findsOneWidget);

      // Expand Bottom Okum Tasks panel and verify course task is displayed cleanly without #scs2203 clutter
      await tester.tap(find.text('Okum Tasks'));
      await tester.pumpAndSettle();
      expect(find.text('Practice induction proofs'), findsOneWidget);

      // Verify Focus Room Ulwazi docs render cover thumbnails & support List/Grid toggle cleanly
      expect(find.byType(FocusDocThumbnail), findsWidgets);
      final docsViewToggle = find.byKey(const Key('focus_docs_view_toggle'));
      expect(docsViewToggle, findsOneWidget);
      await tester.tap(docsViewToggle);
      await tester.pumpAndSettle();
      expect(find.byType(GridView), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(docsViewToggle);
      await tester.pumpAndSettle();

      // Open a Notak note in LeftV -> must render pure Notak ruled diary paper & PatrickHand (never wrapped Read mode)
      await tester.tap(find.text('Graph Isomorphism').first);
      await tester.pumpAndSettle();
      expect(find.byType(DiaryPaperBackground), findsOneWidget);
      expect(find.byKey(const Key('focus_notak_diary_field')), findsOneWidget);
      expect(find.text('Edit'), findsNothing);
      expect(find.text('Read'), findsNothing);

      // Quick-add a task inside the bottom panel and verify it auto-tags #scs2203 in SQLite
      await tester.enterText(
        find.widgetWithText(
          TextField,
          'Quick add task for SCS 2203 (auto-tagged #scs2203)...',
        ),
        'Solve pigeonhole exercises',
      );
      await tester.tap(find.text('Add'));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 120)));
      await tester.pumpAndSettle();

      expect(find.text('Solve pigeonhole exercises'), findsOneWidget);
      final savedTasks = await tester.runAsync(() => DatabaseHelper.instance.getAllTasks());
      expect(
        savedTasks!.any((t) => t.title == 'Solve pigeonhole exercises #scs2203'),
        isTrue,
      );
    });

    testWidgets('CourseFocusWorkspaceScreen renders mobile dock without overflow on phone viewport',
        (tester) async {
      late CourseModel course;
      await tester.runAsync(() async {
        course = await seedCourseWithData();
      });

      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          home: CourseFocusWorkspaceScreen(
            initialCourse: course,
            activeCourses: [course],
          ),
        ),
      );
      for (int i = 0; i < 20 && find.text('Notes (1)').evaluate().isEmpty; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
        await tester.pump();
      }
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
      await tester.pumpAndSettle();

      expect(find.text('Notes (1)'), findsOneWidget);
      expect(find.text('Docs (1)'), findsOneWidget);
      expect(find.text('Tasks (1)'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pump(const Duration(milliseconds: 250));
    });

    testWidgets('FocusRoomHubScreen renders 3-line Study & Focus Room Activity graph',
        (tester) async {
      await tester.runAsync(() async {
        await seedCourseWithData();
        await DatabaseHelper.instance.recordFocusRoomOpen(
          courseCode: 'SCS 2203',
          originDeviceId: 'dev_test',
        );
      });

      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        const MaterialApp(home: FocusRoomHubScreen()),
      );
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 140)));
      await tester.pumpAndSettle();

      expect(find.text('Study & Focus Room Activity'), findsOneWidget);
      expect(find.text('Focus Room (1)'), findsOneWidget);
      expect(
        find.byWidgetPredicate(
          (w) => w is CustomPaint && w.painter is StudyGraphPainter,
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('DashboardFocusStage hides Focus Room upstairs and slides open/closed cleanly',
        (tester) async {
      await tester.runAsync(() async {
        await seedCourseWithData();
        // Seed a locked today edition on temp disk so Morning Press never hits live network in tests
        MorningPressService.instance.resetCacheForTesting();
        final cached = DailyEdition(
          dateKey: MorningPressService.todayDateKey(),
          generatedAt: DateTime.now(),
          usedGroqDigest: true,
          cards: [
            const PressCard(
              slotId: 'systems',
              columnLabel: 'Systems & Dev',
              title: 'Test Systems Story',
              summary: 'Summary one.',
              takeaway: 'Takeaway one.',
              sourceName: 'Hacker News',
            ),
            const PressCard(
              slotId: 'ai_frontier',
              columnLabel: 'AI & Frontier Tech',
              title: 'Test AI Story',
              summary: 'Summary two.',
              takeaway: 'Takeaway two.',
              sourceName: 'Hugging Face',
            ),
            const PressCard(
              slotId: 'regional',
              columnLabel: 'Regional Pulse',
              title: 'Test Regional Story',
              summary: 'Summary three.',
              takeaway: 'Takeaway three.',
              sourceName: 'TechZim',
            ),
            const PressCard(
              slotId: 'wildcard',
              columnLabel: 'Wildcard & Curiosity',
              title: 'Test Wildcard Story',
              summary: 'Summary four.',
              takeaway: 'Takeaway four.',
              sourceName: 'Quanta Magazine',
            ),
            MorningPressService.closingCard,
          ],
        );
        final file = await AppStorage.instance.morningPressFile;
        await file.writeAsString(jsonEncode(cached.toJson()), flush: true);
      });

      tester.view.physicalSize = const Size(1280, 840);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        const MaterialApp(home: DashboardFocusStage()),
      );
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await tester.pump();

      // Ground floor Normal Dashboard is visible; Focus Room is closed
      expect(find.byKey(const Key('dashboard_switch_focus_room')), findsOneWidget);
      expect(find.byKey(const Key('dashboard_top_focus_pull_handle')), findsNothing);

      // Open Focus Room cleanly via AppNavigation.toFocusRoom
      AppNavigation.toFocusRoom(null);
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 180)));
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text('Active Study Rooms'), findsOneWidget);
      expect(find.text('Scroll from bottom to raise Dashboard'), findsNothing);
      expect(find.byKey(const Key('focus_room_bottom_raise_handle')), findsNothing);
      expect(find.byKey(const Key('focus_room_return_dashboard_btn')), findsOneWidget);

      // Return to Normal Dashboard cleanly via the header Dashboard button
      await tester.tap(find.byKey(const Key('focus_room_return_dashboard_btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(AppNavigation.focusRoomOpen.value, isFalse);
      expect(find.text('Active Study Rooms'), findsNothing);
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 120)));
      await tester.pump(const Duration(milliseconds: 250));
    });
  });

  group('Gateway-Grade Morning Press Engine Tests', () {
    test('parseRssOrAtomFeed extracts pubDate and media:content imageUrl cleanly', () {
      const xml = '''
        <rss version="2.0" xmlns:media="http://search.yahoo.com/mrss/">
          <channel>
            <item>
              <title>Mathematicians Prove Perfect Fairness Is Impossible</title>
              <pubDate>Wed, 02 Dec 2026 14:55:00 GMT</pubDate>
              <media:content url="https://cdn.quantamagazine.org/fairness.jpg" medium="image" />
              <description>Researchers constructed a counterexample showing envy-free division is not universally achievable.</description>
              <link>https://www.quantamagazine.org/fairness/</link>
            </item>
          </channel>
        </rss>
      ''';

      final items = MorningPressService.parseRssOrAtomFeed(xml);
      expect(items, hasLength(1));
      expect(items.first.imageUrl, 'https://cdn.quantamagazine.org/fairness.jpg');
      expect(items.first.publishedAt, isNotEmpty);
      expect(items.first.publishedAt, contains('2026'));
    });

    test('sanitizeSnippet cleans arXiv boilerplate, HN raw dumps, and bare Comments', () {
      final cleanedArxiv = MorningPressService.sanitizeSnippet(
        'arXiv:2612.04372v1 Announce Type: new Abstract: Science is cumulative and builds upon shared compression.',
        title: 'Knowledge compression',
        columnLabel: 'AI & Frontier Tech',
        sourceName: 'arXiv AI',
      );
      expect(cleanedArxiv.startsWith('Science is cumulative'), isTrue);

      final cleanedHn = MorningPressService.sanitizeSnippet(
        'Article URL: https://hf.co/qwen Comments URL: https://news.ycombinator.com/item?id=1 Points: 70 # Comments: 7',
        title: 'Qwen4-35B-A3B Released',
        columnLabel: 'Systems & Dev',
        sourceName: 'Hacker News',
      );
      expect(cleanedHn, contains('70 points'));
      expect(cleanedHn, contains('7 community comments'));

      final cleanedComments = MorningPressService.sanitizeSnippet(
        'Comments',
        title: '1.1.1.1 is a palindrome',
        columnLabel: 'Systems & Dev',
        sourceName: 'Lobsters',
      );
      expect(cleanedComments, isNot('Comments'));
      expect(cleanedComments, contains('Lobsters'));
    });

    test('extractOgImageFromHtml & parseGroqDigestJson parse fenced Groq JSON and og:image', () {
      const html = '''
        <html><head>
          <meta property="og:image" content="/assets/hero.png" />
        </head></html>
      ''';
      expect(
        MorningPressService.extractOgImageFromHtml(
          html,
          baseUri: Uri.parse('https://example.org/post'),
        ),
        'https://example.org/assets/hero.png',
      );

      const fenced = '''```json
      {
        "briefs": {
          "systems": {
            "summary": "Qwen released a new 35B MoE model on Hugging Face.",
            "takeaway": "Monitor its coding benchmarks against local alternatives."
          }
        }
      }
      ```''';
      final parsed = MorningPressService.parseGroqDigestJson(fenced);
      expect(parsed, isNotNull);
      final briefs = parsed!['briefs'] as Map<String, dynamic>;
      expect(
        (briefs['systems'] as Map<String, dynamic>)['takeaway'],
        contains('coding benchmarks'),
      );
      expect(MorningPressService.prettySourceName('hnrss.org'), 'Hacker News');
      expect(MorningPressService.prettySourceName('www.quantamagazine.org'), 'Quanta Magazine');
    });
  });
}

