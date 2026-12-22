import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/focusy_message.dart';

class GroqResponse {
  final String content;
  final String modelUsed;
  final List<String> sourcesUsed;
  final String? autoSwitchedFrom;
  final int totalTokens;

  GroqResponse({
    required this.content,
    required this.modelUsed,
    this.sourcesUsed = const [],
    this.autoSwitchedFrom,
    this.totalTokens = 0,
  });
}

/// High-speed, resilient pure-Dart (`dart:io`) Groq Cloud Inference Client for Focusy AI.
/// Upgraded in v1.1.4 Finale:
/// - Zero extra package dependencies (pure `HttpClient`)
/// - Fixes duplicate user-prompt bug
/// - Live SSE token streaming (`stream: true`)
/// - Resilient multi-model failover on 429, 502/503, timeouts, empty replies & 404 decommissioned
/// - Adaptive output token budget (1200–1700) + `reasoning_effort: "low"` for reasoning models
/// - Course-scoped compact web search (3 dense bullets, never hijacks study queries)
class GroqService {
  static final GroqService instance = GroqService._internal();
  GroqService._internal();

  static const String _prefApiKey = 'focusy_groq_api_key';
  static const String _prefModel = 'focusy_groq_model';

  static const String _defaultApiKey =
      String.fromEnvironment('ZWANANE_GROQ_API_KEY', defaultValue: '');

  static const String _defaultModel = 'openai/gpt-oss-120b';

  static const List<String> _fallbackModels = [
    'openai/gpt-oss-120b',
    'llama-3.3-70b-versatile',
    'llama-3.1-8b-instant',
    'openai/gpt-oss-20b',
    'qwen/qwen3.8-27b',
    'qwen/qwen3-32b',
    'gemma2-9b-it',
  ];

  List<String> _cachedModels = List<String>.from(_fallbackModels);

  List<String> get cachedAvailableModels => List.unmodifiable(_cachedModels);

  static bool _isReasoningModel(String model) {
    final lower = model.toLowerCase();
    return lower.contains('gpt-oss') ||
        lower.contains('qwen3') ||
        lower.contains('deepseek-r1');
  }

