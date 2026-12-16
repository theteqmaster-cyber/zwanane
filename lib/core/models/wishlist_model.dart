class WishlistItem {
  final String id;
  final String name;
  final double targetPrice;
  final double savedAmount;
  final String category;
  final String priority; // 'Essential Need', 'Productivity / Career', 'Desire / Want', 'Luxury Goal'
  final DateTime? targetDate;
  final String photoHash;
  final String urlOrStore;
  final DateTime coolOffStart;
  final String status; // 'planning', 'ready_to_buy', 'purchased', 'abandoned'
  final String notes;
  final DateTime createdAt;
  final DateTime updatedAt;
  final bool isDeleted;

  WishlistItem({
    required this.id,
    required this.name,
    required this.targetPrice,
    this.savedAmount = 0.0,
    this.category = 'General',
    this.priority = 'Desire / Want',
    this.targetDate,
    this.photoHash = '',
    this.urlOrStore = '',
    required this.coolOffStart,
    this.status = 'planning',
    this.notes = '',
    required this.createdAt,
    required this.updatedAt,
    this.isDeleted = false,
  });

  /// Days remaining in the 30-day impulse cool-off period
  int get coolOffDaysRemaining {
    final daysPassed = DateTime.now().difference(coolOffStart).inDays;
    final remaining = 30 - daysPassed;
    return remaining > 0 ? remaining : 0;
  }

  bool get isCoolOffPassed => coolOffDaysRemaining == 0;

  double get savingsProgress {
    if (targetPrice <= 0) return 1.0;
    final progress = savedAmount / targetPrice;
    return progress.clamp(0.0, 1.0);
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'name': name,
      'target_price': targetPrice,
      'saved_amount': savedAmount,
      'category': category,
      'priority': priority,
      'target_date': targetDate?.millisecondsSinceEpoch,
      'photo_hash': photoHash,
      'url_or_store': urlOrStore,
      'cool_off_start': coolOffStart.millisecondsSinceEpoch,
      'status': status,
      'notes': notes,
      'created_at': createdAt.millisecondsSinceEpoch,
      'updated_at': updatedAt.millisecondsSinceEpoch,
      'is_deleted': isDeleted ? 1 : 0,
    };
  }

  factory WishlistItem.fromMap(Map<String, dynamic> map) {
    return WishlistItem(
      id: map['id'] as String,
      name: map['name'] as String? ?? 'Untitled Target',
      targetPrice: (map['target_price'] as num?)?.toDouble() ?? 0.0,
      savedAmount: (map['saved_amount'] as num?)?.toDouble() ?? 0.0,
      category: map['category'] as String? ?? 'General',
      priority: map['priority'] as String? ?? 'Desire / Want',
      targetDate: map['target_date'] != null
          ? DateTime.fromMillisecondsSinceEpoch(map['target_date'] as int)
          : null,
      photoHash: map['photo_hash'] as String? ?? '',
      urlOrStore: map['url_or_store'] as String? ?? '',
      coolOffStart: DateTime.fromMillisecondsSinceEpoch(map['cool_off_start'] as int? ?? DateTime.now().millisecondsSinceEpoch),
      status: map['status'] as String? ?? 'planning',
      notes: map['notes'] as String? ?? '',
      createdAt: DateTime.fromMillisecondsSinceEpoch(map['created_at'] as int? ?? DateTime.now().millisecondsSinceEpoch),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(map['updated_at'] as int? ?? DateTime.now().millisecondsSinceEpoch),
      isDeleted: (map['is_deleted'] as int? ?? 0) == 1,
    );
  }

  WishlistItem copyWith({
    String? name,
    double? targetPrice,
    double? savedAmount,
    String? category,
    String? priority,
    DateTime? targetDate,
    String? photoHash,
    String? urlOrStore,
    DateTime? coolOffStart,
    String? status,
    String? notes,
    DateTime? updatedAt,
    bool? isDeleted,
  }) {
    return WishlistItem(
      id: id,
      name: name ?? this.name,
      targetPrice: targetPrice ?? this.targetPrice,
      savedAmount: savedAmount ?? this.savedAmount,
      category: category ?? this.category,
      priority: priority ?? this.priority,
      targetDate: targetDate ?? this.targetDate,
      photoHash: photoHash ?? this.photoHash,
      urlOrStore: urlOrStore ?? this.urlOrStore,
      coolOffStart: coolOffStart ?? this.coolOffStart,
      status: status ?? this.status,
      notes: notes ?? this.notes,
      createdAt: createdAt,
      updatedAt: updatedAt ?? DateTime.now(),
      isDeleted: isDeleted ?? this.isDeleted,
    );
  }
}
