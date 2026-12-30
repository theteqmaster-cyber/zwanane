/// Defensive type-safe SQLite / P2P JSON parsers so malformed external writes,
/// ISO date strings, numeric strings, or empty strings can never throw
/// `type 'String' is not a subtype of type 'int'` inside model `fromMap` factories.
class SafeParsers {
  /// Parses a non-null [DateTime] from epoch ms (`int`/`num`), numeric string,
  /// ISO-8601 date string (`"2026-11-03"`), or [DateTime]. Never throws.
  static DateTime parseDateTime(dynamic raw, {DateTime? fallback}) {
    final parsed = parseNullableDateTime(raw);
    return parsed ?? fallback ?? DateTime.now();
  }

  /// Parses an optional [DateTime], returning `null` for `null`, empty strings,
  /// or unparseable garbage without throwing.
  static DateTime? parseNullableDateTime(dynamic raw) {
    if (raw == null) return null;
    if (raw is DateTime) return raw;
    if (raw is int) {
      if (raw <= 0) return null;
      return DateTime.fromMillisecondsSinceEpoch(raw);
    }
    if (raw is num) {
      final v = raw.toInt();
      if (v <= 0) return null;
      return DateTime.fromMillisecondsSinceEpoch(v);
    }
    if (raw is String) {
      final s = raw.trim();
      if (s.isEmpty) return null;
      final asInt = int.tryParse(s);
      if (asInt != null) {
        if (asInt <= 0) return null;
        return DateTime.fromMillisecondsSinceEpoch(asInt);
      }
      final asIso = DateTime.tryParse(s);
      if (asIso != null) return asIso;
    }
    return null;
  }

  static int parseInt(dynamic raw, {int fallback = 0}) {
    if (raw == null) return fallback;
    if (raw is int) return raw;
    if (raw is num) return raw.toInt();
    if (raw is bool) return raw ? 1 : 0;
    if (raw is String) {
      final s = raw.trim();
      if (s.isEmpty) return fallback;
      return int.tryParse(s) ?? double.tryParse(s)?.toInt() ?? fallback;
    }
    return fallback;
  }

  static double parseDouble(dynamic raw, {double fallback = 0.0}) {
    if (raw == null) return fallback;
    if (raw is num) return raw.toDouble();
    if (raw is String) {
      final s = raw.trim();
      if (s.isEmpty) return fallback;
      return double.tryParse(s) ?? fallback;
    }
    return fallback;
  }

  static bool parseBool(dynamic raw, {bool fallback = false}) {
    if (raw == null) return fallback;
    if (raw is bool) return raw;
    if (raw is num) return raw != 0;
    if (raw is String) {
      final s = raw.trim().toLowerCase();
      if (s == '1' || s == 'true' || s == 'yes') return true;
      if (s == '0' || s == 'false' || s == 'no' || s.isEmpty) return false;
    }
    return fallback;
  }

  static String parseString(dynamic raw, {String fallback = ''}) {
    if (raw == null) return fallback;
    if (raw is String) return raw;
    return raw.toString();
  }
}
