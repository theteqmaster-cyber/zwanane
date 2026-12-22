import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:zwanane/core/database/database_helper.dart';
import 'package:zwanane/core/models/course_model.dart';
import 'package:zwanane/core/models/timio_model.dart';
import 'package:zwanane/core/navigation/app_navigation.dart';
import 'package:zwanane/core/news/morning_press_service.dart';
import 'package:zwanane/core/storage/app_storage.dart';
import 'package:zwanane/services/focus_room/course_focus_workspace_screen.dart';
import 'package:zwanane/services/focus_room/dashboard_focus_stage.dart';
import 'package:zwanane/services/focus_room/focus_room_models.dart';
import 'package:zwanane/services/timio/timio_service.dart';
import 'package:zwanane/services/timio/timio_screen.dart';
import 'package:zwanane/services/timio/widgets/timio_interactive_timeline.dart';
import 'package:zwanane/services/timio/widgets/timio_timeline_math.dart';

import '../helpers/temp_storage.dart';

void main() {
  useTempStorage();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    TimioService.instance.resetForTesting();
    DatabaseHelper.instance.resetFocusRoomOpenDebounceForTesting();
    AppNavigation.currentTab.value = 0;
    AppNavigation.nustSubTab.value = 0;
    AppNavigation.focusRoomOpen.value = false;
    final db = await DatabaseHelper.instance.database;
    await db.delete('courses');
    await db.delete('notes');
    await db.delete('documents');
    await db.delete('tasks');
    await db.delete('timio_blocks');
    await db.delete('focusy_sessions');
    await db.delete('focusy_messages');
    await db.delete('sync_events');
  });

  tearDown(() {
    TimioService.instance.resetForTesting();
  });

  group('TimioTimelineWindow & Lane Packing Unit Tests', () {
    final now = DateTime(2026, 12, 11, 14, 20);
    final window = TimioTimelineWindow.around(now, horizonHours: 48, lookbackHours: 1);

    test('snaps DateTime to nearest 15-minute slot cleanly', () {
      expect(
        TimioTimelineWindow.snapToGrid(DateTime(2026, 12, 11, 14, 7)),
        DateTime(2026, 12, 11, 14, 0),
      );
      expect(
        TimioTimelineWindow.snapToGrid(DateTime(2026, 12, 11, 14, 8)),
        DateTime(2026, 12, 11, 14, 15),
      );
      expect(
        TimioTimelineWindow.snapToGrid(DateTime(2026, 12, 11, 14, 53)),
        DateTime(2026, 12, 11, 15, 0),
      );
    });

    test('defaultNewBlockAt defaults to 1 hour and respects <= 48h cap', () {
      final slot = window.defaultNewBlockAt(DateTime(2026, 12, 11, 16, 4));
      expect(slot.start, DateTime(2026, 12, 11, 16, 0));
      expect(slot.end.difference(slot.start), const Duration(hours: 1));

      // Tapping right at the 48h cap clamps endTime <= horizonEnd
      final nearCap = window.defaultNewBlockAt(now.add(const Duration(hours: 47, minutes: 50)));
      expect(nearCap.end.isAfter(window.horizonEnd), isFalse);
      expect(nearCap.end.isAfter(nearCap.start), isTrue);
    });

    test('clampMovedBlock preserves duration and clamps within [now, 48h cap]', () {
      final moved = window.clampMovedBlock(
        proposedStart: DateTime(2026, 12, 11, 17, 12),
        duration: const Duration(hours: 2),
      );
      expect(moved.start, DateTime(2026, 12, 11, 17, 15));
      expect(moved.end.difference(moved.start), const Duration(hours: 2));

      // Dragging past 48h cap clamps end <= horizonEnd while preserving 1h duration
      final capped = window.clampMovedBlock(
        proposedStart: now.add(const Duration(hours: 50)),
        duration: const Duration(hours: 1),
      );
      expect(capped.end.isAfter(window.horizonEnd), isFalse);
      expect(capped.end.difference(capped.start), const Duration(hours: 1));
    });

    test('clampResizedBlock enforces 15m minimum and <= 48h cap', () {
      final origStart = DateTime(2026, 12, 11, 15, 0);
      final origEnd = DateTime(2026, 12, 11, 16, 0);

      // Extend end to 17:30
      final extended = window.clampResizedBlock(
        originalStart: origStart,
        originalEnd: origEnd,
        resizingStart: false,
        proposedEdge: DateTime(2026, 12, 11, 17, 28),
      );
      expect(extended.start, origStart);
      expect(extended.end, DateTime(2026, 12, 11, 17, 30));

      // Shrink end below minimum 15m -> clamps to 15m
      final minClamped = window.clampResizedBlock(
        originalStart: origStart,
        originalEnd: origEnd,
        resizingStart: false,
        proposedEdge: DateTime(2026, 12, 11, 15, 5),
      );
      expect(minClamped.end.difference(minClamped.start), const Duration(minutes: 15));
    });

    test('packTimioLanes shares lane for adjacent blocks and splits overlapping blocks', () {
      final b1 = TimioBlock(
        id: 'b1',
        title: 'Block 1',
        startTime: DateTime(2026, 12, 11, 14, 0),
        endTime: DateTime(2026, 12, 11, 15, 0),
        createdAt: now,
        updatedAt: now,
      );
      final b2Adjacent = TimioBlock(
        id: 'b2',
        title: 'Block 2',
        startTime: DateTime(2026, 12, 11, 15, 0),
        endTime: DateTime(2026, 12, 11, 16, 0),
        createdAt: now,
        updatedAt: now,
      );
      final b3Overlap = TimioBlock(
        id: 'b3',
        title: 'Overlap',
        startTime: DateTime(2026, 12, 11, 14, 30),
        endTime: DateTime(2026, 12, 11, 15, 30),
        createdAt: now,
        updatedAt: now,
      );

      final packed = packTimioLanes([b1, b2Adjacent, b3Overlap]);
      expect(packed.laneCount, 2);
      final laneById = {for (final p in packed.placements) p.block.id: p.lane};
      expect(laneById['b1'], 0);
      expect(laneById['b2'], 0);
      expect(laneById['b3'], 1);
    });
  });

  group('TimioService Move & Resize Persistence', () {
    test('moveBlock and resizeBlock persist updated times to SQLite', () async {
      await TimioService.instance.init();
      final now = DateTime.now();
      final start = DateTime(now.year, now.month, now.day, now.hour)
          .add(const Duration(hours: 2));
      final end = start.add(const Duration(hours: 1));

      final err = await TimioService.instance.addBlock(
        title: 'SCS 2210 Flutter Study',
        startTime: start,
        endTime: end,
      );
      expect(err, isNull);

      final created = TimioService.instance.allBlocks.first;
      final movedStart = start.add(const Duration(hours: 2));
      final moveErr = await TimioService.instance.moveBlock(created, movedStart);
      expect(moveErr, isNull);

      final afterMove = TimioService.instance.allBlocks.first;
      expect(afterMove.startTime, movedStart);
      expect(afterMove.duration, const Duration(hours: 1));

      final resizedEnd = movedStart.add(const Duration(hours: 2, minutes: 30));
      final resizeErr = await TimioService.instance.resizeBlock(
        afterMove,
        newEndTime: resizedEnd,
      );
      expect(resizeErr, isNull);

      final afterResize = TimioService.instance.allBlocks.first;
      expect(afterResize.endTime, resizedEnd);
      expect(afterResize.duration, const Duration(hours: 2, minutes: 30));
    });
  });

  group('TimioInteractiveTimeline Responsive Orientation & Direct Manipulation', () {
    testWidgets('Large screen renders horizontal Left->Right timeline, tap-adds 1h, drags to move & resize',
        (tester) async {
      final now = DateTime(2026, 12, 11, 14, 0);
      final block = TimioBlock(
        id: 'blk_1',
        title: 'Algorithms Sprint',
        startTime: DateTime(2026, 12, 11, 15, 0),
        endTime: DateTime(2026, 12, 11, 16, 0),
        createdAt: now,
        updatedAt: now,
      );

      DateTime? tappedCreateStart;
      DateTime? tappedCreateEnd;
      DateTime? committedStart;
      DateTime? committedEnd;

      tester.view.physicalSize = const Size(1280, 820);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(16),
              child: TimioInteractiveTimeline(
                blocks: [block],
                now: now,
                horizonHours: 48,
                onCreateBlockAt: (s, e) {
                  tappedCreateStart = s;
                  tappedCreateEnd = e;
                },
                onTapBlock: (_) {},
                onCommitBlockTime: (_, s, e) async {
                  committedStart = s;
                  committedEnd = e;
                },
                onMarkDone: (_) {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Horizontal orientation on large screen + NOW indicator visible
      expect(find.byKey(const Key('timio_interactive_horizontal')), findsOneWidget);
      expect(find.byKey(const Key('timio_interactive_vertical')), findsNothing);
      expect(find.byKey(const Key('timio_now_indicator')), findsOneWidget);
      expect(find.text('Algorithms Sprint'), findsOneWidget);

      // Tap empty timeline canvas -> triggers 1h default block creation
      final trackRect = tester.getRect(find.byKey(const Key('timio_empty_track')));
      await tester.tapAt(Offset(trackRect.left + 460, trackRect.top + 110));
      await tester.pump();
      expect(tappedCreateStart, isNotNull);
      expect(tappedCreateEnd!.difference(tappedCreateStart!), const Duration(hours: 1));

      // Drag block horizontally to move (+132px == +1 hour at 1x zoom; +18px slop to initiate drag)
      await tester.drag(
        find.byKey(const Key('timio_block_blk_1')),
        const Offset(150, 0),
      );
      await tester.pumpAndSettle();
      expect(committedStart, DateTime(2026, 12, 11, 16, 0));
      expect(committedEnd, DateTime(2026, 12, 11, 17, 0));

      // Drag end resize handle horizontally (+66px == +30m at 1x zoom; +18px slop to initiate drag)
      committedStart = null;
      committedEnd = null;
      await tester.drag(
        find.byKey(const Key('timio_block_resize_end_blk_1')),
        const Offset(84, 0),
      );
      await tester.pumpAndSettle();
      expect(committedStart, DateTime(2026, 12, 11, 15, 0));
      expect(committedEnd, DateTime(2026, 12, 11, 16, 30));
    });

    testWidgets('Small screen renders vertical Top->Bottom timeline with grip drag & resize',
        (tester) async {
      final now = DateTime(2026, 12, 11, 14, 0);
      final block = TimioBlock(
        id: 'blk_m',
        title: 'Mobile Study Block',
        startTime: DateTime(2026, 12, 11, 15, 0),
        endTime: DateTime(2026, 12, 11, 16, 0),
        createdAt: now,
        updatedAt: now,
      );

      DateTime? committedStart;
      DateTime? committedEnd;

      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(12),
              child: TimioInteractiveTimeline(
                blocks: [block],
                now: now,
                horizonHours: 48,
                onCreateBlockAt: (_, _) {},
                onTapBlock: (_) {},
                onCommitBlockTime: (_, s, e) async {
                  committedStart = s;
                  committedEnd = e;
                },
                onMarkDone: (_) {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Vertical orientation on small screen
      expect(find.byKey(const Key('timio_interactive_vertical')), findsOneWidget);
      expect(find.byKey(const Key('timio_interactive_horizontal')), findsNothing);
      expect(find.byKey(const Key('timio_now_indicator')), findsOneWidget);

      // Drag vertical grip handle downward (+88px == +1 hour at 1x mobile zoom; +18px slop)
      await tester.drag(
        find.byKey(const Key('timio_block_drag_grip_blk_m')),
        const Offset(0, 106),
      );
      await tester.pumpAndSettle();
      expect(committedStart, DateTime(2026, 12, 11, 16, 0));
      expect(committedEnd, DateTime(2026, 12, 11, 17, 0));
    });
  });

  group('Focus Room Entry Points, Embedded Focusy AI & Smooth Curtain Tests', () {
    testWidgets('Timio 5-icon dock replaces Focusy with Focus and opens Focus Room',
        (tester) async {
      await tester.runAsync(() => TimioService.instance.init());

      tester.view.physicalSize = const Size(1280, 820);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(const MaterialApp(home: TimioScreen()));
      await tester.pumpAndSettle();

      expect(find.text('Focus'), findsOneWidget);
      expect(find.text('Focusy'), findsNothing);

      await tester.tap(find.text('Focus'));
      await tester.pump();
      expect(AppNavigation.currentTab.value, 0);
      expect(AppNavigation.focusRoomOpen.value, isTrue);
    });

    testWidgets('CourseFocusWorkspaceScreen opens and closes embedded Focusy AI inside RightV and LeftV',
        (tester) async {
      final now = DateTime.now();
      final course = CourseModel(
        id: 'c_2210',
        code: 'SCS 2210',
        name: 'Mobile App Dev',
        colorValue: 0xFF10B981,
        isActive: true,
        createdAt: now,
        updatedAt: now,
      );
      await tester.runAsync(() => DatabaseHelper.instance.insertCourse(course, 'dev_test'));

      expect(FocusPaneItem.focusy('SCS 2210').kind, FocusPaneKind.focusy);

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
      for (int i = 0; i < 15 && find.byKey(const Key('empty_open_focusy_right')).evaluate().isEmpty; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
        await tester.pump();
      }
      await tester.pumpAndSettle();

      // Both LeftV and RightV offer an optional Focusy AI launcher
      expect(find.byKey(const Key('empty_open_focusy_left')), findsOneWidget);
      expect(find.byKey(const Key('empty_open_focusy_right')), findsOneWidget);

      // Open Focusy AI inside RightV
      await tester.tap(find.byKey(const Key('empty_open_focusy_right')));
      for (int i = 0; i < 12; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
        await tester.pump(const Duration(milliseconds: 60));
      }

      expect(find.text('Focusy AI'), findsOneWidget);
      expect(find.text('Focusy · R'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Close embedded Focusy AI pane
      await tester.tap(find.byTooltip('Close Focusy AI Pane'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('empty_open_focusy_right')), findsOneWidget);
    });

    testWidgets('DashboardFocusStage opens via switcher button beside Notes & Ulwazi Focus and has slide handles disabled',
        (tester) async {
      await tester.runAsync(() async {
        MorningPressService.instance.resetCacheForTesting();
        final cached = DailyEdition(
          dateKey: MorningPressService.todayDateKey(),
          generatedAt: DateTime.now(),
          usedGroqDigest: true,
          cards: [
            const PressCard(
              slotId: 'systems',
              columnLabel: 'Systems & Dev',
              title: 'Cached Systems Story',
              summary: 'Summary.',
              takeaway: 'Takeaway.',
              sourceName: 'Hacker News',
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

      await tester.pumpWidget(const MaterialApp(home: DashboardFocusStage()));
      for (int i = 0; i < 10; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
        await tester.pump(const Duration(milliseconds: 50));
      }

      // Old top pull-down handle is disabled/removed; new Focus Room pill sits beside Notes & Ulwazi Focus
      expect(find.byKey(const Key('dashboard_top_focus_pull_handle')), findsNothing);
      final focusRoomBtn = find.byKey(const Key('dashboard_switch_focus_room'));
      expect(focusRoomBtn, findsOneWidget);
      await tester.ensureVisible(focusRoomBtn);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(focusRoomBtn);
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 120)));
      await tester.pump(const Duration(milliseconds: 400));

      expect(AppNavigation.focusRoomOpen.value, isTrue);
      expect(find.text('Active Study Rooms'), findsOneWidget);
      expect(find.byKey(const Key('focus_room_bottom_raise_handle')), findsNothing);
      expect(find.byKey(const Key('focus_room_return_dashboard_btn')), findsOneWidget);

      // Tap header Dashboard button to return cleanly to Dashboard
      await tester.tap(find.byKey(const Key('focus_room_return_dashboard_btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(AppNavigation.focusRoomOpen.value, isFalse);
      expect(find.text('Active Study Rooms'), findsNothing);
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 120)));
      await tester.pump(const Duration(milliseconds: 250));
    });
  });
}

