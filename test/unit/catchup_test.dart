import 'package:flutter_test/flutter_test.dart';
import 'package:zwanane/core/constants/constants.dart';
import 'package:zwanane/core/models/focus_model.dart';
import 'package:zwanane/core/models/task_model.dart';
import 'package:zwanane/core/p2p/catchup_service.dart';

void main() {
  group('Catchup Pipeline & Version Verification Tests', () {
    test('App version is updated to v1.1.4+16', () {
      expect(AppConstants.appVersion, '1.1.4');
      expect(AppConstants.appBuildNumber, 16);
      expect(AppConstants.catchupThresholdDays, 5);
    });

    test('Shopping List encodes and decodes checklist items with completion metrics', () {
      final items = [
        ChecklistItem(id: 'c1', title: 'Milk', isDone: true),
        ChecklistItem(id: 'c2', title: 'Eggs', isDone: false),
        ChecklistItem(id: 'c3', title: 'Apples', isDone: true),
      ];

      final encoded = TaskModel.encodeChecklistItems(items);
      expect(encoded.startsWith(TaskModel.checklistPrefix), isTrue);

      final task = TaskModel(
        id: 't_list',
        title: 'Weekly Groceries',
        priority: 'list',
        docContent: encoded,
        createdAt: DateTime(2026, 11, 9),
        updatedAt: DateTime(2026, 11, 9),
      );

      expect(task.isList, isTrue);
      expect(task.checklistItems.length, equals(3));
      expect(task.completedChecklistCount, equals(2));
      expect(task.checklistItems[0].title, equals('Milk'));
      expect(task.checklistItems[0].isDone, isTrue);
      expect(task.checklistItems[1].isDone, isFalse);
    });

    test('GNRE Visual Canvas encodes and decodes up to 4 picture hashes', () {
      final emptyTask = TaskModel(
        id: 't1',
        title: 'Check empty',
        docContent: '',
        createdAt: DateTime(2026, 11, 1),
        updatedAt: DateTime(2026, 11, 1),
      );
      expect(emptyTask.gnreImageHashes, isEmpty);

      final encoded = TaskModel.encodeGnreImageHashes([
        'hash_a',
        'hash_b',
        'hash_c',
        'hash_d',
        'hash_e_overflow',
      ]);
      expect(encoded, equals('gnre_pics:hash_a,hash_b,hash_c,hash_d'));

      final maxedTask = emptyTask.copyWith(docContent: encoded);
      expect(maxedTask.gnreImageHashes, equals(['hash_a', 'hash_b', 'hash_c', 'hash_d']));

      final focusTask = FocusTask(
        id: 't1',
        title: 'Check focus task',
        docContent: FocusTask.encodeGnreImageHashes(['pic_1', 'pic_2']),
        createdAt: DateTime(2026, 11, 1),
        updatedAt: DateTime(2026, 11, 1),
      );
      expect(focusTask.gnreImageHashes, equals(['pic_1', 'pic_2']));
    });

    test('Threshold evaluation: 10 days gap triggers catchup', () {
      final now = DateTime(2026, 10, 13, 12, 0);
      final lastSyncOct3 = DateTime(2026, 10, 3, 12, 0);

      final diffDays = now.difference(lastSyncOct3).inDays;
      expect(diffDays, 10);
      expect(diffDays >= AppConstants.catchupThresholdDays, isTrue);
    });

    test('Threshold evaluation: 2 days gap does NOT trigger catchup', () {
      final now = DateTime(2026, 10, 13, 12, 0);
      final lastSyncOct11 = DateTime(2026, 10, 11, 12, 0);

      final diffDays = now.difference(lastSyncOct11).inDays;
      expect(diffDays, 2);
      expect(diffDays >= AppConstants.catchupThresholdDays, isFalse);
    });

    test('Threshold evaluation: Exact 5 days gap triggers catchup', () {
      final now = DateTime(2026, 10, 13, 12, 0);
      final lastSyncOct8 = DateTime(2026, 10, 8, 12, 0);

      final diffDays = now.difference(lastSyncOct8).inDays;
      expect(diffDays, 5);
      expect(diffDays >= AppConstants.catchupThresholdDays, isTrue);
    });

    test('CatchupProgress state transitions and copying', () {
      const initial = CatchupProgress();
      expect(initial.phase, CatchupPhase.idle);
      expect(initial.overallProgress, 0.0);

      final searching = initial.copyWith(
        phase: CatchupPhase.searchingPeers,
        daysBehind: 10,
        statusMessage: 'Scanning local mesh for peers...',
      );
      expect(searching.phase, CatchupPhase.searchingPeers);
      expect(searching.daysBehind, 10);

      final syncing = searching.copyWith(
        phase: CatchupPhase.syncingEvents,
        eventsSynced: 450,
        overallProgress: 0.5,
      );
      expect(syncing.phase, CatchupPhase.syncingEvents);
      expect(syncing.eventsSynced, 450);

      final completed = syncing.copyWith(
        phase: CatchupPhase.completed,
        overallProgress: 1.0,
      );
      expect(completed.phase, CatchupPhase.completed);
      expect(completed.overallProgress, 1.0);
    });
  });
}
