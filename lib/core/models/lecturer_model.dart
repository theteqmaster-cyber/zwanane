class LecturerModel {
  final String id;
  final String courseId;
  final String name;
  final String officeOrEmail;
  final DateTime createdAt;
  final DateTime updatedAt;
  final bool isDeleted;

  LecturerModel({
    required this.id,
    required this.courseId,
    required this.name,
    this.officeOrEmail = '',
    required this.createdAt,
    required this.updatedAt,
    this.isDeleted = false,
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'course_id': courseId,
      'name': name.trim(),
      'office_or_email': officeOrEmail.trim(),
      'created_at': createdAt.millisecondsSinceEpoch,
      'updated_at': updatedAt.millisecondsSinceEpoch,
      'is_deleted': isDeleted ? 1 : 0,
    };
  }

  factory LecturerModel.fromMap(Map<String, dynamic> map) {
    return LecturerModel(
      id: map['id'] as String,
      courseId: map['course_id'] as String? ?? '',
      name: map['name'] as String? ?? '',
      officeOrEmail: map['office_or_email'] as String? ?? '',
      createdAt: DateTime.fromMillisecondsSinceEpoch(map['created_at'] as int? ?? DateTime.now().millisecondsSinceEpoch),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(map['updated_at'] as int? ?? DateTime.now().millisecondsSinceEpoch),
      isDeleted: (map['is_deleted'] as int? ?? 0) == 1,
    );
  }

  LecturerModel copyWith({
    String? courseId,
    String? name,
    String? officeOrEmail,
    DateTime? updatedAt,
    bool? isDeleted,
  }) {
    return LecturerModel(
      id: id,
      courseId: courseId ?? this.courseId,
      name: name ?? this.name,
      officeOrEmail: officeOrEmail ?? this.officeOrEmail,
      createdAt: createdAt,
      updatedAt: updatedAt ?? DateTime.now(),
      isDeleted: isDeleted ?? this.isDeleted,
    );
  }
}
