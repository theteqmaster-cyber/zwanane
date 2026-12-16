import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:zwanane/core/database/database_helper.dart';
import 'package:zwanane/core/models/sync_event.dart';

import '../helpers/temp_storage.dart';

SyncEvent _event(String id, int timestamp, int seqNum, {String origin = 'peer-a'}) {
  return SyncEvent(
    id: id,
    entityType: 'unknown_type',
    entityId: 'entity-$id',
    operation: 'update',
    payload: const {},
    originDeviceId: origin,
    timestamp: timestamp,
    seqNum: seqNum,
  );
}

Future<void> _seed(List<SyncEvent> events) async {
  final db = await DatabaseHelper.instance.database;
  await db.delete('sync_events');
  for (final e in events) {
    await db.insert('sync_events', e.toMap());
  }
}

/// Mimics a client paging through a peer's journal: ask for 'timestamp > w',
/// then advance w to the highest timestamp received.
Future<List<String>> _pageThrough(int limit) async {
  final received = <String>[];
  var watermark = 0;
  for (var guard = 0; guard < 100; guard++) {
    final batch = await DatabaseHelper.instance.getEventsSince(timestamp: watermark, limit: limit);
    if (batch.isEmpty) break;
    received.addAll(batch.map((e) => e.id));
    for (final e in batch) {
      if (e.timestamp > watermark) watermark = e.timestamp;
    }
    if (batch.length < limit) break;
  }
  return received;
}

void main() {
  useTempStorage();

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  group('getEventsSince paging', () {
    test('orders by timestamp even when seq_num disagrees (remote events keep origin seq)', () async {
      await _seed([
        _event('late-low-seq', 5000, 1),
        _event('early-high-seq', 1000, 900),
        _event('mid', 3000, 450),
      ]);

      final events = await DatabaseHelper.instance.getEventsSince(limit: 10);
      expect(events.map((e) => e.id), ['early-high-seq', 'mid', 'late-low-seq']);
    });

    test('paging never skips events when seq_num order differs from time order', () async {
      final seeded = <SyncEvent>[
        for (var i = 0; i < 25; i++)
          // seq_num runs backwards relative to timestamp
          _event('e$i', 1000 + i * 10, 1000 - i),
      ];
      await _seed(seeded);

      final received = await _pageThrough(4);
      expect(received.toSet(), seeded.map((e) => e.id).toSet());
      expect(received.length, seeded.length);
    });

    test('paging never skips events that share a timestamp across a page boundary', () async {
      final seeded = <SyncEvent>[
        _event('a', 1000, 1),
        _event('b', 2000, 2),
        _event('c', 2000, 3),
        _event('d', 2000, 4),
        _event('e', 2000, 5),
        _event('f', 3000, 6),
      ];
      await _seed(seeded);

      // limit 3 cuts the run of four events at t=2000 in the middle.
      final received = await _pageThrough(3);
      expect(received.toSet(), seeded.map((e) => e.id).toSet());
    });

    test('returns only events strictly newer than the watermark', () async {
      await _seed([_event('old', 1000, 1), _event('new', 2000, 2)]);
      final events = await DatabaseHelper.instance.getEventsSince(timestamp: 1000);
      expect(events.map((e) => e.id), ['new']);
    });
  });
}
