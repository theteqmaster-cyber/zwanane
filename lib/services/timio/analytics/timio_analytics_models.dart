import 'dart:convert';

/// Strongly-typed, forward-compatible data models for the Zero-Rebuild
/// Timio Curated Analytics Blueprint (`~/Zwanane/timio_analytics/analytics_blueprint.json`).
///
/// Any unknown section `type` parses cleanly into [AnalyticsSection] with
/// `type = 'unknown'` so future curated editions never crash an older app build.
class TimioAnalyticsBlueprint {
  final int schemaVersion;
  final String editionId;
  final String editionLabel;
  final DateTime generatedAt;
  final String curatedBy;
  final String periodLabel;
  final AnalyticsDataWindow dataWindow;
  final AnalyticsHeadline headline;
  final List<AnalyticsTabDef> tabs;
  final List<AnalyticsSection> sections;
  final String footerNote;

  const TimioAnalyticsBlueprint({
    this.schemaVersion = 1,
    required this.editionId,
    required this.editionLabel,
    required this.generatedAt,
    this.curatedBy = 'Timio Curation Playbook',
    required this.periodLabel,
    required this.dataWindow,
    required this.headline,
    this.tabs = const [],
    this.sections = const [],
    this.footerNote = '',
  });

  factory TimioAnalyticsBlueprint.fromJson(Map<String, dynamic> json) {
    DateTime parsedGen;
    try {
      final rawTs = json['generated_at'];
      if (rawTs is int) {
        parsedGen = DateTime.fromMillisecondsSinceEpoch(rawTs);
      } else if (rawTs is String && rawTs.isNotEmpty) {
        parsedGen = DateTime.parse(rawTs);
      } else {
        parsedGen = DateTime.now();
      }
    } catch (_) {
      parsedGen = DateTime.now();
    }

    final rawTabs = json['tabs'] as List<dynamic>? ?? const [];
    final rawSections = json['sections'] as List<dynamic>? ?? const [];

    return TimioAnalyticsBlueprint(
      schemaVersion: _asInt(json['schema_version'], 1),
      editionId: _asStr(json['edition_id'], 'edition_01'),
      editionLabel: _asStr(json['edition_label'], 'Edition #01'),
      generatedAt: parsedGen,
      curatedBy: _asStr(json['curated_by'], 'Timio Curation Playbook'),
      periodLabel: _asStr(json['period_label'], 'Recent Window'),
      dataWindow: AnalyticsDataWindow.fromJson(
        _asMap(json['data_window']),
      ),
      headline: AnalyticsHeadline.fromJson(
        _asMap(json['headline']),
      ),
      tabs: rawTabs
          .whereType<Map<String, dynamic>>()
          .map(AnalyticsTabDef.fromJson)
          .toList(),
      sections: rawSections
          .whereType<Map<String, dynamic>>()
          .map(AnalyticsSection.fromJson)
          .toList(),
      footerNote: _asStr(json['footer_note'], ''),
    );
  }

  static TimioAnalyticsBlueprint? tryParseString(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return TimioAnalyticsBlueprint.fromJson(decoded);
      }
    } catch (_) {}
    return null;
  }

  String get safeFileStem =>
      editionId.replaceAll(RegExp(r'[^a-zA-Z0-9_\-]'), '_');
}

class AnalyticsDataWindow {
  final String from;
  final String to;
  final int blocksAnalyzed;
  final int uniqueDays;
  final double rawHours;
  final double deduplicatedHours;
  final int madnessCount;
  final double madnessMinutes;
  final int zwananeEventsMatched;

  const AnalyticsDataWindow({
    this.from = '',
    this.to = '',
    this.blocksAnalyzed = 0,
    this.uniqueDays = 0,
    this.rawHours = 0,
    this.deduplicatedHours = 0,
    this.madnessCount = 0,
    this.madnessMinutes = 0,
    this.zwananeEventsMatched = 0,
  });

