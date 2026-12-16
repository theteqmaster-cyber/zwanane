import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:zwanane/core/database/database_helper.dart';
import 'package:zwanane/core/models/document_model.dart';
import 'package:zwanane/core/models/note_model.dart';
import 'package:zwanane/core/models/print_client_model.dart';
import 'package:zwanane/core/models/print_job_model.dart';
import 'package:zwanane/core/models/sync_event.dart';
import 'package:zwanane/core/p2p/sync_engine.dart';
import 'package:zwanane/core/theme/theme.dart';
import 'package:zwanane/core/theme/theme_controller.dart';
import 'package:zwanane/services/fr/widgets/p2p_sync_pill.dart';
import 'package:zwanane/services/linker/linker_bot_screen.dart';
import 'package:zwanane/services/linker/linker_bot_service.dart';
import 'package:zwanane/services/printing/widgets/print_clients_tab.dart';

import '../helpers/temp_storage.dart';

void main() {
  useTempStorage();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await ThemeController.instance.setThemeMode(ThemeMode.dark);
  });

  group('ThemeController & Compact Header Controls', () {
    test('toggles dark/light mode and updates semantic AppColors', () async {
      expect(ThemeController.instance.isDark, isTrue);
      expect(AppColors.background, const Color(0xFF080C14));
      expect(AppColors.textPrimary, const Color(0xFFF8FAFC));

      await ThemeController.instance.toggleTheme();
      expect(ThemeController.instance.isDark, isFalse);
      expect(AppColors.background, const Color(0xFFF1F5F9));
      expect(AppColors.textPrimary, const Color(0xFF0F172A));

      await ThemeController.instance.setThemeMode(ThemeMode.dark);
      expect(ThemeController.instance.isDark, isTrue);
      expect(AppColors.background, const Color(0xFF080C14));
    });

    testWidgets('P2PSyncPill renders icon-only mesh & theme toggle without verbose text', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Center(child: P2PSyncPill()),
          ),
        ),
      );

      expect(find.text('Mesh Standby'), findsNothing);
      expect(find.text('Syncing...'), findsNothing);
      expect(find.byIcon(Icons.light_mode_rounded), findsOneWidget);
      expect(find.byIcon(Icons.cloud_off_outlined), findsOneWidget);

      await tester.tap(find.byIcon(Icons.light_mode_rounded));
      await tester.pumpAndSettle();

      expect(ThemeController.instance.isDark, isFalse);
      expect(find.byIcon(Icons.dark_mode_rounded), findsOneWidget);
    });
  });

  group('Qprint Clients CRM, Propagation & Trends', () {
    test('upserting PrintJob auto-seeds PrintClient and propagates renames across jobs', () async {
      final now = DateTime.now();
      final job1 = PrintJob(
        id: 'job_c1',
        clientName: 'bhud kanomzamo',
        serviceType: PrintServiceType.blackPrint,
        quantity: 13,
        pricePerUnit: 2.0,
        totalPrice: 26.0,
        status: PrintJobStatus.completed,
        paymentStatus: PrintPaymentStatus.paid,
        amountPaid: 26.0,
        createdAt: now,
        updatedAt: now,
      );
      await DatabaseHelper.instance.upsertPrintJob(job1, 'dev_local');

      final clients = await DatabaseHelper.instance.getAllPrintClients();
      final seeded = clients.where((c) => c.name == 'bhud kanomzamo').toList();
      expect(seeded.length, 1);

      final updatedClient = seeded.first.copyWith(
        name: 'Kanomzamo M',
        phone: '+263771234567',
        notes: 'Usually prints B&W assignments',
        updatedAt: now.add(const Duration(seconds: 5)),
      );
      await DatabaseHelper.instance.updatePrintClientAndPropagateJobs(
        updatedClient,
        previousName: 'bhud kanomzamo',
        deviceId: 'dev_local',
      );

      final jobsAfter = await DatabaseHelper.instance.getAllPrintJobs();
      final migratedJob = jobsAfter.firstWhere((j) => j.id == 'job_c1');
      expect(migratedJob.clientName, 'Kanomzamo M');
      expect(migratedJob.clientPhone, '+263771234567');

      final syncEvents = await DatabaseHelper.instance.getEventsSince(
        timestamp: 0,
        limit: 200,
      );
      expect(syncEvents.any((e) => e.entityType == 'print_client'), isTrue);
    });

    test('applies incoming remote print_client sync event via LWW', () async {
      final t1 = DateTime.now();
      final remoteClient = PrintClient(
        id: 'pc_remote_99',
        name: 'Tinashe NUST',
        phone: '+263780001122',
        notes: 'Engineering Part 3',
        createdAt: t1,
        updatedAt: t1,
      );
      final ev = SyncEvent(
        id: 'ev_pc_99',
        entityType: 'print_client',
        entityId: remoteClient.id,
        operation: 'insert',
        payload: remoteClient.toMap(),
        timestamp: t1.millisecondsSinceEpoch,
        seqNum: 1,
        originDeviceId: 'peer_1',
      );
      final applied = await DatabaseHelper.instance.applyRemoteEvent(ev);
      expect(applied, isTrue);

      final clients = await DatabaseHelper.instance.getAllPrintClients();
      expect(clients.any((c) => c.id == 'pc_remote_99' && c.name == 'Tinashe NUST'), isTrue);
    });

    testWidgets('PrintClientsTab renders client trends and opens detail sheet on tap', (tester) async {
      final now = DateTime.now();
      final client = PrintClient(
        id: 'pc_ui_1',
        name: 'Rudo Chic',
        phone: '077999888',
        notes: 'CV & colour covers',
        createdAt: now,
        updatedAt: now,
      );
      final jobs = [
        PrintJob(
          id: 'j_ui_1',
          clientName: 'Rudo Chic',
          clientPhone: '077999888',
          serviceType: PrintServiceType.blackPrint,
          quantity: 10,
          pricePerUnit: 2.0,
          totalPrice: 20.0,
          status: PrintJobStatus.completed,
          paymentStatus: PrintPaymentStatus.paid,
          amountPaid: 20.0,
          createdAt: now.subtract(const Duration(days: 2)),
          updatedAt: now.subtract(const Duration(days: 2)),
        ),
        PrintJob(
          id: 'j_ui_2',
          clientName: 'Rudo Chic',
          clientPhone: '077999888',
          serviceType: PrintServiceType.cvWriting,
          quantity: 1,
          pricePerUnit: 15.0,
          totalPrice: 15.0,
          status: PrintJobStatus.completed,
          paymentStatus: PrintPaymentStatus.paid,
          amountPaid: 15.0,
          createdAt: now,
          updatedAt: now,
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: PrintClientsTab(
                clients: [client],
                jobs: jobs,
                exchangeRate: 15.0,
                onDataChanged: () {},
                onNewJobForClient: (name, phone) {},
                getServiceColor: (_) => AppColors.cyan,
              ),
            ),
          ),
        ),
      );

      expect(find.text('Rudo Chic'), findsOneWidget);
      expect(find.text('2 visits • 11 units'), findsOneWidget);

      await tester.tap(find.text('Rudo Chic'));
      await tester.pumpAndSettle();

      expect(find.text('What They Print & Trends'), findsOneWidget);
      expect(find.text('Order History (2)'), findsOneWidget);
      expect(find.text('New Print Job for Rudo Chic'), findsOneWidget);
    });
  });

  group('Offline Linker Bot Service & Fullscreen UI', () {
    test('smart search returns clickable note and document link cards', () async {
      final now = DateTime.now();
      await DatabaseHelper.instance.upsertNote(
        NoteModel(
          id: 'note_gp_1',
          title: 'Group Project Architecture',
          content: 'Decide mesh sync module owners with team',
          courseCode: 'SCS 2201',
          createdAt: now,
          updatedAt: now,
        ),
        'dev_local',
      );
      await DatabaseHelper.instance.upsertDocument(
        DocumentModel(
          id: 'doc_mg_1',
          title: 'Mguni Care Package Guidelines',
          fileName: 'mguni_care_package_2026.pdf',
          fileSize: 204800,
          mimeType: 'application/pdf',
          fileHash: 'abc123',
          courseCode: 'GEN 101',
          category: 'notes',
          isDownloaded: true,
          createdAt: now,
          updatedAt: now,
        ),
        'dev_local',
      );

      final service = LinkerBotService();
      final noteRes = await service.processInput(
        sessionId: 'sess_search_1',
        commandOrText: 'group project',
      );
      expect(
        noteRes.botMessage.cards.any((c) => c.entityId == 'note_gp_1'),
        isTrue,
      );

      final docRes = await service.processInput(
        sessionId: 'sess_search_1',
        commandOrText: 'mguni care',
      );
      expect(
        docRes.botMessage.cards.any((c) => c.entityId == 'doc_mg_1'),
        isTrue,
      );

      final sessions = await DatabaseHelper.instance.getAllLinkerSessions();
      expect(sessions.any((s) => s.id == 'sess_search_1'), isTrue);
    });

    test('menu flow creates shopping list and Qprint job at 0ms local latency', () async {
      final service = LinkerBotService();
      final beforeVersion = SyncEngine.instance.remoteChangeVersion.value;

      await service.processInput(sessionId: 'sess_flow_1', commandOrText: 'cmd:list');
      await service.processInput(sessionId: 'sess_flow_1', commandOrText: 'Dorm Supplies');
      final listDone = await service.processInput(
        sessionId: 'sess_flow_1',
        commandOrText: 'soap, tissue, coffee',
      );

      expect(listDone.botMessage.cards.length, 1);
      expect(listDone.botMessage.cards.first.badge, 'LIST');
      expect(SyncEngine.instance.remoteChangeVersion.value, greaterThan(beforeVersion));

      final tasks = await DatabaseHelper.instance.getAllTasks();
      final savedList = tasks.firstWhere((t) => t.title == 'Dorm Supplies');
      expect(savedList.isList, isTrue);
      expect(savedList.checklistItems.length, 3);

      // Qprint guided flow
      await service.processInput(sessionId: 'sess_flow_2', commandOrText: 'cmd:print');
      await service.processInput(sessionId: 'sess_flow_2', commandOrText: 'Nomsa');
      await service.processInput(
        sessionId: 'sess_flow_2',
        commandOrText: 'cmd:pservice:blackPrint',
      );
      await service.processInput(sessionId: 'sess_flow_2', commandOrText: 'cmd:pqty:10');
      final jobDone = await service.processInput(
        sessionId: 'sess_flow_2',
        commandOrText: 'cmd:pconfirm:paid',
      );

      expect(jobDone.botMessage.cards.first.badge, 'PAID');
      final jobs = await DatabaseHelper.instance.getAllPrintJobs();
      expect(jobs.any((j) => j.clientName == 'Nomsa' && j.quantity == 10 && j.totalPrice == 20.0), isTrue);
    });

    testWidgets('LinkerBotScreen always opens in New Chat and shows root menu chips + history', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: LinkerBotScreen(),
        ),
      );

      expect(find.text('Quick Linker Bot'), findsOneWidget);
      expect(find.text('New Chat • Offline 0ms'), findsOneWidget);
      expect(find.text('Quick Task'), findsOneWidget);
      expect(find.text('Quick Note'), findsOneWidget);
      expect(find.text('Shopping List'), findsOneWidget);
      expect(find.text('Qprint Job'), findsOneWidget);
      expect(find.text('Find Note'), findsOneWidget);
      expect(find.text('Find Ulwazi Doc'), findsOneWidget);

      // Pre-warm DB once inside runAsync so sqflite_ffi isolate handshake is ready
      await tester.runAsync(() => DatabaseHelper.instance.database);

      await tester.tap(find.text('Quick Task'));
      for (int i = 0; i < 8; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pump();
      }
      await tester.pumpAndSettle();

      expect(
        find.text('What task do you want in Okum? (supports #tag, !high, tomorrow)'),
        findsOneWidget,
      );

      // Verify Chat History sheet displays the persisted session and New Chat resets cleanly
      await tester.tap(find.byIcon(Icons.history_rounded));
      for (int i = 0; i < 8; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pump();
      }
      await tester.pumpAndSettle();

      expect(find.textContaining('Linker Chat History'), findsOneWidget);
      await tester.tap(find.text('New Chat'));
      await tester.pumpAndSettle();

      expect(find.text('New Chat • Offline 0ms'), findsOneWidget);
    });
  });
}
