import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:zwanane/core/database/database_helper.dart';
import 'package:zwanane/core/models/note_model.dart';
import 'package:zwanane/core/models/task_model.dart';

import '../helpers/temp_storage.dart';

void main() {
  useTempStorage();

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  test('DatabaseHelper concurrent upserts and reads with WAL mode without locking', () async {
    final now = DateTime.now();

    // Perform multiple rapid writes simulating user typing and background sync
    final futures = <Future>[];
    for (int i = 0; i < 20; i++) {
      final note = NoteModel(
        id: 'concurrent-note-$i',
        title: 'Note $i',
        content: 'Content for concurrency test $i',
        courseCode: 'SCS 2201',
        topic: 'Concurrency',
        lecturer: 'Dr. Test',
        tags: ['wal', 'test'],
        createdAt: now,
        updatedAt: now.add(Duration(milliseconds: i * 10)),
      );
      futures.add(DatabaseHelper.instance.upsertNote(note, 'device-test-1'));

      final task = TaskModel(
        id: 'concurrent-task-$i',
        title: 'Task $i',
        description: 'Task description $i',
        isCompleted: false,
        isQuickNote: true,
        priority: 'high',
        createdAt: now,
        updatedAt: now.add(Duration(milliseconds: i * 10)),
      );
      futures.add(DatabaseHelper.instance.upsertTask(task, 'device-test-1'));
    }

    // Await all concurrent operations
    await Future.wait(futures);

    // Verify notes and tasks are read properly
    final notes = await DatabaseHelper.instance.getAllNotes();
    final tasks = await DatabaseHelper.instance.getAllTasks();

    expect(notes.any((n) => n.id == 'concurrent-note-0'), isTrue);
    expect(tasks.any((t) => t.id == 'concurrent-task-0'), isTrue);

    // Test soft delete inside transaction with getNextSeqNum
    await DatabaseHelper.instance.softDeleteNote('concurrent-note-0', 'device-test-1');
    final activeNotes = await DatabaseHelper.instance.getAllNotes(includeDeleted: false);
    expect(activeNotes.any((n) => n.id == 'concurrent-note-0'), isFalse);
  });
}
