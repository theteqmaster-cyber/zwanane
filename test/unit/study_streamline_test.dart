import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:zwanane/core/database/database_helper.dart';
import 'package:zwanane/core/models/course_model.dart';
import 'package:zwanane/core/models/document_model.dart';
import 'package:zwanane/core/models/study_log_model.dart';
import 'package:zwanane/core/models/task_model.dart';
import 'package:zwanane/core/models/timio_model.dart';
import 'package:zwanane/core/theme/theme.dart';
import 'package:zwanane/services/focus_room/focus_room_models.dart';
import 'package:zwanane/services/okum/okum_screen.dart';
import 'package:zwanane/services/timio/timio_service.dart';
import 'package:zwanane/services/timio/widgets/timio_lock_marquee.dart';
import 'package:zwanane/services/timio/widgets/timio_takeover_gate.dart';

import '../helpers/temp_storage.dart';

void main() {
  useTempStorage();

  Future<({CourseModel activeA, CourseModel activeB, CourseModel inactive})>
      seedCoursesAndBooks() async {
    final now = DateTime.now();
    final activeA = CourseModel(
      id: 'c_2209',
      code: 'SCS 2209',
      name: 'Computational Modelling & Simulation',
      colorValue: 0xFF10B981,
      isActive: true,
      createdAt: now,
      updatedAt: now,
    );
    final activeB = CourseModel(
      id: 'c_2210',
      code: 'SCS 2210',
      name: 'Mobile Application Development',
      colorValue: 0xFF8B5CF6,
      isActive: true,
      createdAt: now,
      updatedAt: now,
    );
    final inactive = CourseModel(
      id: 'c_old',
      code: 'SCS 1101',
      name: 'Archived Intro Module',
      colorValue: 0xFF64748B,
      isActive: false,
      createdAt: now,
      updatedAt: now,
    );

    await DatabaseHelper.instance.insertCourse(activeA, 'dev_test');
    await DatabaseHelper.instance.insertCourse(activeB, 'dev_test');
    await DatabaseHelper.instance.insertCourse(inactive, 'dev_test');

    final docs = [
      DocumentModel(
        id: 'doc_2209_1',
        title: 'Lecture 1 Monte Carlo Systems',
        fileName: 'monte_carlo.pdf',
        fileSize: 204800,
        mimeType: 'application/pdf',
        fileHash: 'h_2209_1',
        courseCode: 'SCS 2209',
        category: 'Lecture Notes',
        createdAt: now.subtract(const Duration(hours: 2)),
        updatedAt: now.subtract(const Duration(hours: 2)),
      ),
      DocumentModel(
        id: 'doc_2209_2',
        title: 'Differential Equations Handbook',
        fileName: 'diff_eq.pdf',
        fileSize: 512000,
        mimeType: 'application/pdf',
        fileHash: 'h_2209_2',
        courseCode: 'SCS 2209',
        category: 'Textbook',
        createdAt: now.subtract(const Duration(days: 2)),
        updatedAt: now.subtract(const Duration(days: 2)),
      ),
      DocumentModel(
        id: 'doc_2210_1',
        title: 'Flutter Architecture & State',
        fileName: 'flutter_arch.pdf',
        fileSize: 350000,
        mimeType: 'application/pdf',
        fileHash: 'h_2210_1',
        courseCode: 'SCS 2210',
        category: 'Lecture Notes',
        createdAt: now.subtract(const Duration(hours: 1)),
        updatedAt: now.subtract(const Duration(hours: 1)),
      ),
      DocumentModel(
        id: 'doc_2210_2',
        title: 'Dart Async Streams Deep Dive',
        fileName: 'dart_streams.pdf',
        fileSize: 180000,
        mimeType: 'application/pdf',
        fileHash: 'h_2210_2',
        courseCode: 'SCS 2210',
        category: 'Reference',
        createdAt: now.subtract(const Duration(days: 3)),
        updatedAt: now.subtract(const Duration(days: 3)),
      ),
      DocumentModel(
        id: 'doc_inactive_1',
        title: 'Old Archived Syllabus',
        fileName: 'old_syllabus.pdf',
        fileSize: 90000,
        mimeType: 'application/pdf',
        fileHash: 'h_old_1',
        courseCode: 'SCS 1101',
        category: 'Syllabus',
        createdAt: now,
        updatedAt: now,
      ),
    ];

    for (final d in docs) {
      await DatabaseHelper.instance.upsertDocument(d, 'dev_test');
    }

    await DatabaseHelper.instance.upsertTask(
      TaskModel(
        id: 'task_dash_1',
        title: 'Review SCS 2209 notes #scs2209',
        description: 'Check chapter 2 formulas',
        createdAt: now,
        updatedAt: now,
      ),
      'dev_test',
    );

    return (activeA: activeA, activeB: activeB, inactive: inactive);
  }

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    TimioService.instance.resetForTesting();
    final db = await DatabaseHelper.instance.database;
    await db.delete('timio_blocks');
    await db.delete('courses');
    await db.delete('documents');
    await db.delete('notes');
    await db.delete('tasks');
    await db.delete('study_logs');
    await db.delete('sync_events');
  });

  tearDown(() {
    TimioService.instance.resetForTesting();
  });

  group('Timio Categories & Unpredictable Book Selector', () {
    test('TimioBlock.categories includes Assignment, Test, Research and excludes Deep Focus while keeping legacy fallback', () {
      final ids = TimioBlock.categories.map((c) => c.id).toList();
      expect(ids, containsAll(['study', 'assignment', 'test', 'research', 'coding', 'class', 'errand', 'rest']));
      expect(ids, isNot(contains('focus')));
      expect(ids, isNot(contains('madness')));

      // Legacy & special blocks still decode cleanly
      expect(TimioBlock.categoryMeta('focus').label, 'Deep Focus');
      expect(TimioBlock.categoryMeta('madness').label, 'Moment of Madness');
      expect(TimioBlock.categoryMeta('assignment').label, 'Assignment');
      expect(TimioBlock.categoryMeta('test').label, 'Test');
      expect(TimioBlock.categoryMeta('research').label, 'Research');
    });

    test('TimioMarqueeBookSelector picks up to 3 distinct active-course books and varies unpredictably across seeds', () {
      final now = DateTime.now();
      final c1 = CourseModel(
        id: 'c1',
        code: 'SCS 2209',
        name: 'Comp Modelling',
        colorValue: 0xFF10B981,
        isActive: true,
        createdAt: now,
        updatedAt: now,
      );
      final c2 = CourseModel(
        id: 'c2',
        code: 'SCS 2210',
        name: 'Mobile Dev',
        colorValue: 0xFF8B5CF6,
        isActive: true,
        createdAt: now,
        updatedAt: now,
      );
      final inactive = CourseModel(
        id: 'c3',
        code: 'OLD 1001',
        name: 'Old',
        colorValue: 0xFF64748B,
        isActive: false,
        createdAt: now,
        updatedAt: now,
      );

      DocumentModel mkDoc(String id, String code, int hoursAgo) => DocumentModel(
            id: id,
            title: 'Book $id',
            fileName: '$id.pdf',
            fileSize: 1000,
            mimeType: 'application/pdf',
            fileHash: 'hash_$id',
            courseCode: code,
            createdAt: now.subtract(Duration(hours: hoursAgo)),
            updatedAt: now.subtract(Duration(hours: hoursAgo)),
          );

      final bundles = [
        FocusCourseBundle(
          course: c1,
          notes: const [],
          documents: [
            mkDoc('a1', 'SCS 2209', 1),
            mkDoc('a2', 'SCS 2209', 4),
            mkDoc('a3', 'SCS 2209', 10),
          ],
          tasks: const [],
        ),
        FocusCourseBundle(
          course: c2,
          notes: const [],
          documents: [
            mkDoc('b1', 'SCS 2210', 2),
            mkDoc('b2', 'SCS 2210', 8),
            mkDoc('b3', 'SCS 2210', 20),
          ],
          tasks: const [],
        ),
        FocusCourseBundle(
          course: inactive,
          notes: const [],
          documents: [mkDoc('old1', 'OLD 1001', 0)],
          tasks: const [],
        ),
      ];

      final logs = [
        StudyLog(
          id: 'l1',
          documentId: 'a2',
          docTitle: 'Book a2',
          courseCode: 'SCS 2209',
          timestamp: now.subtract(const Duration(minutes: 20)),
          createdAt: now.subtract(const Duration(minutes: 20)),
          sessionType: 'day',
        ),
        StudyLog(
          id: 'l2',
          documentId: 'a2',
          docTitle: 'Book a2',
          courseCode: 'SCS 2209',
          timestamp: now.subtract(const Duration(minutes: 10)),
          createdAt: now.subtract(const Duration(minutes: 10)),
          sessionType: 'day',
        ),
      ];

      final combos = <String>{};
      for (int seed = 1; seed <= 12; seed++) {
        final picks = TimioMarqueeBookSelector.pickUnpredictableBooks(
          activeBundles: bundles,
          studyLogs: logs,
          count: 3,
          random: math.Random(seed),
        );
        expect(picks.length, 3);
        expect(picks.map((p) => p.doc.id).toSet().length, 3);
        expect(picks.any((p) => p.doc.id == 'old1'), isFalse);
        combos.add(picks.map((p) => p.doc.id).join(','));
      }
      // Must produce unpredictable variety across different opens
      expect(combos.length, greaterThan(3));
    });
  });

  group('TimioTakeoverGate Marquee, 25m Unlock & Course/Tag Rows (Desktop + 390px Mobile)', () {
    testWidgets('Lock Window slides across 3 Netflix views, unlocks 25m on book tap, and renders cleanly on 390px phone',
        (tester) async {
      await tester.runAsync(() async {
        await seedCoursesAndBooks();
        await TimioService.instance.init();
      });
      expect(TimioService.instance.needsTakeover, isTrue);

      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      DocumentModel? openedDoc;
      CourseModel? openedCourse;

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: TimioTakeoverGate(
            autoPlayMarquee: true,
            marqueeInterval: const Duration(milliseconds: 400),
            onQuickOpenBook: (doc, course, _) {
              openedDoc = doc;
              openedCourse = course;
            },
          ),
        ),
      );
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 120)));
      await tester.pump(const Duration(milliseconds: 100));

      // Slide 0: What Must You Be Doing?
      expect(find.text('What Must You Be Doing?'), findsOneWidget);

      // Row 1: General (default) + Active Courses (no inactive course!)
      expect(find.byKey(const Key('timio_gate_course_GENERAL')), findsOneWidget);
      expect(find.byKey(const Key('timio_gate_course_SCS 2209')), findsOneWidget);
      expect(find.byKey(const Key('timio_gate_course_SCS 2210')), findsOneWidget);
      expect(find.byKey(const Key('timio_gate_course_SCS 1101')), findsNothing);

      // Row 2: Assignment, Test, Research present; Deep Focus removed
      expect(find.byKey(const Key('timio_gate_cat_assignment')), findsOneWidget);
      expect(find.byKey(const Key('timio_gate_cat_test')), findsOneWidget);
      expect(find.byKey(const Key('timio_gate_cat_research')), findsOneWidget);
      expect(find.text('Deep Focus'), findsNothing);
      expect(tester.takeException(), isNull);

      // Auto-advance to Slide 1 (Ulwazi Books)
      await tester.pump(const Duration(milliseconds: 450));
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('ULWAZI · 25M QUICK READ'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Auto-advance to Slide 2 (Active Courses in Focus Room)
      await tester.pump(const Duration(milliseconds: 450));
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('ACTIVE COURSES · FOCUS ROOM (2)'), findsOneWidget);
      expect(find.byKey(const Key('timio_marquee_course_SCS 2209')), findsOneWidget);
      expect(find.text('Computational Modelling & Simulation'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Tap back to Slide 1 dot and click a book card -> unlocks 25m Timio reading block & triggers book open!
      await tester.tap(find.byKey(const Key('timio_marquee_dot_1')));
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('Unlock 25m'), findsWidgets);

      await tester.tap(find.text('Unlock 25m').first);
      for (int i = 0; i < 10 && TimioService.instance.needsTakeover; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.pump(const Duration(milliseconds: 350));

      expect(TimioService.instance.needsTakeover, isFalse);
      expect(openedDoc, isNotNull);
      expect(openedCourse, isNotNull);
      expect(TimioService.instance.allBlocks.length, 1);
      final block = TimioService.instance.allBlocks.first;
      expect(block.duration.inMinutes, 25);
      expect(block.category, 'study');
      expect(block.title, startsWith('Reading: '));
      expect(block.notes, contains('#ulwazi_quick_read'));
      expect(tester.takeException(), isNull);

      // Flush background recordStudySession SQLite write cleanly before teardown
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 180)));
      await tester.pump(const Duration(milliseconds: 200));
    });

    testWidgets('Selecting an active course chip + Assignment tag locks in course-associated block cleanly',
        (tester) async {
      await tester.runAsync(() async {
        await seedCoursesAndBooks();
        await TimioService.instance.init();
      });

      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: const TimioTakeoverGate(autoPlayMarquee: false),
        ),
      );
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 120)));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('timio_gate_course_SCS 2209')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('timio_gate_cat_assignment')));
      await tester.pump();
      await tester.ensureVisible(find.text('Lock In & Unlock Zwanane'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Lock In & Unlock Zwanane'));
      for (int i = 0; i < 10 && TimioService.instance.needsTakeover; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.pump(const Duration(milliseconds: 350));

      expect(TimioService.instance.needsTakeover, isFalse);
      final block = TimioService.instance.allBlocks.first;
      expect(block.title, 'SCS 2209 · Assignment');
      expect(block.category, 'assignment');
      expect(block.notes, '#course:SCS 2209');
    });
  });

  group('Landing Dashboard Notes <-> Ulwazi Focus Switcher & 5-Min Auto-Switch', () {
    testWidgets('Auto-switches from Notes to Ulwazi Focus after duration, filters to active courses, and toggles freely on 390px mobile',
        (tester) async {
      await tester.runAsync(() async {
        await seedCoursesAndBooks();
      });

      tester.view.physicalSize = const Size(520, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: const Scaffold(
            body: OkumScreen(
              autoSwitchToUlwaziAfter: Duration(milliseconds: 350),
            ),
          ),
        ),
      );
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 150)));
      await tester.pump(const Duration(milliseconds: 100));

      // Initially starts on Notes view
      expect(find.byKey(const Key('dashboard_switch_notes')), findsOneWidget);
      expect(find.byKey(const Key('dashboard_switch_ulwazi_focus')), findsOneWidget);
      expect(find.byKey(const Key('dashboard_ulwazi_focus_view')), findsNothing);
      expect(find.text('Review SCS 2209 notes #scs2209'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Advance past auto-switch duration -> smoothly transitions to Ulwazi Focus!
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pump(const Duration(milliseconds: 450));

      expect(find.byKey(const Key('dashboard_ulwazi_focus_view')), findsOneWidget);
      // Shows active-course books and excludes inactive course book
      expect(find.byKey(const Key('ulwazi_focus_book_doc_2209_1')), findsOneWidget);
      expect(find.byKey(const Key('ulwazi_focus_book_doc_2210_1')), findsOneWidget);
      expect(find.text('Lecture 1 Monte Carlo Systems'), findsWidgets);
      expect(find.text('Flutter Architecture & State'), findsWidgets);
      expect(find.text('Old Archived Syllabus'), findsNothing);
      expect(tester.takeException(), isNull);

      // Manual switch back to Notes works freely
      await tester.ensureVisible(find.byKey(const Key('dashboard_switch_notes')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('dashboard_switch_notes')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      expect(find.byKey(const Key('dashboard_ulwazi_focus_view')), findsNothing);
      expect(find.text('Review SCS 2209 notes #scs2209'), findsOneWidget);

      // Manual switch back to Ulwazi Focus works freely
      await tester.tap(find.byKey(const Key('dashboard_switch_ulwazi_focus')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      expect(find.byKey(const Key('dashboard_ulwazi_focus_view')), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Flush background SQLite queries cleanly before teardown
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 180)));
      await tester.pump(const Duration(milliseconds: 200));
    });
  });
}