  factory AnalyticsDataWindow.fromJson(Map<String, dynamic> json) {
    return AnalyticsDataWindow(
      from: _asStr(json['from'], ''),
      to: _asStr(json['to'], ''),
      blocksAnalyzed: _asInt(json['blocks_analyzed'], 0),
      uniqueDays: _asInt(json['unique_days'], 0),
      rawHours: _asDouble(json['raw_hours'], 0),
      deduplicatedHours: _asDouble(json['deduplicated_hours'], 0),
      madnessCount: _asInt(json['madness_count'], 0),
      madnessMinutes: _asDouble(json['madness_minutes'], 0),
      zwananeEventsMatched: _asInt(json['zwanane_events_matched'], 0),
    );
  }
}

class AnalyticsHeadline {
  final String title;
  final String subtitle;
  final String verdictBadge;
  final String accent;
  final int scoreValue; // 0..100
  final String scoreLabel;
  final String scoreNote;

  const AnalyticsHeadline({
    this.title = 'Timio Time Intelligence',
    this.subtitle = '',
    this.verdictBadge = 'CURATED EDITION',
    this.accent = 'amber',
    this.scoreValue = 0,
    this.scoreLabel = 'Focus Integrity',
    this.scoreNote = '',
  });

  factory AnalyticsHeadline.fromJson(Map<String, dynamic> json) {
    return AnalyticsHeadline(
      title: _asStr(json['title'], 'Timio Time Intelligence'),
      subtitle: _asStr(json['subtitle'], ''),
      verdictBadge: _asStr(json['verdict_badge'], 'CURATED EDITION'),
      accent: _asStr(json['accent'], 'amber'),
      scoreValue: _asInt(json['score_value'], 0).clamp(0, 100),
      scoreLabel: _asStr(json['score_label'], 'Focus Integrity'),
      scoreNote: _asStr(json['score_note'], ''),
    );
  }
}

class AnalyticsTabDef {
  final String id;
  final String label;
  final String icon;

  const AnalyticsTabDef({
    required this.id,
    required this.label,
    this.icon = 'insights',
  });

  factory AnalyticsTabDef.fromJson(Map<String, dynamic> json) {
    return AnalyticsTabDef(
      id: _asStr(json['id'], 'overview'),
      label: _asStr(json['label'], 'Overview'),
      icon: _asStr(json['icon'], 'insights'),
    );
  }
}

/// Composable dashboard block inside [TimioAnalyticsBlueprint.sections].
///
/// Supported [type] values:
/// - `kpi_strip`
/// - `donut_pie`
/// - `bar_chart`
/// - `line_area_chart`
/// - `radial_gauges`
/// - `hour_heatmap`
/// - `comparison_split`
/// - `callout_grid`
/// - `ranked_table`
/// - `timeline_story`
class AnalyticsSection {
  final String id;
  final String type;
  final String tab;
  final String span; // 'full' or 'half'
  final String title;
  final String subtitle;
  final String badge;
  final String accent;
  final String footnote;
  final Map<String, dynamic> data;

  const AnalyticsSection({
    required this.id,
    required this.type,
    this.tab = 'overview',
    this.span = 'full',
    this.title = '',
    this.subtitle = '',
    this.badge = '',
    this.accent = 'cyan',
    this.footnote = '',
    this.data = const {},
  });

  bool get isHalf => span == 'half';

  factory AnalyticsSection.fromJson(Map<String, dynamic> json) {
    return AnalyticsSection(
      id: _asStr(json['id'], 'sec_${json.hashCode}'),
      type: _asStr(json['type'], 'unknown'),
      tab: _asStr(json['tab'], 'overview'),
      span: _asStr(json['span'], 'full'),
      title: _asStr(json['title'], ''),
      subtitle: _asStr(json['subtitle'], ''),
      badge: _asStr(json['badge'], ''),
      accent: _asStr(json['accent'], 'cyan'),
      footnote: _asStr(json['footnote'], ''),
      data: _asMap(json['data']),
    );
  }
}

// ============================================================================
// TYPED DATA PAYLOADS FOR ALL 10 VISUAL PRIMITIVES
// ============================================================================

class KpiItem {
  final String label;
  final String value;
  final String unit;
  final String delta;
  final String deltaTone; // 'good', 'warn', 'bad', 'neutral'
  final String sublabel;
  final String color;
  final String icon;
  final List<double> sparkline;

  const KpiItem({
    required this.label,
    required this.value,
    this.unit = '',
    this.delta = '',
    this.deltaTone = 'neutral',
    this.sublabel = '',
    this.color = 'cyan',
    this.icon = 'bolt',
    this.sparkline = const [],
  });

