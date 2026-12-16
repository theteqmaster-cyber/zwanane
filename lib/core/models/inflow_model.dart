class InflowItem {
  final String id;
  final String title;
  final double amount;
  final String category;
  final String source;
  final String paymentMethod;
  final String notes;
  final String receiptHash;
  final DateTime date;
  final DateTime createdAt;
  final DateTime updatedAt;
  final bool isDeleted;

  InflowItem({
    required this.id,
    required this.title,
    required this.amount,
    required this.category,
    this.source = '',
    this.paymentMethod = 'Bank Transfer',
    this.notes = '',
    this.receiptHash = '',
    required this.date,
    required this.createdAt,
    required this.updatedAt,
    this.isDeleted = false,
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'title': title,
      'amount': amount,
      'category': category,
      'source': source,
      'payment_method': paymentMethod,
      'notes': notes,
      'receipt_hash': receiptHash,
      'date': date.millisecondsSinceEpoch,
      'created_at': createdAt.millisecondsSinceEpoch,
      'updated_at': updatedAt.millisecondsSinceEpoch,
      'is_deleted': isDeleted ? 1 : 0,
    };
  }

  factory InflowItem.fromMap(Map<String, dynamic> map) {
    return InflowItem(
      id: map['id'] as String,
      title: map['title'] as String? ?? 'Untitled Inflow',
      amount: (map['amount'] as num?)?.toDouble() ?? 0.0,
      category: map['category'] as String? ?? 'Other Inflow',
      source: map['source'] as String? ?? '',
      paymentMethod: map['payment_method'] as String? ?? 'Bank Transfer',
      notes: map['notes'] as String? ?? '',
      receiptHash: map['receipt_hash'] as String? ?? '',
      date: DateTime.fromMillisecondsSinceEpoch(map['date'] as int? ?? DateTime.now().millisecondsSinceEpoch),
      createdAt: DateTime.fromMillisecondsSinceEpoch(map['created_at'] as int? ?? DateTime.now().millisecondsSinceEpoch),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(map['updated_at'] as int? ?? DateTime.now().millisecondsSinceEpoch),
      isDeleted: (map['is_deleted'] as int? ?? 0) == 1,
    );
  }

  InflowItem copyWith({
    String? title,
    double? amount,
    String? category,
    String? source,
    String? paymentMethod,
    String? notes,
    String? receiptHash,
    DateTime? date,
    DateTime? updatedAt,
    bool? isDeleted,
  }) {
    return InflowItem(
      id: id,
      title: title ?? this.title,
      amount: amount ?? this.amount,
      category: category ?? this.category,
      source: source ?? this.source,
      paymentMethod: paymentMethod ?? this.paymentMethod,
      notes: notes ?? this.notes,
      receiptHash: receiptHash ?? this.receiptHash,
      date: date ?? this.date,
      createdAt: createdAt,
      updatedAt: updatedAt ?? DateTime.now(),
      isDeleted: isDeleted ?? this.isDeleted,
    );
  }
}
