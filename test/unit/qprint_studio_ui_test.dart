import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:zwanane/core/database/database_helper.dart';
import 'package:zwanane/core/models/print_job_model.dart';
import 'package:zwanane/core/theme/theme_controller.dart';
import 'package:zwanane/services/printing/printcraft_screen.dart';

import '../helpers/temp_storage.dart';

Future<void> _seedSampleShopData() async {
  final now = DateTime.now();
  await DatabaseHelper.instance.upsertPrintJob(
    PrintJob(
      id: 'qs_job_1',
      clientName: 'Bhud kanomzamo',
      clientPhone: '0771112222',
      serviceType: PrintServiceType.blackPrint,
      quantity: 3,
      pricePerUnit: 2.0,
      totalPrice: 6.0,
      status: PrintJobStatus.printing,
      paymentStatus: PrintPaymentStatus.paid,
      amountPaid: 6.0,
      notes: '3 copies birth certificate',
      docSource: 'physical',
      originalReturned: false,
      createdAt: now.subtract(const Duration(minutes: 15)),
      updatedAt: now.subtract(const Duration(minutes: 15)),
    ),
    'dev_test',
  );
  await DatabaseHelper.instance.upsertPrintJob(
    PrintJob(
      id: 'qs_job_2',
      clientName: 'Big Small Kid',
      serviceType: PrintServiceType.cvWriting,
      quantity: 1,
      pricePerUnit: 15.0,
      totalPrice: 15.0,
      status: PrintJobStatus.completed,
      paymentStatus: PrintPaymentStatus.unpaid,
      amountPaid: 0.0,
      notes: 'CV polish & print',
      docSource: 'phone',
      createdAt: now.subtract(const Duration(hours: 3)),
      updatedAt: now.subtract(const Duration(hours: 3)),
    ),
    'dev_test',
  );
  await DatabaseHelper.instance.upsertPrintJob(
    PrintJob(
      id: 'qs_job_3',
      clientName: 'Walk-in Client',
      serviceType: PrintServiceType.colourPrint,
      quantity: 2,
      pricePerUnit: 5.0,
      totalPrice: 10.0,
      status: PrintJobStatus.cancelled,
      lostReason: 'No Colour Ink',
      notes: '2 colour cover pages',
      createdAt: now.subtract(const Duration(hours: 5)),
      updatedAt: now.subtract(const Duration(hours: 5)),
    ),
    'dev_test',
  );
  await DatabaseHelper.instance.upsertPrintResource(
    PrintResource(
      id: 'qs_res_1',
      resourceType: PrintResourceType.paper,
      quantity: 1,
      unitCost: 75.0,
      totalCost: 75.0,
      notes: '500-sheet A4 ream',
      purchasedAt: now.subtract(const Duration(days: 2)),
      createdAt: now.subtract(const Duration(days: 2)),
      updatedAt: now.subtract(const Duration(days: 2)),
    ),
    'dev_test',
  );
  await DatabaseHelper.instance.upsertPrintWithdrawal(
    PrintWithdrawal(
      id: 'qs_w_1',
      amount: 20.0,
      reason: 'Transport',
      withdrawnAt: now.subtract(const Duration(days: 1)),
      createdAt: now.subtract(const Duration(days: 1)),
      updatedAt: now.subtract(const Duration(days: 1)),
    ),
    'dev_test',
  );
}

Future<void> _settleAsyncDb(WidgetTester tester) async {
  for (int i = 0; i < 10; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
    await tester.pump();
  }
  await tester.pumpAndSettle();
}

void main() {
  useTempStorage();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await ThemeController.instance.setThemeMode(ThemeMode.light);
  });

  group('Qprint Studio — Clean Canvas Responsive & Flow Verification', () {
    testWidgets('Desktop (1366x800) Light Mode: all 4 tabs, inspector modal & receipt render cleanly with 0 overflows', (tester) async {
      await tester.runAsync(_seedSampleShopData);

      tester.view.physicalSize = const Size(1366, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        const MaterialApp(
          home: PrintCraftScreen(),
        ),
      );
      await _settleAsyncDb(tester);

      // 1. Counter Cockpit renders both Pulse + Quick Counter + Job Ledger
      expect(find.text('Qprint'), findsOneWidget);
      expect(find.text('Counter'), findsOneWidget);
      expect(find.text('Clients'), findsOneWidget);
      expect(find.text('Cashbox'), findsOneWidget);
      expect(find.text('Analytics'), findsOneWidget);
      expect(find.text('Bhud kanomzamo'), findsOneWidget);
      expect(find.text('Big Small Kid'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Open Job Inspector modal on active physical-original job
      await tester.tap(find.text('Bhud kanomzamo'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Receipt'), findsWidgets);
      expect(tester.takeException(), isNull);

      // Close modal
      await tester.tap(find.byIcon(Icons.close_rounded).first);
      await tester.pumpAndSettle();

      // 2. Clients Master-Detail Studio View
      await tester.tap(find.text('Clients'));
      await tester.pumpAndSettle();
      expect(find.text('Bhud kanomzamo'), findsWidgets);
      expect(tester.takeException(), isNull);

      // 3. Cashbox 2-Column Bento View (1-Tap $5 Ink & Paper Restock Deck)
      await tester.tap(find.text('Cashbox'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Restock'), findsWidgets);
      expect(tester.takeException(), isNull);

      // 4. Analytics 2-Column Bento View
      await tester.tap(find.text('Analytics'));
      await tester.pumpAndSettle();
      expect(find.text('Qprint Business Intelligence'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Mobile (390x844) Dark Mode with Back button: all 4 tabs & New Job modal render with 0 overflows', (tester) async {
      await ThemeController.instance.setThemeMode(ThemeMode.dark);
      await tester.runAsync(_seedSampleShopData);

      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      // Push PrintCraftScreen onto a real Navigator so Navigator.canPop == true
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (ctx) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () => Navigator.push(
                    ctx,
                    MaterialPageRoute(builder: (_) => const PrintCraftScreen()),
                  ),
                  child: const Text('Open Qprint'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Qprint'));
      await _settleAsyncDb(tester);

      // 1. Mobile Counter View
      expect(find.text('Counter'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Open New Job Studio Bottom Sheet on Mobile
      await tester.tap(find.text('Job'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.tap(find.byIcon(Icons.close_rounded).first);
      await tester.pumpAndSettle();

      // 2. Mobile Clients View
      await tester.tap(find.text('Clients'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // 3. Mobile Cashbox View
      await tester.tap(find.text('Cashbox'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // 4. Mobile Analytics View
      await tester.tap(find.text('Analytics'));
      await tester.pumpAndSettle();
      expect(find.text('Qprint Business Intelligence'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
