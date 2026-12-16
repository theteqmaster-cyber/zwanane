import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:zwanane/core/database/database_helper.dart';
import 'package:zwanane/core/models/grocery_model.dart';
import 'package:zwanane/core/models/inflow_model.dart';
import 'package:zwanane/core/models/sync_event.dart';
import 'package:zwanane/core/storage/blob_storage.dart';

import '../helpers/temp_storage.dart';

void main() {
  useTempStorage();

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  group('Federal Reserve Storage & DB Integration Tests in Zwanane', () {
    test('CAS Blob Storage hashes and stores content accurately', () async {
      final sampleBytes = Uint8List.fromList(utf8.encode('Federal Reserve Test Receipt 2026'));
      final result = await BlobStorage.instance.storeBytes(sampleBytes);

      expect(result.hash.isNotEmpty, true);
      expect(result.size, sampleBytes.length);

      final hasIt = await BlobStorage.instance.hasBlob(result.hash);
      expect(hasIt, true);

      final blobFile = await BlobStorage.instance.getBlobFile(result.hash);
      expect(blobFile, isNotNull);
      expect(await blobFile!.readAsString(), 'Federal Reserve Test Receipt 2026');
    });

    test('SQLite Inflow CRUD and Sync Journal generation', () async {
      final now = DateTime.now();
      const deviceId = 'test-laptop-1';
      final item = InflowItem(
        id: 'inflow-test-1',
        title: 'Software Consulting',
        amount: 3200.0,
        category: 'Freelance / Gig',
        source: 'Acme Corp',
        date: now,
        createdAt: now,
        updatedAt: now,
      );

      await DatabaseHelper.instance.insertInflow(item, deviceId);

      final fetched = await DatabaseHelper.instance.getInflowById('inflow-test-1');
      expect(fetched, isNotNull);
      expect(fetched!.title, 'Software Consulting');
      expect(fetched.amount, 3200.0);

      // Verify sync journal event was recorded
      final events = await DatabaseHelper.instance.getEventsSince(timestamp: now.subtract(const Duration(minutes: 1)).millisecondsSinceEpoch);
      expect(events.any((e) => e.entityId == 'inflow-test-1' && e.entityType == 'inflow'), true);
    });

    test('Last-Write-Wins (LWW) resolution for remote sync events', () async {
      const deviceId = 'phone-peer-2';
      final oldTime = DateTime.now().subtract(const Duration(hours: 1));
      final newTime = DateTime.now();

      // Local item
      final localGrocery = GroceryItem(
        id: 'grocery-sync-1',
        name: 'Fresh Apples',
        category: 'Fresh Produce',
        quantity: 1,
        estimatedPrice: 3.0,
        createdAt: oldTime,
        updatedAt: oldTime,
      );
      await DatabaseHelper.instance.insertGroceryItem(localGrocery, 'test-laptop-1');

      // Remote event with older timestamp should NOT overwrite
      final olderEvent = SyncEvent(
        id: 'ev-older',
        entityType: 'grocery_item',
        entityId: 'grocery-sync-1',
        operation: 'update',
        payload: localGrocery.copyWith(name: 'Outdated Apples', updatedAt: oldTime.subtract(const Duration(minutes: 5))).toMap(),
        originDeviceId: deviceId,
        timestamp: oldTime.subtract(const Duration(minutes: 5)).millisecondsSinceEpoch,
        seqNum: 999,
      );
      final appliedOld = await DatabaseHelper.instance.applyRemoteEvent(olderEvent);
      expect(appliedOld, false);

      // Remote event with newer timestamp SHOULD overwrite
      final newerEvent = SyncEvent(
        id: 'ev-newer',
        entityType: 'grocery_item',
        entityId: 'grocery-sync-1',
        operation: 'update',
        payload: localGrocery.copyWith(name: 'Fresh Red Apples 2kg', quantity: 2, updatedAt: newTime).toMap(),
        originDeviceId: deviceId,
        timestamp: newTime.millisecondsSinceEpoch,
        seqNum: 1000,
      );
      final appliedNew = await DatabaseHelper.instance.applyRemoteEvent(newerEvent);
      expect(appliedNew, true);

      final updatedItem = await DatabaseHelper.instance.getGroceryItemById('grocery-sync-1');
      expect(updatedItem!.name, 'Fresh Red Apples 2kg');
      expect(updatedItem.quantity, 2);
    });

    test('Net Worth Summary calculates correctly across tables', () async {
      final summary = await DatabaseHelper.instance.calculateNetWorth();
      expect(summary.totalInflows, greaterThan(0.0));
      expect(summary.netWorth, isNotNull);
    });
  });
}
