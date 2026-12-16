import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/focusy_message.dart';
import 'search_service.dart';

class FocusyResponse {
  final String content;
  final String modelUsed;
  final List<String> sourcesUsed;
  final String? autoSwitchedFrom; // If model was decommissioned and auto-switched

  const FocusyResponse({
    required this.content,
    required this.modelUsed,
    this.sourcesUsed = const [],
    this.autoSwitchedFrom,
  });
}

class GroqService {
  static final GroqService instance = GroqService._internal();
  GroqService._internal();

  static const String _defaultApiKey = String.fromEnvironment('ZWANANE_GROQ_API_KEY', defaultValue: '');
  static const String _defaultModel = 'openai/gpt-oss-120b';

  static const List<String> _fallbackModels = [
    'openai/gpt-oss-120b',
    'openai/gpt-oss-20b',
    'qwen/qwen3.8-27b',
    'allam-2-7b',
    'llama-3.3-70b-versatile',
    'llama-3.1-8b-instant',
  ];

  static const String _systemPrompt = '''
You are Focusy AI, the sharp, intelligent, and chill academic & productivity companion built into Zwanane.
Core Guidelines:
1. Deliver a clear, engaging, and condensed response of approximately 150 to 200 words maximum.
2. Tone: Friendly, cool, insightful, and easy to digest. Avoid stuffy academic boilerplate, but never be rude, blunt, or dismissively brief.
3. Structure: Highlight key takeaways or bullet points where it makes reading effortless.
4. If Real-time Web Grounding context is provided, ground your answer in those factual details.
''';

  String? _cachedApiKey;
  String? _cachedModel;
  List<String> _availableModels = [];

  Future<String> get apiKey async {
    if (_cachedApiKey != null) return _cachedApiKey!;
    final prefs = await SharedPreferences.getInstance();
    _cachedApiKey = prefs.getString('focusy_api_key') ?? _defaultApiKey;
    return _cachedApiKey!;
  }

  Future<void> setApiKey(String key) async {
    _cachedApiKey = key.trim();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('focusy_api_key', _cachedApiKey!);
  }

  Future<String> get currentModel async {
    if (_cachedModel != null) return _cachedModel!;
    final prefs = await SharedPreferences.getInstance();
    _cachedModel = prefs.getString('focusy_active_model') ?? _defaultModel;
    return _cachedModel!;
  }

  Future<void> setModel(String model) async {
    _cachedModel = model.trim();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('focusy_active_model', _cachedModel!);
  }

  List<String> get cachedAvailableModels => _availableModels.isNotEmpty ? _availableModels : _fallbackModels;

  /// Fetch all active models live from Groq API so users can choose
  /// and the app never breaks when models get decommissioned.
  Future<List<String>> fetchAvailableModels() async {
    final key = await apiKey;
    final client = HttpClient();
    client.connectionTimeout = const Duration(seconds: 4);

    try {
      final uri = Uri.parse('https://api.groq.com/openai/v1/models');
      final request = await client.getUrl(uri);
      request.headers.set('Authorization', 'Bearer $key');
      final response = await request.close();

      if (response.statusCode == 200) {
        final body = await response.transform(utf8.decoder).join();
        final json = jsonDecode(body) as Map<String, dynamic>;
        final data = json['data'] as List?;
        if (data != null) {
          final List<String> textModels = [];
          for (final item in data) {
            final active = item['active'] == true;
            final id = item['id'] as String?;
            final outModalities = (item['output_modalities'] as List?)?.map((e) => e.toString()).toList() ?? [];

            // Filter for text generation chat models (exclude audio/whisper/guard)
            if (active && id != null && outModalities.contains('text') && !id.contains('whisper') && !id.contains('guard')) {
              textModels.add(id);
            }
          }
          if (textModels.isNotEmpty) {
            _availableModels = textModels;
            return textModels;
          }
        }
      } else {
        await response.drain<void>().catchError((_) {});
      }
    } catch (_) {} finally {
      client.close();
    }
    return _fallbackModels;
  }

