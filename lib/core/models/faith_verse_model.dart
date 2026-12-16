// ──────────────────────────────────────────────
//  Faith Word (FW) Data Model
// ──────────────────────────────────────────────

class FaithVerse {
  final String id;
  final String verseReference; // e.g., "Philippians 4:13"
  final String verseText;      // e.g., "I can do all things through Christ..."
  final String reflection;     // Personal reflection or events of that day
  final String dateKey;        // 'YYYY-MM-DD' for streak tracking
  final DateTime timestamp;
  final DateTime createdAt;
  final DateTime updatedAt;
  final bool isDeleted;

  FaithVerse({
    required this.id,
    required this.verseReference,
    required this.verseText,
    this.reflection = '',
    required this.dateKey,
    required this.timestamp,
    required this.createdAt,
    required this.updatedAt,
    this.isDeleted = false,
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'verse_reference': verseReference,
      'verse_text': verseText,
      'reflection': reflection,
      'date_key': dateKey,
      'timestamp': timestamp.millisecondsSinceEpoch,
      'created_at': createdAt.millisecondsSinceEpoch,
      'updated_at': updatedAt.millisecondsSinceEpoch,
      'is_deleted': isDeleted ? 1 : 0,
    };
  }

  factory FaithVerse.fromMap(Map<String, dynamic> map) {
    return FaithVerse(
      id: map['id'] as String,
      verseReference: map['verse_reference'] as String? ?? '',
      verseText: map['verse_text'] as String? ?? '',
      reflection: map['reflection'] as String? ?? '',
      dateKey: map['date_key'] as String? ?? '',
      timestamp: DateTime.fromMillisecondsSinceEpoch(map['timestamp'] as int? ?? DateTime.now().millisecondsSinceEpoch),
      createdAt: DateTime.fromMillisecondsSinceEpoch(map['created_at'] as int? ?? DateTime.now().millisecondsSinceEpoch),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(map['updated_at'] as int? ?? DateTime.now().millisecondsSinceEpoch),
      isDeleted: (map['is_deleted'] as int? ?? 0) == 1,
    );
  }

  FaithVerse copyWith({
    String? verseReference,
    String? verseText,
    String? reflection,
    String? dateKey,
    DateTime? timestamp,
    DateTime? updatedAt,
    bool? isDeleted,
  }) {
    return FaithVerse(
      id: id,
      verseReference: verseReference ?? this.verseReference,
      verseText: verseText ?? this.verseText,
      reflection: reflection ?? this.reflection,
      dateKey: dateKey ?? this.dateKey,
      timestamp: timestamp ?? this.timestamp,
      createdAt: createdAt,
      updatedAt: updatedAt ?? DateTime.now(),
      isDeleted: isDeleted ?? this.isDeleted,
    );
  }
}
