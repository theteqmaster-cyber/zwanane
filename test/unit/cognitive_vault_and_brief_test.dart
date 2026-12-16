import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:zwanane/core/database/database_helper.dart';
import 'package:zwanane/core/models/course_vault_model.dart';
import 'package:zwanane/core/models/sync_event.dart';
import 'package:zwanane/core/news/morning_press_service.dart';
import 'package:zwanane/core/storage/app_storage.dart';
import 'package:zwanane/core/storage/vault_service.dart';
import 'package:zwanane/core/telemetry/survey_engine.dart';

import '../helpers/temp_storage.dart';

void main() {
  useTempStorage();

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    SharedPreferences.setMockInitialValues({});
  });

  group('CourseVault Schema, Disk Scan & P2P Sync Tests', () {
    test('CourseVault serializes and parses full schema accurately', () {
      final vault = CourseVault(
        courseCode: 'SCS_PM',
        courseTitle: 'Software Project Management',
        lastCompiled: DateTime.utc(2026, 11, 18, 6, 0),
        topics: const [
          CourseTopic(
            topicId: 't_01',
            title: 'Earned Value Management',
            cleanedNotes: 'SV = EV - PV. CPI = EV / AC.',
            formulas: ['SV = EV - PV', 'EAC = BAC / CPI'],
            commonTraps: ['Round CPI to 3 decimal places before EAC.'],
            quizBank: [
              QuizItem(
                q: 'Calculate CPI when EV=4000, AC=5000.',
                a: 'CPI = 0.800',
              ),
            ],
            masteryStatus: 'needs_review',
          ),
        ],
      );

      final decoded = CourseVault.fromJson(
        jsonDecode(vault.toPrettyJson()) as Map<String, dynamic>,
      );

      expect(decoded.courseCode, equals('SCS_PM'));
      expect(decoded.topics, hasLength(1));
      expect(decoded.topics.first.formulas, contains('EAC = BAC / CPI'));
      expect(decoded.topics.first.quizBank.first.a, equals('CPI = 0.800'));
    });

    test('VaultService disk detection queues sync event & remote event applies LWW', () async {
      final vaultDir = await AppStorage.instance.vaultDir;
      final file = File(p.join(vaultDir.path, 'SCS2211.json'));
      file.writeAsStringSync(jsonEncode({
        'course_code': 'SCS2211',
        'course_title': 'Operating Systems',
        'last_compiled': '2026-11-18T06:00:00Z',
        'topics': [
          {
            'topic_id': 'os_01',
            'title': 'Virtual Memory Paging',
            'cleaned_notes': 'Page table maps virtual pages to physical frames.',
            'formulas': ['Effective Access Time = (1-p)*ma + p*page_fault_time'],
            'common_traps': ['Convert page fault time ms to ns cleanly.'],
            'quiz_bank': [],
            'mastery_status': 'needs_review',
          }
        ],
      }));

      final queued = await VaultService.instance.scanDiskToJournal('dev-linux');
      expect(queued, equals(1));

      final events = await DatabaseHelper.instance.getEventsSince(timestamp: 0, limit: 50);
      expect(
        events.any((e) => e.entityType == 'course_vault' && e.entityId == 'SCS2211'),
        isTrue,
      );

      // Simulate newer remote mastery update arriving from phone peer
      final remoteEvent = SyncEvent(
        id: 'evt-vault-remote-1',
        entityType: 'course_vault',
        entityId: 'SCS2211',
        operation: 'update',
        payload: {
          'course_code': 'SCS2211',
          'updated_at': DateTime.utc(2026, 11, 18, 8, 0).millisecondsSinceEpoch,
          'json_content': jsonEncode({
            'course_code': 'SCS2211',
            'course_title': 'Operating Systems',
            'last_compiled': '2026-11-18T08:00:00Z',
            'topics': [
              {
                'topic_id': 'os_01',
                'title': 'Virtual Memory Paging',
                'cleaned_notes': 'Page table maps virtual pages to physical frames.',
                'formulas': ['Effective Access Time = (1-p)*ma + p*page_fault_time'],
                'common_traps': ['Convert page fault time ms to ns cleanly.'],
                'quiz_bank': [],
                'mastery_status': 'mastered',
              }
            ],
          }),
        },
        originDeviceId: 'dev-phone',
        timestamp: DateTime.utc(2026, 11, 18, 8, 0).millisecondsSinceEpoch,
        seqNum: 99,
      );

      final applied = await DatabaseHelper.instance.applyRemoteEvent(remoteEvent);
      expect(applied, isTrue);

      final updatedVault = await VaultService.instance.getVaultForCourse('SCS 2211');
      expect(updatedVault, isNotNull);
      expect(updatedVault!.topics.first.masteryStatus, equals('mastered'));

      // Context builder keeps grounded tokens compact
      final ctx = await VaultService.instance.buildGroundedPromptContext(
        userPrompt: 'Explain page table mapping',
        selectedCourseCode: 'SCS2211',
        socraticMode: true,
      );
      expect(ctx.systemPrompt, contains('Socratic Tutor'));
      expect(ctx.systemPrompt, contains('Virtual Memory Paging'));
      expect(ctx.estimatedTokens, lessThan(4000));
    });
  });

  group('MorningPress RSS & 24h Edition Cache Tests', () {
    test('parseRssOrAtomFeed parses RSS 2.0 CDATA & Atom link href cleanly', () {
      const sampleRss = '''
      <rss version="2.0"><channel>
        <item>
          <title><![CDATA[Understanding SQLite WAL Mode & Concurrency]]></title>
          <link>https://example.com/sqlite-wal</link>
          <description><![CDATA[<p>WAL improves <b>read/write</b> speed dramatically.</p>]]></description>
        </item>
      </channel></rss>''';

      final rssItems = MorningPressService.parseRssOrAtomFeed(sampleRss);
      expect(rssItems, hasLength(1));
      expect(rssItems.first.title, equals('Understanding SQLite WAL Mode & Concurrency'));
      expect(rssItems.first.url, equals('https://example.com/sqlite-wal'));
      expect(rssItems.first.snippet, equals('WAL improves read/write speed dramatically.'));

      const sampleAtom = '''
      <feed xmlns="http://www.w3.org/2005/Atom">
        <entry>
          <title>Local-First P2P Mesh Topologies</title>
          <link rel="alternate" href="https://arxiv.org/abs/2611.0001"/>
          <summary>Compact delta sync with LWW resolution.</summary>
        </entry>
      </feed>''';

      final atomItems = MorningPressService.parseRssOrAtomFeed(sampleAtom);
      expect(atomItems, hasLength(1));
      expect(atomItems.first.title, equals('Local-First P2P Mesh Topologies'));
      expect(atomItems.first.url, equals('https://arxiv.org/abs/2611.0001'));
    });

    test('loads locked DailyEdition from today cache without hitting network', () async {
      final today = MorningPressService.todayDateKey();
      final pressFile = await AppStorage.instance.morningPressFile;
      pressFile.writeAsStringSync(jsonEncode({
        'date_key': today,
        'generated_at': DateTime.now().toIso8601String(),
        'used_groq_digest': true,
        'cards': [
          {
            'slot_id': 'systems',
            'column_label': 'Systems & Dev',
            'title': 'Cached Headline 1',
            'summary': 'Brief cached summary.',
            'source_name': 'lobste.rs',
            'url': 'https://lobste.rs/s/abc',
            'is_closing_card': false,
          },
          {
            'slot_id': 'ai_frontier',
            'column_label': 'AI & Frontier Tech',
            'title': 'Cached Headline 2',
            'summary': 'Brief cached summary 2.',
            'source_name': 'arXiv cs.AI',
            'url': 'https://arxiv.org/abs/1',
            'is_closing_card': false,
          },
          {
            'slot_id': 'regional',
            'column_label': 'Regional Pulse',
            'title': 'Cached Headline 3',
            'summary': 'Brief cached summary 3.',
            'source_name': 'Techzim',
            'url': 'https://www.techzim.co.zw/1',
            'is_closing_card': false,
          },
          {
            'slot_id': 'wildcard',
            'column_label': 'Deep Curiosity',
            'title': 'Cached Headline 4',
            'summary': 'Brief cached summary 4.',
            'source_name': 'Quanta Magazine',
            'url': 'https://www.quantamagazine.org/1',
            'is_closing_card': false,
          },
          MorningPressService.closingCard.toJson(),
        ],
      }));

      final edition = await MorningPressService.instance.getDailyEdition();
      expect(edition.dateKey, equals(today));
      expect(edition.cards, hasLength(5));
      expect(edition.cards.first.title, equals('Cached Headline 1'));
      expect(edition.cards.last.isClosingCard, isTrue);
    });
  });

  group('SurveyEngine 50 Prompts, Telemetry Triggers & JSONL Logging Tests', () {
    test('All 50 poetic prompts are registered with exactly 3 choices each', () {
      expect(SurveyEngine.prompts, hasLength(50));
      for (final p in SurveyEngine.prompts) {
        expect(p.question, isNotEmpty);
        expect(p.choices, hasLength(3));
      }
    });

    test('Telemetry trigger rules pick expected poetic survey groups', () {
      expect(
        SurveyEngine.selectGroupForContext(const SurveyContextSnapshot(
          hasHeavyDoorBounce: true,
          studyStreakDays: 4,
        )),
        equals(SurveyGroup.heavyDoor),
      );
      expect(
        SurveyEngine.selectGroupForContext(const SurveyContextSnapshot(
          studyStreakDays: 3,
          studySessionsToday: 1,
        )),
        equals(SurveyGroup.quietRhythm),
      );
      expect(
        SurveyEngine.selectGroupForContext(const SurveyContextSnapshot(
          studySessionsToday: 0,
          recentTasksCount: 4,
        )),
        equals(SurveyGroup.architectsDistraction),
      );
      expect(
        SurveyEngine.selectGroupForContext(const SurveyContextSnapshot(
          studySessionsToday: 0,
          daysSinceLastStudy: 3,
        )),
        equals(SurveyGroup.stillness),
      );
      expect(
        SurveyEngine.selectGroupForContext(const SurveyContextSnapshot(
          studySessionsToday: 1,
          studyStreakDays: 1,
          recentNotesCount: 2,
        )),
        equals(SurveyGroup.inkAndPage),
      );
    });

    test('recordResponse appends valid JSONL telemetry record', () async {
      final prompt = SurveyEngine.prompts.first;
      await SurveyEngine.instance.recordResponse(prompt: prompt, choiceIndex: 2);

      final logFile = await AppStorage.instance.telemetrySurveyFile;
      expect(await logFile.exists(), isTrue);
      final lines = await logFile.readAsLines();
      expect(lines, isNotEmpty);
      final parsed = jsonDecode(lines.last) as Map<String, dynamic>;
      expect(parsed['prompt_id'], equals(prompt.id));
      expect(parsed['choice_index'], equals(2));
      expect(parsed['survey_tag'], equals(prompt.choices[2].tag));
    });
  });
}

