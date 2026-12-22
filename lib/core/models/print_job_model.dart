// ──────────────────────────────────────────────
//  Qprint (PrintCraft) Data Models (v1.1.4 Finale)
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
        return 'Typing + Print';
      case PrintServiceType.cvWriting:
        return 'CV Creation';
      case PrintServiceType.picture:
        return 'Photo / Copy';
      case PrintServiceType.custom:
        return 'Project / Custom';
    }
  }

  String get shortLabel {
    switch (this) {
      case PrintServiceType.blackPrint:
        return 'B&W (R2)';
      case PrintServiceType.colourPrint:
        return 'Colour (R5)';
      case PrintServiceType.typing:
        return 'Typing (R5)';
      case PrintServiceType.cvWriting:
        return 'CV (R15)';
      case PrintServiceType.picture:
        return 'Photo (R5)';
      case PrintServiceType.custom:
        return 'Project';
    }
  }

  double get defaultPriceZar {
    switch (this) {
      case PrintServiceType.blackPrint:
        return 2.00; // R2 per copy
      case PrintServiceType.colourPrint:
        return 5.00; // R5 per colour copy
      case PrintServiceType.typing:
        return 5.00; // R5 typing + print
      case PrintServiceType.cvWriting:
        return 15.00; // R15 per CV
      case PrintServiceType.picture:
        return 5.00; // R5 per photo/copy
      case PrintServiceType.custom:
        return 0.00; // Determined by printing officer
    }
  }
}

extension PrintJobStatusExt on PrintJobStatus {
  String get label {
    switch (this) {
      case PrintJobStatus.inquiry:
        return 'Inquiry / Quote';
      case PrintJobStatus.printing:
        return 'Printing';
      case PrintJobStatus.collection:
        return 'Ready for Collection';
      case PrintJobStatus.completed:
        return 'Completed';
      case PrintJobStatus.cancelled:
        return 'Unavailable / Lost';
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
  static const double defaultExchangeRateZarPerUsd = 15.0;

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

  /// How the client delivered the document: `'phone'` (WhatsApp/digital) or `'physical'` (hard copy original).
  final String docSource;

  /// Whether a physical original document has been handed back to the client.
  final bool originalReturned;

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
    this.docSource = 'phone',
    this.originalReturned = true,
  });

  double get balance => (totalPrice - amountPaid).clamp(0.0, double.infinity);
  bool get isFullyPaid => amountPaid >= totalPrice - 0.001;
  bool get isPhysicalOriginal => docSource == 'physical';
  bool get needsOriginalReturn =>
      isPhysicalOriginal &&
      !originalReturned &&
      status != PrintJobStatus.cancelled &&
      status != PrintJobStatus.inquiry;
  bool get isUnavailableLoss =>
      status == PrintJobStatus.cancelled &&
      (lostReason != null && lostReason!.trim().isNotEmpty);
  bool get isInquiry => status == PrintJobStatus.inquiry;

  /// Builds a clean Qprint digital receipt text for WhatsApp/Clipboard/Print.
  String buildDigitalReceipt({double exchangeRate = defaultExchangeRateZarPerUsd}) {
    final safeRate = exchangeRate > 0 ? exchangeRate : defaultExchangeRateZarPerUsd;
    final usd = totalPrice / safeRate;
    final desc = (notes != null && notes!.trim().isNotEmpty)
        ? notes!.trim()
        : serviceType.label;
    final buf = StringBuffer()
      ..writeln('━━━ QPRINT DIGITAL RECEIPT ━━━')
      ..writeln('Client: $clientName')
      ..writeln('Work: $desc')
      ..writeln('Service: ${serviceType.label} × $quantity @ R${pricePerUnit.toStringAsFixed(2)}')
      ..writeln('Total: R ${totalPrice.toStringAsFixed(2)} (\$${usd.toStringAsFixed(2)} USD)')
      ..writeln(
        isFullyPaid
            ? 'Payment: PAID IN FULL'
            : 'Paid: R ${amountPaid.toStringAsFixed(2)} | Balance: R ${balance.toStringAsFixed(2)}',
      );
    if (isPhysicalOriginal) {
      buf.writeln(
        'Physical Original: ${originalReturned ? "Returned ✓" : "Held for return"}',
      );
    }
    buf.writeln(
      'Date: ${createdAt.year}-${createdAt.month.toString().padLeft(2, '0')}-${createdAt.day.toString().padLeft(2, '0')} '
      '${createdAt.hour.toString().padLeft(2, '0')}:${createdAt.minute.toString().padLeft(2, '0')}',
    );
    buf.write('━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━');
    return buf.toString();
  }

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
      'doc_source': docSource,
      'original_returned': originalReturned ? 1 : 0,
    };
  }

  factory PrintJob.fromMap(Map<String, dynamic> map) {
    final docSrc = (map['doc_source'] as String?)?.trim().toLowerCase() ?? 'phone';
    final returnedRaw = map['original_returned'];
    final returned = returnedRaw == null ? (docSrc != 'physical') : (returnedRaw == 1 || returnedRaw == true);
    return PrintJob(
      id: map['id'] as String,
      clientName: map['client_name'] as String? ?? 'Unnamed Client',
      clientPhone: map['client_phone'] as String?,
      serviceType: PrintServiceType.values[(map['service_type'] as int? ?? 0)
          .clamp(0, PrintServiceType.values.length - 1)],
      quantity: map['quantity'] as int? ?? 1,
      pricePerUnit: (map['price_per_unit'] as num?)?.toDouble() ?? 0.0,
      totalPrice: (map['total_price'] as num?)?.toDouble() ?? 0.0,
      status: PrintJobStatus.values[(map['status'] as int? ?? 0)
          .clamp(0, PrintJobStatus.values.length - 1)],
      paymentStatus: PrintPaymentStatus.values[(map['payment_status'] as int? ?? 0)
          .clamp(0, PrintPaymentStatus.values.length - 1)],
      amountPaid: (map['amount_paid'] as num?)?.toDouble() ?? 0.0,
      notes: map['notes'] as String?,
      createdAt: DateTime.fromMillisecondsSinceEpoch(
        map['created_at'] as int? ?? DateTime.now().millisecondsSinceEpoch,
      ),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(
        map['updated_at'] as int? ?? DateTime.now().millisecondsSinceEpoch,
      ),
      isDebtAllowed: (map['is_debt_allowed'] as int? ?? 0) == 1,
      lostReason: map['lost_reason'] as String?,
      isDeleted: (map['is_deleted'] as int? ?? 0) == 1,
      docSource: docSrc == 'physical' ? 'physical' : 'phone',
      originalReturned: returned,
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
    String? docSource,
    bool? originalReturned,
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
      docSource: docSource ?? this.docSource,
      originalReturned: originalReturned ?? this.originalReturned,
    );
  }
}

