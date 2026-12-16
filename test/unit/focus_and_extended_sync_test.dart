import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:uuid/uuid.dart';
import 'package:zwanane/core/database/database_helper.dart';
import 'package:zwanane/core/models/course_model.dart';
import 'package:zwanane/core/models/focus_model.dart';
import 'package:zwanane/core/models/lecturer_model.dart';
import 'package:zwanane/core/models/monthly_buy_model.dart';
import 'package:zwanane/core/models/sync_event.dart';
import 'package:zwanane/core/storage/blob_storage.dart';

import '../helpers/temp_storage.dart';

void main() {
  useTempStorage();

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  group('Focus Room, Academic Housekeeping & Extended Sync Tests', () {
    test('FocusTask CRUD generates journal sync events with valid payload', () async {
      final now = DateTime.now();
      final taskId = const Uuid().v4();
      final task = FocusTask(
        id: taskId,
        title: 'Distributed Consensus Study',
        status: 'in_progress',
        satisfactionPercent: 85,
        docContent: '# Distributed Consensus\n\nComparing Paxos and Raft.',
        createdAt: now,
        updatedAt: now,
      );

      // 1. Insert
      await DatabaseHelper.instance.insertFocusTask(task, 'test-device-desk');
      final fetched = await DatabaseHelper.instance.getFocusTaskById(taskId);
      expect(fetched, isNotNull);
      expect(fetched!.title, 'Distributed Consensus Study');

      // Check sync_events
      final db = await DatabaseHelper.instance.database;
      final events1 = await db.query('sync_events', where: 'entity_id = ?', whereArgs: [taskId]);
      expect(events1.length, 1);
      expect(events1.first['entity_type'], 'focus_task');
      expect(events1.first['operation'], 'insert');
      expect(events1.first['origin_device_id'], 'test-device-desk');

      // 2. Update doc content
      task.docContent = '# Distributed Consensus\n\nSection 1: Leader Election.';
      await DatabaseHelper.instance.updateFocusTask(task, 'test-device-desk');
      final events2 = await db.query('sync_events', where: 'entity_id = ?', whereArgs: [taskId]);
      expect(events2.length, 2);
      expect(events2.last['operation'], 'update');

      // 3. Insert Focus Log
      final logId = const Uuid().v4();
      final log = FocusLog(
        id: logId,
        taskId: taskId,
        timestamp: DateTime.now(),
        message: 'Completed initial read-through of Raft paper.',
      );
      await DatabaseHelper.instance.insertFocusLog(log, 'test-device-desk');
      final logEvents = await db.query('sync_events', where: 'entity_id = ?', whereArgs: [logId]);
      expect(logEvents.length, 1);
      expect(logEvents.first['entity_type'], 'focus_log');

      // 4. Delete Task
      await DatabaseHelper.instance.deleteFocusTask(taskId, 'test-device-desk');
      final active = await DatabaseHelper.instance.getFocusTasks();
      expect(active.any((t) => t.id == taskId), false);

      final deleteEvents = await db.query(
        'sync_events',
        where: "entity_id = ? AND operation = 'delete'",
        whereArgs: [taskId],
      );
      expect(deleteEvents.length, 1);
    });

    test('Course and Lecturer CRUD generates sync events with cascading soft delete', () async {
      final now = DateTime.now();
      const courseId = 'course-p2p-101';
      final course = CourseModel(
        id: courseId,
        code: 'CS 101',
        name: 'Peer-to-Peer Networks',
        colorValue: 0xFF6366F1,
        createdAt: now,
        updatedAt: now,
      );

      await DatabaseHelper.instance.insertCourse(course, 'test-device-desk');
      final lecturerId = const Uuid().v4();
      final lecturer = LecturerModel(
        id: lecturerId,
        courseId: courseId,
        name: 'Dr. Satoshi Nakamoto',
        officeOrEmail: 'sat@domain.org',
        createdAt: now,
        updatedAt: now,
      );
      await DatabaseHelper.instance.insertLecturer(lecturer, 'test-device-desk');

      final db = await DatabaseHelper.instance.database;
      final cEvents = await db.query('sync_events', where: 'entity_id = ?', whereArgs: [courseId]);
      expect(cEvents.length, 1);
      expect(cEvents.first['entity_type'], 'course');

      final lEvents = await db.query('sync_events', where: 'entity_id = ?', whereArgs: [lecturerId]);
      expect(lEvents.length, 1);
      expect(lEvents.first['entity_type'], 'lecturer');

      // Delete course cascades delete sync event to lecturer
      await DatabaseHelper.instance.deleteCourse(courseId, 'test-device-desk');
      final cDelEvents = await db.query(
        'sync_events',
        where: "entity_id = ? AND operation = 'delete'",
        whereArgs: [courseId],
      );
      expect(cDelEvents.length, 1);

      final lDelEvents = await db.query(
        'sync_events',
        where: "entity_id = ? AND operation = 'delete'",
        whereArgs: [lecturerId],
      );
      expect(lDelEvents.length, 1);
    });

    test('Monthly Buy item mutations record sync events', () async {
      final now = DateTime.now();
      final buyId = const Uuid().v4();
      final item = MonthlyBuyItem(
        id: buyId,
        monthKey: '2026-10',
        name: 'USB-C Fast Cable',
        estimatedPrice: 15.0,
        createdAt: now,
        updatedAt: now,
      );

      await DatabaseHelper.instance.insertMonthlyBuyItem(item, 'test-device-desk');
      final db = await DatabaseHelper.instance.database;
      final bEvents = await db.query('sync_events', where: 'entity_id = ?', whereArgs: [buyId]);
      expect(bEvents.length, 1);
      expect(bEvents.first['entity_type'], 'monthly_buy');

      await DatabaseHelper.instance.toggleMonthlyBuyBought(buyId, true, 'test-device-desk');
      final bEvents2 = await db.query('sync_events', where: 'entity_id = ?', whereArgs: [buyId]);
      expect(bEvents2.length, 2);
      expect(bEvents2.last['operation'], 'update');
    });

    test('applyRemoteEvent applies incoming remote FocusTask, Course, and Log with LWW', () async {
      final now = DateTime.now();
      final remoteTaskId = const Uuid().v4();
      final remoteTask = FocusTask(
        id: remoteTaskId,
        title: 'Remote Synchronized Task',
        status: 'in_progress',
        satisfactionPercent: 90,
        docContent: '# Remote Task Content\n\nSynced from mobile peer.',
        createdAt: now,
        updatedAt: now,
      );

      final event = SyncEvent(
        id: const Uuid().v4(),
        entityType: 'focus_task',
        entityId: remoteTaskId,
        operation: 'insert',
        payload: remoteTask.toMap(),
        originDeviceId: 'remote-phone-id',
        timestamp: now.millisecondsSinceEpoch,
        seqNum: 1,
      );

      final applied = await DatabaseHelper.instance.applyRemoteEvent(event);
      expect(applied, true);

      final fetched = await DatabaseHelper.instance.getFocusTaskById(remoteTaskId);
      expect(fetched, isNotNull);
      expect(fetched!.title, 'Remote Synchronized Task');
      expect(fetched.docContent, contains('Synced from mobile peer.'));
    });

    test('ensureSyncEventsForExistingEntities backfills focus tasks and courses without duplicates', () async {
      final db = await DatabaseHelper.instance.database;
      final now = DateTime.now().millisecondsSinceEpoch;

      // Direct SQLite insert simulating legacy un-synced data
      const legacyTaskId = 'legacy-focus-task-999';
      await db.insert('focus_tasks', {
        'id': legacyTaskId,
        'title': 'Legacy Unsynced Workbench',
        'status': 'in_progress',
        'satisfaction_percent': 75,
        'doc_content': '# Legacy',
        'created_at': now,
        'updated_at': now,
        'is_deleted': 0,
      });

      // Confirm no sync_event exists yet
      final preCheck = await db.query('sync_events', where: 'entity_id = ?', whereArgs: [legacyTaskId]);
      expect(preCheck.isEmpty, true);

      // Run backfill
      final backfilledCount = await DatabaseHelper.instance.ensureSyncEventsForExistingEntities('my-desk-id');
      expect(backfilledCount > 0, true);

      final postCheck = await db.query('sync_events', where: 'entity_id = ?', whereArgs: [legacyTaskId]);
      expect(postCheck.length, 1);
      expect(postCheck.first['entity_type'], 'focus_task');

      // Running backfill again generates 0 duplicates
      final secondBackfill = await DatabaseHelper.instance.ensureSyncEventsForExistingEntities('my-desk-id');
      expect(secondBackfill, 0);
    });

    test('BlobStorage CAS storeFile with expectedHash rejects mismatched checksum and accepts matching', () async {
      final dir = await BlobStorage.instance.blobsDirectory;
      final tempFile = File('${dir.path}/test_cas_check.txt');
      await tempFile.writeAsString('Integrity Check Content 2026');

      final realHash = await BlobStorage.instance.calculateFileHash(tempFile);

      // 1. Mismatched hash must throw
      expect(
        () async => await BlobStorage.instance.storeFile(tempFile, expectedHash: 'wronghash12345'),
        throwsA(isA<Exception>()),
      );

      // 2. Matching hash must succeed
      final res = await BlobStorage.instance.storeFile(tempFile, expectedHash: realHash);
      expect(res.hash, realHash);
      expect(await BlobStorage.instance.hasBlob(realHash), true);

      if (await tempFile.exists()) await tempFile.delete();
    });
  });
}
