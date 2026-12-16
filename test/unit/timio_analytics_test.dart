import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:zwanane/core/database/database_helper.dart';
import 'package:zwanane/core/models/note_model.dart';
import 'package:zwanane/core/models/timio_model.dart';
import 'package:zwanane/core/p2p/device_identity.dart';
import 'package:zwanane/core/theme/theme.dart';
import 'package:zwanane/services/timio/analytics/timio_analytics_screen.dart';
import 'package:zwanane/services/timio/analytics/timio_analytics_service.dart';
import 'package:zwanane/services/timio/timio_screen.dart';
import 'package:zwanane/services/timio/timio_service.dart';
import 'package:zwanane/services/timio/widgets/timio_takeover_gate.dart';

import '../helpers/temp_storage.dart';

String _sampleFullBlueprintJson({
  String editionId = 'edition_test_01',
  String editionLabel = 'Edition #01 · Test',
  String generatedAt = '2026-12-11T15:00:00Z',
}) {
  return jsonEncode({
    'schema_version': 1,
    'edition_id': editionId,
    'edition_label': editionLabel,
    'generated_at': generatedAt,
    'curated_by': 'Test Playbook',
    'period_label': 'Dec 1 – Dec 11, 2026',
    'data_window': {
      'from': '2026-12-01',
      'to': '2026-12-11',
      'blocks_analyzed': 24,
      'unique_days': 7,
      'raw_hours': 42.0,
      'deduplicated_hours': 38.5,
      'madness_count': 2,
      'madness_minutes': 10,
      'zwanane_events_matched': 45,
    },
    'headline': {
      'title': 'Focused Execution With Honest 5m Madness Passes',
      'subtitle': 'Zero junk unlocks and strong Focus Room follow-through.',
      'verdict_badge': 'CURATED TEST',
      'accent': 'amber',
      'score_value': 78,
      'score_label': 'Focus Integrity',
      'score_note': 'Solid momentum',
    },
    'tabs': [
      {'id': 'overview', 'label': 'Overview', 'icon': 'chart'},
      {'id': 'zwanane', 'label': 'Zwanane × Focus', 'icon': 'focus'},
      {'id': 'leaks', 'label': 'Leaks & Madness', 'icon': 'fire'},
    ],
    'sections': [
      {
        'id': 'kpis',
        'type': 'kpi_strip',
        'tab': 'overview',
        'span': 'full',
        'title': 'Key Pulse',
        'accent': 'cyan',
        'data': {
          'items': [
            {
              'label': 'True Focus',
              'value': '24.5',
              'unit': 'hrs',
              'delta': '+14%',
              'delta_tone': 'good',
              'sublabel': 'Deduplicated deep work',
              'color': 'cyan',
              'icon': 'code',
              'sparkline': [2, 4, 3, 5, 6],
            },
            {
              'label': 'Zwanane Used',
              'value': '82',
              'unit': '%',
              'delta': '18/22 blocks',
              'delta_tone': 'good',
              'sublabel': 'Notak & Focus Room backed',
              'color': 'mint',
              'icon': 'focus',
              'sparkline': [60, 70, 75, 80, 82],
            },
          ],
        },
      },
      {
        'id': 'raw_vs_truth',
        'type': 'comparison_split',
        'tab': 'overview',
        'span': 'full',
        'title': 'Raw vs Truth',
        'accent': 'amber',
        'data': {
          'tracks': [
            {
              'title': 'Raw Tags',
              'badge': 'MISLEADING',
              'segments': [
                {'label': 'Study', 'percent': 80, 'color': 'purple', 'value_label': '32h'},
                {'label': 'Rest', 'percent': 20, 'color': 'pink', 'value_label': '8h'},
              ],
            },
            {
              'title': 'Curated Truth',
              'badge': 'REALITY',
              'segments': [
                {'label': 'Build', 'percent': 45, 'color': 'cyan', 'value_label': '18h'},
                {'label': 'Rest', 'percent': 35, 'color': 'pink', 'value_label': '14h'},
                {'label': 'Madness', 'percent': 20, 'color': 'rose', 'value_label': '8h'},
              ],
            },
          ],
        },
      },
      {
        'id': 'pie',
        'type': 'donut_pie',
        'tab': 'overview',
        'span': 'half',
        'title': 'Activity Mix',
        'accent': 'cyan',
        'data': {
          'unit': 'h',
          'center_value': '38.5h',
          'center_label': 'Real Hours',
          'slices': [
            {'label': 'Deep Study', 'value': 18.0, 'color': 'purple', 'block_count': 9, 'note': 'SCS 2203 & 2210'},
            {'label': 'Coding', 'value': 12.5, 'color': 'cyan', 'block_count': 6, 'note': 'Zwanane updates'},
            {'label': 'Moment of Madness', 'value': 8.0, 'color': 'rose', 'block_count': 2, 'note': 'Bypass tracking'},
          ],
        },
      },
      {
        'id': 'stacked_bars',
        'type': 'bar_chart',
        'tab': 'overview',
        'span': 'half',
        'title': 'Daily Stacked Volume',
        'accent': 'purple',
        'data': {
          'orientation': 'vertical',
          'mode': 'stacked',
          'unit': 'h',
          'labels': ['Mon', 'Tue', 'Wed', 'Thu'],
          'series': [
            {'name': 'Study', 'color': 'cyan', 'values': [3.0, 4.5, 2.0, 5.0]},
            {'name': 'Rest', 'color': 'pink', 'values': [1.0, 2.0, 1.5, 1.0]},
          ],
        },
      },
      {
        'id': 'trend',
        'type': 'line_area_chart',
        'tab': 'overview',
        'span': 'full',
        'title': 'Focus Trendline',
        'accent': 'mint',
        'data': {
          'unit': 'h',
          'target_value': 4.0,
          'target_label': '4h Target',
          'labels': ['Mon', 'Tue', 'Wed', 'Thu'],
          'series': [
            {'name': 'Output', 'color': 'mint', 'values': [3.0, 4.5, 2.0, 5.0]},
            {'name': 'Leaks', 'color': 'rose', 'values': [0.5, 0.0, 1.0, 0.2]},
          ],
        },
      },
      {
        'id': 'gauges',
        'type': 'radial_gauges',
        'tab': 'zwanane',
        'span': 'full',
        'title': 'Integrity Gauges',
        'accent': 'mint',
        'data': {
          'gauges': [
            {'label': 'Zwanane Backed', 'percent': 82, 'value_label': '82%', 'sublabel': '18/22 blocks', 'color': 'mint'},
            {'label': 'Honesty', 'percent': 74, 'value_label': '74%', 'sublabel': 'Clean tags', 'color': 'amber'},
          ],
        },
      },
      {
        'id': 'horiz_tools',
        'type': 'bar_chart',
        'tab': 'zwanane',
        'span': 'half',
        'title': 'Zwanane Tool Usage',
        'accent': 'cyan',
        'data': {
          'orientation': 'horizontal',
          'unit': 'x',
          'labels': ['Focus Room', 'Notak', 'Focusy AI'],
          'bar_colors': ['mint', 'amber', 'rose'],
          'series': [
            {'name': 'Usage', 'color': 'cyan', 'values': [14, 11, 5]},
          ],
        },
      },
      {
        'id': 'heatmap',
        'type': 'hour_heatmap',
        'tab': 'leaks',
        'span': 'half',
        'title': '24h Circadian Rhythm',
        'accent': 'amber',
        'data': {
          'unit': 'h',
          'hours': [
            {'hour': 9, 'value': 4.0, 'dominant_label': 'Lectures', 'color': 'indigo'},
            {'hour': 14, 'value': 2.0, 'dominant_label': 'Madness Zone', 'color': 'rose'},
            {'hour': 21, 'value': 3.5, 'dominant_label': 'Coding', 'color': 'cyan'},
          ],
        },
      },
      {
        'id': 'callouts',
        'type': 'callout_grid',
        'tab': 'leaks',
        'span': 'full',
        'title': 'Coaching Insights',
        'accent': 'rose',
        'data': {
          'cards': [
            {
              'tone': 'leak',
              'title': '14:00 Madness Cluster',
              'metric_pill': '10m lost',
              'body': 'Two quick bypasses right after lunch.',
              'action': 'Schedule a planned 30m reset at 14:00.',
            },
            {
              'tone': 'win',
              'title': 'Strong Focus Room Usage',
              'metric_pill': '82% backed',
              'body': 'Most study blocks opened Notak or Ulwazi.',
              'action': 'Keep using split view.',
            },
          ],
        },
      },
      {
        'id': 'ledger',
        'type': 'ranked_table',
        'tab': 'zwanane',
        'span': 'full',
        'title': 'Normalized Ledger',
        'accent': 'cyan',
        'data': {
          'rows': [
            {
              'cluster': 'Resource Gathering',
              'color': 'amber',
              'blocks': 5,
              'hours': 8.5,
              'share_percent': 30,
              'avg_duration': '102m',
              'zwanane_badge': '80% Zwanane',
              'raw_aliases': ['gather resources', 'gather sorces'],
            },
          ],
        },
      },
      {
        'id': 'story',
        'type': 'timeline_story',
        'tab': 'leaks',
        'span': 'full',
        'title': 'Story & Targets',
        'accent': 'mint',
        'data': {
          'chapters': [
            {
              'date_range': 'Dec 1 – Dec 5',
              'tag': 'SPRINT',
              'title': 'Deep Build Week',
              'summary': 'Built Timio analytics engine cleanly.',
              'color': 'cyan',
            },
          ],
          'targets': [
            {
              'title': 'Keep Moment of Madness under 30m/wk',
              'metric_goal': '< 30m',
              'why': 'Reclaim afternoon slump hours.',
              'color': 'rose',
            },
          ],
        },
      },
      {
        'id': 'future_unknown',
        'type': 'future_3d_radar',
        'tab': 'overview',
        'span': 'full',
        'title': 'Forward Compatibility Check',
        'data': {},
      },
    ],
  });
}

