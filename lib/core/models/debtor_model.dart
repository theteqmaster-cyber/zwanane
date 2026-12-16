class Debtor {
  final String id;
  final String name;
  final String phone;
  final double totalLent;
  final DateTime dateLent;
  final DateTime? expectedDueDate;
  final String notes;
  final String agreementHash;
  final String status; // 'active', 'due_soon', 'overdue', 'settled'
  final DateTime createdAt;
  final DateTime updatedAt;
  final bool isDeleted;

  Debtor({
    required this.id,
    required this.name,
    this.phone = '',
    required this.totalLent,
    required this.dateLent,
    this.expectedDueDate,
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
      'name': name,
      'phone': phone,
      'total_lent': totalLent,
      'date_lent': dateLent.millisecondsSinceEpoch,
      'expected_due_date': expectedDueDate?.millisecondsSinceEpoch,
      'notes': notes,
      'agreement_hash': agreementHash,
      'status': status,
      'created_at': createdAt.millisecondsSinceEpoch,
      'updated_at': updatedAt.millisecondsSinceEpoch,
      'is_deleted': isDeleted ? 1 : 0,
    };
  }

  factory Debtor.fromMap(Map<String, dynamic> map) {
    return Debtor(
      id: map['id'] as String,
      name: map['name'] as String? ?? 'Unnamed Debtor',
      phone: map['phone'] as String? ?? '',
      totalLent: (map['total_lent'] as num?)?.toDouble() ?? 0.0,
      dateLent: DateTime.fromMillisecondsSinceEpoch(map['date_lent'] as int? ?? DateTime.now().millisecondsSinceEpoch),
      expectedDueDate: map['expected_due_date'] != null
          ? DateTime.fromMillisecondsSinceEpoch(map['expected_due_date'] as int)
          : null,
      notes: map['notes'] as String? ?? '',
      agreementHash: map['agreement_hash'] as String? ?? '',
      status: map['status'] as String? ?? 'active',
      createdAt: DateTime.fromMillisecondsSinceEpoch(map['created_at'] as int? ?? DateTime.now().millisecondsSinceEpoch),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(map['updated_at'] as int? ?? DateTime.now().millisecondsSinceEpoch),
      isDeleted: (map['is_deleted'] as int? ?? 0) == 1,
    );
  }

  Debtor copyWith({
    String? name,
    String? phone,
    double? totalLent,
    DateTime? dateLent,
    DateTime? expectedDueDate,
    String? notes,
    String? agreementHash,
    String? status,
    DateTime? updatedAt,
    bool? isDeleted,
  }) {
    return Debtor(
      id: id,
      name: name ?? this.name,
      phone: phone ?? this.phone,
      totalLent: totalLent ?? this.totalLent,
      dateLent: dateLent ?? this.dateLent,
      expectedDueDate: expectedDueDate ?? this.expectedDueDate,
      notes: notes ?? this.notes,
      agreementHash: agreementHash ?? this.agreementHash,
      status: status ?? this.status,
      createdAt: createdAt,
      updatedAt: updatedAt ?? DateTime.now(),
      isDeleted: isDeleted ?? this.isDeleted,
    );
  }
}

class DebtorPayment {
  final String id;
  final String debtorId;
  final double amount;
  final DateTime paymentDate;
  final String paymentMethod;
  final String notes;
  final String receiptHash;
  final DateTime createdAt;
  final DateTime updatedAt;
  final bool isDeleted;

  DebtorPayment({
    required this.id,
    required this.debtorId,
    required this.amount,
    required this.paymentDate,
    this.paymentMethod = 'Cash',
    this.notes = '',
    this.receiptHash = '',
    required this.createdAt,
    required this.updatedAt,
    this.isDeleted = false,
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'debtor_id': debtorId,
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

  factory DebtorPayment.fromMap(Map<String, dynamic> map) {
    return DebtorPayment(
      id: map['id'] as String,
      debtorId: map['debtor_id'] as String,
      amount: (map['amount'] as num?)?.toDouble() ?? 0.0,
      paymentDate: DateTime.fromMillisecondsSinceEpoch(map['payment_date'] as int? ?? DateTime.now().millisecondsSinceEpoch),
      paymentMethod: map['payment_method'] as String? ?? 'Cash',
      notes: map['notes'] as String? ?? '',
      receiptHash: map['receipt_hash'] as String? ?? '',
      createdAt: DateTime.fromMillisecondsSinceEpoch(map['created_at'] as int? ?? DateTime.now().millisecondsSinceEpoch),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(map['updated_at'] as int? ?? DateTime.now().millisecondsSinceEpoch),
      isDeleted: (map['is_deleted'] as int? ?? 0) == 1,
    );
  }
}