  factory KpiItem.fromJson(Map<String, dynamic> json) {
    return KpiItem(
      label: _asStr(json['label'], ''),
      value: _asStr(json['value'], '0'),
      unit: _asStr(json['unit'], ''),
      delta: _asStr(json['delta'], ''),
      deltaTone: _asStr(json['delta_tone'], 'neutral'),
      sublabel: _asStr(json['sublabel'], ''),
      color: _asStr(json['color'], 'cyan'),
      icon: _asStr(json['icon'], 'bolt'),
      sparkline: _asDoubleList(json['sparkline']),
    );
  }
}

class DonutSlice {
  final String label;
  final double value;
  final String displayValue;
  final String color;
  final String note;
  final int blockCount;

  const DonutSlice({
    required this.label,
    required this.value,
    this.displayValue = '',
    this.color = 'cyan',
    this.note = '',
    this.blockCount = 0,
  });

  factory DonutSlice.fromJson(Map<String, dynamic> json) {
    return DonutSlice(
      label: _asStr(json['label'], ''),
      value: _asDouble(json['value'], 0),
      displayValue: _asStr(json['display_value'], ''),
      color: _asStr(json['color'], 'cyan'),
      note: _asStr(json['note'], ''),
      blockCount: _asInt(json['block_count'], 0),
    );
  }
}

class ChartSeries {
  final String name;
  final String color;
  final List<double> values;

  const ChartSeries({
    required this.name,
    required this.color,
    required this.values,
  });

  factory ChartSeries.fromJson(Map<String, dynamic> json) {
    return ChartSeries(
      name: _asStr(json['name'], ''),
      color: _asStr(json['color'], 'cyan'),
      values: _asDoubleList(json['values']),
    );
  }
}

class RadialGaugeItem {
  final String label;
  final double percent; // 0..100
  final String valueLabel;
  final String sublabel;
  final String color;

  const RadialGaugeItem({
    required this.label,
    required this.percent,
    this.valueLabel = '',
    this.sublabel = '',
    this.color = 'cyan',
  });

  factory RadialGaugeItem.fromJson(Map<String, dynamic> json) {
    return RadialGaugeItem(
      label: _asStr(json['label'], ''),
      percent: _asDouble(json['percent'], 0).clamp(0, 100),
      valueLabel: _asStr(json['value_label'], ''),
      sublabel: _asStr(json['sublabel'], ''),
      color: _asStr(json['color'], 'cyan'),
    );
  }
}

class HeatmapHourSlot {
  final int hour; // 0..23
  final double value;
  final String dominantLabel;
  final String color;

  const HeatmapHourSlot({
    required this.hour,
    required this.value,
    this.dominantLabel = '',
    this.color = 'amber',
  });

  factory HeatmapHourSlot.fromJson(Map<String, dynamic> json) {
    return HeatmapHourSlot(
      hour: _asInt(json['hour'], 0).clamp(0, 23),
      value: _asDouble(json['value'], 0),
      dominantLabel: _asStr(json['dominant_label'], ''),
      color: _asStr(json['color'], 'amber'),
    );
  }
}

class ComparisonSegment {
  final String label;
  final double percent;
  final String color;
  final String valueLabel;

  const ComparisonSegment({
    required this.label,
    required this.percent,
    required this.color,
    this.valueLabel = '',
  });

  factory ComparisonSegment.fromJson(Map<String, dynamic> json) {
    return ComparisonSegment(
      label: _asStr(json['label'], ''),
      percent: _asDouble(json['percent'], 0),
      color: _asStr(json['color'], 'cyan'),
      valueLabel: _asStr(json['value_label'], ''),
    );
  }
}

class ComparisonTrack {
  final String title;
  final String subtitle;
  final String badge;
  final List<ComparisonSegment> segments;

  const ComparisonTrack({
    required this.title,
    this.subtitle = '',
    this.badge = '',
    required this.segments,
  });

