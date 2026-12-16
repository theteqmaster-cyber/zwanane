class FocusTask {
  final String id;
  String title;
  String status; // 'in_progress', 'completed'
  int satisfactionPercent; // 0 to 100
  String docContent;
  final DateTime createdAt;
  DateTime updatedAt;
  final bool isDeleted;

  FocusTask({
    required this.id,
    required this.title,
    this.status = 'in_progress',
    this.satisfactionPercent = 80,
    this.docContent = '',
    required this.createdAt,
    required this.updatedAt,
    this.isDeleted = false,
  });

  bool get isCompleted => status == 'completed';

  static const String gnrePicsPrefix = 'gnre_pics:';
  static const int maxGnreImages = 4;

  List<String> get gnreImageHashes {
    final raw = docContent.trim();
    if (!raw.startsWith(gnrePicsPrefix)) return const [];
    final payload = raw.substring(gnrePicsPrefix.length).trim();
    if (payload.isEmpty) return const [];
    return payload
        .split(',')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .take(maxGnreImages)
        .toList();
  }

  static String encodeGnreImageHashes(List<String> hashes) {
    final clean = hashes
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .take(maxGnreImages)
        .toList();
    if (clean.isEmpty) return '';
    return '$gnrePicsPrefix${clean.join(',')}';
  }

  int get wordCount {
    if (docContent.trim().isEmpty) return 0;
    return docContent.trim().split(RegExp(r'\s+')).length;
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'title': title,
      'status': status,
      'satisfaction_percent': satisfactionPercent,
      'doc_content': docContent,
      'created_at': createdAt.millisecondsSinceEpoch,
      'updated_at': updatedAt.millisecondsSinceEpoch,
      'is_deleted': isDeleted ? 1 : 0,
    };
  }

  factory FocusTask.fromMap(Map<String, dynamic> map) {
    return FocusTask(
      id: map['id'] as String,
      title: map['title'] as String? ?? 'Untitled Task',
      status: map['status'] as String? ?? 'in_progress',
      satisfactionPercent: (map['satisfaction_percent'] as int?) ?? 80,
      docContent: map['doc_content'] as String? ?? '',
      createdAt: DateTime.fromMillisecondsSinceEpoch(map['created_at'] as int? ?? DateTime.now().millisecondsSinceEpoch),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(map['updated_at'] as int? ?? DateTime.now().millisecondsSinceEpoch),
      isDeleted: (map['is_deleted'] as int? ?? 0) == 1,
    );
  }
}

class FocusLog {
  final String id;
  final String taskId;
  final DateTime timestamp;
  final String message;

  FocusLog({
    required this.id,
    required this.taskId,
    required this.timestamp,
    required this.message,
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'task_id': taskId,
      'timestamp': timestamp.millisecondsSinceEpoch,
      'message': message,
    };
  }

  factory FocusLog.fromMap(Map<String, dynamic> map) {
    return FocusLog(
      id: map['id'] as String,
      taskId: map['task_id'] as String? ?? '',
      timestamp: DateTime.fromMillisecondsSinceEpoch(map['timestamp'] as int? ?? DateTime.now().millisecondsSinceEpoch),
      message: map['message'] as String? ?? '',
    );
  }
}
