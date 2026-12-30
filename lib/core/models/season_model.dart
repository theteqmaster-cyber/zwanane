import '../utils/safe_parsers.dart';

class IncomeSeason {
  final String id;
  final String title;
  final double startingBalance;
  double currentBalance;
  final DateTime startDate;
  DateTime? endDate;
  bool isActive;
  final String notes;
  final DateTime createdAt;
  final DateTime updatedAt;
  final bool isDeleted;

  IncomeSeason({
    required this.id,
    required this.title,
    required this.startingBalance,
    required this.currentBalance,
    required this.startDate,
    this.endDate,
    this.isActive = true,
    this.notes = '',
    required this.createdAt,
    required this.updatedAt,
    this.isDeleted = false,
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'title': title,
      'starting_balance': startingBalance,
      'current_balance': currentBalance,
      'start_date': startDate.millisecondsSinceEpoch,
      'end_date': endDate?.millisecondsSinceEpoch,
      'is_active': isActive ? 1 : 0,
      'notes': notes,
      'created_at': createdAt.millisecondsSinceEpoch,
      'updated_at': updatedAt.millisecondsSinceEpoch,
      'is_deleted': isDeleted ? 1 : 0,
    };
  }

  factory IncomeSeason.fromMap(Map<String, dynamic> map) {
    return IncomeSeason(
      id: SafeParsers.parseString(map['id']),
      title: SafeParsers.parseString(map['title'], fallback: 'Untitled Season'),
      startingBalance: SafeParsers.parseDouble(map['starting_balance']),
      currentBalance: SafeParsers.parseDouble(map['current_balance']),
      startDate: SafeParsers.parseDateTime(map['start_date']),
      endDate: SafeParsers.parseNullableDateTime(map['end_date']),
      isActive: SafeParsers.parseBool(map['is_active'], fallback: true),
      notes: SafeParsers.parseString(map['notes']),
      createdAt: SafeParsers.parseDateTime(map['created_at']),
      updatedAt: SafeParsers.parseDateTime(map['updated_at']),
      isDeleted: SafeParsers.parseBool(map['is_deleted']),
    );
  }
}

class SeasonExpense {
  final String id;
  final String seasonId;
  final String category;
  final double amount;
  final String description;
  final DateTime date;
  final DateTime createdAt;
  final DateTime updatedAt;
  final bool isDeleted;

  SeasonExpense({
    required this.id,
    required this.seasonId,
    required this.category,
    required this.amount,
    this.description = '',
    required this.date,
    required this.createdAt,
    required this.updatedAt,
    this.isDeleted = false,
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'season_id': seasonId,
      'category': category,
      'amount': amount,
      'description': description,
      'date': date.millisecondsSinceEpoch,
      'created_at': createdAt.millisecondsSinceEpoch,
      'updated_at': updatedAt.millisecondsSinceEpoch,
      'is_deleted': isDeleted ? 1 : 0,
    };
  }

  factory SeasonExpense.fromMap(Map<String, dynamic> map) {
    return SeasonExpense(
      id: SafeParsers.parseString(map['id']),
      seasonId: SafeParsers.parseString(map['season_id']),
      category: SafeParsers.parseString(map['category'], fallback: 'General'),
      amount: SafeParsers.parseDouble(map['amount']),
      description: SafeParsers.parseString(map['description']),
      date: SafeParsers.parseDateTime(map['date']),
      createdAt: SafeParsers.parseDateTime(map['created_at']),
      updatedAt: SafeParsers.parseDateTime(map['updated_at']),
      isDeleted: SafeParsers.parseBool(map['is_deleted']),
    );
  }
}

class SeasonTopUp {
  final String id;
  final String seasonId;
  final double amount;
  final String source;
  final DateTime date;
  final DateTime createdAt;
  final DateTime updatedAt;
  final bool isDeleted;

  SeasonTopUp({
    required this.id,
    required this.seasonId,
    required this.amount,
    this.source = '',
    required this.date,
    required this.createdAt,
    required this.updatedAt,
    this.isDeleted = false,
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'season_id': seasonId,
      'amount': amount,
      'source': source,
      'date': date.millisecondsSinceEpoch,
      'created_at': createdAt.millisecondsSinceEpoch,
      'updated_at': updatedAt.millisecondsSinceEpoch,
      'is_deleted': isDeleted ? 1 : 0,
    };
  }

  factory SeasonTopUp.fromMap(Map<String, dynamic> map) {
    return SeasonTopUp(
      id: SafeParsers.parseString(map['id']),
      seasonId: SafeParsers.parseString(map['season_id']),
      amount: SafeParsers.parseDouble(map['amount']),
      source: SafeParsers.parseString(map['source']),
      date: SafeParsers.parseDateTime(map['date']),
      createdAt: SafeParsers.parseDateTime(map['created_at']),
      updatedAt: SafeParsers.parseDateTime(map['updated_at']),
      isDeleted: SafeParsers.parseBool(map['is_deleted']),
    );
  }
}