  factory ComparisonTrack.fromJson(Map<String, dynamic> json) {
    final raw = json['segments'] as List<dynamic>? ?? const [];
    return ComparisonTrack(
      title: _asStr(json['title'], ''),
      subtitle: _asStr(json['subtitle'], ''),
      badge: _asStr(json['badge'], ''),
      segments: raw
          .whereType<Map<String, dynamic>>()
          .map(ComparisonSegment.fromJson)
          .toList(),
    );
  }
}

class InsightCalloutItem {
  final String tone; // 'win', 'warning', 'leak', 'pattern', 'coaching'
  final String title;
  final String metricPill;
  final String body;
  final String action;

  const InsightCalloutItem({
    this.tone = 'pattern',
    required this.title,
    this.metricPill = '',
    required this.body,
    this.action = '',
  });

  factory InsightCalloutItem.fromJson(Map<String, dynamic> json) {
    return InsightCalloutItem(
      tone: _asStr(json['tone'], 'pattern'),
      title: _asStr(json['title'], ''),
      metricPill: _asStr(json['metric_pill'], ''),
      body: _asStr(json['body'], ''),
      action: _asStr(json['action'], ''),
    );
  }
}

class RankedLedgerRow {
  final String cluster;
  final String color;
  final int blocks;
  final double hours;
  final double sharePercent;
  final String avgDuration;
  final List<String> rawAliases;
  final String zwananeBadge;

  const RankedLedgerRow({
    required this.cluster,
    this.color = 'cyan',
    this.blocks = 0,
    this.hours = 0,
    this.sharePercent = 0,
    this.avgDuration = '',
    this.rawAliases = const [],
    this.zwananeBadge = '',
  });

  factory RankedLedgerRow.fromJson(Map<String, dynamic> json) {
    final raw = json['raw_aliases'] as List<dynamic>? ?? const [];
    return RankedLedgerRow(
      cluster: _asStr(json['cluster'], ''),
      color: _asStr(json['color'], 'cyan'),
      blocks: _asInt(json['blocks'], 0),
      hours: _asDouble(json['hours'], 0),
      sharePercent: _asDouble(json['share_percent'], 0),
      avgDuration: _asStr(json['avg_duration'], ''),
      rawAliases: raw.map((e) => e.toString()).toList(),
      zwananeBadge: _asStr(json['zwanane_badge'], ''),
    );
  }
}

class StoryChapterItem {
  final String dateRange;
  final String title;
  final String summary;
  final String tag;
  final String color;

  const StoryChapterItem({
    required this.dateRange,
    required this.title,
    required this.summary,
    this.tag = '',
    this.color = 'cyan',
  });

  factory StoryChapterItem.fromJson(Map<String, dynamic> json) {
    return StoryChapterItem(
      dateRange: _asStr(json['date_range'], ''),
      title: _asStr(json['title'], ''),
      summary: _asStr(json['summary'], ''),
      tag: _asStr(json['tag'], ''),
      color: _asStr(json['color'], 'cyan'),
    );
  }
}

class FocusTargetItem {
  final String title;
  final String metricGoal;
  final String why;
  final String color;

  const FocusTargetItem({
    required this.title,
    this.metricGoal = '',
    this.why = '',
    this.color = 'mint',
  });

  factory FocusTargetItem.fromJson(Map<String, dynamic> json) {
    return FocusTargetItem(
      title: _asStr(json['title'], ''),
      metricGoal: _asStr(json['metric_goal'], ''),
      why: _asStr(json['why'], ''),
      color: _asStr(json['color'], 'mint'),
    );
  }
}

// ============================================================================
// SAFE PARSING HELPERS
// ============================================================================

String _asStr(dynamic v, String fallback) => v == null ? fallback : v.toString();

int _asInt(dynamic v, int fallback) {
  if (v is int) return v;
  if (v is num) return v.round();
  if (v is String) return int.tryParse(v) ?? fallback;
  return fallback;
}

double _asDouble(dynamic v, double fallback) {
  if (v is double) return v;
  if (v is num) return v.toDouble();
  if (v is String) return double.tryParse(v) ?? fallback;
  return fallback;
}

Map<String, dynamic> _asMap(dynamic v) =>
    v is Map<String, dynamic> ? v : const <String, dynamic>{};

List<double> _asDoubleList(dynamic v) {
  if (v is! List) return const [];
  return v.map((e) => _asDouble(e, 0)).toList();
}

