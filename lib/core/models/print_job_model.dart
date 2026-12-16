// ──────────────────────────────────────────────
//  PrintCraft Data Models (Ported & Synced for Zwanane)
// ──────────────────────────────────────────────

enum PrintServiceType {
  blackPrint,
  colourPrint,
  typing,
  cvWriting,
  picture,
  custom,
}

enum PrintJobStatus {
  inquiry,
  printing,
  collection,
  completed,
  cancelled,
}

enum PrintPaymentStatus {
  unpaid,
  partiallyPaid,
  paid,
  debtAllowed,
}

extension PrintServiceTypeExt on PrintServiceType {
  String get label {
    switch (this) {
      case PrintServiceType.blackPrint:
        return 'Black & White Print';
      case PrintServiceType.colourPrint:
        return 'Colour Print';
      case PrintServiceType.typing:
        return 'Typing';
      case PrintServiceType.cvWriting:
        return 'CV Writing';
      case PrintServiceType.picture:
        return 'Picture / Photo';
      case PrintServiceType.custom:
        return 'Custom Project';
    }
  }

  double get defaultPriceZar {
    switch (this) {
      case PrintServiceType.blackPrint:
        return 2.00; // R2 per copy
      case PrintServiceType.colourPrint:
        return 4.00; // R4 per copy
      case PrintServiceType.typing:
        return 10.00; // R10 per page
      case PrintServiceType.cvWriting:
        return 15.00; // R15 per CV
      case PrintServiceType.picture:
        return 6.00; // R6 per photo
      case PrintServiceType.custom:
        return 0.00;
    }
  }
}

extension PrintJobStatusExt on PrintJobStatus {
  String get label {
    switch (this) {
      case PrintJobStatus.inquiry:
        return 'Inquiry';
      case PrintJobStatus.printing:
        return 'Printing';
      case PrintJobStatus.collection:
        return 'Ready for Collection';
      case PrintJobStatus.completed:
        return 'Completed';
      case PrintJobStatus.cancelled:
        return 'Cancelled / Lost';
    }
  }
}

extension PrintPaymentStatusExt on PrintPaymentStatus {
  String get label {
    switch (this) {
      case PrintPaymentStatus.unpaid:
        return 'Unpaid';
      case PrintPaymentStatus.partiallyPaid:
        return 'Partially Paid';
      case PrintPaymentStatus.paid:
        return 'Paid in Full';
      case PrintPaymentStatus.debtAllowed:
        return 'Credit Allowed';
    }
  }
}

class PrintJob {
  final String id;
  final String clientName;
  final String? clientPhone;
  final PrintServiceType serviceType;
  final int quantity;
  final double pricePerUnit;
  final double totalPrice;
  final PrintJobStatus status;
  final PrintPaymentStatus paymentStatus;
  final double amountPaid;
  final String? notes;
  final DateTime createdAt;
  final DateTime updatedAt;
  final bool isDebtAllowed;
  final String? lostReason;
  final bool isDeleted;

  PrintJob({
    required this.id,
    required this.clientName,
    this.clientPhone,
    required this.serviceType,
    required this.quantity,
    required this.pricePerUnit,
    required this.totalPrice,
    this.status = PrintJobStatus.inquiry,
    this.paymentStatus = PrintPaymentStatus.unpaid,
    this.amountPaid = 0.0,
    this.notes,
    required this.createdAt,
    required this.updatedAt,
    this.isDebtAllowed = false,
    this.lostReason,
    this.isDeleted = false,
  });

