import 'package:flutter_test/flutter_test.dart';
import 'package:zwanane/core/ai/groq_service.dart';
import 'package:zwanane/core/ai/search_service.dart';
import 'package:zwanane/core/models/focusy_message.dart';
import 'package:zwanane/core/models/focusy_session.dart';

void main() {
  group('Focusy AI Message Model Tests', () {
    test('FocusyMessage serialization and deserialization with string sources', () {
      final now = DateTime.now();
      final original = FocusyMessage(
        id: 'msg-1234',
        sessionId: 'session-default',
        role: 'assistant',
        content: 'Zwanane is a unified local executive suite designed for unmatched speed.',
        model: 'openai/gpt-oss-120b',
        searchQuery: 'Zwanane executive suite',
        sources: const [
          'DuckDuckGo Result: Fast search',
          'Wikipedia: Process scheduling'
        ],
        tokens: 77,
        timestamp: now,
      );

      final map = original.toMap();
      expect(map['id'], equals('msg-1234'));
      expect(map['role'], equals('assistant'));
      expect(map['model'], equals('openai/gpt-oss-120b'));
      expect(map['search_query'], equals('Zwanane executive suite'));
      expect(map['tokens'], equals(77));
      expect(map['sources'], contains('DuckDuckGo Result'));

      final reconstructed = FocusyMessage.fromMap(map);
      expect(reconstructed.id, equals('msg-1234'));
      expect(reconstructed.role, equals('assistant'));
      expect(reconstructed.content, equals(original.content));
      expect(reconstructed.model, equals('openai/gpt-oss-120b'));
      expect(reconstructed.searchQuery, equals('Zwanane executive suite'));
      expect(reconstructed.tokens, equals(77));
      expect(reconstructed.sources.length, equals(2));
      expect(reconstructed.sources.first, contains('DuckDuckGo Result'));
      expect(reconstructed.isAssistant, isTrue);
      expect(reconstructed.isUser, isFalse);
    });

    test('FocusyMessage handles empty sources cleanly', () {
      final msg = FocusyMessage(
        id: 'user-001',
        role: 'user',
        content: 'Summarize Operating System paging.',
        timestamp: DateTime.now(),
      );

      final map = msg.toMap();
      expect(map['sources'], equals('[]'));

      final reconstructed = FocusyMessage.fromMap(map);
      expect(reconstructed.sources, isEmpty);
      expect(reconstructed.role, equals('user'));
      expect(reconstructed.isUser, isTrue);
      expect(reconstructed.isAssistant, isFalse);
    });
  });

  group('Focusy AI Session Model Tests', () {
    test('FocusySession serialization, deserialization, and preview snippet', () {
      final now = DateTime.now();
      final session = FocusySession(
        id: 'session-xyz',
        title: 'Quantum computing principles',
        createdAt: now,
        updatedAt: now,
        messageCount: 4,
        lastSnippet: 'Quantum superposition enables simultaneous state representation.',
      );

      final map = session.toMap();
      expect(map['id'], equals('session-xyz'));
      expect(map['title'], equals('Quantum computing principles'));
      expect(map['message_count'], equals(4));
      expect(map['last_snippet'], contains('superposition'));

      final restored = FocusySession.fromMap(map);
      expect(restored.id, equals('session-xyz'));
      expect(restored.title, equals('Quantum computing principles'));
      expect(restored.messageCount, equals(4));
      expect(restored.lastSnippet, contains('superposition'));
    });
  });

  group('Focusy AI Search Snippet Tests', () {
    test('SearchSnippet holds title, snippet, and url correctly', () {
      const snippet = SearchSnippet(
        title: 'Operating System Memory Paging',
        snippet: 'Paging is a memory management scheme by which a computer stores and retrieves data.',
        url: 'https://en.wikipedia.org/wiki/Paging',
      );

      expect(snippet.title, equals('Operating System Memory Paging'));
      expect(snippet.snippet, contains('memory management scheme'));
      expect(snippet.url, equals('https://en.wikipedia.org/wiki/Paging'));
    });
  });

  group('Focusy AI Groq Service Fallback Fleet Tests', () {
    test('GroqService provides cached available models including gpt-oss and qwen', () {
      final models = GroqService.instance.cachedAvailableModels;
      expect(models, isNotEmpty);
      expect(models, contains('openai/gpt-oss-120b'));
      expect(models, contains('openai/gpt-oss-20b'));
      expect(models, contains('qwen/qwen3.8-27b'));
    });
  });
}
