import 'dart:convert';

enum LinkerCardType {
  note,
  document,
  task,
  printJob,
  client,
  receipt,
}

/// Interactive result/confirmation card served inside an Offline Linker Bot reply.
class LinkerCardData {
  final LinkerCardType type;
  final String entityId;
  final String title;
  final String subtitle;
  final String? badge;
  final Map<String, dynamic> extra;

  const LinkerCardData({
    required this.type,
    required this.entityId,
    required this.title,
    required this.subtitle,
    this.badge,
    this.extra = const {},
  });

  Map<String, dynamic> toJson() {
    return {
      'type': type.name,
      'entity_id': entityId,
      'title': title,
      'subtitle': subtitle,
      'badge': badge,
      'extra': extra,
    };
  }

  factory LinkerCardData.fromJson(Map<String, dynamic> json) {
    final typeName = json['type'] as String? ?? 'note';
    final parsedType = LinkerCardType.values.firstWhere(
      (t) => t.name == typeName,
      orElse: () => LinkerCardType.note,
    );
    return LinkerCardData(
      type: parsedType,
      entityId: json['entity_id'] as String? ?? '',
      title: json['title'] as String? ?? '',
      subtitle: json['subtitle'] as String? ?? '',
      badge: json['badge'] as String?,
      extra: (json['extra'] as Map?)?.cast<String, dynamic>() ?? const {},
    );
  }
}

/// Quick-action menu option pill attached to an Offline Linker Bot turn.
class LinkerQuickChip {
  final String command;
  final String label;
  final String iconKey;

  const LinkerQuickChip({
    required this.command,
    required this.label,
    this.iconKey = 'bolt',
  });

  Map<String, dynamic> toJson() => {
        'command': command,
        'label': label,
        'icon_key': iconKey,
      };

  factory LinkerQuickChip.fromJson(Map<String, dynamic> json) {
    return LinkerQuickChip(
      command: json['command'] as String? ?? '',
      label: json['label'] as String? ?? '',
      iconKey: json['icon_key'] as String? ?? 'bolt',
    );
  }
}

class LinkerMessage {
  final String id;
  final String sessionId;
  final String role; // 'user' | 'bot'
  final String text;
  final List<LinkerCardData> cards;
  final List<LinkerQuickChip> chips;
  final DateTime timestamp;
  final bool isDeleted;

  const LinkerMessage({
    required this.id,
    required this.sessionId,
    required this.role,
    required this.text,
    this.cards = const [],
    this.chips = const [],
    required this.timestamp,
    this.isDeleted = false,
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'session_id': sessionId,
      'role': role,
      'text': text,
      'cards_json': jsonEncode(cards.map((c) => c.toJson()).toList()),
      'chips_json': jsonEncode(chips.map((c) => c.toJson()).toList()),
      'timestamp': timestamp.millisecondsSinceEpoch,
      'is_deleted': isDeleted ? 1 : 0,
    };
  }

  factory LinkerMessage.fromMap(Map<String, dynamic> map) {
    final cardsRaw = map['cards_json'] as String? ?? '[]';
    final chipsRaw = map['chips_json'] as String? ?? '[]';
    List<LinkerCardData> parsedCards = const [];
    List<LinkerQuickChip> parsedChips = const [];
    try {
      final decoded = jsonDecode(cardsRaw);
      if (decoded is List) {
        parsedCards = decoded
            .whereType<Map>()
            .map((e) => LinkerCardData.fromJson(e.cast<String, dynamic>()))
            .toList();
      }
    } catch (_) {}
    try {
      final decoded = jsonDecode(chipsRaw);
      if (decoded is List) {
        parsedChips = decoded
            .whereType<Map>()
            .map((e) => LinkerQuickChip.fromJson(e.cast<String, dynamic>()))
            .toList();
      }
    } catch (_) {}

    return LinkerMessage(
      id: map['id'] as String,
      sessionId: map['session_id'] as String? ?? '',
      role: map['role'] as String? ?? 'bot',
      text: map['text'] as String? ?? '',
      cards: parsedCards,
      chips: parsedChips,
      timestamp: DateTime.fromMillisecondsSinceEpoch(
        map['timestamp'] as int? ?? DateTime.now().millisecondsSinceEpoch,
      ),
      isDeleted: (map['is_deleted'] as int? ?? 0) == 1,
    );
  }
}

class LinkerSession {
  final String id;
  final String title;
  final DateTime createdAt;
  final DateTime updatedAt;
  final int messageCount;
  final String lastSnippet;
  final bool isDeleted;

  const LinkerSession({
    required this.id,
    required this.title,
    required this.createdAt,
    required this.updatedAt,
    this.messageCount = 0,
    this.lastSnippet = '',
    this.isDeleted = false,
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'title': title,
      'created_at': createdAt.millisecondsSinceEpoch,
      'updated_at': updatedAt.millisecondsSinceEpoch,
      'message_count': messageCount,
      'last_snippet': lastSnippet,
      'is_deleted': isDeleted ? 1 : 0,
    };
  }

  factory LinkerSession.fromMap(Map<String, dynamic> map) {
    return LinkerSession(
      id: map['id'] as String,
      title: map['title'] as String? ?? 'Quick Session',
      createdAt: DateTime.fromMillisecondsSinceEpoch(
        map['created_at'] as int? ?? DateTime.now().millisecondsSinceEpoch,
      ),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(
        map['updated_at'] as int? ?? DateTime.now().millisecondsSinceEpoch,
      ),
      messageCount: map['message_count'] as int? ?? 0,
      lastSnippet: map['last_snippet'] as String? ?? '',
      isDeleted: (map['is_deleted'] as int? ?? 0) == 1,
    );
  }
}

