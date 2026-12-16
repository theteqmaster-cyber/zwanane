class MonthlyBuyItem {
  final String id;
  final String monthKey; // e.g. '2026-10'
  final String name;
  final double estimatedPrice;
  bool isBought;
  DateTime? boughtDate;
  final String notes;
  final DateTime createdAt;
  final DateTime updatedAt;
  final bool isDeleted;

  MonthlyBuyItem({
    required this.id,
    required this.monthKey,
    required this.name,
    this.estimatedPrice = 0.0,
    this.isBought = false,
    this.boughtDate,
    this.notes = '',
    required this.createdAt,
    required this.updatedAt,
    this.isDeleted = false,
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'month_key': monthKey,
      'name': name,
      'estimated_price': estimatedPrice,
      'is_bought': isBought ? 1 : 0,
      'bought_date': boughtDate?.millisecondsSinceEpoch,
      'notes': notes,
      'created_at': createdAt.millisecondsSinceEpoch,
      'updated_at': updatedAt.millisecondsSinceEpoch,
      'is_deleted': isDeleted ? 1 : 0,
    };
  }

  factory MonthlyBuyItem.fromMap(Map<String, dynamic> map) {
    return MonthlyBuyItem(
      id: map['id'] as String,
      monthKey: map['month_key'] as String? ?? '',
      name: map['name'] as String? ?? 'Item',
      estimatedPrice: (map['estimated_price'] as num?)?.toDouble() ?? 0.0,
      isBought: (map['is_bought'] as int? ?? 0) == 1,
      boughtDate: map['bought_date'] != null ? DateTime.fromMillisecondsSinceEpoch(map['bought_date'] as int) : null,
      notes: map['notes'] as String? ?? '',
      createdAt: DateTime.fromMillisecondsSinceEpoch(map['created_at'] as int? ?? DateTime.now().millisecondsSinceEpoch),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(map['updated_at'] as int? ?? DateTime.now().millisecondsSinceEpoch),
      isDeleted: (map['is_deleted'] as int? ?? 0) == 1,
    );
  }

  MonthlyBuyItem copyWithMonth(String newMonthKey) {
    return MonthlyBuyItem(
      id: id,
      monthKey: newMonthKey,
      name: name,
      estimatedPrice: estimatedPrice,
      isBought: isBought,
      boughtDate: boughtDate,
      notes: notes,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
      isDeleted: false,
    );
  }
}