// ── Resource Purchase (Qprint Real Supplies: 4×500ml Ink Bottles + Paper Ream @ $5 / R75) ──
enum PrintResourceType {
  blackCartridge, // 0: Black Ink 500ml ($5 / R75)
  colourCartridge, // 1: Legacy Colour Ink Pack ($5 / R75)
  paper, // 2: Paper Ream 500 sheets ($5 / R75)
  other, // 3: Other Supply
  redInk, // 4: Red / Magenta Ink 500ml ($5 / R75)
  blueInk, // 5: Blue / Cyan Ink 500ml ($5 / R75)
  yellowInk, // 6: Yellow Ink 500ml ($5 / R75)
}

extension PrintResourceTypeExt on PrintResourceType {
  String get label {
    switch (this) {
      case PrintResourceType.blackCartridge:
        return 'Black Ink Bottle (500ml)';
      case PrintResourceType.colourCartridge:
        return 'Colour Ink Bottle (500ml)';
      case PrintResourceType.paper:
        return 'Paper Ream (500 sheets)';
      case PrintResourceType.other:
        return 'Other Supply';
      case PrintResourceType.redInk:
        return 'Red Ink Bottle (500ml)';
      case PrintResourceType.blueInk:
        return 'Blue Ink Bottle (500ml)';
      case PrintResourceType.yellowInk:
        return 'Yellow Ink Bottle (500ml)';
    }
  }

  /// Standard cost is $5 (~R75 at R15/$1) per 500ml bottle or 500-sheet ream.
  double get defaultCostZar {
    switch (this) {
      case PrintResourceType.blackCartridge:
      case PrintResourceType.colourCartridge:
      case PrintResourceType.paper:
      case PrintResourceType.redInk:
      case PrintResourceType.blueInk:
      case PrintResourceType.yellowInk:
        return 75.00; // $5 @ R15/$1
      case PrintResourceType.other:
        return 0.00;
    }
  }

  /// Primary ordered list shown in Qprint Add Supply picker.
  static List<PrintResourceType> get shopSupplyTypes => const [
        PrintResourceType.paper,
        PrintResourceType.blackCartridge,
        PrintResourceType.redInk,
        PrintResourceType.blueInk,
        PrintResourceType.yellowInk,
        PrintResourceType.other,
      ];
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
      resourceType: PrintResourceType.values[(map['resource_type'] as int? ?? 0)
          .clamp(0, PrintResourceType.values.length - 1)],
      quantity: map['quantity'] as int? ?? 1,
      unitCost: (map['unit_cost'] as num?)?.toDouble() ?? 0.0,
      totalCost: (map['total_cost'] as num?)?.toDouble() ?? 0.0,
      notes: map['notes'] as String?,
      purchasedAt: DateTime.fromMillisecondsSinceEpoch(
        map['purchased_at'] as int? ?? DateTime.now().millisecondsSinceEpoch,
      ),
      createdAt: DateTime.fromMillisecondsSinceEpoch(
        map['created_at'] as int? ?? DateTime.now().millisecondsSinceEpoch,
      ),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(
        map['updated_at'] as int? ?? DateTime.now().millisecondsSinceEpoch,
      ),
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
      withdrawnAt: DateTime.fromMillisecondsSinceEpoch(
        map['withdrawn_at'] as int? ?? DateTime.now().millisecondsSinceEpoch,
      ),
      createdAt: DateTime.fromMillisecondsSinceEpoch(
        map['created_at'] as int? ?? DateTime.now().millisecondsSinceEpoch,
      ),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(
        map['updated_at'] as int? ?? DateTime.now().millisecondsSinceEpoch,
      ),
      isDeleted: (map['is_deleted'] as int? ?? 0) == 1,
    );
  }
}
