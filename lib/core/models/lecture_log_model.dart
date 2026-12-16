class LectureLog {
  final String id;
  final String courseCode;
  String topic;
  String description;
  String venue;
  String lecturerName;
  DateTime lectureDate;
  final DateTime createdAt;
  DateTime updatedAt;
  final bool isDeleted;

  LectureLog({
    required this.id,
    required this.courseCode,
    required this.topic,
    this.description = '',
    this.venue = '',
    this.lecturerName = '',
    required this.lectureDate,
    required this.createdAt,
    required this.updatedAt,
    this.isDeleted = false,
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'course_code': courseCode.trim().toUpperCase(),
      'topic': topic.trim(),
      'description': description.trim(),
      'venue': venue.trim(),
      'lecturer_name': lecturerName.trim(),
      'lecture_date': lectureDate.millisecondsSinceEpoch,
      'created_at': createdAt.millisecondsSinceEpoch,
      'updated_at': updatedAt.millisecondsSinceEpoch,
      'is_deleted': isDeleted ? 1 : 0,
    };
  }

  factory LectureLog.fromMap(Map<String, dynamic> map) {
    return LectureLog(
      id: map['id'] as String,
      courseCode: map['course_code'] as String? ?? '',
      topic: map['topic'] as String? ?? 'Untitled Lecture',
      description: map['description'] as String? ?? '',
      venue: map['venue'] as String? ?? '',
      lecturerName: map['lecturer_name'] as String? ?? '',
      lectureDate: DateTime.fromMillisecondsSinceEpoch(
        map['lecture_date'] as int? ?? DateTime.now().millisecondsSinceEpoch,
      ),
      createdAt: DateTime.fromMillisecondsSinceEpoch(
        map['created_at'] as int? ?? DateTime.now().millisecondsSinceEpoch,
      ),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(
        map['updated_at'] as int? ?? DateTime.now().millisecondsSinceEpoch,
      ),
      isDeleted: (map['is_deleted'] as int? ?? 0) == 1,
    );
  }

  LectureLog copyWith({
    String? courseCode,
    String? topic,
    String? description,
    String? venue,
    String? lecturerName,
    DateTime? lectureDate,
    DateTime? updatedAt,
    bool? isDeleted,
  }) {
    return LectureLog(
      id: id,
      courseCode: courseCode ?? this.courseCode,
      topic: topic ?? this.topic,
      description: description ?? this.description,
      venue: venue ?? this.venue,
      lecturerName: lecturerName ?? this.lecturerName,
      lectureDate: lectureDate ?? this.lectureDate,
      createdAt: createdAt,
      updatedAt: updatedAt ?? DateTime.now(),
      isDeleted: isDeleted ?? this.isDeleted,
    );
  }
}
