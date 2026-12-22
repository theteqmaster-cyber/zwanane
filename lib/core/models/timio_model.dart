import 'package:flutter/material.dart';

import '../theme/theme.dart';

/// A time-anchored timeline block inside Timio (strictly bounded within a 48h horizon).
class TimioBlock {
  final String id;
  final String title;
  final String category; // 'study', 'assignment', 'test', 'research', 'coding', 'class', 'errand', 'rest', 'madness' (legacy: 'focus')
  final String notes;
  final DateTime startTime;
  final DateTime endTime;
  final String status; // 'scheduled', 'done', 'skipped'
  final DateTime createdAt;
  final DateTime updatedAt;
  final bool isDeleted;

  static const int hardMaxHorizonHours = 48;
  static const String momentOfMadnessCategoryId = 'madness';
  static const int momentOfMadnessDefaultMinutes = 5;

  /// One-tap honest reason tags for the 5-minute Moment of Madness bypass unlock.
  static const List<String> momentOfMadnessReasonTags = [
    "I'm lazy",
    "I'm delaying",
    'Quick peek',
  ];

  static const List<({String id, String label, IconData icon, Color color})>
      categories = [
    (id: 'study', label: 'Study', icon: Icons.menu_book_rounded, color: AppColors.okumPurple),
    (id: 'assignment', label: 'Assignment', icon: Icons.assignment_turned_in_rounded, color: AppColors.amber),
    (id: 'test', label: 'Test', icon: Icons.quiz_rounded, color: Color(0xFFF97316)),
    (id: 'research', label: 'Research', icon: Icons.science_rounded, color: Color(0xFF14B8A6)),
    (id: 'coding', label: 'Build / Code', icon: Icons.code_rounded, color: AppColors.cyan),
    (id: 'class', label: 'Lecture', icon: Icons.school_rounded, color: AppColors.indigo),
    (id: 'errand', label: 'Errand / Task', icon: Icons.directions_run_rounded, color: AppColors.mint),
    (id: 'rest', label: 'Rest / Reset', icon: Icons.self_improvement_rounded, color: AppColors.pink),
  ];

  /// Special & legacy categories retained for backward-compatible rendering of
  /// existing SQLite blocks (`focus`) and Moment of Madness bypass blocks (`madness`).
  static const List<({String id, String label, IconData icon, Color color})>
      _specialCategories = [
    (
      id: momentOfMadnessCategoryId,
      label: 'Moment of Madness',
      icon: Icons.local_fire_department_rounded,
      color: AppColors.rose,
    ),
    (id: 'focus', label: 'Deep Focus', icon: Icons.bolt_rounded, color: AppColors.amber),
  ];

  const TimioBlock({
    required this.id,
    required this.title,
    this.category = 'study',
    this.notes = '',
    required this.startTime,
    required this.endTime,
    this.status = 'scheduled',
    required this.createdAt,
    required this.updatedAt,
    this.isDeleted = false,
  });

  bool get isDone => status == 'done';
  bool get isSkipped => status == 'skipped';
  bool get isScheduled => status == 'scheduled';
  bool get isMomentOfMadness =>
      category == momentOfMadnessCategoryId ||
      notes.toLowerCase().contains('#moment_of_madness') ||
      title.toLowerCase().startsWith('moment of madness');

  Duration get duration => endTime.difference(startTime);

  bool isActiveAt(DateTime now) {
    if (!isScheduled || isDeleted) return false;
    return !now.isBefore(startTime) && now.isBefore(endTime);
  }

  bool isUpcomingAt(DateTime now) {
    if (!isScheduled || isDeleted) return false;
    return startTime.isAfter(now);
  }

  bool isExpiredAt(DateTime now) {
    if (isDeleted) return false;
    return !now.isBefore(endTime);
  }

  /// Fraction [0.0..1.0] elapsed through this block for the animated Hourglass logo.
  double progressAt(DateTime now) {
    final totalMs = endTime.millisecondsSinceEpoch - startTime.millisecondsSinceEpoch;
    if (totalMs <= 0) return 1.0;
    final elapsedMs = now.millisecondsSinceEpoch - startTime.millisecondsSinceEpoch;
    return (elapsedMs / totalMs).clamp(0.0, 1.0);
  }

