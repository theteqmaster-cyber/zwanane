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
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    return ReceiptModel(
      id: map['id'] as String,
      title: map['title'] as String? ?? 'Receipt',
      merchant: map['merchant'] as String? ?? '',
      groupName: (map['group_name'] as String?)?.trim().isNotEmpty == true
          ? (map['group_name'] as String).trim()
          : 'General',
      totalAmount: (map['total_amount'] as num?)?.toDouble() ?? 0.0,
      currency: (map['currency'] as String?)?.trim().isNotEmpty == true
          ? (map['currency'] as String).trim()
          : 'R',
      blobHash: map['blob_hash'] as String? ?? '',
      mimeType: map['mime_type'] as String? ?? 'image/jpeg',
      notes: map['notes'] as String? ?? '',
      purchasedAt: DateTime.fromMillisecondsSinceEpoch(
        map['purchased_at'] as int? ?? nowMs,
      ),
      createdAt: DateTime.fromMillisecondsSinceEpoch(
        map['created_at'] as int? ?? nowMs,
      ),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(
        map['updated_at'] as int? ?? nowMs,
      ),
      isDeleted: (map['is_deleted'] as int? ?? 0) == 1,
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

