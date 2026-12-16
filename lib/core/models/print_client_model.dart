/// Persistent CRM profile for a Qprint client, synced across P2P nodes.
class PrintClient {
  final String id;
  final String name;
  final String? phone;
  final String? notes;
  final DateTime createdAt;
  final DateTime updatedAt;
  final bool isDeleted;

  PrintClient({
    required this.id,
    required this.name,
    this.phone,
    this.notes,
    required this.createdAt,
    required this.updatedAt,
    this.isDeleted = false,
  });

  /// Canonical lowercase key used to match clients across print jobs safely.
  static String normalizeKey(String rawName) {
    final trimmed = rawName.trim();
    return (trimmed.isEmpty ? 'Walk-in Client' : trimmed).toLowerCase();
  }

  String get normalizedKey => normalizeKey(name);

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'name': name,
      'phone': phone,
      'notes': notes,
      'created_at': createdAt.millisecondsSinceEpoch,
      'updated_at': updatedAt.millisecondsSinceEpoch,
      'is_deleted': isDeleted ? 1 : 0,
    };
  }

  factory PrintClient.fromMap(Map<String, dynamic> map) {
    return PrintClient(
      id: map['id'] as String,
      name: map['name'] as String? ?? 'Walk-in Client',
      phone: map['phone'] as String?,
      notes: map['notes'] as String?,
      createdAt: DateTime.fromMillisecondsSinceEpoch(
        map['created_at'] as int? ?? DateTime.now().millisecondsSinceEpoch,
      ),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(
        map['updated_at'] as int? ?? DateTime.now().millisecondsSinceEpoch,
      ),
      isDeleted: (map['is_deleted'] as int? ?? 0) == 1,
    );
  }

  PrintClient copyWith({
    String? name,
    String? phone,
    String? notes,
    DateTime? updatedAt,
    bool? isDeleted,
  }) {
    return PrintClient(
      id: id,
      name: name ?? this.name,
      phone: phone ?? this.phone,
      notes: notes ?? this.notes,
      createdAt: createdAt,
      updatedAt: updatedAt ?? DateTime.now(),
      isDeleted: isDeleted ?? this.isDeleted,
    );
  }
}

