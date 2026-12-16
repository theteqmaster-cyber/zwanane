class StudyLog {
  final String id;
  final String documentId;
  final String docTitle;
  final String courseCode;
  final DateTime timestamp;
  final String sessionType; // 'day' (06:00 - 18:00), 'night' (18:00 - 06:00), or 'focus_room'
  final DateTime createdAt;
  final bool isDeleted;

  static const String focusRoomSessionType = 'focus_room';

  StudyLog({
    required this.id,
    required this.documentId,
    required this.docTitle,
    required this.courseCode,
    required this.timestamp,
    required this.sessionType,
    required this.createdAt,
    this.isDeleted = false,
  });

  bool get isDayStudy => sessionType == 'day';
  bool get isNightStudy => sessionType == 'night';
  bool get isFocusRoomOpen => sessionType == focusRoomSessionType;

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'document_id': documentId,
      'doc_title': docTitle,
      'course_code': courseCode.trim().toUpperCase(),
      'timestamp': timestamp.millisecondsSinceEpoch,
      'session_type': sessionType,
      'created_at': createdAt.millisecondsSinceEpoch,
      'is_deleted': isDeleted ? 1 : 0,
    };
  }

  factory StudyLog.fromMap(Map<String, dynamic> map) {
    return StudyLog(
      id: map['id'] as String,
      documentId: map['document_id'] as String? ?? '',
      docTitle: map['doc_title'] as String? ?? 'Document',
      courseCode: map['course_code'] as String? ?? 'GENERAL',
      timestamp: DateTime.fromMillisecondsSinceEpoch(
        map['timestamp'] as int? ?? DateTime.now().millisecondsSinceEpoch,
      ),
      sessionType: map['session_type'] as String? ?? 'day',
      createdAt: DateTime.fromMillisecondsSinceEpoch(
        map['created_at'] as int? ?? DateTime.now().millisecondsSinceEpoch,
      ),
      isDeleted: (map['is_deleted'] as int? ?? 0) == 1,
    );
  }
}
