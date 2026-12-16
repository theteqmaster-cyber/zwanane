class InvestmentAsset {
  final String id;
  final String name;
  final String assetClass; // 'Equities & Stocks', 'Crypto & Digital Assets', 'Real Estate & Land', etc.
  final double initialCost;
  final double currentValue;
  final DateTime purchaseDate;
  final String documentHash; // CAS blob of deed, stock screenshot, agreement
  final String notes;
  final DateTime createdAt;
  final DateTime updatedAt;
  final bool isDeleted;

  InvestmentAsset({
    required this.id,
    required this.name,
    required this.assetClass,
    required this.initialCost,
    required this.currentValue,
    required this.purchaseDate,
    this.documentHash = '',
    this.notes = '',
    required this.createdAt,
    required this.updatedAt,
    this.isDeleted = false,
  });

  /// Nominal Gain / Loss
  double get profitOrLoss => currentValue - initialCost;

  /// Percentage Return on Investment (ROI)
  double get roiPercentage {
    if (initialCost <= 0) return 0.0;
    return ((currentValue - initialCost) / initialCost) * 100.0;
  }

  bool get isProfitable => profitOrLoss >= 0;

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'name': name,
      'asset_class': assetClass,
      'initial_cost': initialCost,
      'current_value': currentValue,
      'purchase_date': purchaseDate.millisecondsSinceEpoch,
      'document_hash': documentHash,
      'notes': notes,
      'created_at': createdAt.millisecondsSinceEpoch,
      'updated_at': updatedAt.millisecondsSinceEpoch,
      'is_deleted': isDeleted ? 1 : 0,
    };
  }

  factory InvestmentAsset.fromMap(Map<String, dynamic> map) {
    return InvestmentAsset(
      id: map['id'] as String,
      name: map['name'] as String? ?? 'Untitled Asset',
      assetClass: map['asset_class'] as String? ?? 'Other Investment',
      initialCost: (map['initial_cost'] as num?)?.toDouble() ?? 0.0,
      currentValue: (map['current_value'] as num?)?.toDouble() ?? 0.0,
      purchaseDate: DateTime.fromMillisecondsSinceEpoch(map['purchase_date'] as int? ?? DateTime.now().millisecondsSinceEpoch),
      documentHash: map['document_hash'] as String? ?? '',
      notes: map['notes'] as String? ?? '',
      createdAt: DateTime.fromMillisecondsSinceEpoch(map['created_at'] as int? ?? DateTime.now().millisecondsSinceEpoch),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(map['updated_at'] as int? ?? DateTime.now().millisecondsSinceEpoch),
      isDeleted: (map['is_deleted'] as int? ?? 0) == 1,
    );
  }

  InvestmentAsset copyWith({
    String? name,
    String? assetClass,
    double? initialCost,
    double? currentValue,
    DateTime? purchaseDate,
    String? documentHash,
    String? notes,
    DateTime? updatedAt,
    bool? isDeleted,
  }) {
    return InvestmentAsset(
      id: id,
      name: name ?? this.name,
      assetClass: assetClass ?? this.assetClass,
      initialCost: initialCost ?? this.initialCost,
      currentValue: currentValue ?? this.currentValue,
      purchaseDate: purchaseDate ?? this.purchaseDate,
      documentHash: documentHash ?? this.documentHash,
      notes: notes ?? this.notes,
      createdAt: createdAt,
      updatedAt: updatedAt ?? DateTime.now(),
      isDeleted: isDeleted ?? this.isDeleted,
    );
  }
}
