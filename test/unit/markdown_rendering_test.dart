import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:zwanane/core/database/database_helper.dart';
import 'package:zwanane/core/export/zwanane_pdf_generator.dart';
import 'package:zwanane/core/markdown/markdown_aware_text_controller.dart';
import 'package:zwanane/core/markdown/zwanane_markdown_helper.dart';
import 'package:zwanane/core/models/note_model.dart';
import 'package:zwanane/core/models/task_model.dart';
import 'package:zwanane/core/theme/theme.dart';
import 'package:zwanane/services/focus_room/widgets/focus_note_pane.dart';
import 'package:zwanane/services/notak/note_editor_screen.dart';
import 'package:zwanane/services/notak/widgets/diary_paper_background.dart';
import 'package:zwanane/services/okum/okum_detail_screen.dart';
import 'package:zwanane/services/okum/okum_screen.dart';

import '../helpers/temp_storage.dart';

void main() {
  useTempStorage();

  group('ZwananeMarkdownHelper — Strict Auto-Detection & Parsing', () {
    test('plain handwritten notes, simple dashes, and #tags do NOT trigger AI Markdown mode', () {
      const handwritten = '''
groups

medicine and health
engineering
the built environment
commerce
communication and information science
applied sciences
''';
      expect(ZwananeMarkdownHelper.hasRichMarkdown(handwritten), isFalse);

      const simpleListAndTags = '''
Study plan for tomorrow #scs2203 #urgent
- read chapter 3
- solve 4 problems
1. review proofs
''';
      expect(ZwananeMarkdownHelper.hasRichMarkdown(simpleListAndTags), isFalse);
      expect(ZwananeMarkdownHelper.hasRichMarkdown(''), isFalse);
    });

    test('AI-pasted headings, tables, bold, code, and checklists ARE detected accurately', () {
      expect(
        ZwananeMarkdownHelper.hasRichMarkdown('## Key Concepts\nGraphs have vertices.'),
        isTrue,
      );
      expect(
        ZwananeMarkdownHelper.hasRichMarkdown('###Overview\nGlued heading from AI'),
        isTrue,
      );
      expect(
        ZwananeMarkdownHelper.hasRichMarkdown('This is **bold** important text.'),
        isTrue,
      );
      expect(
        ZwananeMarkdownHelper.hasRichMarkdown('| Alg | Time |\n|---|---|\n| BFS | O(V+E) |'),
        isTrue,
      );
      expect(
        ZwananeMarkdownHelper.hasRichMarkdown('```python\nprint("hi")\n```'),
        isTrue,
      );
      expect(
        ZwananeMarkdownHelper.hasRichMarkdown('- [ ] Review Dijkstra\n- [x] Practice BFS'),
        isTrue,
      );
    });

    test('parseBlocks handles glued AI tables, irregular row lengths, <br> breaks, and escaped pipes', () {
      const messyAi = '''
###Algorithm Comparison
| Algorithm | Best | Worst | Notes |
| :--- | :---: | ---: | --- |
| QuickSort | O(n log n) | O(n^2) | In-place<br>Unstable |
| MergeSort | O(n log n) |
| HeapSort | O(n log n) | O(n log n) | Uses A \\| B | Extra Overflow |
Plain handwritten line after table
Second handwritten line
''';

      final blocks = ZwananeMarkdownHelper.parseBlocks(messyAi);
      expect(blocks.length, 3);
      expect(blocks[0], isA<ZwananeMdTextBlock>());
      expect((blocks[0] as ZwananeMdTextBlock).markdown, contains('### Algorithm Comparison'));

      final table = blocks[1] as ZwananeMdTableBlock;
      expect(table.headers, ['Algorithm', 'Best', 'Worst', 'Notes']);
      expect(
        table.alignments,
        [TextAlign.left, TextAlign.center, TextAlign.right, TextAlign.left],
      );
      expect(table.rows.length, 3);
      expect(table.rows[0][3], 'In-place\nUnstable');
      // Short row padded cleanly to 4 columns
      expect(table.rows[1].length, 4);
      expect(table.rows[1][2], '');
      expect(table.rows[1][3], '');
      // Overflow row safely merged into last column + escaped pipe preserved
      expect(table.rows[2].length, 4);
      expect(table.rows[2][3], 'Uses A | B · Extra Overflow');

      // Trailing handwritten lines preserved
      final trailing = blocks[2] as ZwananeMdTextBlock;
      expect(trailing.markdown, contains('Plain handwritten line after table'));
      expect(trailing.markdown, contains('Second handwritten line'));
    });

    test('toggleCheckboxAtLine mutates only the exact target line without drifting offsets', () {
      const raw = '''
## Study Checklist
| Topic | Status |
|---|---|
| Graphs | Active |
- [ ] Read lecture 4
- [x] Complete lab 2
- [ ] Review past paper
''';

      final blocks = ZwananeMarkdownHelper.parseBlocks(raw);
      final chkBlock = blocks.whereType<ZwananeMdChecklistBlock>().first;
      expect(chkBlock.items.length, 3);
      expect(chkBlock.items[0].checked, isFalse);
      expect(chkBlock.items[1].checked, isTrue);

      final toggled = ZwananeMarkdownHelper.toggleCheckboxAtLine(
        raw,
        chkBlock.items[0].lineIndex,
      );
      expect(toggled, contains('- [x] Read lecture 4'));
      expect(toggled, contains('- [x] Complete lab 2'));
      expect(toggled, contains('- [ ] Review past paper'));
    });

    test('toCleanPreview removes hashes and pipe soup while OkumScreen.extractTags ignores markdown/hex noise', () {
      const aiNote = '''
## Database Normalization
| Form | Rule |
|---|---|
| 1NF | Atomic values |
| 2NF | No partial dependency |

Check `#141923` and #FF5733 and https://example.com#section-2 and item #1
Real tags: #scs2211 #exam_prep
```python
# not_a_tag_in_code
```
''';
      final preview = ZwananeMarkdownHelper.toCleanPreview(aiNote);
      expect(preview, isNot(contains('##')));
      expect(preview, isNot(contains('|---|')));
      expect(preview, contains('Database Normalization'));
      expect(preview, contains('1NF'));

      final tags = OkumScreen.extractTags(aiNote);
      expect(tags, containsAll(['scs2211', 'exam_prep']));
      expect(tags, isNot(contains('141923')));
      expect(tags, isNot(contains('ff5733')));
      expect(tags, isNot(contains('section-2')));
      expect(tags, isNot(contains('1')));
      expect(tags, isNot(contains('not_a_tag_in_code')));
    });

    test('ZwananePdfGenerator renders Markdown tables into valid PDF bytes cleanly', () {
      final now = DateTime.now();
      final note = NoteModel(
        id: 'pdf_md_note',
        title: 'AI Summary with Table',
        courseCode: 'SCS 2203',
        content: '''
## Sorting Complexity
| Algorithm | Best | Average | Worst |
|---|---|---|---|
| Merge Sort | O(n log n) | O(n log n) | O(n log n) |
| Quick Sort | O(n log n) | O(n log n) | O(n^2)<br>Bad pivot |

- [x] Memorize bounds
''',
        createdAt: now,
        updatedAt: now,
      );
      final bytes = ZwananePdfGenerator.generateNotePdf(note);
      expect(bytes.length, greaterThan(1000));
      expect(String.fromCharCodes(bytes.take(8)), startsWith('%PDF-1.4'));
    });
  });

  group('MarkdownAwareTextController — 1:1 Character Offset Safety', () {
    testWidgets('buildTextSpan preserves exact text length and characters on rich AI markdown',
        (tester) async {
      const sample = '''
# Title Heading
###Glued Heading
Normal line with **bold**, *italic*, ~~strike~~, and `inline_code`.
> Important quote here
- [ ] First task
- [x] Done task
| Col A | Col B |
|---|---|
| Val 1 | **Val 2** |
---
```dart
void main() => print('ok');
```
Handwritten closing note.''';

      final controller = MarkdownAwareTextController(
        text: sample,
        preserveLineHeight: true,
      );
      addTearDown(controller.dispose);

      late TextSpan built;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              built = controller.buildTextSpan(
                context: context,
                style: const TextStyle(fontFamily: 'PatrickHand', fontSize: 18),
                withComposing: false,
              );
              return const SizedBox.shrink();
            },
          ),
        ),
      );

      expect(built.toPlainText(), equals(sample));
      expect(built.toPlainText().length, equals(sample.length));
    });
  });

  group('Smart Auto-Detect UI Flows (Notak, Focus Room & Okum — Desktop + Mobile)', () {
    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      final db = await DatabaseHelper.instance.database;
      await db.delete('notes');
      await db.delete('tasks');
      await db.delete('courses');
      await db.delete('lecturers');
      await db.delete('lecture_logs');
      await db.delete('sync_events');
    });

    testWidgets('NoteEditorScreen keeps plain handwritten notes pure and auto-renders AI Markdown notes cleanly on 390px mobile',
        (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final now = DateTime.now();
      // 1. Plain handwritten note -> pure diary editor, NO Edit/Done toggle
      final plainNote = NoteModel(
        id: 'note_plain',
        title: 'IMCN groups',
        content: 'groups\nmedicine and health\nengineering\ncommerce',
        createdAt: now,
        updatedAt: now,
      );
      await tester.runAsync(() => DatabaseHelper.instance.upsertNote(plainNote, 'dev_test'));

      await tester.pumpWidget(MaterialApp(theme: AppTheme.darkTheme, home: NoteEditorScreen(key: const ValueKey('plain'), note: plainNote)));
      await tester.pumpAndSettle();

      expect(find.byType(DiaryPaperBackground), findsOneWidget);
      expect(find.byKey(const Key('notak_editor_diary_field')), findsOneWidget);
      expect(find.byKey(const Key('notak_markdown_mode_toggle')), findsNothing);
      expect(find.byKey(const Key('notak_markdown_clean_view')), findsNothing);

      // Paste AI markdown into the plain note -> non-intrusive banner appears!
      await tester.enterText(
        find.byKey(const Key('notak_editor_diary_field')),
        '## AI Table\n| Protocol | Port |\n|---|---|\n| HTTP | 80 |\n| HTTPS | 443 |',
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('notak_ai_paste_banner')), findsOneWidget);
      expect(find.text('Render Clean'), findsOneWidget);

      await tester.tap(find.text('Render Clean'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('notak_markdown_clean_view')), findsOneWidget);
      expect(find.byKey(const Key('zwanane_markdown_table')), findsOneWidget);
      expect(tester.takeException(), isNull);

      // 2. Existing AI note with wide 6-column table + checklist -> auto-opens clean on 390px phone with 0 overflow
      final aiNote = NoteModel(
        id: 'note_ai_wide',
        title: 'OS Scheduling',
        content: '''
## CPU Scheduling Algorithms
| Algorithm | Preemptive | Starvation | Overhead | Avg Wait | Best Use Case |
|---|---|---|---|---|---|
| FCFS | No | No | Very Low | High | Batch systems |
| Round Robin | Yes | No | Medium | Good | Time-sharing OS |

- [ ] Compare turnaround time
- [x] Draw Gantt chart
''',
        createdAt: now,
        updatedAt: now,
      );
      await tester.runAsync(() => DatabaseHelper.instance.upsertNote(aiNote, 'dev_test'));

      await tester.pumpWidget(MaterialApp(theme: AppTheme.darkTheme, home: NoteEditorScreen(key: const ValueKey('ai'), note: aiNote)));
      await tester.pumpAndSettle();

      expect(find.byType(DiaryPaperBackground), findsOneWidget);
      expect(find.byKey(const Key('notak_markdown_clean_view')), findsOneWidget);
      expect(find.byKey(const Key('zwanane_markdown_table')), findsOneWidget);
      expect(find.byKey(const Key('notak_markdown_mode_toggle')), findsOneWidget);
      expect(find.text('Edit'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Tap interactive checklist item -> persists updated [x] to SQLite
      await tester.ensureVisible(find.text('Compare turnaround time'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Compare turnaround time'));
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await tester.pump(const Duration(milliseconds: 200));
      final savedNote = await tester.runAsync(() => DatabaseHelper.instance.getNoteById('note_ai_wide'));
      expect(savedNote!.content, contains('- [x] Compare turnaround time'));

      // Tap Edit -> switches cleanly to diary TextField
      await tester.tap(find.byKey(const Key('notak_markdown_mode_toggle')));
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.byKey(const Key('notak_editor_diary_field')), findsOneWidget);
      expect(find.text('Done'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('FocusNotePane auto-detects AI Markdown vs plain handwritten notes smoothly',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final now = DateTime.now();
      final aiNote = NoteModel(
        id: 'focus_ai_1',
        title: 'AI Networking Notes',
        content: '## OSI Layers\n| Layer | Example |\n|---|---|\n| 3 | IP |\n| 4 | TCP |',
        courseCode: 'SCS 2203',
        createdAt: now,
        updatedAt: now,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: Scaffold(
            body: FocusNotePane(
              note: aiNote,
              courseAccent: const Color(0xFF10B981),
              slotLabel: 'LeftV',
              onNoteSaved: (_) {},
              onClose: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(DiaryPaperBackground), findsOneWidget);
      expect(find.byKey(const Key('focus_note_markdown_clean_view')), findsOneWidget);
      expect(find.byKey(const Key('zwanane_markdown_table')), findsOneWidget);
      expect(find.byKey(const Key('focus_note_markdown_toggle')), findsOneWidget);
      expect(find.text('Edit'), findsOneWidget);

      // Tap Edit -> pure Notak diary TextField with Done pill
      await tester.tap(find.byKey(const Key('focus_note_markdown_toggle')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('focus_notak_diary_field')), findsOneWidget);
      expect(find.text('Done'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('OkumDetailScreen keeps plain notes direct-edit and renders AI Markdown + interactive checklists on 390px mobile',
        (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final now = DateTime.now();
      final plainTask = TaskModel(
        id: 'okum_plain_1',
        title: 'Quick reminder #study',
        description: 'Pick up printed lab sheets from library.',
        isQuickNote: true,
        createdAt: now,
        updatedAt: now,
      );
      final aiTask = TaskModel(
        id: 'okum_ai_1',
        title: 'AI Exam Prep Matrix #scs2211',
        description: '''
## Priority Topics
| Topic | Weight | Difficulty | Notes |
|---|---|---|---|
| SQL Joins | 30% | Medium | Practice outer joins |
| Indexing | 25% | High | B+ tree splits<br>Clustered vs non-clustered |

- [ ] Drill SQL joins
- [x] Review ER diagrams
''',
        isQuickNote: true,
        createdAt: now,
        updatedAt: now,
      );

      await tester.runAsync(() async {
        await DatabaseHelper.instance.upsertTask(plainTask, 'dev_test');
        await DatabaseHelper.instance.upsertTask(aiTask, 'dev_test');
      });

      // 1. Plain Okum Quick Note -> direct edit, NO Edit/Done toggle
      await tester.pumpWidget(MaterialApp(theme: AppTheme.darkTheme, home: const OkumDetailScreen(taskId: 'okum_plain_1')));
      for (int i = 0; i < 15 && find.byKey(const Key('okum_desc_editor_field')).evaluate().isEmpty; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
        await tester.pump();
      }
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('okum_desc_editor_field')), findsOneWidget);
      expect(find.byKey(const Key('okum_markdown_mode_toggle')), findsNothing);
      expect(tester.takeException(), isNull);

      // 2. AI Markdown Okum Quick Note -> auto-opens clean with scrollable table + interactive checklist
      await tester.pumpWidget(MaterialApp(theme: AppTheme.darkTheme, home: const OkumDetailScreen(taskId: 'okum_ai_1')));
      for (int i = 0; i < 15 && find.byKey(const Key('okum_markdown_clean_view')).evaluate().isEmpty; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
        await tester.pump();
      }
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('okum_markdown_clean_view')), findsOneWidget);
      expect(find.byKey(const Key('zwanane_markdown_table')), findsOneWidget);
      expect(find.byKey(const Key('okum_markdown_mode_toggle')), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Toggle checklist item inside Okum Clean View -> persists to SQLite
      await tester.ensureVisible(find.text('Drill SQL joins'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Drill SQL joins'));
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 150)));
      await tester.pumpAndSettle();
      final savedTask = await tester.runAsync(() => DatabaseHelper.instance.getTaskById('okum_ai_1'));
      expect(savedTask!.description, contains('- [x] Drill SQL joins'));
      expect(tester.takeException(), isNull);
    });
  });
}
