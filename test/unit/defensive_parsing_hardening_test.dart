import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zwanane/core/database/database_helper.dart';
import 'package:zwanane/core/models/debt_model.dart';
import 'package:zwanane/core/models/debtor_model.dart';
import 'package:zwanane/core/models/grocery_model.dart';
import 'package:zwanane/core/models/inflow_model.dart';
import 'package:zwanane/core/models/note_model.dart';
import 'package:zwanane/core/models/receipt_model.dart';
import 'package:zwanane/core/models/season_model.dart';
import 'package:zwanane/core/models/task_model.dart';
import 'package:zwanane/core/utils/safe_parsers.dart';
import 'package:zwanane/services/okum/okum_screen.dart';

import '../helpers/temp_storage.dart';

void main() {
  useTempStorage();

  group('SafeParsers & Malformed External Write Hardening', () {
    test('parses epoch ints, numeric strings, ISO date strings, and empty strings without throwing', () {
      expect(SafeParsers.parseNullableDateTime('2026-11-03'), DateTime(2026, 11, 3));
      expect(SafeParsers.parseNullableDateTime(''), isNull);
      expect(SafeParsers.parseNullableDateTime('   '), isNull);
      expect(SafeParsers.parseNullableDateTime(null), isNull);
      expect(SafeParsers.parseNullableDateTime('not-a-date'), isNull);
      expect(
        SafeParsers.parseDateTime('1793656800000'),
        DateTime.fromMillisecondsSinceEpoch(1793656800000),
      );
      expect(SafeParsers.parseInt('80'), 80);
      expect(SafeParsers.parseBool('1'), isTrue);
      expect(SafeParsers.parseBool('0'), isFalse);
      expect(SafeParsers.parseDouble('17.49'), 17.49);
      expect(SafeParsers.parseString(1), '1');
    });

    test('core models survive ISO date strings, empty date strings, and int priorities cleanly', () {
      final task = TaskModel.fromMap({
        'id': 'bad-task-1',
        'title': 'zmc hackathon',
        'due_date': '2026-11-03',
        'is_completed': '0',
        'is_quick_note': 1,
        'priority': 2,
        'created_at': '2026-11-01T12:36:40',
        'updated_at': 1798467293720,
      });
      expect(task.dueDate, DateTime(2026, 11, 3));
      expect(task.priority, '2');

      final debtor = Debtor.fromMap({
        'id': 'mcr_deb_1',
        'name': 'reuben',
        'total_lent': '3.0',
        'date_lent': '2026-11-01',
        'expected_due_date': '',
        'created_at': 1798467331598,
        'updated_at': 1798467331598,
      });
      expect(debtor.dateLent, DateTime(2026, 11, 1));
      expect(debtor.expectedDueDate, isNull);

      final debt = CreditorDebt.fromMap({
        'id': 'mcr_crd_1',
        'creditor_name': 'kashagi',
        'total_borrowed': 15,
        'borrow_date': '2026-11-10',
        'due_date': '',
        'priority': 1,
        'created_at': 1798467342895,
        'updated_at': 1798467342895,
      });
      expect(debt.borrowDate, DateTime(2026, 11, 10));
      expect(debt.dueDate, isNull);
      expect(debt.priority, '1');

      final inflow = InflowItem.fromMap({
        'id': 'mcr_inf_1',
        'title': 'Rods job',
        'amount': 10.0,
        'date': '2026-11-21',
        'created_at': 1798488712429,
        'updated_at': 1798488712429,
      });
      expect(inflow.date, DateTime(2026, 11, 21));

      final expense = SeasonExpense.fromMap({
        'id': 'mcr_exp_1',
        'season_id': 's1',
        'amount': 33.0,
        'date': '2026-11-21',
        'created_at': 1798488715977,
        'updated_at': 1798488715977,
      });
      expect(expense.date, DateTime(2026, 11, 21));

      final note = NoteModel.fromMap({
        'id': 'n1',
        'title': 'Note',
        'content': 'Body',
        'created_at': '2026-12-22',
        'updated_at': '',
      });
      expect(note.createdAt, DateTime(2026, 12, 22));

      final grocery = GroceryItem.fromMap({
        'id': 'g1',
        'name': 'Milk',
        'created_at': '2026-12-22',
        'updated_at': '2026-12-22',
      });
      expect(grocery.name, 'Milk');

      final receipt = ReceiptModel.fromMap({
        'id': 'r1',
        'title': 'Receipt',
        'purchased_at': '2026-12-21',
        'created_at': '2026-12-21',
        'updated_at': '2026-12-21',
      });
      expect(receipt.purchasedAt, DateTime(2026, 12, 21));
    });

    test('raw SQLite text dates in tasks, debtors, debts & expenses survive getAllTasks and startup backfill', () async {
      final db = await DatabaseHelper.instance.database;
      final nowMs = DateTime.now().millisecondsSinceEpoch;

      // Reproduce the exact MCR Core SQLite type mismatch!
      await db.rawInsert(
        "INSERT INTO tasks (id, title, description, is_completed, is_quick_note, priority, due_date, created_at, updated_at, is_deleted) VALUES ('ext_task_1', 'zmc hackathon', 'desc', 0, 1, 'medium', '2026-11-03', ?, ?, 0)",
        [nowMs, nowMs],
      );
      await db.rawInsert(
        "INSERT INTO debtors (id, name, phone, total_lent, date_lent, expected_due_date, notes, status, created_at, updated_at, is_deleted) VALUES ('ext_deb_1', 'reuben', '', 3.0, '2026-11-01', '', 'test', 'pending', ?, ?, 0)",
        [nowMs, nowMs],
      );
      await db.rawInsert(
        "INSERT INTO debts (id, creditor_name, total_borrowed, borrow_date, due_date, priority, notes, status, created_at, updated_at, is_deleted) VALUES ('ext_crd_1', 'kashagi', 15.0, '2026-11-10', '', '1', 'test', 'pending', ?, ?, 0)",
        [nowMs, nowMs],
      );

      final tasks = await DatabaseHelper.instance.getAllTasks();
      final badTask = tasks.firstWhere((t) => t.id == 'ext_task_1');
      expect(badTask.dueDate, DateTime(2026, 11, 3));

      // Startup sync backfill succeeds with 0 uncaught exceptions and emits valid int-epoch sync payloads!
      final backfilled = await DatabaseHelper.instance
          .ensureSyncEventsForExistingEntities('dev_hardening_test');
      expect(backfilled, greaterThanOrEqualTo(3));
    });

    testWidgets('OkumScreen renders cleanly and clears loading spinner even with ISO text due_date in DB', (tester) async {
      await tester.runAsync(() async {
        final db = await DatabaseHelper.instance.database;
        final nowMs = DateTime.now().millisecondsSinceEpoch;
        await db.rawInsert(
          "INSERT INTO tasks (id, title, description, is_completed, is_quick_note, priority, due_date, created_at, updated_at, is_deleted) VALUES ('ext_ui_1', 'Hardened Task Check', 'still loads!', 0, 0, 'medium', '2026-11-03', ?, ?, 0)",
          [nowMs, nowMs],
        );
      });

      tester.view.physicalSize = const Size(1280, 840);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(const MaterialApp(home: OkumScreen()));
      for (int i = 0; i < 10; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
        await tester.pump(const Duration(milliseconds: 50));
      }

      expect(find.text('Hardened Task Check'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
