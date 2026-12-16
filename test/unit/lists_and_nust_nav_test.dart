import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:zwanane/core/database/database_helper.dart';
import 'package:zwanane/core/export/zwanane_pdf_generator.dart';
import 'package:zwanane/core/models/task_model.dart';
import 'package:zwanane/core/navigation/app_navigation.dart';
import 'package:zwanane/core/theme/theme.dart';
import 'package:zwanane/services/nust/nust_hub_screen.dart';
import 'package:zwanane/services/okum/okum_detail_screen.dart';
import 'package:zwanane/services/timio/timio_service.dart';

import '../helpers/temp_storage.dart';

void main() {
  useTempStorage();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    TimioService.instance.resetForTesting();
    AppNavigation.currentTab.value = 0;
    AppNavigation.nustSubTab.value = 0;
    AppNavigation.focusRoomOpen.value = false;
    final db = await DatabaseHelper.instance.database;
    await db.delete('tasks');
    await db.delete('receipts');
    await db.delete('notes');
    await db.delete('documents');
    await db.delete('courses');
    await db.delete('sync_events');
  });

  tearDown(() {
    TimioService.instance.resetForTesting();
  });

  Future<void> waitUntil(WidgetTester tester, Finder finder) async {
    for (int i = 0; i < 60 && finder.evaluate().isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
      await tester.pump(const Duration(milliseconds: 30));
    }
    await tester.pump(const Duration(milliseconds: 200));
  }

  group('Direct Dashboard -> NUST Academics Navigation', () {
    testWidgets('NustHubScreen honors AppNavigation.nustSubTab on initial mount (1-click Notak & Ulwazi)', (tester) async {
      await tester.runAsync(() async {
        await DatabaseHelper.instance.database;
        await TimioService.instance.init();
      });

      // Simulate clicking Notak Notes from Dashboard before NustHubScreen is mounted
      AppNavigation.toNust(null, subTab: 1);
      expect(AppNavigation.currentTab.value, 1);
      expect(AppNavigation.nustSubTab.value, 1);

      tester.view.physicalSize = const Size(1600, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: const NustHubScreen(),
        ),
      );
      for (int i = 0; i < 8; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
        await tester.pump(const Duration(milliseconds: 40));
      }

      // Header must show 'Notes' active (tab 1), NOT 'Timio' (tab 0)!
      expect(find.text('Notes'), findsOneWidget);
      expect(find.text('Timio'), findsNothing);
      expect(tester.takeException(), isNull);

      // Now simulate clicking Ulwazi Library from Dashboard before fresh mount
      AppNavigation.toNust(null, subTab: 2);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: const NustHubScreen(key: ValueKey('fresh_ulwazi_mount')),
        ),
      );
      for (int i = 0; i < 8; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
        await tester.pump(const Duration(milliseconds: 40));
      }
      expect(find.text('Library'), findsOneWidget);
      expect(find.text('Timio'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  group('Upgraded Shopping List Model (Currencies, Auto-Totals, Out-of-Stock, Max-2 Photos, Receipt, Close)', () {
    test('round-trips v2 ShoppingListData, enforces max 2 photos, calculates totals excluding Out of Stock, and exports PDF', () {
      final now = DateTime(2026, 12, 15, 10, 0);
      final data = ShoppingListData(
        currencyCode: 'ZAR',
        imageHashes: const ['hash_1', 'hash_2', 'hash_3_ignored'],
        receiptId: 'rec_99',
        receiptTitle: 'Pick n Pay Receipt',
        receiptBlobHash: 'rec_blob_99',
        closedAt: now,
        items: [
          ChecklistItem(id: 'i1', title: '2L Milk', status: ChecklistItemStatus.done, price: 32.50),
          ChecklistItem(id: 'i2', title: 'Bread', status: ChecklistItemStatus.pending, price: 18.00),
          ChecklistItem(id: 'i3', title: 'Avocados', status: ChecklistItemStatus.unavailable, price: 45.00),
        ],
      );

      final encoded = TaskModel.encodeShoppingListData(data);
      final task = TaskModel(
        id: 'list_v2_1',
        title: 'Weekly Groceries',
        priority: 'list',
        isCompleted: true,
        docContent: encoded,
        createdAt: DateTime(2026, 12, 12, 8, 30),
        updatedAt: now,
      );

      final decoded = task.shoppingListData;
      expect(decoded.currency, ListCurrency.zar);
      expect(decoded.currency.format(32.5), 'R 32.50');
      expect(ListCurrency.usd.format(12.5), '\$12.50');
      expect(ListCurrency.zwg.format(340), 'ZWG 340.00');

      // Max 2 photos strictly enforced + receipt blob included in P2P sync hashes
      expect(decoded.imageHashes, ['hash_1', 'hash_2']);
      expect(task.allAttachmentBlobHashes, containsAll(['hash_1', 'hash_2', 'rec_blob_99']));
      expect(decoded.hasLinkedReceipt, isTrue);
      expect(task.isListClosed, isTrue);

      // Totals exclude Out-of-Stock item cleanly
      expect(decoded.doneCount, 1);
      expect(decoded.pendingCount, 1);
      expect(decoded.unavailableCount, 1);
      expect(decoded.foundTotal, closeTo(32.50, 0.001));
      expect(decoded.pendingTotal, closeTo(18.00, 0.001));
      expect(decoded.activeTotal, closeTo(50.50, 0.001));
      expect(decoded.unavailableTotal, closeTo(45.00, 0.001));

      // PDF export captures CREATED, Closed, Rand totals, and Out-of-Stock marker
      final pdfRaw = latin1.decode(ZwananePdfGenerator.generateTaskOrListPdf(task));
      expect(pdfRaw.startsWith('%PDF-1.4'), isTrue);
      expect(pdfRaw, contains('Closed'));
      expect(pdfRaw, contains('R 32.50'));
      expect(pdfRaw, contains('OUT OF STOCK'));
      expect(pdfRaw, contains('CREATED'));
    });

    test('parses legacy v1 checklist:[...] arrays cleanly without data loss', () {
      final legacyTask = TaskModel(
        id: 'legacy_1',
        title: 'Legacy List',
        priority: 'list',
        docContent: TaskModel.encodeChecklistItems([
          ChecklistItem(id: 'a', title: 'Sugar', isDone: true),
          ChecklistItem(id: 'b', title: 'Salt', isDone: false),
        ]),
        createdAt: DateTime(2026, 12, 1),
        updatedAt: DateTime(2026, 12, 2),
      );
      expect(legacyTask.shoppingListData.items.length, 2);
      expect(legacyTask.completedChecklistCount, 1);
      expect(legacyTask.shoppingListData.currency, ListCurrency.usd);
    });
  });

  group('Spacious OkumDetailScreen Shopping List Widget Tests (Desktop + Mobile)', () {
    testWidgets('supports currency switch, priced item add, auto-totals, Out-of-Stock X, and Close/Reopen List with zero overflow', (tester) async {
      final now = DateTime(2026, 12, 15, 9, 30);
      final listTask = TaskModel(
        id: 'list_ui_1',
        title: 'Campus Run',
        priority: 'list',
        docContent: TaskModel.encodeShoppingListData(
          ShoppingListData(
            currencyCode: 'USD',
            items: [
              ChecklistItem(id: 'i1', title: 'Notebook', price: 3.50),
              ChecklistItem(id: 'i2', title: 'Blue Pen', price: 1.50),
            ],
          ),
        ),
        createdAt: DateTime(2026, 12, 14, 10, 0),
        updatedAt: now,
      );

      await tester.runAsync(() async {
        await DatabaseHelper.instance.database;
        await DatabaseHelper.instance.upsertTask(listTask, 'dev_local');
      });

      // 1. Desktop viewport (1280x860)
      tester.view.physicalSize = const Size(1280, 860);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: const OkumDetailScreen(taskId: 'list_ui_1'),
        ),
      );
      await waitUntil(tester, find.text('Notebook'));

      // Metadata stamps visible
      expect(find.textContaining('Created Dec 14, 2026'), findsOneWidget);
      expect(find.textContaining('Modified Dec 15, 2026'), findsOneWidget);
      // Initial USD totals ($0.00 found, $5.00 est total)
      expect(find.text('\$5.00'), findsWidgets);

      // Switch currency to ZWG
      await tester.tap(find.byKey(const Key('list_currency_ZWG')));
      await waitUntil(tester, find.text('ZWG 5.00'));
      expect(find.text('ZWG 5.00'), findsWidgets);

      // Switch currency to Rand (R)
      await tester.tap(find.byKey(const Key('list_currency_ZAR')));
      await waitUntil(tester, find.text('R 5.00'));
      expect(find.text('R 5.00'), findsWidgets);

      // Add priced item ("Water" @ 10.00) via sticky quick-adder
      await tester.enterText(find.byKey(const Key('list_new_item_field')), 'Water');
      await tester.enterText(find.byKey(const Key('list_new_item_price_field')), '10');
      await tester.tap(find.byKey(const Key('list_add_item_btn')));
      await waitUntil(tester, find.text('Water'));
      expect(find.text('R 15.00'), findsWidgets);

      // Mark "Blue Pen" (R 1.50) as Out of Stock (×) -> excluded from Est. Total (drops to R 13.50)
      await tester.tap(find.byKey(const Key('list_item_oos_i2')));
      await waitUntil(tester, find.text('OUT OF STOCK ×'));
      expect(find.text('OUT OF STOCK ×'), findsOneWidget);
      expect(find.text('R 13.50'), findsWidgets);

      // Close list even though Notebook & Water are still pending and Blue Pen is out of stock!
      await tester.ensureVisible(find.byKey(const Key('list_close_toggle_btn')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('list_close_toggle_btn')));
      await waitUntil(tester, find.text('Reopen List'));
      expect(find.text('Reopen List'), findsOneWidget);
      expect(find.byKey(const Key('list_new_item_field')), findsNothing);
      expect(tester.takeException(), isNull);

      // Reopen list -> sticky adder returns cleanly
      await tester.tap(find.byKey(const Key('list_close_toggle_btn')));
      await waitUntil(tester, find.text('Close List'));
      expect(find.byKey(const Key('list_new_item_field')), findsOneWidget);
      expect(tester.takeException(), isNull);

      // 2. Mobile viewport (390x844) -> verify zero RenderFlex overflows!
      tester.view.physicalSize = const Size(390, 844);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: const OkumDetailScreen(taskId: 'list_ui_1'),
        ),
      );
      await waitUntil(tester, find.text('Notebook'));
      expect(tester.takeException(), isNull);
    });
  });
}

