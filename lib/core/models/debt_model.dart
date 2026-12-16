class CreditorDebt {
  final String id;
  final String creditorName;
  final double totalBorrowed;
  final DateTime borrowDate;
  final DateTime? dueDate;
  final String priority; // 'Urgent / Overdue', 'High Priority', 'Medium Priority', 'Low Priority'
  final String notes;
  final String agreementHash;
  final String status; // 'active', 'settled'
  final DateTime createdAt;
  final DateTime updatedAt;
  final bool isDeleted;

  CreditorDebt({
    required this.id,
    required this.creditorName,
    required this.totalBorrowed,
    required this.borrowDate,
    this.dueDate,
    this.priority = 'Medium Priority',
    this.notes = '',
    this.agreementHash = '',
    this.status = 'active',
    required this.createdAt,
    required this.updatedAt,
    this.isDeleted = false,
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'creditor_name': creditorName,
      'total_borrowed': totalBorrowed,
      'borrow_date': borrowDate.millisecondsSinceEpoch,
      'due_date': dueDate?.millisecondsSinceEpoch,
      'priority': priority,
      'notes': notes,
      'agreement_hash': agreementHash,
      'status': status,
      'created_at': createdAt.millisecondsSinceEpoch,
      'updated_at': updatedAt.millisecondsSinceEpoch,
      'is_deleted': isDeleted ? 1 : 0,
    };
  }

  factory CreditorDebt.fromMap(Map<String, dynamic> map) {
    return CreditorDebt(
      id: map['id'] as String,
      creditorName: map['creditor_name'] as String? ?? 'Unnamed Creditor',
      totalBorrowed: (map['total_borrowed'] as num?)?.toDouble() ?? 0.0,
      borrowDate: DateTime.fromMillisecondsSinceEpoch(map['borrow_date'] as int? ?? DateTime.now().millisecondsSinceEpoch),
      dueDate: map['due_date'] != null
          ? DateTime.fromMillisecondsSinceEpoch(map['due_date'] as int)
          : null,
      priority: map['priority'] as String? ?? 'Medium Priority',
      notes: map['notes'] as String? ?? '',
      agreementHash: map['agreement_hash'] as String? ?? '',
      status: map['status'] as String? ?? 'active',
      createdAt: DateTime.fromMillisecondsSinceEpoch(map['created_at'] as int? ?? DateTime.now().millisecondsSinceEpoch),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(map['updated_at'] as int? ?? DateTime.now().millisecondsSinceEpoch),
      isDeleted: (map['is_deleted'] as int? ?? 0) == 1,
    );
  }

  CreditorDebt copyWith({
    String? creditorName,
    double? totalBorrowed,
    DateTime? borrowDate,
    DateTime? dueDate,
    String? priority,
    String? notes,
    String? agreementHash,
    String? status,
    DateTime? updatedAt,
    bool? isDeleted,
  }) {
    return CreditorDebt(
      id: id,
      creditorName: creditorName ?? this.creditorName,
      totalBorrowed: totalBorrowed ?? this.totalBorrowed,
      borrowDate: borrowDate ?? this.borrowDate,
      dueDate: dueDate ?? this.dueDate,
      priority: priority ?? this.priority,
      notes: notes ?? this.notes,
      agreementHash: agreementHash ?? this.agreementHash,
      status: status ?? this.status,
      createdAt: createdAt,
      updatedAt: updatedAt ?? DateTime.now(),
      isDeleted: isDeleted ?? this.isDeleted,
    );
  }
}

class DebtPayment {
  final String id;
  final String debtId;
  final double amount;
  final DateTime paymentDate;
  final String paymentMethod;
  final String notes;
  final String receiptHash;
  final DateTime createdAt;
  final DateTime updatedAt;
  final bool isDeleted;

  DebtPayment({
    required this.id,
    required this.debtId,
    required this.amount,
    required this.paymentDate,
    this.paymentMethod = 'Bank Transfer',
    this.notes = '',
    this.receiptHash = '',
    required this.createdAt,
    required this.updatedAt,
    this.isDeleted = false,
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'debt_id': debtId,
      'amount': amount,
      'payment_date': paymentDate.millisecondsSinceEpoch,
      'payment_method': paymentMethod,
      'notes': notes,
      'receipt_hash': receiptHash,
      'created_at': createdAt.millisecondsSinceEpoch,
      'updated_at': updatedAt.millisecondsSinceEpoch,
      'is_deleted': isDeleted ? 1 : 0,
    };
  }

  factory DebtPayment.fromMap(Map<String, dynamic> map) {
    return DebtPayment(
      id: map['id'] as String,
      debtId: map['debt_id'] as String,
      amount: (map['amount'] as num?)?.toDouble() ?? 0.0,
      paymentDate: DateTime.fromMillisecondsSinceEpoch(map['payment_date'] as int? ?? DateTime.now().millisecondsSinceEpoch),
      paymentMethod: map['payment_method'] as String? ?? 'Bank Transfer',
      notes: map['notes'] as String? ?? '',
      receiptHash: map['receipt_hash'] as String? ?? '',
      createdAt: DateTime.fromMillisecondsSinceEpoch(map['created_at'] as int? ?? DateTime.now().millisecondsSinceEpoch),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(map['updated_at'] as int? ?? DateTime.now().millisecondsSinceEpoch),
      isDeleted: (map['is_deleted'] as int? ?? 0) == 1,
    );
  }
}
