/// Dual-track Zwanane App Review & Bug Feedback model (mSpot-style, offline + P2P synced).
class AppReviewModel {
  final String id;

  /// `'like'` (experience / what user liked) or `'bug'` (issue / bug severity).
  final String feedbackType;

  /// 1–5 stars (satisfaction for `'like'`, severity/impact for `'bug'`).
  final int rating;

  /// Area/module chip, e.g., `'Focus Room'`, `'Uplite'`, `'Qprint'`, `'Focusy AI'`.
  final String area;

  final String message;
  final String appVersion;
  final String deviceName;
  final String platform;
  final DateTime createdAt;
  final DateTime updatedAt;
  final bool isDeleted;

  const AppReviewModel({
    required this.id,
    required this.feedbackType,
    required this.rating,
    required this.area,
    required this.message,
    required this.appVersion,
    required this.deviceName,
    required this.platform,
    required this.createdAt,
    required this.updatedAt,
    this.isDeleted = false,
  });

  bool get isBug => feedbackType == 'bug';

  static const List<String> areas = [
    'Focus Room',
    'Uplite',
    'Timio',
    'Focusy AI',
    'Notak',
    'Ulwazi',
    'All Courses',
    'Qprint',
    'mReceipt',
    'Lists / Okum',
    'P2P Sync',
    'Overall App',
  ];

  Map<String, dynamic> toMap() => {
        'id': id,
        'feedback_type': feedbackType,
        'rating': rating,
        'area': area,
        'message': message,
        'app_version': appVersion,
        'device_name': deviceName,
        'platform': platform,
        'created_at': createdAt.millisecondsSinceEpoch,
        'updated_at': updatedAt.millisecondsSinceEpoch,
        'is_deleted': isDeleted ? 1 : 0,
      };

  Map<String, dynamic> toExportJson() => {
        'id': id,
        'feedback_type': feedbackType,
        'rating': rating,
        'area': area,
        'message': message,
        'app_version': appVersion,
        'device_name': deviceName,
        'platform': platform,
        'created_at': createdAt.toIso8601String(),
      };

  factory AppReviewModel.fromMap(Map<String, dynamic> map) {
    return AppReviewModel(
      id: map['id'] as String,
      feedbackType: (map['feedback_type'] as String?) == 'bug' ? 'bug' : 'like',
      rating: ((map['rating'] as num?)?.toInt() ?? 5).clamp(1, 5),
      area: (map['area'] as String?) ?? 'Overall App',
      message: (map['message'] as String?) ?? '',
      appVersion: (map['app_version'] as String?) ?? '',
      deviceName: (map['device_name'] as String?) ?? '',
      platform: (map['platform'] as String?) ?? '',
      createdAt: DateTime.fromMillisecondsSinceEpoch(
        (map['created_at'] as num?)?.toInt() ??
            DateTime.now().millisecondsSinceEpoch,
      ),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(
        (map['updated_at'] as num?)?.toInt() ??
            DateTime.now().millisecondsSinceEpoch,
      ),
      isDeleted: (map['is_deleted'] as int? ?? 0) == 1,
    );
  }
}
