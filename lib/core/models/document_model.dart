class DocumentModel {
  final String id;
  final String title;
  final String fileName;
  final int fileSize;
  final String mimeType;
  final String fileHash; // SHA-256 for CAS
  final String courseCode;
  final String topic;
  final String category; // 'textbook', 'slides', 'past_paper', 'notes', 'video', 'image', 'other'
  final bool isDownloaded;
  final DateTime createdAt;
  final DateTime updatedAt;
  final bool isDeleted;

  DocumentModel({
    required this.id,
    required this.title,
    required this.fileName,
    required this.fileSize,
    required this.mimeType,
    required this.fileHash,
    this.courseCode = '',
    this.topic = '',
    this.category = 'other',
    this.isDownloaded = false,
    required this.createdAt,
    required this.updatedAt,
    this.isDeleted = false,
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'title': title,
      'file_name': fileName,
      'file_size': fileSize,
      'mime_type': mimeType,
      'file_hash': fileHash,
      'course_code': courseCode,
      'topic': topic,
      'category': category,
      'is_downloaded': isDownloaded ? 1 : 0,
      'created_at': createdAt.millisecondsSinceEpoch,
      'updated_at': updatedAt.millisecondsSinceEpoch,
      'is_deleted': isDeleted ? 1 : 0,
    };
  }

  factory DocumentModel.fromMap(Map<String, dynamic> map) {
    return DocumentModel(
      id: map['id'] as String,
      title: map['title'] as String? ?? '',
      fileName: map['file_name'] as String? ?? '',
      fileSize: map['file_size'] as int? ?? 0,
      mimeType: map['mime_type'] as String? ?? 'application/octet-stream',
      fileHash: map['file_hash'] as String? ?? '',
      courseCode: map['course_code'] as String? ?? '',
      topic: map['topic'] as String? ?? '',
      category: map['category'] as String? ?? 'other',
      isDownloaded: (map['is_downloaded'] as int? ?? 0) == 1,
      createdAt: DateTime.fromMillisecondsSinceEpoch(map['created_at'] as int? ?? DateTime.now().millisecondsSinceEpoch),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(map['updated_at'] as int? ?? DateTime.now().millisecondsSinceEpoch),
      isDeleted: (map['is_deleted'] as int? ?? 0) == 1,
    );
  }

  DocumentModel copyWith({
    String? title,
    String? fileName,
    int? fileSize,
    String? mimeType,
    String? fileHash,
    String? courseCode,
    String? topic,
    String? category,
    bool? isDownloaded,
    DateTime? updatedAt,
    bool? isDeleted,
  }) {
    return DocumentModel(
      id: id,
      title: title ?? this.title,
      fileName: fileName ?? this.fileName,
      fileSize: fileSize ?? this.fileSize,
      mimeType: mimeType ?? this.mimeType,
      fileHash: fileHash ?? this.fileHash,
      courseCode: courseCode ?? this.courseCode,
      topic: topic ?? this.topic,
      category: category ?? this.category,
      isDownloaded: isDownloaded ?? this.isDownloaded,
      createdAt: createdAt,
      updatedAt: updatedAt ?? DateTime.now(),
      isDeleted: isDeleted ?? this.isDeleted,
    );
  }
}
