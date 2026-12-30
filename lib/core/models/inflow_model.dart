import '../utils/safe_parsers.dart';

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
      id: SafeParsers.parseString(map['id']),
      title: SafeParsers.parseString(map['title'], fallback: 'Untitled Inflow'),
      amount: SafeParsers.parseDouble(map['amount']),
      category: SafeParsers.parseString(map['category'], fallback: 'Other Inflow'),
      source: SafeParsers.parseString(map['source']),
      paymentMethod: SafeParsers.parseString(map['payment_method'], fallback: 'Bank Transfer'),
      notes: SafeParsers.parseString(map['notes']),
      receiptHash: SafeParsers.parseString(map['receipt_hash']),
      date: SafeParsers.parseDateTime(map['date']),
      createdAt: SafeParsers.parseDateTime(map['created_at']),
      updatedAt: SafeParsers.parseDateTime(map['updated_at']),
      isDeleted: SafeParsers.parseBool(map['is_deleted']),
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