  double get balance => totalPrice - amountPaid;
  bool get isFullyPaid => amountPaid >= totalPrice;

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'client_name': clientName,
      'client_phone': clientPhone,
      'service_type': serviceType.index,
      'quantity': quantity,
      'price_per_unit': pricePerUnit,
      'total_price': totalPrice,
      'status': status.index,
      'payment_status': paymentStatus.index,
      'amount_paid': amountPaid,
      'notes': notes,
      'created_at': createdAt.millisecondsSinceEpoch,
      'updated_at': updatedAt.millisecondsSinceEpoch,
      'is_debt_allowed': isDebtAllowed ? 1 : 0,
      'lost_reason': lostReason,
      'is_deleted': isDeleted ? 1 : 0,
    };
  }

  factory PrintJob.fromMap(Map<String, dynamic> map) {
    return PrintJob(
      id: map['id'] as String,
      clientName: map['client_name'] as String? ?? 'Unnamed Client',
      clientPhone: map['client_phone'] as String?,
      serviceType: PrintServiceType.values[(map['service_type'] as int? ?? 0).clamp(0, PrintServiceType.values.length - 1)],
      quantity: map['quantity'] as int? ?? 1,
      pricePerUnit: (map['price_per_unit'] as num?)?.toDouble() ?? 0.0,
      totalPrice: (map['total_price'] as num?)?.toDouble() ?? 0.0,
      status: PrintJobStatus.values[(map['status'] as int? ?? 0).clamp(0, PrintJobStatus.values.length - 1)],
      paymentStatus: PrintPaymentStatus.values[(map['payment_status'] as int? ?? 0).clamp(0, PrintPaymentStatus.values.length - 1)],
      amountPaid: (map['amount_paid'] as num?)?.toDouble() ?? 0.0,
      notes: map['notes'] as String?,
      createdAt: DateTime.fromMillisecondsSinceEpoch(map['created_at'] as int? ?? DateTime.now().millisecondsSinceEpoch),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(map['updated_at'] as int? ?? DateTime.now().millisecondsSinceEpoch),
      isDebtAllowed: (map['is_debt_allowed'] as int? ?? 0) == 1,
      lostReason: map['lost_reason'] as String?,
      isDeleted: (map['is_deleted'] as int? ?? 0) == 1,
    );
  }

  PrintJob copyWith({
    String? clientName,
    String? clientPhone,
    PrintServiceType? serviceType,
    int? quantity,
    double? pricePerUnit,
    double? totalPrice,
    PrintJobStatus? status,
    PrintPaymentStatus? paymentStatus,
    double? amountPaid,
    String? notes,
    DateTime? updatedAt,
    bool? isDebtAllowed,
    String? lostReason,
    bool? isDeleted,
  }) {
    return PrintJob(
      id: id,
      clientName: clientName ?? this.clientName,
      clientPhone: clientPhone ?? this.clientPhone,
      serviceType: serviceType ?? this.serviceType,
      quantity: quantity ?? this.quantity,
      pricePerUnit: pricePerUnit ?? this.pricePerUnit,
      totalPrice: totalPrice ?? this.totalPrice,
      status: status ?? this.status,
      paymentStatus: paymentStatus ?? this.paymentStatus,
      amountPaid: amountPaid ?? this.amountPaid,
      notes: notes ?? this.notes,
      createdAt: createdAt,
      updatedAt: updatedAt ?? DateTime.now(),
      isDebtAllowed: isDebtAllowed ?? this.isDebtAllowed,
      lostReason: lostReason ?? this.lostReason,
      isDeleted: isDeleted ?? this.isDeleted,
    );
  }
}

// ── Resource Purchase ─────────────────────────
enum PrintResourceType {
  blackCartridge,
  colourCartridge,
  paper,
  other,
}

extension PrintResourceTypeExt on PrintResourceType {
  String get label {
    switch (this) {
      case PrintResourceType.blackCartridge:
        return 'Black Cartridge / Ink';
      case PrintResourceType.colourCartridge:
        return 'Colour Cartridge / Ink';
      case PrintResourceType.paper:
        return 'Paper Rim (500 sheets)';
      case PrintResourceType.other:
        return 'Other Resource';
    }
  }