  Future<String> get apiKey async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(_prefApiKey);
    if (saved != null && saved.trim().isNotEmpty) return saved.trim();
    return _defaultApiKey;
  }

  Future<void> setApiKey(String key) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefApiKey, key.trim());
  }

  Future<String> get currentModel async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_prefModel) ?? _defaultModel;
  }

  Future<void> setModel(String model) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefModel, model.trim());
  }

  Future<({int statusCode, String body})> _httpGet(
    String url, {
    Map<String, String> headers = const {},
    Duration timeout = const Duration(seconds: 8),
  }) async {
    final client = HttpClient()..connectionTimeout = timeout;
    try {
      final req = await client.getUrl(Uri.parse(url)).timeout(timeout);
      headers.forEach((k, v) => req.headers.set(k, v));
      final res = await req.close().timeout(timeout);
      final body = await res.transform(utf8.decoder).join().timeout(timeout);
      return (statusCode: res.statusCode, body: body);
    } finally {
      client.close(force: true);
    }
  }

  Future<List<String>> fetchAvailableModels() async {
    final key = await apiKey;
    if (key.isEmpty) return List<String>.from(_cachedModels);
    try {
      final res = await _httpGet(
        'https://api.groq.com/openai/v1/models',
        headers: {
          'Authorization': 'Bearer $key',
          'Content-Type': 'application/json',
        },
        timeout: const Duration(seconds: 10),
      );
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        final List<dynamic> list = data['data'] ?? [];
        final models = list
            .map((e) => e['id'] as String)
            .where((id) =>
                !id.contains('whisper') &&
                !id.contains('guard') &&
                !id.contains('vision') &&
                !id.contains('tts') &&
                !id.contains('playai'))
            .toList();
        if (models.isNotEmpty) {
          models.sort();
          _cachedModels = models;
          return models;
        }
      }
    } catch (e) {
      debugPrint('GroqService: Failed fetching live models: $e');
    }
    return List<String>.from(_cachedModels);
  }

  /// Compact course-scoped web search via DuckDuckGo Instant Answer + Wikipedia summary.
  Future<({String snippet, List<String> sources})> _performWebSearch(
    String rawQuery, {
    String? courseScope,
  }) async {
    final sources = <String>[];
    final bullets = <String>[];

    final cleanQ = rawQuery.trim();
    final scopedQuery = (courseScope != null &&
            courseScope.trim().isNotEmpty &&
            cleanQ.split(RegExp(r'\s+')).length <= 5 &&
            !cleanQ.toLowerCase().contains(courseScope.toLowerCase()))
        ? '$cleanQ $courseScope'
        : cleanQ;

    try {
      final encoded = Uri.encodeComponent(scopedQuery);
      final res = await _httpGet(
        'https://api.duckduckgo.com/?q=$encoded&format=json&no_html=1&skip_disambig=1',
        timeout: const Duration(seconds: 5),
      );
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        final abs = (data['AbstractText'] as String? ?? '').trim();
        if (abs.isNotEmpty) {
          bullets.add(abs.length > 360 ? '${abs.substring(0, 360)}...' : abs);
          final absUrl = (data['AbstractURL'] as String? ?? '').trim();
          final absSrc = (data['AbstractSource'] as String? ?? 'Web').trim();
          if (absUrl.isNotEmpty) {
            sources.add('web:$absSrc|$absUrl');
          }
        }
        final topics = (data['RelatedTopics'] as List<dynamic>? ?? const []);
        for (final t in topics.take(2)) {
          if (t is Map && t['Text'] != null) {
            final txt = (t['Text'] as String).trim();
            if (txt.isNotEmpty) {
              bullets.add(txt.length > 220 ? '${txt.substring(0, 220)}...' : txt);
            }
          }
        }
      }
    } catch (_) {}

    if (bullets.isEmpty) {
      try {
        final searchTitle = scopedQuery
            .replaceAll(
                RegExp(r'^(what is|define|explain|how does|why)\s+',
                    caseSensitive: false),
                '')
            .trim();
        if (searchTitle.isNotEmpty) {
          final wikiSearch = await _httpGet(
            'https://en.wikipedia.org/w/api.php?action=opensearch&search=${Uri.encodeComponent(searchTitle)}&limit=1&format=json',
            timeout: const Duration(seconds: 5),
          );
          if (wikiSearch.statusCode == 200) {
            final arr = jsonDecode(wikiSearch.body);
            if (arr is List && arr.length >= 4) {
              final titles = arr[1] as List;
              final urls = arr[3] as List;
              if (titles.isNotEmpty) {
                final topTitle = Uri.encodeComponent(titles.first.toString());
                final sumRes = await _httpGet(
                  'https://en.wikipedia.org/api/rest_v1/page/summary/$topTitle',
                  timeout: const Duration(seconds: 5),
                );
                if (sumRes.statusCode == 200) {
                  final sumData = jsonDecode(sumRes.body);
                  final extract = (sumData['extract'] as String? ?? '').trim();
                  if (extract.isNotEmpty) {
                    bullets.add(
                        extract.length > 420 ? '${extract.substring(0, 420)}...' : extract);
                    final url = urls.isNotEmpty
                        ? urls.first.toString()
                        : 'https://en.wikipedia.org';
                    sources.add('web:Wikipedia|$url');
                  }
                }
              }
            }
          }
        }
      } catch (_) {}
    }

    final compact = bullets.take(3).map((b) => '- $b').join('\n');
    return (snippet: compact, sources: sources);
  }

  List<Map<String, String>> _buildMessagesPayload({
    required String prompt,
    required List<FocusyMessage> history,
    required String systemPrompt,
    required String webSnippet,
  }) {
    final messages = <Map<String, String>>[
      {'role': 'system', 'content': systemPrompt},
    ];

    final cleanedHistory = history
        .where((m) =>
            !m.isDeleted &&
            m.content.trim().isNotEmpty &&
            !m.content.startsWith('Unable to complete'))
        .toList();

    if (cleanedHistory.isNotEmpty &&
        cleanedHistory.last.isUser &&
        cleanedHistory.last.content.trim() == prompt.trim()) {
      cleanedHistory.removeLast();
    }

    final recent = cleanedHistory.length > 10
        ? cleanedHistory.sublist(cleanedHistory.length - 10)
        : cleanedHistory;

    for (final m in recent) {
      final text =
          m.content.length > 900 ? '${m.content.substring(0, 900)}...' : m.content;
      messages.add({'role': m.role, 'content': text});
    }

    final userContent = webSnippet.isNotEmpty
        ? '[WEB CONCEPTS SNAPSHOT]\n$webSnippet\n\nUser Question: $prompt'
        : prompt;
    messages.add({'role': 'user', 'content': userContent});
    return messages;
  }

  List<String> _buildFailoverOrder(String activeModel) {
    final ordered = <String>[activeModel];
    for (final m in _fallbackModels) {
      if (!ordered.contains(m)) ordered.add(m);
    }
    return ordered;
  }

  Future<GroqResponse> sendMessage({
    required String prompt,
    required List<FocusyMessage> history,
    bool enableWebSearch = false,
    String? courseScope,
    String? systemPromptOverride,
    int maxTokens = 1500,
    void Function(String accumulatedText)? onDelta,
  }) async {
    final key = await apiKey;
    if (key.isEmpty) {
      throw Exception(
          'Groq API key is not configured. Tap the Tune icon in Focusy AI to add your key.');
    }

    final activeModel = await currentModel;
    final webSources = <String>[];
    String webSnippet = '';

    if (enableWebSearch && prompt.trim().length > 3) {
      final web = await _performWebSearch(prompt, courseScope: courseScope);
      webSnippet = web.snippet;
      webSources.addAll(web.sources);
    }

    final systemPrompt = systemPromptOverride ??
        'You are Focusy AI inside Zwanane — sharp, clear, structured, and exam-accurate.';

    final messages = _buildMessagesPayload(
      prompt: prompt,
      history: history,
      systemPrompt: systemPrompt,
      webSnippet: webSnippet,
    );

    final candidates = _buildFailoverOrder(activeModel);
    Object? lastError;

    for (int i = 0; i < candidates.length; i++) {
      final candidate = candidates[i];
      try {
        final result = onDelta != null
            ? await _executeStreamingCompletion(
                key: key,
                model: candidate,
                messages: messages,
                maxTokens: maxTokens,
                onDelta: onDelta,
              )
            : await _executeCompletion(
                key: key,
                model: candidate,
                messages: messages,
                maxTokens: maxTokens,
              );

        if (result.content.trim().isEmpty) {
          lastError = Exception('Empty reply from $candidate');
          continue;
        }

        return GroqResponse(
          content: result.content.trim(),
          modelUsed: candidate,
          sourcesUsed: webSources,
          autoSwitchedFrom: i > 0 ? activeModel : null,
          totalTokens: result.totalTokens,
        );
      } catch (e) {
        lastError = e;
        final errLower = e.toString().toLowerCase();
        if (errLower.contains('401') || errLower.contains('invalid api key')) {
          rethrow;
        }
        debugPrint('GroqService: Model $candidate failed ($e), trying next fallback...');
      }
    }

    throw Exception('All Groq models failed right now: $lastError');
  }

  Future<({String content, int totalTokens})> _executeStreamingCompletion({
    required String key,
    required String model,
    required List<Map<String, String>> messages,
    required int maxTokens,
    required void Function(String accumulated) onDelta,
  }) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 25);
    try {
      final bodyMap = <String, dynamic>{
        'model': model,
        'messages': messages,
        'temperature': 0.35,
        'max_tokens': maxTokens,
        'stream': true,
      };
      if (_isReasoningModel(model)) {
        bodyMap['reasoning_effort'] = 'low';
      }

      final req = await client
          .postUrl(Uri.parse('https://api.groq.com/openai/v1/chat/completions'))
          .timeout(const Duration(seconds: 30));
      req.headers.set('Authorization', 'Bearer $key');
      req.headers.set('Content-Type', 'application/json');
      req.headers.set('Accept', 'text/event-stream');
      req.add(utf8.encode(jsonEncode(bodyMap)));

      final res = await req.close().timeout(const Duration(seconds: 30));
      if (res.statusCode != 200) {
        final errBody = await res.transform(utf8.decoder).join();
        throw Exception('HTTP ${res.statusCode}: $errBody');
      }

      final buf = StringBuffer();
      int tokens = 0;

      await for (final line in res
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .timeout(const Duration(seconds: 30))) {
        final trimmed = line.trim();
        if (!trimmed.startsWith('data:')) continue;
        final payload = trimmed.substring(5).trim();
        if (payload == '[DONE]' || payload.isEmpty) continue;
        try {
          final parsed = jsonDecode(payload);
          if (parsed is Map<String, dynamic>) {
            final choices = parsed['choices'] as List<dynamic>? ?? const [];
            if (choices.isNotEmpty) {
              final delta = choices.first['delta'] as Map<String, dynamic>?;
              final chunk = delta?['content'] as String?;
              if (chunk != null && chunk.isNotEmpty) {
                buf.write(chunk);
                onDelta(buf.toString());
              }
            }
            final usage = parsed['x_groq']?['usage'] ?? parsed['usage'];
            if (usage is Map<String, dynamic> && usage['total_tokens'] is num) {
              tokens = (usage['total_tokens'] as num).toInt();
            }
          }
        } catch (_) {}
      }

      final finalText = buf.toString();
      if (tokens == 0 && finalText.isNotEmpty) {
        tokens = (finalText.length / 4).ceil();
      }
      return (content: finalText, totalTokens: tokens);
    } finally {
      client.close(force: true);
    }
  }

  Future<({String content, int totalTokens})> _executeCompletion({
    required String key,
    required String model,
    required List<Map<String, String>> messages,
    required int maxTokens,
    bool jsonMode = false,
    double temperature = 0.35,
  }) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 25);
    try {
      final bodyMap = <String, dynamic>{
        'model': model,
        'messages': messages,
        'temperature': temperature,
        'max_tokens': maxTokens,
      };
      if (jsonMode) {
        bodyMap['response_format'] = {'type': 'json_object'};
      }
      if (_isReasoningModel(model)) {
        bodyMap['reasoning_effort'] = 'low';
      }

      final req = await client
          .postUrl(Uri.parse('https://api.groq.com/openai/v1/chat/completions'))
          .timeout(const Duration(seconds: 30));
      req.headers.set('Authorization', 'Bearer $key');
      req.headers.set('Content-Type', 'application/json');
      req.add(utf8.encode(jsonEncode(bodyMap)));

      final res = await req.close().timeout(const Duration(seconds: 30));
      final body = await res.transform(utf8.decoder).join().timeout(const Duration(seconds: 30));
      if (res.statusCode != 200) {
        throw Exception('HTTP ${res.statusCode}: $body');
      }

      final data = jsonDecode(body);
      final content = (data['choices']?[0]?['message']?['content'] as String?) ?? '';
      final usage = data['usage'] as Map<String, dynamic>?;
      final tokens =
          (usage?['total_tokens'] as num?)?.toInt() ?? (content.length / 4).ceil();
      return (content: content, totalTokens: tokens);
    } finally {
      client.close(force: true);
    }
  }

  /// Lightweight one-shot prompt (for structured JSON quizzes, Morning Press curation, etc.)
  /// with optional [modelOverride] and full multi-model failover.
  Future<String?> runOneShotPrompt({
    required String systemPrompt,
    required String userPrompt,
    bool jsonMode = false,
    int maxTokens = 1100,
    double temperature = 0.25,
    String? modelOverride,
  }) async {
    final key = await apiKey;
    if (key.isEmpty) return null;
    final leadModel = (modelOverride != null && modelOverride.trim().isNotEmpty)
        ? modelOverride.trim()
        : await currentModel;
    final candidates = _buildFailoverOrder(leadModel);
    final messages = [
      {'role': 'system', 'content': systemPrompt},
      {'role': 'user', 'content': userPrompt},
    ];

    for (final candidate in candidates) {
      try {
        final res = await _executeCompletion(
          key: key,
          model: candidate,
          messages: messages,
          maxTokens: maxTokens,
          jsonMode: jsonMode,
          temperature: temperature,
        );
        if (res.content.trim().isNotEmpty) return res.content.trim();
      } catch (e) {
        debugPrint('GroqService one-shot failover ($candidate): $e');
      }
    }
    return null;
  }
}
