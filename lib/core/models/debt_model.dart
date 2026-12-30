import '../utils/safe_parsers.dart';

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
      id: SafeParsers.parseString(map['id']),
      creditorName: SafeParsers.parseString(map['creditor_name'], fallback: 'Unnamed Creditor'),
      totalBorrowed: SafeParsers.parseDouble(map['total_borrowed']),
      borrowDate: SafeParsers.parseDateTime(map['borrow_date']),
      dueDate: SafeParsers.parseNullableDateTime(map['due_date']),
      priority: SafeParsers.parseString(map['priority'], fallback: 'Medium Priority'),
      notes: SafeParsers.parseString(map['notes']),
      agreementHash: SafeParsers.parseString(map['agreement_hash']),
      status: SafeParsers.parseString(map['status'], fallback: 'active'),
      createdAt: SafeParsers.parseDateTime(map['created_at']),
      updatedAt: SafeParsers.parseDateTime(map['updated_at']),
      isDeleted: SafeParsers.parseBool(map['is_deleted']),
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
      id: SafeParsers.parseString(map['id']),
      debtId: SafeParsers.parseString(map['debt_id']),
      amount: SafeParsers.parseDouble(map['amount']),
      paymentDate: SafeParsers.parseDateTime(map['payment_date']),
      paymentMethod: SafeParsers.parseString(map['payment_method'], fallback: 'Bank Transfer'),
      notes: SafeParsers.parseString(map['notes']),
      receiptHash: SafeParsers.parseString(map['receipt_hash']),
      createdAt: SafeParsers.parseDateTime(map['created_at']),
      updatedAt: SafeParsers.parseDateTime(map['updated_at']),
      isDeleted: SafeParsers.parseBool(map['is_deleted']),
    );
  }
}
