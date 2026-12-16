class GroceryTrip {
  final String id;
  final String storeName;
  final DateTime date;
  double totalAmount;
  final double budgetLimit;
  bool isCompleted;
  final DateTime createdAt;
  final DateTime updatedAt;
  final bool isDeleted;

  GroceryTrip({
    required this.id,
    required this.storeName,
    required this.date,
    this.totalAmount = 0.0,
    this.budgetLimit = 0.0,
    this.isCompleted = false,
    required this.createdAt,
    required this.updatedAt,
    this.isDeleted = false,
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'store_name': storeName,
      'date': date.millisecondsSinceEpoch,
      'total_amount': totalAmount,
      'budget_limit': budgetLimit,
      'is_completed': isCompleted ? 1 : 0,
      'created_at': createdAt.millisecondsSinceEpoch,
      'updated_at': updatedAt.millisecondsSinceEpoch,
      'is_deleted': isDeleted ? 1 : 0,
    };
  }

  factory GroceryTrip.fromMap(Map<String, dynamic> map) {
    return GroceryTrip(
      id: map['id'] as String,
      storeName: map['store_name'] as String? ?? 'Grocery Store',
      date: DateTime.fromMillisecondsSinceEpoch(map['date'] as int? ?? DateTime.now().millisecondsSinceEpoch),
      totalAmount: (map['total_amount'] as num?)?.toDouble() ?? 0.0,
      budgetLimit: (map['budget_limit'] as num?)?.toDouble() ?? 0.0,
      isCompleted: (map['is_completed'] as int? ?? 0) == 1,
      createdAt: DateTime.fromMillisecondsSinceEpoch(map['created_at'] as int? ?? DateTime.now().millisecondsSinceEpoch),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(map['updated_at'] as int? ?? DateTime.now().millisecondsSinceEpoch),
      isDeleted: (map['is_deleted'] as int? ?? 0) == 1,
    );
  }
}

class GroceryTripItem {
  final String id;
  final String tripId;
  final String name;
  double quantity;
  double unitPrice;
  bool isInCart;
  final String category;
  final DateTime createdAt;
  final DateTime updatedAt;
  final bool isDeleted;

  GroceryTripItem({
    required this.id,
    required this.tripId,
    required this.name,
    this.quantity = 1.0,
    this.unitPrice = 0.0,
    this.isInCart = false,
    this.category = 'General',
    required this.createdAt,
    required this.updatedAt,
    this.isDeleted = false,
  });

  double get subtotal => quantity * unitPrice;

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'trip_id': tripId,
      'name': name,
      'quantity': quantity,
      'unit_price': unitPrice,
      'is_in_cart': isInCart ? 1 : 0,
      'category': category,
      'created_at': createdAt.millisecondsSinceEpoch,
      'updated_at': updatedAt.millisecondsSinceEpoch,
      'is_deleted': isDeleted ? 1 : 0,
    };
  }

  factory GroceryTripItem.fromMap(Map<String, dynamic> map) {
    return GroceryTripItem(
      id: map['id'] as String,
      tripId: map['trip_id'] as String? ?? '',
      name: map['name'] as String? ?? 'Item',
      quantity: (map['quantity'] as num?)?.toDouble() ?? 1.0,
      unitPrice: (map['unit_price'] as num?)?.toDouble() ?? 0.0,
      isInCart: (map['is_in_cart'] as int? ?? 0) == 1,
      category: map['category'] as String? ?? 'General',
      createdAt: DateTime.fromMillisecondsSinceEpoch(map['created_at'] as int? ?? DateTime.now().millisecondsSinceEpoch),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(map['updated_at'] as int? ?? DateTime.now().millisecondsSinceEpoch),
      isDeleted: (map['is_deleted'] as int? ?? 0) == 1,
    );
  }
}