  Duration remainingAt(DateTime now) {
    final diff = endTime.difference(now);
    return diff.isNegative ? Duration.zero : diff;
  }

  static ({String id, String label, IconData icon, Color color}) categoryMeta(
    String categoryId,
  ) {
    for (final c in categories) {
      if (c.id == categoryId) return c;
    }
    for (final c in _specialCategories) {
      if (c.id == categoryId) return c;
    }
    return categories.first;
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'title': title,
      'category': category,
      'notes': notes,
      'start_time': startTime.millisecondsSinceEpoch,
      'end_time': endTime.millisecondsSinceEpoch,
      'status': status,
      'created_at': createdAt.millisecondsSinceEpoch,
      'updated_at': updatedAt.millisecondsSinceEpoch,
      'is_deleted': isDeleted ? 1 : 0,
    };
  }

  factory TimioBlock.fromMap(Map<String, dynamic> map) {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    return TimioBlock(
      id: map['id'] as String,
      title: map['title'] as String? ?? 'Focus Block',
      category: map['category'] as String? ?? 'study',
      notes: map['notes'] as String? ?? '',
      startTime: DateTime.fromMillisecondsSinceEpoch(
        map['start_time'] as int? ?? nowMs,
      ),
      endTime: DateTime.fromMillisecondsSinceEpoch(
        map['end_time'] as int? ?? (nowMs + 3600000),
      ),
      status: map['status'] as String? ?? 'scheduled',
      createdAt: DateTime.fromMillisecondsSinceEpoch(
        map['created_at'] as int? ?? nowMs,
      ),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(
        map['updated_at'] as int? ?? nowMs,
      ),
      isDeleted: (map['is_deleted'] as int? ?? 0) == 1,
    );
  }

  TimioBlock copyWith({
    String? title,
    String? category,
    String? notes,
    DateTime? startTime,
    DateTime? endTime,
    String? status,
    DateTime? updatedAt,
    bool? isDeleted,
  }) {
    return TimioBlock(
      id: id,
      title: title ?? this.title,
      category: category ?? this.category,
      notes: notes ?? this.notes,
      startTime: startTime ?? this.startTime,
      endTime: endTime ?? this.endTime,
      status: status ?? this.status,
      createdAt: createdAt,
      updatedAt: updatedAt ?? DateTime.now(),
      isDeleted: isDeleted ?? this.isDeleted,
    );
  }
}

/// Configurable Timio settings persisted locally.
class TimioSettings {
  final bool intrusiveTakeoverEnabled;
  final int maxHorizonHours; // Capped strictly at 48 hours (2 days)
  final bool persistentNotificationEnabled;
  final bool startAlertsEnabled;
  final int nudgeIntervalMinutes; // 0 = off, else e.g. 20 / 30 / 45 / 60
  final int lowTimelineThresholdBlocks; // Warn when <= N active/upcoming blocks left
  final bool quietHoursEnabled; // Silences push notifications overnight (takeover still triggers on app open)
  final int quietStartHour;
  final int quietStartMinute;
  final int quietEndHour;
  final int quietEndMinute;

  const TimioSettings({
    this.intrusiveTakeoverEnabled = true,
    this.maxHorizonHours = 48,
    this.persistentNotificationEnabled = true,
    this.startAlertsEnabled = true,
    this.nudgeIntervalMinutes = 30,
    this.lowTimelineThresholdBlocks = 1,
    this.quietHoursEnabled = true,
    this.quietStartHour = 22,
    this.quietStartMinute = 30,
    this.quietEndHour = 6,
    this.quietEndMinute = 0,
  });

  int get clampedHorizonHours =>
      maxHorizonHours.clamp(1, TimioBlock.hardMaxHorizonHours);