void main() {
  useTempStorage();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    TimioService.instance.resetForTesting();
    TimioAnalyticsService.instance.resetForTesting();
    DatabaseHelper.instance.resetFocusRoomOpenDebounceForTesting();
    final db = await DatabaseHelper.instance.database;
    await db.delete('courses');
    await db.delete('notes');
    await db.delete('documents');
    await db.delete('tasks');
    await db.delete('study_logs');
    await db.delete('timio_blocks');
    await db.delete('focusy_sessions');
    await db.delete('focusy_messages');
    await db.delete('sync_events');
  });

  tearDown(() {
    TimioService.instance.resetForTesting();
    TimioAnalyticsService.instance.resetForTesting();
  });

  group('Moment of Madness 5-Minute Honest Bypass & Telemetry', () {
    test('triggerMomentOfMadness adds 5m madness block, unlocks guard, formats anchor & logs event', () async {
      await TimioService.instance.init();
      expect(TimioService.instance.needsTakeover, isTrue);

      final block = await TimioService.instance.triggerMomentOfMadness(
        reasonTag: "I'm delaying",
        source: 'takeover_gate',
      );

      expect(block.category, TimioBlock.momentOfMadnessCategoryId);
      expect(block.isMomentOfMadness, isTrue);
      expect(block.duration, const Duration(minutes: 5));
      expect(block.title, contains("I'm delaying"));
      expect(TimioService.instance.needsTakeover, isFalse);

      // Anchor notification copy clearly reflects Moment of Madness
      final anchor = TimioService.instance.buildAnchorCopy();
      expect(anchor.title, contains('MOMENT OF MADNESS'));
      expect(anchor.title, contains("I'm delaying"));
      expect(anchor.body, contains('5m quick bypass'));

      // Raw event ledger captured the moment_of_madness event cleanly
      final events = await TimioAnalyticsService.instance.readRecentRawEvents();
      expect(
        events.any(
          (e) =>
              e['event'] == 'moment_of_madness' &&
              e['reason_tag'] == "I'm delaying",
        ),
        isTrue,
      );
    });

    test('logAppActivity correlates Zwanane tools with active Timio block and exports rich raw_snapshot.json', () async {
      await TimioService.instance.init();
      final now = DateTime.now();
      final err = await TimioService.instance.addBlock(
        title: 'Read SCS 2203 Bayes Notes',
        category: 'study',
        startTime: now.subtract(const Duration(minutes: 5)),
        endTime: now.add(const Duration(minutes: 55)),
      );
      expect(err, isNull);

      // Insert a matching note inside the block window & emit live activity pulses
      final note = NoteModel(
        id: 'note-1',
        title: 'Bayes Summary',
        content: 'P(A|B) = P(B|A)P(A)/P(B)',
        courseCode: 'SCS 2203',
        createdAt: now,
        updatedAt: now,
      );
      await DatabaseHelper.instance.upsertNote(note, DeviceIdentity.instance.deviceId);

      await TimioAnalyticsService.instance.logAppActivity(
        tool: 'notak',
        action: 'focus_note_write',
        courseCode: 'SCS 2203',
        targetId: note.id,
        targetTitle: note.title,
        bypassDebounce: true,
      );

      final events = await TimioAnalyticsService.instance.readRecentRawEvents();
      final eng = events.where((e) => e['event'] == 'zwanane_engagement').toList();
      expect(eng, isNotEmpty);
      expect(eng.last['during_timio_block'], isTrue);
      expect(eng.last['active_block_title'], 'Read SCS 2203 Bayes Notes');
      expect(eng.last['tool'], 'notak');

      final snapFile = await TimioAnalyticsService.instance.exportRawSnapshot();
      expect(snapFile, isNotNull);
      expect(await snapFile!.exists(), isTrue);

      final snap = jsonDecode(await snapFile.readAsString()) as Map<String, dynamic>;
      final summary = snap['summary'] as Map<String, dynamic>;
      expect(summary['active_blocks'], 1);
      expect(summary['blocks_with_zwanane_engagement'], 1);
      final blocksList = snap['blocks'] as List<dynamic>;
      final firstEng = (blocksList.first as Map<String, dynamic>)['zwanane_engagement']
          as Map<String, dynamic>;
      expect(firstEng['has_activity'], isTrue);
      expect(firstEng['notak_notes'], 1);
      expect(firstEng['live_pulses'], 1);
    });
  });

  group('Zero-Rebuild Blueprint Parser & P2P LWW Sync', () {
    test('scanDiskToJournal queues sync_events and applyRemoteBlueprintPayload respects LWW', () async {
      final svc = TimioAnalyticsService.instance;
      final file = await svc.blueprintFile;
      await file.writeAsString(
        _sampleFullBlueprintJson(
          editionId: 'edition_01',
          editionLabel: 'Edition #01',
          generatedAt: '2026-12-11T12:00:00Z',
        ),
        flush: true,
      );

      // First scan detects externally written blueprint and records sync event
      final changed1 = await svc.scanDiskToJournal(DeviceIdentity.instance.deviceId);
      expect(changed1, isTrue);

      // Second scan with unchanged content is a no-op
      final changed2 = await svc.scanDiskToJournal(DeviceIdentity.instance.deviceId);
      expect(changed2, isFalse);

      // Older remote payload is rejected by LWW
      final staleApplied = await svc.applyRemoteBlueprintPayload({
        'edition_id': 'edition_00',
        'json_content': _sampleFullBlueprintJson(
          editionId: 'edition_00',
          editionLabel: 'Stale Edition',
          generatedAt: '2026-12-10T10:00:00Z',
        ),
        'updated_at': DateTime.parse('2026-12-10T10:00:00Z').millisecondsSinceEpoch,
      });
      expect(staleApplied, isFalse);

      // Newer remote payload wins and archives cleanly
      final freshApplied = await svc.applyRemoteBlueprintPayload({
        'edition_id': 'edition_02',
        'json_content': _sampleFullBlueprintJson(
          editionId: 'edition_02',
          editionLabel: 'Edition #02 · Remote',
          generatedAt: '2026-12-12T10:00:00Z',
        ),
        'updated_at': DateTime.parse('2026-12-12T10:00:00Z').millisecondsSinceEpoch,
      });
      expect(freshApplied, isTrue);

      final loaded = await svc.loadActiveBlueprint();
      expect(loaded, isNotNull);
      expect(loaded!.editionId, 'edition_02');
      expect(loaded.sections.length, 12);
    });
  });

  Future<void> waitUntilLoaded(WidgetTester tester, {Finder? untilFound}) async {
    for (int i = 0; i < 80; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pump(const Duration(milliseconds: 30));
      if (untilFound != null && untilFound.evaluate().isNotEmpty) break;
    }
    await tester.pump(const Duration(milliseconds: 300));
  }

  group('Timio Analytics & Moment of Madness Widget Tests (Desktop + Mobile)', () {
    testWidgets('TimioTakeoverGate Moment of Madness 1-tap unlocks guard cleanly', (tester) async {
      await tester.runAsync(() => DatabaseHelper.instance.database);
      await tester.runAsync(() => TimioService.instance.init());
      expect(TimioService.instance.needsTakeover, isTrue);

      tester.view.physicalSize = const Size(520, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: const TimioTakeoverGate(),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.byKey(const Key('moment_of_madness_strip')), findsOneWidget);
      final lazyChip = find.byKey(const Key("moment_of_madness_tag_I'm lazy"));
      expect(lazyChip, findsOneWidget);

      await tester.ensureVisible(lazyChip);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(lazyChip);
      for (int i = 0; i < 60 && TimioService.instance.needsTakeover; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
        await tester.pump(const Duration(milliseconds: 30));
      }
      // Drain post-mutation reload & SyncEngine's 150ms quick-sync debounce
      for (int i = 0; i < 6; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.pump(const Duration(milliseconds: 350));

      expect(TimioService.instance.needsTakeover, isFalse);
      expect(TimioService.instance.allBlocks.length, 1);
      expect(TimioService.instance.allBlocks.first.isMomentOfMadness, isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('TimioScreen header shows Analytics button next to Settings & opens command center on Desktop and Mobile with zero overflow', (tester) async {
      await tester.runAsync(() async {
        await DatabaseHelper.instance.database;
        await TimioService.instance.init();
        await TimioAnalyticsService.instance.saveBlueprintJson(
          _sampleFullBlueprintJson(),
          DeviceIdentity.instance.deviceId,
          notifySync: false,
        );
      });

      // 1. Desktop viewport (1366x860)
      tester.view.physicalSize = const Size(1366, 860);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: const TimioScreen(showAcademicDock: false),
        ),
      );
      final analyticsBtn = find.byKey(const Key('timio_analytics_btn'));
      await waitUntilLoaded(tester, untilFound: analyticsBtn);
      expect(tester.takeException(), isNull);
      expect(analyticsBtn, findsOneWidget);

      await tester.tap(analyticsBtn);
      final heroTitle = find.text('Focused Execution With Honest 5m Madness Passes');
      await waitUntilLoaded(tester, untilFound: heroTitle);

      expect(find.text('Timio Analytics'), findsOneWidget);
      expect(heroTitle, findsOneWidget);
      expect(find.text('Raw vs Truth'), findsOneWidget);
      expect(find.text('Activity Mix'), findsOneWidget);
      expect(find.text('Daily Stacked Volume'), findsOneWidget);
      expect(find.text('Focus Trendline'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Tap filter tab "Zwanane × Focus" -> switches smoothly
      await tester.tap(find.byKey(const Key('timio_analytics_tab_zwanane')));
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text('Integrity Gauges'), findsOneWidget);
      expect(find.text('Zwanane Tool Usage'), findsOneWidget);
      expect(find.text('Normalized Ledger'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Tap "Leaks & Madness" tab -> heatmap, coaching cards, story & targets render
      await tester.tap(find.byKey(const Key('timio_analytics_tab_leaks')));
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text('24h Circadian Rhythm'), findsOneWidget);
      expect(find.text('Coaching Insights'), findsOneWidget);
      expect(find.text('Story & Targets'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // 2. Mobile viewport (390x844) — verify zero RenderFlex overflow on BOTH TimioScreen & TimioAnalyticsScreen
      tester.view.physicalSize = const Size(390, 844);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: const TimioScreen(showAcademicDock: false),
        ),
      );
      await waitUntilLoaded(tester, untilFound: analyticsBtn);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: const TimioAnalyticsScreen(),
        ),
      );
      await waitUntilLoaded(tester, untilFound: heroTitle);
      expect(find.text('Timio Analytics'), findsOneWidget);
      expect(heroTitle, findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
