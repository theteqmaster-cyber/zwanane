import 'package:flutter_test/flutter_test.dart';
import 'package:uuid/uuid.dart';
import 'package:zwanane/core/models/task_model.dart';
import 'package:zwanane/services/okum/okum_screen.dart';

void main() {
  group('Okum Option 3: Natural Language & Action Feed Logic', () {
    test('extractTags correctly parses multiple hashtags from text', () {
      const text = 'Finish presentation tomorrow #work #urgent and check #p2p_mesh status';
      final tags = OkumScreen.extractTags(text);
      expect(tags, contains('work'));
      expect(tags, contains('urgent'));
      expect(tags, contains('p2p_mesh'));
      expect(tags.length, 3);
    });

    test('extractTags returns empty list if no hashtags present', () {
      const text = 'Just a regular clean task without any tags';
      final tags = OkumScreen.extractTags(text);
      expect(tags, isEmpty);
    });

    test('Idea items can be promoted to actionable tasks', () {
      final now = DateTime.now();
      final idea = TaskModel(
        id: const Uuid().v4(),
        title: 'Decentralized distributed storage sharding idea #infra',
        description: 'Using content-addressed blocks for peer indexing',
        isCompleted: false,
        isQuickNote: true,
        priority: 'idea',
        createdAt: now,
        updatedAt: now,
      );

      expect(idea.isQuickNote, isTrue);
      expect(idea.priority, 'idea');

      // Promote to task
      final promoted = idea.copyWith(
        isQuickNote: false,
        priority: 'medium',
        updatedAt: DateTime.now(),
      );

      expect(promoted.isQuickNote, isFalse);
      expect(promoted.priority, 'medium');
      expect(promoted.isCompleted, isFalse);
    });

    test('Task completion toggle preserves properties and toggles isCompleted', () {
      final now = DateTime.now();
      final task = TaskModel(
        id: const Uuid().v4(),
        title: 'Verify P2P updates endpoint',
        description: 'Ensure sha256 checksum matches',
        isCompleted: false,
        isQuickNote: false,
        priority: 'high',
        dueDate: now.add(const Duration(days: 1)),
        createdAt: now,
        updatedAt: now,
      );

      final completed = task.copyWith(isCompleted: !task.isCompleted);
      expect(completed.isCompleted, isTrue);
      expect(completed.priority, 'high');
      expect(completed.title, task.title);

      final uncompleted = completed.copyWith(isCompleted: !completed.isCompleted);
      expect(uncompleted.isCompleted, isFalse);
    });

    test('Tag cloud aggregates tag counts across multiple items', () {
      final now = DateTime.now();
      final items = [
        TaskModel(
          id: '1',
          title: 'Review #design and #p2p protocols',
          createdAt: now,
          updatedAt: now,
        ),
        TaskModel(
          id: '2',
          title: 'Build #p2p sync engine',
          description: 'Includes #network tests',
          createdAt: now,
          updatedAt: now,
        ),
        TaskModel(
          id: '3',
          title: 'Write docs for #design system',
          createdAt: now,
          updatedAt: now,
        ),
      ];

      final counts = <String, int>{};
      for (final item in items) {
        final text = '${item.title} ${item.description}';
        for (final tag in OkumScreen.extractTags(text)) {
          counts[tag] = (counts[tag] ?? 0) + 1;
        }
      }

      expect(counts['p2p'], 2);
      expect(counts['design'], 2);
      expect(counts['network'], 1);
    });
  });
}
