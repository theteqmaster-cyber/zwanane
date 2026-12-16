import 'dart:convert';

class NoteModel {
  final String id;
  final String title;
  final String content;
  final String courseCode; // e.g. 'SCS 2201'
  final String topic;
  final String lecturer;
  final List<String> tags;
  final DateTime createdAt;
  final DateTime updatedAt;
  final bool isDeleted;

  NoteModel({
    required this.id,
    required this.title,
    required this.content,
    this.courseCode = '',
    this.topic = '',
    this.lecturer = '',
    this.tags = const [],
    required this.createdAt,
    required this.updatedAt,
    this.isDeleted = false,
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'title': title,
      'content': content,
      'course_code': courseCode,
      'topic': topic,
      'lecturer': lecturer,
      'tags': jsonEncode(tags),
      'created_at': createdAt.millisecondsSinceEpoch,
      'updated_at': updatedAt.millisecondsSinceEpoch,
      'is_deleted': isDeleted ? 1 : 0,
    };
  }

  factory NoteModel.fromMap(Map<String, dynamic> map) {
    List<String> parsedTags = [];
    if (map['tags'] != null) {
      if (map['tags'] is String) {
        try {
          parsedTags = List<String>.from(jsonDecode(map['tags'] as String));
        } catch (_) {}
      } else if (map['tags'] is List) {
        parsedTags = List<String>.from(map['tags'] as List);
      }
    }

    return NoteModel(
      id: map['id'] as String,
      title: map['title'] as String? ?? '',
      content: map['content'] as String? ?? '',
      courseCode: map['course_code'] as String? ?? '',
      topic: map['topic'] as String? ?? '',
      lecturer: map['lecturer'] as String? ?? '',
      tags: parsedTags,
      createdAt: DateTime.fromMillisecondsSinceEpoch(map['created_at'] as int? ?? DateTime.now().millisecondsSinceEpoch),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(map['updated_at'] as int? ?? DateTime.now().millisecondsSinceEpoch),
      isDeleted: (map['is_deleted'] as int? ?? 0) == 1,
    );
  }

  NoteModel copyWith({
    String? title,
    String? content,
    String? courseCode,
    String? topic,
    String? lecturer,
    List<String>? tags,
    DateTime? updatedAt,
    bool? isDeleted,
  }) {
    return NoteModel(
      id: id,
      title: title ?? this.title,
      content: content ?? this.content,
      courseCode: courseCode ?? this.courseCode,
      topic: topic ?? this.topic,
      lecturer: lecturer ?? this.lecturer,
      tags: tags ?? this.tags,
      createdAt: createdAt,
      updatedAt: updatedAt ?? DateTime.now(),
      isDeleted: isDeleted ?? this.isDeleted,
    );
  }
}