  /// True when push notifications should stay silent overnight.
  bool isQuietNow(DateTime now) {
    if (!quietHoursEnabled) return false;
    final currentMin = now.hour * 60 + now.minute;
    final startMin = quietStartHour * 60 + quietStartMinute;
    final endMin = quietEndHour * 60 + quietEndMinute;
    if (startMin == endMin) return false;
    if (startMin < endMin) {
      return currentMin >= startMin && currentMin < endMin;
    }
    // Overnight wrap (e.g. 22:30 -> 06:00)
    return currentMin >= startMin || currentMin < endMin;
  }

  Map<String, dynamic> toJson() => {
        'intrusive_takeover_enabled': intrusiveTakeoverEnabled,
        'max_horizon_hours': clampedHorizonHours,
        'persistent_notification_enabled': persistentNotificationEnabled,
        'start_alerts_enabled': startAlertsEnabled,
        'nudge_interval_minutes': nudgeIntervalMinutes,
        'low_timeline_threshold_blocks': lowTimelineThresholdBlocks,
        'quiet_hours_enabled': quietHoursEnabled,
        'quiet_start_hour': quietStartHour,
        'quiet_start_minute': quietStartMinute,
        'quiet_end_hour': quietEndHour,
        'quiet_end_minute': quietEndMinute,
      };

  factory TimioSettings.fromJson(Map<String, dynamic> json) {
    return TimioSettings(
      intrusiveTakeoverEnabled:
          json['intrusive_takeover_enabled'] as bool? ?? true,
      maxHorizonHours: ((json['max_horizon_hours'] as num?)?.toInt() ?? 48)
          .clamp(1, TimioBlock.hardMaxHorizonHours),
      persistentNotificationEnabled:
          json['persistent_notification_enabled'] as bool? ?? true,
      startAlertsEnabled: json['start_alerts_enabled'] as bool? ?? true,
      nudgeIntervalMinutes:
          (json['nudge_interval_minutes'] as num?)?.toInt() ?? 30,
      lowTimelineThresholdBlocks:
          ((json['low_timeline_threshold_blocks'] as num?)?.toInt() ?? 1)
              .clamp(1, 5),
      quietHoursEnabled: json['quiet_hours_enabled'] as bool? ?? true,
      quietStartHour: (json['quiet_start_hour'] as num?)?.toInt() ?? 22,
      quietStartMinute: (json['quiet_start_minute'] as num?)?.toInt() ?? 30,
      quietEndHour: (json['quiet_end_hour'] as num?)?.toInt() ?? 6,
      quietEndMinute: (json['quiet_end_minute'] as num?)?.toInt() ?? 0,
    );
  }

  TimioSettings copyWith({
    bool? intrusiveTakeoverEnabled,
    int? maxHorizonHours,
    bool? persistentNotificationEnabled,
    bool? startAlertsEnabled,
    int? nudgeIntervalMinutes,
    int? lowTimelineThresholdBlocks,
    bool? quietHoursEnabled,
    int? quietStartHour,
    int? quietStartMinute,
    int? quietEndHour,
    int? quietEndMinute,
  }) {
    return TimioSettings(
      intrusiveTakeoverEnabled:
          intrusiveTakeoverEnabled ?? this.intrusiveTakeoverEnabled,
      maxHorizonHours:
          (maxHorizonHours ?? this.maxHorizonHours).clamp(1, TimioBlock.hardMaxHorizonHours),
      persistentNotificationEnabled:
          persistentNotificationEnabled ?? this.persistentNotificationEnabled,
      startAlertsEnabled: startAlertsEnabled ?? this.startAlertsEnabled,
      nudgeIntervalMinutes: nudgeIntervalMinutes ?? this.nudgeIntervalMinutes,
      lowTimelineThresholdBlocks:
          lowTimelineThresholdBlocks ?? this.lowTimelineThresholdBlocks,
      quietHoursEnabled: quietHoursEnabled ?? this.quietHoursEnabled,
      quietStartHour: quietStartHour ?? this.quietStartHour,
      quietStartMinute: quietStartMinute ?? this.quietStartMinute,
      quietEndHour: quietEndHour ?? this.quietEndHour,
      quietEndMinute: quietEndMinute ?? this.quietEndMinute,
    );
  }
}

