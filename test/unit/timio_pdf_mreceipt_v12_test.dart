import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:zwanane/core/database/database_helper.dart';
import 'package:zwanane/core/export/zwanane_pdf_generator.dart';
import 'package:zwanane/core/models/note_model.dart';
import 'package:zwanane/core/models/receipt_model.dart';
import 'package:zwanane/core/models/sync_event.dart';
import 'package:zwanane/core/models/task_model.dart';
import 'package:zwanane/core/models/timio_model.dart';
import 'package:zwanane/services/nust/nust_hub_screen.dart';
import 'package:zwanane/services/timio/timio_service.dart';
import 'package:zwanane/services/timio/widgets/timio_takeover_gate.dart';

import '../helpers/temp_storage.dart';

void main() {
  useTempStorage();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    TimioService.instance.resetForTesting();
    final db = await DatabaseHelper.instance.database;
    await db.delete('timio_blocks');
    await db.delete('receipts');
    await db.delete('sync_events');
  });

  tearDown(() {
    TimioService.instance.resetForTesting();
  });

  group('Timio 48h Timeline Engine, Quiet Hours & P2P Sync', () {
    test('enforces strict 48h cap, triggers takeover when empty, and unlocks on 1 block', () async {
      await TimioService.instance.init();

      // Empty timeline with intrusive takeover enabled -> locked
      expect(TimioService.instance.needsTakeover, isTrue);

      // Block exceeding 48h cap must be rejected
      final now = DateTime.now();
      final tooFarErr = await TimioService.instance.addBlock(
        title: 'Way too far ahead',
        startTime: now.add(const Duration(hours: 48)),
        endTime: now.add(const Duration(hours: 49)),
      );
      expect(tooFarErr, isNotNull);
      expect(tooFarErr!.toLowerCase(), contains('48'));
      expect(TimioService.instance.needsTakeover, isTrue);

      // Adding 1 valid block immediately unlocks Zwanane
      final okErr = await TimioService.instance.addBlock(
        title: 'Algorithms Revision',
        category: 'study',
        startTime: now.subtract(const Duration(minutes: 5)),
        endTime: now.add(const Duration(minutes: 55)),
      );
      expect(okErr, isNull);
      expect(TimioService.instance.needsTakeover, isFalse);
      expect(TimioService.instance.currentBlockAt(now)?.title, 'Algorithms Revision');
      expect(TimioService.instance.isRunningLowAt(now), isTrue); // 1 block <= default threshold 1

      // Adding a second block clears the running-low warning
      final secondErr = await TimioService.instance.addBlock(
        title: 'Build Zwanane Features',
        category: 'coding',
        startTime: now.add(const Duration(hours: 2)),
        endTime: now.add(const Duration(hours: 3)),
      );
      expect(secondErr, isNull);
      expect(TimioService.instance.isRunningLowAt(now), isFalse);
    });

    test('overnight quiet hours silence notifications across midnight while takeover still guards empty app opens', () async {
      const settings = TimioSettings(
        intrusiveTakeoverEnabled: true,
        quietHoursEnabled: true,
        quietStartHour: 22,
        quietStartMinute: 30,
        quietEndHour: 6,
        quietEndMinute: 0,
      );

      expect(settings.isQuietNow(DateTime(2026, 11, 30, 22, 30)), isTrue);
      expect(settings.isQuietNow(DateTime(2026, 11, 30, 23, 45)), isTrue);
      expect(settings.isQuietNow(DateTime(2026, 12, 1, 3, 15)), isTrue);
      expect(settings.isQuietNow(DateTime(2026, 12, 1, 5, 59)), isTrue);
      expect(settings.isQuietNow(DateTime(2026, 12, 1, 6, 0)), isFalse);
      expect(settings.isQuietNow(DateTime(2026, 12, 1, 14, 0)), isFalse);

      await TimioService.instance.init();
      await TimioService.instance.updateSettings(settings);
      // Even with quiet hours enabled, an empty timeline still activates takeover on open
      expect(TimioService.instance.needsTakeover, isTrue);
    });

    test('timio_block replicates via SQLite sync_events and LWW applyRemoteEvent', () async {
      final now = DateTime.now();
      final remoteBlock = TimioBlock(
        id: 'timio_remote_1',
        title: 'Synced Study Block',
        category: 'study',
        notes: 'Chapter 5',
        startTime: now.add(const Duration(minutes: 10)),
        endTime: now.add(const Duration(minutes: 70)),
        createdAt: now,
        updatedAt: now,
      );

      final applied = await DatabaseHelper.instance.applyRemoteEvent(
        SyncEvent(
          id: 'evt_timio_1',
          originDeviceId: 'peer_phone',
          entityType: 'timio_block',
          entityId: remoteBlock.id,
          operation: 'upsert',
          payload: remoteBlock.toMap(),
          timestamp: now.millisecondsSinceEpoch,
          seqNum: 1,
        ),
      );
      expect(applied, isTrue);

      final loaded = await DatabaseHelper.instance.getTimioBlockById('timio_remote_1');
      expect(loaded, isNotNull);
      expect(loaded!.title, 'Synced Study Block');
      expect(loaded.notes, 'Chapter 5');
    });
  });

  group('mReceipt Sync Backfill Resilience', () {
    test('ensureSyncEventsForExistingEntities backfills missing receipt sync events for P2P catchup', () async {
      final db = await DatabaseHelper.instance.database;
      final now = DateTime.now();
      final receipt = ReceiptModel(
        id: 'rcpt_legacy_1',
        title: 'Pick n Pay Groceries',
        merchant: 'Pick n Pay',
        groupName: 'Groceries',
        totalAmount: 42.50,
        currency: 'USD',
        blobHash: 'fake_hash_abc',
        purchasedAt: now,
        createdAt: now,
        updatedAt: now,
      );

      // Simulate an older receipt row sitting in SQLite without a sync_event
      await db.insert('receipts', receipt.toMap());
      await DatabaseHelper.instance.ensureSyncEventsForExistingEntities('local_pc');

      final events = await DatabaseHelper.instance.getEventsSince(timestamp: 0);
      expect(
        events.any((e) => e.entityType == 'receipt' && e.entityId == 'rcpt_legacy_1'),
        isTrue,
      );
    });
  });

  group('NUST Academics Timio Landing & Takeover Gate Widgets', () {
    testWidgets('NustHubScreen opens on Timio with ONLY the 5 academic icons and zero duplicate Okum tasks', (tester) async {
      await tester.runAsync(() => DatabaseHelper.instance.database);
      await tester.runAsync(() => TimioService.instance.init());

      await tester.pumpWidget(
        const MaterialApp(
          home: NustHubScreen(),
        ),
      );
      for (int i = 0; i < 8; i++) {
        await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 35)));
        await tester.pump(const Duration(milliseconds: 60));
      }

      // The 5 academic icons docked cleanly at the top of Timio
      expect(find.text('Notak'), findsOneWidget);
      expect(find.text('Ulwazi'), findsOneWidget);
      expect(find.text('Focus'), findsOneWidget);
      expect(find.text('STrack'), findsOneWidget);
      expect(find.text('LTrack'), findsOneWidget);

      // Timio title & 48h timeline present
      expect(find.text('Timio'), findsWidgets);
      expect(find.text('48-Hour Timeline'), findsOneWidget);

      // No duplicate Okum dashboard elements on Tab 0
      expect(find.text('Recent Notes & Tasks'), findsNothing);
      expect(find.text('Search academic notes, tasks, or courses...'), findsNothing);
    });

    testWidgets('TimioTakeoverGate locks empty timeline and unlocks immediately after adding 1 block', (tester) async {
      await tester.runAsync(() => DatabaseHelper.instance.database);
      await tester.runAsync(() => TimioService.instance.init());
      expect(TimioService.instance.needsTakeover, isTrue);

      await tester.pumpWidget(
        const MaterialApp(
          home: TimioTakeoverGate(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('TIMIO GUARD ACTIVE'), findsOneWidget);
      expect(find.text('What Must You Be Doing?'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'Complete Data Structures Lab');
      await tester.pump();

      final unlockBtn = find.text('Lock In & Unlock Zwanane');
      await tester.ensureVisible(unlockBtn);
      await tester.tap(unlockBtn);
      for (int i = 0; i < 10; i++) {
        await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 40)));
        await tester.pump(const Duration(milliseconds: 50));
      }
      // Advance fake clock past SyncEngine's 150ms quick-sync debounce timer
      await tester.pump(const Duration(milliseconds: 350));

      expect(TimioService.instance.needsTakeover, isFalse);
      expect(
        TimioService.instance.allBlocks.any((b) => b.title == 'Complete Data Structures Lab'),
        isTrue,
      );
    });
  });

  group('Print-Ready Pure-Dart Zwanane PDF Generator', () {
    test('generates valid multi-page A4 PDF for long Notak notes with headers, footers & Teqmaster colophon', () {
      final longBody = StringBuffer()
        ..writeln('# Distributed Systems & P2P Sync')
        ..writeln('Offline-first consensus ensures zero data loss across laptops and phones.')
        ..writeln()
        ..writeln('## Core Architecture Principles')
        ..writeln('- Content-addressed SHA-256 blobs prevent duplicate media storage.')
        ..writeln('- Last-Write-Wins (LWW) conflict resolution keeps devices converged.')
        ..writeln('> Build software that keeps working when the Wi-Fi goes down.')
        ..writeln();

      for (int i = 1; i <= 55; i++) {
        longBody.writeln(
          '$i. Lecture insight #$i: Deterministic state reconciliation lets every peer replay journal events reliably without a central cloud broker.',
        );
      }

      final note = NoteModel(
        id: 'n_pdf_1',
        title: 'Distributed Systems Lecture 07',
        content: longBody.toString(),
        courseCode: 'SCS 2201',
        topic: 'Lecture Hall 2',
        lecturer: 'Dr. Ncube',
        tags: ['p2p', 'offline', 'exam'],
        createdAt: DateTime(2026, 11, 30, 8, 0),
        updatedAt: DateTime(2026, 11, 30, 9, 15),
      );

      final bytes = ZwananePdfGenerator.generateNotePdf(note);
      final raw = latin1.decode(bytes);

      expect(raw.startsWith('%PDF-1.4'), isTrue);
      expect(raw.trimRight().endsWith('%%EOF'), isTrue);
      expect(raw, contains('1.000 1.000 1.000 rg')); // crisp white print background
      expect(raw, contains('NOTAK LECTURE NOTE'));
      expect(raw, contains('SCS 2201'));
      expect(raw, contains('Dr. Ncube'));
      expect(raw, contains('Page 1 of'));
      expect(raw, contains('Page 2 of')); // verified smooth multi-page break!
      expect(raw, contains('Document generated by Zwanane Ecosystem'));
      expect(raw, contains('mphatic  --  The Teqmaster'));
      expect(raw, contains('It is foolish to fear what we have yet to see and feel.'));
    });

    test('generates valid multi-page print-ready PDF for Okum Shopping Lists and Timio timelines', () {
      final items = List.generate(
        32,
        (i) => ChecklistItem(
          id: 'c_$i',
          title: 'Grocery item #${i + 1} — Fresh Organic Supplies Pack',
          isDone: i % 3 == 0,
        ),
      );
      final listTask = TaskModel(
        id: 't_shop_1',
        title: 'Monthly Campus Groceries',
        description: 'Pick up essentials from town before Friday.',
        priority: 'list',
        docContent: TaskModel.encodeChecklistItems(items),
        createdAt: DateTime(2026, 11, 30),
        updatedAt: DateTime(2026, 11, 30),
      );

      final listPdf = latin1.decode(ZwananePdfGenerator.generateTaskOrListPdf(listTask));
      expect(listPdf.startsWith('%PDF-1.4'), isTrue);
      expect(listPdf.trimRight().endsWith('%%EOF'), isTrue);
      expect(listPdf, contains('OKUM SHOPPING LIST'));
      expect(listPdf, contains('Page 1 of'));
      expect(listPdf, contains('Page 2 of'));
      expect(listPdf, contains('It is foolish to fear what we have yet to see and feel.'));

      final now = DateTime(2026, 11, 30, 8, 30);
      final timioPdf = latin1.decode(
        ZwananePdfGenerator.generateTimioTimelinePdf([
          TimioBlock(
            id: 'tb1',
            title: 'Operating Systems Kernel Lab',
            category: 'coding',
            notes: 'Finish scheduler benchmarks',
            startTime: now,
            endTime: now.add(const Duration(hours: 2)),
            createdAt: now,
            updatedAt: now,
          ),
        ]),
      );
      expect(timioPdf.startsWith('%PDF-1.4'), isTrue);
      expect(timioPdf, contains('TIMIO 48H TIMELINE'));
      expect(timioPdf, contains('Operating Systems Kernel Lab'));
      expect(timioPdf, contains('mphatic  --  The Teqmaster'));
    });
  });
}