  double get defaultCostZar {
    switch (this) {
      case PrintResourceType.blackCartridge:
        return 30.00;
      case PrintResourceType.colourCartridge:
        return 30.00;
      case PrintResourceType.paper:
        return 75.00;
      case PrintResourceType.other:
        return 0.00;
    }
  }
}

class PrintResource {
  final String id;
  final PrintResourceType resourceType;
  final int quantity;
  final double unitCost;
  final double totalCost;
  final String? notes;
  final DateTime purchasedAt;
  final DateTime createdAt;
  final DateTime updatedAt;
  final bool isDeleted;

  PrintResource({
    required this.id,
    required this.resourceType,
    required this.quantity,
    required this.unitCost,
    required this.totalCost,
    this.notes,
    required this.purchasedAt,
    required this.createdAt,
    required this.updatedAt,
    this.isDeleted = false,
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'resource_type': resourceType.index,
      'quantity': quantity,
      'unit_cost': unitCost,
      'total_cost': totalCost,
      'notes': notes,
      'purchased_at': purchasedAt.millisecondsSinceEpoch,
      'created_at': createdAt.millisecondsSinceEpoch,
      'updated_at': updatedAt.millisecondsSinceEpoch,
      'is_deleted': isDeleted ? 1 : 0,
    };
  }

  factory PrintResource.fromMap(Map<String, dynamic> map) {
    return PrintResource(
      id: map['id'] as String,
      resourceType: PrintResourceType.values[(map['resource_type'] as int? ?? 0).clamp(0, PrintResourceType.values.length - 1)],
      quantity: map['quantity'] as int? ?? 1,
      unitCost: (map['unit_cost'] as num?)?.toDouble() ?? 0.0,
      totalCost: (map['total_cost'] as num?)?.toDouble() ?? 0.0,
      notes: map['notes'] as String?,
      purchasedAt: DateTime.fromMillisecondsSinceEpoch(map['purchased_at'] as int? ?? DateTime.now().millisecondsSinceEpoch),
      createdAt: DateTime.fromMillisecondsSinceEpoch(map['created_at'] as int? ?? DateTime.now().millisecondsSinceEpoch),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(map['updated_at'] as int? ?? DateTime.now().millisecondsSinceEpoch),
      isDeleted: (map['is_deleted'] as int? ?? 0) == 1,
    );
  }
}

// ── Owner Withdrawal ─────────────────────────
class PrintWithdrawal {
  final String id;
  final double amount;
  final String reason;
  final DateTime withdrawnAt;
  final DateTime createdAt;
  final DateTime updatedAt;
  final bool isDeleted;

  PrintWithdrawal({
    required this.id,
    required this.amount,
    required this.reason,
    required this.withdrawnAt,
    required this.createdAt,
    required this.updatedAt,
    this.isDeleted = false,
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'amount': amount,
      'reason': reason,
      'withdrawn_at': withdrawnAt.millisecondsSinceEpoch,
      'created_at': createdAt.millisecondsSinceEpoch,
      'updated_at': updatedAt.millisecondsSinceEpoch,
      'is_deleted': isDeleted ? 1 : 0,
    };
  }

  factory PrintWithdrawal.fromMap(Map<String, dynamic> map) {
    return PrintWithdrawal(
      id: map['id'] as String,
      amount: (map['amount'] as num?)?.toDouble() ?? 0.0,
      reason: map['reason'] as String? ?? 'General Withdrawal',
      withdrawnAt: DateTime.fromMillisecondsSinceEpoch(map['withdrawn_at'] as int? ?? DateTime.now().millisecondsSinceEpoch),
      createdAt: DateTime.fromMillisecondsSinceEpoch(map['created_at'] as int? ?? DateTime.now().millisecondsSinceEpoch),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(map['updated_at'] as int? ?? DateTime.now().millisecondsSinceEpoch),
      isDeleted: (map['is_deleted'] as int? ?? 0) == 1,
    );
  }
}
