import '../utils/safe_parsers.dart';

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
      id: SafeParsers.parseString(map['id']),
      name: SafeParsers.parseString(map['name'], fallback: 'Unnamed Debtor'),
      phone: SafeParsers.parseString(map['phone']),
      totalLent: SafeParsers.parseDouble(map['total_lent']),
      dateLent: SafeParsers.parseDateTime(map['date_lent']),
      expectedDueDate: SafeParsers.parseNullableDateTime(map['expected_due_date']),
      notes: SafeParsers.parseString(map['notes']),
      agreementHash: SafeParsers.parseString(map['agreement_hash']),
      status: SafeParsers.parseString(map['status'], fallback: 'active'),
      createdAt: SafeParsers.parseDateTime(map['created_at']),
      updatedAt: SafeParsers.parseDateTime(map['updated_at']),
      isDeleted: SafeParsers.parseBool(map['is_deleted']),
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
      id: SafeParsers.parseString(map['id']),
      debtorId: SafeParsers.parseString(map['debtor_id']),
      amount: SafeParsers.parseDouble(map['amount']),
      paymentDate: SafeParsers.parseDateTime(map['payment_date']),
      paymentMethod: SafeParsers.parseString(map['payment_method'], fallback: 'Cash'),
      notes: SafeParsers.parseString(map['notes']),
      receiptHash: SafeParsers.parseString(map['receipt_hash']),
      createdAt: SafeParsers.parseDateTime(map['created_at']),
      updatedAt: SafeParsers.parseDateTime(map['updated_at']),
      isDeleted: SafeParsers.parseBool(map['is_deleted']),
    );
  }
}
