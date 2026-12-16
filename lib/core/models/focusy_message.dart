import 'dart:convert';

/// Represents a single chat message inside Focusy AI.
class FocusyMessage {
  final String id;
  final String role; // 'user' or 'assistant'
  final String content;
  final String? model;
  final String? searchQuery;
  final List<String> sources;
  final int tokens;
  final DateTime timestamp;
  final String sessionId;
  final bool isDeleted;

  const FocusyMessage({
    required this.id,
    required this.role,
    required this.content,
    this.model,
    this.searchQuery,
    this.sources = const [],
    this.tokens = 0,
    required this.timestamp,
    this.sessionId = 'default',
    this.isDeleted = false,
  });

  bool get isUser => role == 'user';
  bool get isAssistant => role == 'assistant';

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'role': role,
      'content': content,
      'model': model,
      'search_query': searchQuery,
      'sources': jsonEncode(sources),
      'tokens': tokens,
      'timestamp': timestamp.millisecondsSinceEpoch,
      'session_id': sessionId,
      'is_deleted': isDeleted ? 1 : 0,
    };
  }

  factory FocusyMessage.fromMap(Map<String, dynamic> map) {
    List<String> parsedSources = [];
    if (map['sources'] != null) {
      try {
        final decoded = jsonDecode(map['sources'] as String);
        if (decoded is List) {
          parsedSources = decoded.map((e) => e.toString()).toList();
        }
      } catch (_) {}
    }

    return FocusyMessage(
      id: map['id'] as String,
      role: map['role'] as String,
      content: map['content'] as String,
      model: map['model'] as String?,
      searchQuery: map['search_query'] as String?,
      sources: parsedSources,
      tokens: (map['tokens'] as int?) ?? 0,
      timestamp: DateTime.fromMillisecondsSinceEpoch(map['timestamp'] as int),
      sessionId: (map['session_id'] as String?) ?? 'default',
      isDeleted: (map['is_deleted'] as int? ?? 0) == 1,
    );
  }

  FocusyMessage copyWith({
    String? id,
    String? role,
    String? content,
    String? model,
    String? searchQuery,
    List<String>? sources,
    int? tokens,
    DateTime? timestamp,
    String? sessionId,
    bool? isDeleted,
  }) {
    return FocusyMessage(
      id: id ?? this.id,
      role: role ?? this.role,
      content: content ?? this.content,
      model: model ?? this.model,
      searchQuery: searchQuery ?? this.searchQuery,
      sources: sources ?? this.sources,
      tokens: tokens ?? this.tokens,
      timestamp: timestamp ?? this.timestamp,
      sessionId: sessionId ?? this.sessionId,
      isDeleted: isDeleted ?? this.isDeleted,
    );
  }
}
