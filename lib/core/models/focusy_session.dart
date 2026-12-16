/// Represents a chat session / conversation thread inside Focusy AI.
class FocusySession {
  final String id;
  final String title;
  final DateTime createdAt;
  final DateTime updatedAt;
  final int messageCount;
  final String? lastSnippet;
  final bool isDeleted;

  const FocusySession({
    required this.id,
    required this.title,
    required this.createdAt,
    required this.updatedAt,
    this.messageCount = 0,
    this.lastSnippet,
    this.isDeleted = false,
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'title': title,
      'created_at': createdAt.millisecondsSinceEpoch,
      'updated_at': updatedAt.millisecondsSinceEpoch,
      'message_count': messageCount,
      'last_snippet': lastSnippet,
      'is_deleted': isDeleted ? 1 : 0,
    };
  }

  factory FocusySession.fromMap(Map<String, dynamic> map) {
    return FocusySession(
      id: map['id'] as String,
      title: (map['title'] as String?) ?? 'New Conversation',
      createdAt: DateTime.fromMillisecondsSinceEpoch(map['created_at'] as int),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(map['updated_at'] as int),
      messageCount: (map['message_count'] as int?) ?? 0,
      lastSnippet: map['last_snippet'] as String?,
      isDeleted: (map['is_deleted'] as int? ?? 0) == 1,
    );
  }

  FocusySession copyWith({
    String? id,
    String? title,
    DateTime? createdAt,
    DateTime? updatedAt,
    int? messageCount,
    String? lastSnippet,
    bool? isDeleted,
  }) {
    return FocusySession(
      id: id ?? this.id,
      title: title ?? this.title,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      messageCount: messageCount ?? this.messageCount,
      lastSnippet: lastSnippet ?? this.lastSnippet,
      isDeleted: isDeleted ?? this.isDeleted,
    );
  }
}
