class GroceryItem {
  final String id;
  final String name;
  final String category;
  final double quantity;
  final String unit; // 'kg', 'items', 'litres', 'packs', 'cans'
  final double estimatedPrice;
  final double actualPrice;
  final bool isBought;
  final String storeTag;
  final String photoHash;
  final String notes;
  final DateTime createdAt;
  final DateTime updatedAt;
  final bool isDeleted;

  GroceryItem({
    required this.id,
    required this.name,
    required this.category,
    this.quantity = 1.0,
    this.unit = 'items',
    this.estimatedPrice = 0.0,
    this.actualPrice = 0.0,
    this.isBought = false,
    this.storeTag = '',
    this.photoHash = '',
    this.notes = '',
    required this.createdAt,
    required this.updatedAt,
    this.isDeleted = false,
  });

  double get effectiveCost => isBought ? actualPrice : estimatedPrice;

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'name': name,
      'category': category,
      'quantity': quantity,
      'unit': unit,
      'estimated_price': estimatedPrice,
      'actual_price': actualPrice,
      'is_bought': isBought ? 1 : 0,
      'store_tag': storeTag,
      'photo_hash': photoHash,
      'notes': notes,
      'created_at': createdAt.millisecondsSinceEpoch,
      'updated_at': updatedAt.millisecondsSinceEpoch,
      'is_deleted': isDeleted ? 1 : 0,
    };
  }

  factory GroceryItem.fromMap(Map<String, dynamic> map) {
    return GroceryItem(
      id: map['id'] as String,
      name: map['name'] as String? ?? 'Untitled Grocery Item',
      category: map['category'] as String? ?? 'Other Groceries',
      quantity: (map['quantity'] as num?)?.toDouble() ?? 1.0,
      unit: map['unit'] as String? ?? 'items',
      estimatedPrice: (map['estimated_price'] as num?)?.toDouble() ?? 0.0,
      actualPrice: (map['actual_price'] as num?)?.toDouble() ?? 0.0,
      isBought: (map['is_bought'] as int? ?? 0) == 1,
      storeTag: map['store_tag'] as String? ?? '',
      photoHash: map['photo_hash'] as String? ?? '',
      notes: map['notes'] as String? ?? '',
      createdAt: DateTime.fromMillisecondsSinceEpoch(map['created_at'] as int? ?? DateTime.now().millisecondsSinceEpoch),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(map['updated_at'] as int? ?? DateTime.now().millisecondsSinceEpoch),
      isDeleted: (map['is_deleted'] as int? ?? 0) == 1,
    );
  }

  GroceryItem copyWith({
    String? name,
    String? category,
    double? quantity,
    String? unit,
    double? estimatedPrice,
    double? actualPrice,
    bool? isBought,
    String? storeTag,
    String? photoHash,
    String? notes,
    DateTime? updatedAt,
    bool? isDeleted,
  }) {
    return GroceryItem(
      id: id,
      name: name ?? this.name,
      category: category ?? this.category,
      quantity: quantity ?? this.quantity,
      unit: unit ?? this.unit,
      estimatedPrice: estimatedPrice ?? this.estimatedPrice,
      actualPrice: actualPrice ?? this.actualPrice,
      isBought: isBought ?? this.isBought,
      storeTag: storeTag ?? this.storeTag,
      photoHash: photoHash ?? this.photoHash,
      notes: notes ?? this.notes,
      createdAt: createdAt,
      updatedAt: updatedAt ?? DateTime.now(),
      isDeleted: isDeleted ?? this.isDeleted,
    );
  }
}
