class WardrobeItem {
  final String id;
  final String name;
  final String category;
  final double price;
  final DateTime purchaseDate;
  final String storeOrBrand;
  final String photoHash;
  final int wearCount;
  final String condition; // 'new', 'good', 'worn', 'donated'
  final String notes;
  final DateTime createdAt;
  final DateTime updatedAt;
  final bool isDeleted;

  WardrobeItem({
    required this.id,
    required this.name,
    required this.category,
    required this.price,
    required this.purchaseDate,
    this.storeOrBrand = '',
    this.photoHash = '',
    this.wearCount = 0,
    this.condition = 'new',
    this.notes = '',
    required this.createdAt,
    required this.updatedAt,
    this.isDeleted = false,
  });

  /// Cost Per Wear calculation: how much each wear has cost so far
  double get costPerWear {
    if (wearCount <= 0) return price;
    return price / wearCount;
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'name': name,
      'category': category,
      'price': price,
      'purchase_date': purchaseDate.millisecondsSinceEpoch,
      'store_or_brand': storeOrBrand,
      'photo_hash': photoHash,
      'wear_count': wearCount,
      'condition': condition,
      'notes': notes,
      'created_at': createdAt.millisecondsSinceEpoch,
      'updated_at': updatedAt.millisecondsSinceEpoch,
      'is_deleted': isDeleted ? 1 : 0,
    };
  }

  factory WardrobeItem.fromMap(Map<String, dynamic> map) {
    return WardrobeItem(
      id: map['id'] as String,
      name: map['name'] as String? ?? 'Untitled Clothing Item',
      category: map['category'] as String? ?? 'Other Clothing',
      price: (map['price'] as num?)?.toDouble() ?? 0.0,
      purchaseDate: DateTime.fromMillisecondsSinceEpoch(map['purchase_date'] as int? ?? DateTime.now().millisecondsSinceEpoch),
      storeOrBrand: map['store_or_brand'] as String? ?? '',
      photoHash: map['photo_hash'] as String? ?? '',
      wearCount: map['wear_count'] as int? ?? 0,
      condition: map['condition'] as String? ?? 'new',
      notes: map['notes'] as String? ?? '',
      createdAt: DateTime.fromMillisecondsSinceEpoch(map['created_at'] as int? ?? DateTime.now().millisecondsSinceEpoch),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(map['updated_at'] as int? ?? DateTime.now().millisecondsSinceEpoch),
      isDeleted: (map['is_deleted'] as int? ?? 0) == 1,
    );
  }

  WardrobeItem copyWith({
    String? name,
    String? category,
    double? price,
    DateTime? purchaseDate,
    String? storeOrBrand,
    String? photoHash,
    int? wearCount,
    String? condition,
    String? notes,
    DateTime? updatedAt,
    bool? isDeleted,
  }) {
    return WardrobeItem(
      id: id,
      name: name ?? this.name,
      category: category ?? this.category,
      price: price ?? this.price,
      purchaseDate: purchaseDate ?? this.purchaseDate,
      storeOrBrand: storeOrBrand ?? this.storeOrBrand,
      photoHash: photoHash ?? this.photoHash,
      wearCount: wearCount ?? this.wearCount,
      condition: condition ?? this.condition,
      notes: notes ?? this.notes,
      createdAt: createdAt,
      updatedAt: updatedAt ?? DateTime.now(),
      isDeleted: isDeleted ?? this.isDeleted,
    );
  }
}
