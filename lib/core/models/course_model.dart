class CourseModel {
  final String id;
  final String code; // e.g. 'SCS 2203' or 'TEXPO 26'
  final String name; // e.g. 'Adv. Math Structures'
  final int colorValue;
  final bool isActive;
  final DateTime createdAt;
  DateTime updatedAt;
  final bool isDeleted;

  CourseModel({
    required this.id,
    required this.code,
    required this.name,
    this.colorValue = 0xFF6366F1,
    this.isActive = true,
    required this.createdAt,
    required this.updatedAt,
    this.isDeleted = false,
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'code': code.trim().toUpperCase(),
      'name': name.trim(),
      'color_value': colorValue,
      'is_active': isActive ? 1 : 0,
      'created_at': createdAt.millisecondsSinceEpoch,
      'updated_at': updatedAt.millisecondsSinceEpoch,
      'is_deleted': isDeleted ? 1 : 0,
    };
  }

  factory CourseModel.fromMap(Map<String, dynamic> map) {
    return CourseModel(
      id: map['id'] as String,
      code: map['code'] as String? ?? '',
      name: map['name'] as String? ?? '',
      colorValue: map['color_value'] as int? ?? 0xFF6366F1,
      isActive: (map['is_active'] as int? ?? 1) == 1,
      createdAt: DateTime.fromMillisecondsSinceEpoch(map['created_at'] as int? ?? DateTime.now().millisecondsSinceEpoch),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(map['updated_at'] as int? ?? DateTime.now().millisecondsSinceEpoch),
      isDeleted: (map['is_deleted'] as int? ?? 0) == 1,
    );
  }

  CourseModel copyWith({
    String? code,
    String? name,
    int? colorValue,
    bool? isActive,
    DateTime? updatedAt,
    bool? isDeleted,
  }) {
    return CourseModel(
      id: id,
      code: code ?? this.code,
      name: name ?? this.name,
      colorValue: colorValue ?? this.colorValue,
      isActive: isActive ?? this.isActive,
      createdAt: createdAt,
      updatedAt: updatedAt ?? DateTime.now(),
      isDeleted: isDeleted ?? this.isDeleted,
    );
  }
}

