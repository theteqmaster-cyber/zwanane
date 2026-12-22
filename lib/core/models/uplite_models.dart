import 'dart:convert';

/// Message kinds inside UPLITE ("WhatsApp where only your notes, books, lists & progress talk to you").
enum UpliteMessageKind {
  neglectCourse, // 1. Active Focus Room course untouched for >= 4 days
  randomDoc, // 2. Random Ulwazi book / doc pull with thumbnail
  unfinishedList, // 3. Unfinished shopping list / task checklist nudge
  randomNote, // 4. Random Notak note resurface
  readingGraph3d, // 5. HD 3-day reading & activity graph dropped in inbox
  studySpark, // Paired note + unread book micro-session spark
  systemInfo, // Welcome / status info
  userChat, // User's interactive chat / quick button message
}

extension UpliteMessageKindExt on UpliteMessageKind {
  String get wire => name;

  static UpliteMessageKind fromWire(String? raw) {
    for (final v in UpliteMessageKind.values) {
      if (v.name == raw) return v;
    }
    return UpliteMessageKind.systemInfo;
  }
}

class UpliteMessage {
  final String id;
  final bool isUser;
  final UpliteMessageKind kind;
  final String senderLabel; // e.g., 'Uplite · Ulwazi Shelf', 'Uplite · Focus Room'
  final String title;
  final String body;

  /// Target entity type for 1-tap open: `'course'`, `'document'`, `'note'`, `'task'`, `'graph'`, `''`
  final String targetType;
  final String targetId;
  final String courseCode;

  /// Rich JSON payload (e.g., 3-day graph series, checklist progress, doc file_hash, preview snippet).
  final Map<String, dynamic> payload;
  final bool isRead;
  final DateTime createdAt;

  const UpliteMessage({
    required this.id,
    this.isUser = false,
    required this.kind,
    required this.senderLabel,
    required this.title,
    required this.body,
    this.targetType = '',
    this.targetId = '',
    this.courseCode = '',
    this.payload = const {},
    this.isRead = false,
    required this.createdAt,
  });

  Map<String, dynamic> toMap() => {
        'id': id,
        'is_user': isUser ? 1 : 0,
        'kind': kind.wire,
        'sender_label': senderLabel,
        'title': title,
        'body': body,
        'target_type': targetType,
        'target_id': targetId,
        'course_code': courseCode,
        'payload_json': jsonEncode(payload),
        'is_read': isRead ? 1 : 0,
        'created_at': createdAt.millisecondsSinceEpoch,
      };

  factory UpliteMessage.fromMap(Map<String, dynamic> map) {
    Map<String, dynamic> parsed = const {};
    try {
      final dec = jsonDecode(map['payload_json'] as String? ?? '{}');
      if (dec is Map<String, dynamic>) parsed = dec;
    } catch (_) {}

    return UpliteMessage(
      id: map['id'] as String,
      isUser: (map['is_user'] as int? ?? 0) == 1,
      kind: UpliteMessageKindExt.fromWire(map['kind'] as String?),
      senderLabel: (map['sender_label'] as String?) ?? 'Uplite',
      title: (map['title'] as String?) ?? '',
      body: (map['body'] as String?) ?? '',
      targetType: (map['target_type'] as String?) ?? '',
      targetId: (map['target_id'] as String?) ?? '',
      courseCode: (map['course_code'] as String?) ?? '',
      payload: parsed,
      isRead: (map['is_read'] as int? ?? 0) == 1,
      createdAt: DateTime.fromMillisecondsSinceEpoch(
        (map['created_at'] as num?)?.toInt() ??
            DateTime.now().millisecondsSinceEpoch,
      ),
    );
  }

  UpliteMessage copyWith({bool? isRead}) => UpliteMessage(
        id: id,
        isUser: isUser,
        kind: kind,
        senderLabel: senderLabel,
        title: title,
        body: body,
        targetType: targetType,
        targetId: targetId,
        courseCode: courseCode,
        payload: payload,
        isRead: isRead ?? this.isRead,
        createdAt: createdAt,
      );
}

class UpliteSettings {
  final bool notificationsEnabled;
  final int cadenceMinutes; // 60 (Crunch), 120 (Active), 240 (Gentle)
  final int quietStartHour; // 23
  final int quietEndHour; // 6
  final bool inAppBannersEnabled;

  const UpliteSettings({
    this.notificationsEnabled = true,
    this.cadenceMinutes = 120,
    this.quietStartHour = 23,
    this.quietEndHour = 6,
    this.inAppBannersEnabled = true,
  });

  bool isQuietHour(DateTime now) {
    final h = now.hour;
    if (quietStartHour > quietEndHour) {
      return h >= quietStartHour || h < quietEndHour;
    }
    return h >= quietStartHour && h < quietEndHour;
  }

  Map<String, dynamic> toJson() => {
        'notifications_enabled': notificationsEnabled,
        'cadence_minutes': cadenceMinutes,
        'quiet_start_hour': quietStartHour,
        'quiet_end_hour': quietEndHour,
        'in_app_banners_enabled': inAppBannersEnabled,
      };

  factory UpliteSettings.fromJson(Map<String, dynamic> j) => UpliteSettings(
        notificationsEnabled: j['notifications_enabled'] as bool? ?? true,
        cadenceMinutes: ((j['cadence_minutes'] as num?)?.toInt() ?? 120).clamp(30, 480),
        quietStartHour: ((j['quiet_start_hour'] as num?)?.toInt() ?? 23).clamp(0, 23),
        quietEndHour: ((j['quiet_end_hour'] as num?)?.toInt() ?? 6).clamp(0, 23),
        inAppBannersEnabled: j['in_app_banners_enabled'] as bool? ?? true,
      );

  UpliteSettings copyWith({
    bool? notificationsEnabled,
    int? cadenceMinutes,
    int? quietStartHour,
    int? quietEndHour,
    bool? inAppBannersEnabled,
  }) =>
      UpliteSettings(
        notificationsEnabled: notificationsEnabled ?? this.notificationsEnabled,
        cadenceMinutes: cadenceMinutes ?? this.cadenceMinutes,
        quietStartHour: quietStartHour ?? this.quietStartHour,
        quietEndHour: quietEndHour ?? this.quietEndHour,
        inAppBannersEnabled: inAppBannersEnabled ?? this.inAppBannersEnabled,
      );
}
