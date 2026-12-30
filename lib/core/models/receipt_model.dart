import '../utils/safe_parsers.dart';

/// Persistent physical receipt snapshot & spend record backed by CAS blob storage.
class ReceiptModel {
  final String id;
  final String title;
  final String merchant;
  final String groupName;
  final double totalAmount;
  final String currency;
  final String blobHash;
  final String mimeType;
  final String notes;
  final DateTime purchasedAt;
  final DateTime createdAt;
  final DateTime updatedAt;
  final bool isDeleted;

  static const List<String> defaultGroups = [
    'General',
    'Groceries',
    'Warranties',
    'Hardware',
    'Campus',
    'Medical',
  ];

  const ReceiptModel({
    required this.id,
    required this.title,
    this.merchant = '',
    this.groupName = 'General',
    this.totalAmount = 0.0,
    this.currency = 'R',
    required this.blobHash,
    this.mimeType = 'image/jpeg',
    this.notes = '',
    required this.purchasedAt,
    required this.createdAt,
    required this.updatedAt,
    this.isDeleted = false,
  });

  bool get isPdf =>
      mimeType.toLowerCase().contains('pdf');

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'title': title,
      'merchant': merchant,
      'group_name': groupName,
      'total_amount': totalAmount,
      'currency': currency,
      'blob_hash': blobHash,
      'mime_type': mimeType,
      'notes': notes,
      'purchased_at': purchasedAt.millisecondsSinceEpoch,
      'created_at': createdAt.millisecondsSinceEpoch,
      'updated_at': updatedAt.millisecondsSinceEpoch,
      'is_deleted': isDeleted ? 1 : 0,
    };
  }

  factory ReceiptModel.fromMap(Map<String, dynamic> map) {
    final rawGroup = SafeParsers.parseString(map['group_name']).trim();
    final rawCurrency = SafeParsers.parseString(map['currency']).trim();
    return ReceiptModel(
      id: SafeParsers.parseString(map['id']),
      title: SafeParsers.parseString(map['title'], fallback: 'Receipt'),
      merchant: SafeParsers.parseString(map['merchant']),
      groupName: rawGroup.isNotEmpty ? rawGroup : 'General',
      totalAmount: SafeParsers.parseDouble(map['total_amount']),
      currency: rawCurrency.isNotEmpty ? rawCurrency : 'R',
      blobHash: SafeParsers.parseString(map['blob_hash']),
      mimeType: SafeParsers.parseString(map['mime_type'], fallback: 'image/jpeg'),
      notes: SafeParsers.parseString(map['notes']),
      purchasedAt: SafeParsers.parseDateTime(map['purchased_at']),
      createdAt: SafeParsers.parseDateTime(map['created_at']),
      updatedAt: SafeParsers.parseDateTime(map['updated_at']),
      isDeleted: SafeParsers.parseBool(map['is_deleted']),
    );
  }

  ReceiptModel copyWith({
    String? title,
    String? merchant,
    String? groupName,
    double? totalAmount,
    String? currency,
    String? blobHash,
    String? mimeType,
    String? notes,
    DateTime? purchasedAt,
    DateTime? updatedAt,
    bool? isDeleted,
  }) {
    return ReceiptModel(
      id: id,
      title: title ?? this.title,
      merchant: merchant ?? this.merchant,
      groupName: groupName ?? this.groupName,
      totalAmount: totalAmount ?? this.totalAmount,
      currency: currency ?? this.currency,
      blobHash: blobHash ?? this.blobHash,
      mimeType: mimeType ?? this.mimeType,
      notes: notes ?? this.notes,
      purchasedAt: purchasedAt ?? this.purchasedAt,
      createdAt: createdAt,
      updatedAt: updatedAt ?? DateTime.now(),
      isDeleted: isDeleted ?? this.isDeleted,
    );
  }
}

