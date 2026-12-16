import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:zwanane/core/database/database_helper.dart';
import 'package:zwanane/core/models/linker_models.dart';
import 'package:zwanane/core/models/receipt_model.dart';
import 'package:zwanane/core/models/sync_event.dart';
import 'package:zwanane/core/models/task_model.dart';
import 'package:zwanane/core/news/morning_press_service.dart';
import 'package:zwanane/services/linker/linker_bot_service.dart';
import 'package:zwanane/services/notak/widgets/diary_paper_background.dart';
import 'package:zwanane/services/okum/okum_detail_screen.dart';
import 'package:zwanane/services/receipts/mreceipt_screen.dart';

import '../helpers/temp_storage.dart';

void main() {
  useTempStorage();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('Morning Press Entity & Refresh Fixes', () {
    test('parseRssOrAtomFeed strips double-encoded HTML tags and numeric entities', () {
      const xml = '''
        <rss version="2.0">
          <channel>
            <item>
              <title>Meta&#8217;s AI &amp; Systems Update</title>
              <description>&lt;p&gt;&lt;del&gt;Old note:&lt;/del&gt; Clean summary &amp;#8212; now readable.&lt;/p&gt;</description>
              <link>https://example.com/post-1</link>
            </item>
          </channel>
        </rss>
      ''';

      final items = MorningPressService.parseRssOrAtomFeed(xml);
      expect(items, hasLength(1));
      expect(items.first.title, "Meta’s AI & Systems Update");
      expect(items.first.snippet.contains('<p>'), isFalse);
      expect(items.first.snippet.contains('<del>'), isFalse);
      expect(items.first.snippet, contains('Clean summary — now readable.'));
    });
  });

  group('Smart Notak Ruled Lines', () {
    testWidgets('DiaryPaperBackground renders ruled painter with toggle & scroll controller', (tester) async {
      final sc = ScrollController();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DiaryPaperBackground(
              scrollController: sc,
              showRuledLines: true,
              child: ListView(
                controller: sc,
                children: const [SizedBox(height: 600)],
              ),
            ),
          ),
        ),
      );

      final customPaint = tester.widget<CustomPaint>(
        find.descendant(
          of: find.byType(DiaryPaperBackground),
          matching: find.byType(CustomPaint),
        ),
      );
      final painter = customPaint.painter! as DiaryPaperPainter;
      expect(painter.showRuledLines, isTrue);
      expect(painter.scrollController, sc);
      sc.dispose();
    });
  });

  group('Dedicated OkumDetailScreen', () {
    testWidgets('opens long Shopping List and adds/toggles items live in DB', (tester) async {
      final now = DateTime.now();
      final items = List.generate(
        8,
        (i) => ChecklistItem(id: 'item_$i', title: 'Grocery Item ${i + 1}'),
      );
      final listTask = TaskModel(
        id: 'list_detail_1',
        title: 'Monthly House List',
        priority: 'list',
        docContent: TaskModel.encodeChecklistItems(items),
        createdAt: now,
        updatedAt: now,
      );

      await tester.runAsync(() async {
        await DatabaseHelper.instance.database;
        await DatabaseHelper.instance.upsertTask(listTask, 'dev_local');
      });

      await tester.pumpWidget(
        const MaterialApp(
          home: OkumDetailScreen(taskId: 'list_detail_1'),
        ),
      );

      for (int i = 0; i < 20 && find.text('Shopping List').evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pump();
      }
      await tester.pumpAndSettle();

      expect(find.text('Shopping List'), findsOneWidget);
      expect(find.text('Grocery Item 1'), findsOneWidget);
      expect(find.text('0 of 8 items done'), findsOneWidget);

      await tester.tap(find.text('Grocery Item 1'));
      for (int i = 0; i < 20 && find.text('1 of 8 items done').evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pump();
      }
      await tester.pumpAndSettle();

      expect(find.text('1 of 8 items done'), findsOneWidget);
    });
  });

  group('mReceipt Vault, P2P Sync & Linker Search', () {
    test('stores receipts, syncs via LWW, and surfaces in Offline Linker Bot', () async {
      final now = DateTime.now();
      final r1 = ReceiptModel(
        id: 'rec_1',
        title: 'Double Curtain Rods',
        merchant: 'Build It Bulawayo',
        groupName: 'Hardware',
        totalAmount: 320.50,
        currency: 'R',
        blobHash: 'fake_hash_001',
        notes: '2 sets + brackets',
        purchasedAt: now,
        createdAt: now,
        updatedAt: now,
      );
      await DatabaseHelper.instance.upsertReceipt(r1, 'dev_local');

      final list = await DatabaseHelper.instance.getAllReceipts();
      expect(list.any((r) => r.id == 'rec_1' && r.totalAmount == 320.50), isTrue);

      // Verify remote sync event applies cleanly
      final r2 = ReceiptModel(
        id: 'rec_remote_2',
        title: 'Printer Ink Bottles',
        merchant: 'Tech Hub',
        groupName: 'Warranties',
        totalAmount: 450.0,
        currency: 'R',
        blobHash: 'fake_hash_002',
        purchasedAt: now,
        createdAt: now,
        updatedAt: now,
      );
      final applied = await DatabaseHelper.instance.applyRemoteEvent(
        SyncEvent(
          id: 'ev_rec_2',
          entityType: 'receipt',
          entityId: r2.id,
          operation: 'insert',
          payload: r2.toMap(),
          originDeviceId: 'peer_android',
          timestamp: now.millisecondsSinceEpoch,
          seqNum: 1,
        ),
      );
      expect(applied, isTrue);

      // Verify Linker Bot finds receipts when searching what was paid earlier
      final bot = LinkerBotService();
      final res = await bot.processInput(
        sessionId: 'sess_rec_1',
        commandOrText: 'curtain rods',
      );
      expect(
        res.botMessage.cards.any(
          (c) => c.type == LinkerCardType.receipt && c.entityId == 'rec_1',
        ),
        isTrue,
      );
    });

    testWidgets('MReceiptScreen displays groups, search, and total spend', (tester) async {
      await tester.runAsync(() async {
        await DatabaseHelper.instance.database;
      });

      await tester.pumpWidget(
        const MaterialApp(
          home: MReceiptScreen(),
        ),
      );

      for (int i = 0; i < 6; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pump();
      }
      await tester.pumpAndSettle();

      expect(find.text('mReceipt Vault'), findsOneWidget);
      expect(find.text('Groceries (0)'), findsNothing);
      expect(find.textContaining('Hardware'), findsWidgets);
      expect(find.textContaining('Double Curtain Rods'), findsOneWidget);
    });
  });
}