  /// Sends a prompt to Groq API.
  /// Handles web grounding, custom system prompts (e.g. CourseVault injection),
  /// and resilient auto-fallback if the model has been decommissioned.
  Future<FocusyResponse> sendMessage({
    required String prompt,
    required List<FocusyMessage> history,
    bool enableWebSearch = false,
    String? systemPromptOverride,
    String? modelOverride,
    bool jsonMode = false,
    int maxTokens = 650,
  }) async {
    String model = (modelOverride != null && modelOverride.trim().isNotEmpty)
        ? modelOverride.trim()
        : await currentModel;
    final key = await apiKey;
    List<String> sources = [];
    String groundedPrompt = prompt;

    // 1. Web Grounding (if requested)
    if (enableWebSearch) {
      try {
        final snippets = await SearchService.instance.search(prompt);
        if (snippets.isNotEmpty) {
          final buffer = StringBuffer();
          buffer.writeln('[Real-time Web Search Results]');
          for (int i = 0; i < snippets.length; i++) {
            buffer.writeln('${i + 1}. ${snippets[i].snippet}');
            sources.add(snippets[i].snippet.length > 60 ? '${snippets[i].snippet.substring(0, 58)}...' : snippets[i].snippet);
          }
          buffer.writeln('[End of Web Search Results]\n');
          buffer.writeln('User Question: $prompt');
          groundedPrompt = buffer.toString();
        }
      } catch (_) {}
    }

    // 2. Perform Request with Auto-Fallback
    try {
      final res = await _executeChat(
        key: key,
        model: model,
        groundedPrompt: groundedPrompt,
        history: history,
        systemPrompt: systemPromptOverride ?? _systemPrompt,
        jsonMode: jsonMode,
        maxTokens: maxTokens,
      );
      return FocusyResponse(
        content: _cleanReasoningOutput(res),
        modelUsed: model,
        sourcesUsed: sources,
      );
    } catch (e) {
      final errStr = e.toString().toLowerCase();
      // Check if model was decommissioned or not found
      if (errStr.contains('model_not_found') || errStr.contains('does not exist') || errStr.contains('decommissioned') || errStr.contains('404')) {
        // Auto-switch to next active model!
        final liveModels = await fetchAvailableModels();
        String fallbackModel = liveModels.firstWhere(
          (m) => m != model,
          orElse: () => 'openai/gpt-oss-20b',
        );

        if (modelOverride == null || modelOverride.trim().isEmpty) {
          await setModel(fallbackModel);
        }
        final retryRes = await _executeChat(
          key: key,
          model: fallbackModel,
          groundedPrompt: groundedPrompt,
          history: history,
          systemPrompt: systemPromptOverride ?? _systemPrompt,
          jsonMode: jsonMode,
          maxTokens: maxTokens,
        );

        return FocusyResponse(
          content: _cleanReasoningOutput(retryRes),
          modelUsed: fallbackModel,
          sourcesUsed: sources,
          autoSwitchedFrom: model,
        );
      }
      rethrow;
    }
  }

  /// Stateless one-shot helper used by Quick Quiz & Morning Press daily digest.
  Future<String?> runOneShotPrompt({
    required String systemPrompt,
    required String userPrompt,
    String? modelOverride,
    bool jsonMode = false,
    int maxTokens = 700,
  }) async {
    try {
      final res = await sendMessage(
        prompt: userPrompt,
        history: const [],
        enableWebSearch: false,
        systemPromptOverride: systemPrompt,
        modelOverride: modelOverride,
        jsonMode: jsonMode,
        maxTokens: maxTokens,
      );
      return res.content;
    } catch (_) {
      return null;
    }
  }

  Future<String> _executeChat({
    required String key,
    required String model,
    required String groundedPrompt,
    required List<FocusyMessage> history,
    required String systemPrompt,
    bool jsonMode = false,
    int maxTokens = 650,
  }) async {
    final client = HttpClient();
    client.connectionTimeout = const Duration(seconds: 15);

    try {
      final uri = Uri.parse('https://api.groq.com/openai/v1/chat/completions');
      final request = await client.postUrl(uri);
      request.headers.set('Authorization', 'Bearer $key');
      request.headers.set('Content-Type', 'application/json; charset=utf-8');

      final messages = <Map<String, String>>[
        {'role': 'system', 'content': systemPrompt},
      ];

      // Append past conversation turns for context (excluding the prompt currently being answered)
      final pastTurns = (history.isNotEmpty && history.last.role == 'user')
          ? history.sublist(0, history.length - 1)
          : history;
      final recentHistory = pastTurns.length > 6 ? pastTurns.sublist(pastTurns.length - 6) : pastTurns;
      for (final msg in recentHistory) {
        messages.add({
          'role': msg.role,
          'content': msg.content,
        });
      }

      // Append latest user message (with web grounding context)
      messages.add({
        'role': 'user',
        'content': groundedPrompt,
      });

      final payloadMap = <String, dynamic>{
        'model': model,
        'messages': messages,
        'max_tokens': maxTokens,
        'temperature': jsonMode ? 0.35 : 0.7,
      };
      if (jsonMode) {
        payloadMap['response_format'] = {'type': 'json_object'};
      }
      final payload = jsonEncode(payloadMap);

      // Write raw UTF-8 bytes to prevent ArgumentError with Unicode/smart quotes/em-dashes
      request.add(utf8.encode(payload));
      final response = await request.close();
      final body = await response.transform(utf8.decoder).join();

      if (response.statusCode == 200) {
        final json = jsonDecode(body) as Map<String, dynamic>;
        final choices = json['choices'] as List?;
        if (choices != null && choices.isNotEmpty) {
          final content = choices[0]['message']?['content'] as String?;
          if (content != null && content.isNotEmpty) {
            return content.trim();
          }
        }
        return 'No response content generated.';
      } else {
        throw HttpException('Groq API Error (${response.statusCode}): $body');
      }
    } finally {
      client.close();
    }
  }

  /// Removes internal reasoning tags e.g. `<think>...</think>` if returned by reasoning models.
  String _cleanReasoningOutput(String text) {
    var cleaned = text.replaceAll(RegExp(r'<think>[\s\S]*?<\/think>', caseSensitive: false), '').trim();
    if (cleaned.isEmpty && text.isNotEmpty) return text.trim();
    return cleaned;
  }
}
