import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';

import '../ai/groq_service.dart';
import '../storage/app_storage.dart';

class PressFeedSource {
  final String slotId;
  final String columnLabel;
  final List<String> feedUrls;

  const PressFeedSource({
    required this.slotId,
    required this.columnLabel,
    required this.feedUrls,
  });
}

class RawRssItem {
  final String title;
  final String snippet;
  final String url;
  final String publishedAt;
  final String imageUrl;

  const RawRssItem({
    required this.title,
    required this.snippet,
    required this.url,
    this.publishedAt = '',
    this.imageUrl = '',
  });
}

class PressCard {
  final String slotId;
  final String columnLabel;
  final String title;
  final String summary;
  final String takeaway;
  final String sourceName;
  final String publishedAt;
  final String imageUrl;
  final String url;
  final bool isClosingCard;

  const PressCard({
    required this.slotId,
    required this.columnLabel,
    required this.title,
    required this.summary,
    this.takeaway = '',
    this.sourceName = '',
    this.publishedAt = '',
    this.imageUrl = '',
    this.url = '',
    this.isClosingCard = false,
  });

  PressCard copyWith({
    String? summary,
    String? takeaway,
    String? imageUrl,
    String? publishedAt,
    String? sourceName,
  }) =>
      PressCard(
        slotId: slotId,
        columnLabel: columnLabel,
        title: title,
        summary: summary ?? this.summary,
        takeaway: takeaway ?? this.takeaway,
        sourceName: sourceName ?? this.sourceName,
        publishedAt: publishedAt ?? this.publishedAt,
        imageUrl: imageUrl ?? this.imageUrl,
        url: url,
        isClosingCard: isClosingCard,
      );

  factory PressCard.fromJson(Map<String, dynamic> json) => PressCard(
        slotId: json['slot_id'] as String? ?? '',
        columnLabel: json['column_label'] as String? ?? '',
        title: json['title'] as String? ?? '',
        summary: json['summary'] as String? ?? '',
        takeaway: json['takeaway'] as String? ?? '',
        sourceName: json['source_name'] as String? ?? '',
        publishedAt: json['published_at'] as String? ?? '',
        imageUrl: json['image_url'] as String? ?? '',
        url: json['url'] as String? ?? '',
        isClosingCard: json['is_closing_card'] as bool? ?? false,
      );

  Map<String, dynamic> toJson() => {
        'slot_id': slotId,
        'column_label': columnLabel,
        'title': title,
        'summary': summary,
        'takeaway': takeaway,
        'source_name': sourceName,
        'published_at': publishedAt,
        'image_url': imageUrl,
        'url': url,
        'is_closing_card': isClosingCard,
      };
}

class DailyEdition {
  final String dateKey;
  final DateTime generatedAt;
  final bool usedGroqDigest;
  final List<PressCard> cards;

  const DailyEdition({
    required this.dateKey,
    required this.generatedAt,
    required this.usedGroqDigest,
    required this.cards,
  });

  factory DailyEdition.fromJson(Map<String, dynamic> json) => DailyEdition(
        dateKey: json['date_key'] as String? ?? '',
        generatedAt:
            DateTime.tryParse(json['generated_at'] as String? ?? '') ??
                DateTime.now(),
        usedGroqDigest: json['used_groq_digest'] as bool? ?? false,
        cards: (json['cards'] as List<dynamic>?)
                ?.whereType<Map<String, dynamic>>()
                .map(PressCard.fromJson)
                .toList() ??
            const [],
      );

  Map<String, dynamic> toJson() => {
        'date_key': dateKey,
        'generated_at': generatedAt.toIso8601String(),
        'used_groq_digest': usedGroqDigest,
        'cards': cards.map((c) => c.toJson()).toList(),
      };
}

/// Curated 4-card Morning Press edition (+ Card 5 Study Bridge) locked once per
/// calendar day (`YYYY-MM-DD`) with Gateway-grade Groq briefs, takeaways, and imagery.
class MorningPressService {
  static final MorningPressService instance = MorningPressService._internal();
  MorningPressService._internal();

  static const String closingQuote =
      'Four stories from the wider world, and now the morning paper is folded. Your own pages are ready whenever you are.';

  static const PressCard closingCard = PressCard(
    slotId: 'closing',
    columnLabel: 'Study Bridge',
    title: 'Morning Paper Folded',
    summary: closingQuote,
    takeaway: 'Pull into Focus Room or open Ulwazi to lock in your next study block.',
    sourceName: 'Zwanane Broadsheet',
    isClosingCard: true,
  );

  /// Fast non-reasoning Groq models that reliably obey JSON mode for Morning Press briefs.
  static const List<String> digestModels = [
    'llama-3.3-70b-versatile',
    'llama-3.1-8b-instant',
  ];

  static const List<PressFeedSource> defaultSources = [
    PressFeedSource(
      slotId: 'systems',
      columnLabel: 'Systems & Dev',
      feedUrls: [
        'https://hnrss.org/frontpage?count=8',
        'https://lobste.rs/rss',
      ],
    ),
    PressFeedSource(
      slotId: 'ai_frontier',
      columnLabel: 'AI & Frontier Tech',
      feedUrls: [
        'https://huggingface.co/blog/feed.xml',
        'https://www.technologyreview.com/topic/artificial-intelligence/feed',
        'https://rss.arxiv.org/rss/cs.AI',
      ],
    ),
    PressFeedSource(
      slotId: 'regional',
      columnLabel: 'Regional Pulse',
      feedUrls: [
        'https://www.techzim.co.zw/feed/',
        'https://disrupt-africa.com/feed/',
      ],
    ),
    PressFeedSource(
      slotId: 'wildcard',
      columnLabel: 'Wildcard & Curiosity',
      feedUrls: [
        'https://www.quantamagazine.org/feed/',
        'https://spectrum.ieee.org/feeds/feed.rss',
      ],
    ),
  ];

  DailyEdition? _memoryCache;
  Future<DailyEdition>? _inFlightFetch;

  static String todayDateKey([DateTime? now]) =>
      DateFormat('yyyy-MM-dd').format(now ?? DateTime.now());

  @visibleForTesting
  void resetCacheForTesting() {
    _memoryCache = null;
    _inFlightFetch = null;
  }

  /// Loads today's locked edition from disk if `date_key == today` and all slots succeeded.
  /// If a same-day edition was previously saved without Groq enrichment (`usedGroqDigest == false`),
  /// automatically upgrades those exact stories with Groq briefs + takeaways when online.
  Future<DailyEdition> getDailyEdition({bool forceRefresh = false}) async {
    final today = todayDateKey();

    bool editionHasAllSlots(DailyEdition ed) {
      final liveCount = ed.cards
          .where((c) => !c.isClosingCard && c.sourceName != 'Local Cache')
          .length;
      return liveCount >= defaultSources.length;
    }

    if (!forceRefresh &&
        _memoryCache != null &&
        _memoryCache!.dateKey == today &&
        editionHasAllSlots(_memoryCache!) &&
        _memoryCache!.usedGroqDigest) {
      return _memoryCache!;
    }

    DailyEdition? existing;
    if (!forceRefresh) {
      final cached = await _readCachedEdition();
      if (cached != null &&
          cached.dateKey == today &&
          editionHasAllSlots(cached)) {
        if (cached.usedGroqDigest) {
          _memoryCache = cached;
          return cached;
        }
        // Upgrade today's cached raw RSS cards with Groq brief + takeaway once online
        final upgraded = await _upgradeCachedEditionWithGroq(cached);
        _memoryCache = upgraded;
        return upgraded;
      }
      existing = cached;
    } else {
      existing = _memoryCache ?? await _readCachedEdition();
    }

    if (_inFlightFetch != null) {
      return _inFlightFetch!;
    }

    final excludeUrls = forceRefresh && existing != null
        ? existing.cards
            .where((c) => !c.isClosingCard && c.url.isNotEmpty)
            .map((c) => c.url)
            .toSet()
        : const <String>{};

    _inFlightFetch = _buildAndCacheEdition(
      today,
      excludeUrls: excludeUrls,
    );
    try {
      final edition = await _inFlightFetch!;
      _memoryCache = edition;
      return edition;
    } finally {
      _inFlightFetch = null;
    }
  }

  Future<DailyEdition> _upgradeCachedEditionWithGroq(DailyEdition cached) async {
    final headlines = cached.cards.where((c) => !c.isClosingCard).toList();
    if (headlines.isEmpty) return cached;

    final summarized = await _summarizeWithGroqOnceDaily(headlines);
    if (summarized == null) return cached;

    final upgraded = DailyEdition(
      dateKey: cached.dateKey,
      generatedAt: DateTime.now(),
      usedGroqDigest: true,
      cards: [...summarized, closingCard],
    );
    await _writeCachedEdition(upgraded);
    return upgraded;
  }

  Future<DailyEdition?> _readCachedEdition() async {
    try {
      final file = await AppStorage.instance.morningPressFile;
      if (!await file.exists()) return null;
      final raw = await file.readAsString();
      if (raw.trim().isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return DailyEdition.fromJson(decoded);
      }
    } catch (_) {}
    return null;
  }

  Future<void> _writeCachedEdition(DailyEdition edition) async {
    try {
      final file = await AppStorage.instance.morningPressFile;
      await file.writeAsString(
        const JsonEncoder.withIndent('  ').convert(edition.toJson()),
        flush: true,
      );
    } catch (_) {}
  }

  Future<DailyEdition> _buildAndCacheEdition(
    String today, {
    Set<String> excludeUrls = const {},
  }) async {
    final List<PressCard> headlineCards = [];
    bool anyLiveFetched = false;

    final futures = defaultSources
        .map((src) => _fetchSlotCard(src, excludeUrls: excludeUrls))
        .toList();
    final results = await Future.wait(futures);

    for (final res in results) {
      if (res.isLive) anyLiveFetched = true;
      headlineCards.add(res.card);
    }

    bool usedGroq = false;
    if (anyLiveFetched) {
      final summarized = await _summarizeWithGroqOnceDaily(headlineCards);
      if (summarized != null) {
        headlineCards
          ..clear()
          ..addAll(summarized);
        usedGroq = true;
      }
    }

    final edition = DailyEdition(
      dateKey: today,
      generatedAt: DateTime.now(),
      usedGroqDigest: usedGroq,
      cards: [...headlineCards, closingCard],
    );

    if (anyLiveFetched) {
      await _writeCachedEdition(edition);
    }

    return edition;
  }

  Future<({PressCard card, bool isLive})> _fetchSlotCard(
    PressFeedSource source, {
    Set<String> excludeUrls = const {},
  }) async {
    final allFeedItems = <({RawRssItem item, String sourceName})>[];

    for (final feedUrl in source.feedUrls) {
      final items = await _fetchAndParseFeed(feedUrl);
      final host = Uri.tryParse(feedUrl)?.host.replaceFirst('www.', '') ?? '';
      final prettyName = prettySourceName(host);
      for (final item in items) {
        allFeedItems.add((item: item, sourceName: prettyName));
      }
      if (allFeedItems.any((e) => !excludeUrls.contains(e.item.url))) {
        break;
      }
    }

    if (allFeedItems.isNotEmpty) {
      final fresh = allFeedItems.firstWhere(
        (e) => !excludeUrls.contains(e.item.url),
        orElse: () => allFeedItems.first,
      );

      String imageUrl = fresh.item.imageUrl;
      if (imageUrl.isEmpty && fresh.item.url.startsWith('http')) {
        imageUrl = await _fetchOgImage(fresh.item.url);
      }

      final cleanSummary = sanitizeSnippet(
        fresh.item.snippet,
        title: fresh.item.title,
        columnLabel: source.columnLabel,
        sourceName: fresh.sourceName,
      );

      return (
        isLive: true,
        card: PressCard(
          slotId: source.slotId,
          columnLabel: source.columnLabel,
          title: fresh.item.title,
          summary: cleanSummary,
          sourceName: fresh.sourceName,
          publishedAt: fresh.item.publishedAt,
          imageUrl: imageUrl,
          url: fresh.item.url,
        ),
      );
    }

    return (
      isLive: false,
      card: PressCard(
        slotId: source.slotId,
        columnLabel: source.columnLabel,
        title: '${source.columnLabel} (Offline)',
        summary:
            'Tap "New 4" when online to pull today\'s headlines for ${source.columnLabel}.',
        sourceName: 'Local Cache',
      ),
    );
  }

  @visibleForTesting
  static String prettySourceName(String rawHost) {
    final h = rawHost.trim().toLowerCase().replaceFirst('www.', '');
    if (h.contains('hnrss.org') || h.contains('ycombinator.com')) {
      return 'Hacker News';
    }
    if (h.contains('lobste.rs')) return 'Lobsters';
    if (h.contains('huggingface.co')) return 'Hugging Face';
    if (h.contains('technologyreview.com')) return 'MIT Tech Review';
    if (h.contains('arxiv.org')) return 'arXiv AI';
    if (h.contains('techzim.co.zw')) return 'TechZim';
    if (h.contains('disrupt-africa.com')) return 'Disrupt Africa';
    if (h.contains('quantamagazine.org')) return 'Quanta Magazine';
    if (h.contains('spectrum.ieee.org')) return 'IEEE Spectrum';
    return h.isEmpty ? 'Morning Press' : h;
  }

  /// Cleans raw RSS snippets (removing arXiv boilerplate, bare `"Comments"`, or raw HN URL dumps)
  /// so even offline fallback cards read cleanly.
  @visibleForTesting
  static String sanitizeSnippet(
    String raw, {
    required String title,
    required String columnLabel,
    String sourceName = '',
  }) {
    var s = raw.trim();

    // Strip arXiv boilerplate prefix: "arXiv:2612.04372v1 Announce Type: new Abstract: ..."
    s = s.replaceFirst(
      RegExp(
        r'^arXiv:\S+\s+Announce\s+Type:\s*\S+\s+Abstract:\s*',
        caseSensitive: false,
      ),
      '',
    );

    // Format Hacker News RSS metadata cleanly when Groq is offline
    if (s.contains('Article URL:') && s.contains('Comments URL:')) {
      final pts = RegExp(r'Points:\s*(\d+)').firstMatch(s)?.group(1);
      final cmts = RegExp(r'#\s*Comments:\s*(\d+)').firstMatch(s)?.group(1);
      if (pts != null && cmts != null) {
        return 'Trending on Hacker News with $pts points and $cmts community comments. Tap Read Source to explore the discussion.';
      }
      return 'Featured front-page engineering story on Hacker News. Tap Read Source to inspect the article.';
    }

    // Reject useless boilerplate snippets like bare "Comments" or very short fragments
    final lower = s.toLowerCase();
    if (s.isEmpty ||
        lower == 'comments' ||
        lower == 'read more' ||
        s.length < 18) {
      final by = sourceName.isNotEmpty ? ' via $sourceName' : '';
      return 'Featured $columnLabel story$by — open Read Source for the full article.';
    }

    if (s.length > 260) {
      s = '${s.substring(0, 257).trim()}...';
    }
    return s;
  }

  Future<List<RawRssItem>> _fetchAndParseFeed(String feedUrl) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 7);
    try {
      final request = await client.getUrl(Uri.parse(feedUrl));
      request.followRedirects = true;
      request.maxRedirects = 4;
      request.headers.set('User-Agent', 'ZwananeMorningPress/1.2');
      request.headers.set(
        'Accept',
        'application/rss+xml, application/atom+xml, application/xml, text/xml;q=0.9, */*;q=0.8',
      );
      final response = await request.close().timeout(const Duration(seconds: 8));
      if (response.statusCode != HttpStatus.ok) {
        await response.drain<void>().catchError((_) {});
        return const [];
      }
      final bytes = await response.expand((b) => b).toList();
      final xmlBody = utf8.decode(bytes, allowMalformed: true);
      return parseRssOrAtomFeed(xmlBody, maxItems: 8);
    } catch (_) {
      return const [];
    } finally {
      client.close(force: true);
    }
  }

  /// Fast capped HTML head peek (3.5s max, ~48 KB cap) to pull `og:image` / `twitter:image`
  /// for rich editorial card backdrops when RSS feeds omit media tags.
  Future<String> _fetchOgImage(String articleUrl) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 3);
    try {
      final uri = Uri.tryParse(articleUrl);
      if (uri == null || !(uri.isScheme('http') || uri.isScheme('https'))) {
        return '';
      }
      final request = await client.getUrl(uri);
      request.followRedirects = true;
      request.maxRedirects = 3;
      request.headers.set('User-Agent', 'ZwananeMorningPress/1.2');
      final response = await request.close().timeout(const Duration(seconds: 4));
      if (response.statusCode != HttpStatus.ok) {
        await response.drain<void>().catchError((_) {});
        return '';
      }
      final buffer = <int>[];
      await for (final chunk in response.timeout(const Duration(seconds: 4))) {
        buffer.addAll(chunk);
        if (buffer.length >= 48 * 1024) break;
      }
      final html = utf8.decode(buffer, allowMalformed: true);
      return extractOgImageFromHtml(html, baseUri: uri);
    } catch (_) {
      return '';
    } finally {
      client.close(force: true);
    }
  }

  @visibleForTesting
  static String extractOgImageFromHtml(String html, {Uri? baseUri}) {
    final patterns = [
      RegExp(
        '''<meta[^>]+(?:property|name)=["'](?:og:image|twitter:image)["'][^>]+content=["']([^"']+)["']''',
        caseSensitive: false,
      ),
      RegExp(
        '''<meta[^>]+content=["']([^"']+)["'][^>]+(?:property|name)=["'](?:og:image|twitter:image)["']''',
        caseSensitive: false,
      ),
    ];
    for (final rx in patterns) {
      final m = rx.firstMatch(html);
      final candidate = _decodeXmlEntities(m?.group(1) ?? '').trim();
      if (candidate.isEmpty) continue;
      if (candidate.startsWith('http://') || candidate.startsWith('https://')) {
        return candidate;
      }
      if (baseUri != null && candidate.startsWith('/')) {
        return baseUri.resolve(candidate).toString();
      }
    }
    return '';
  }

  /// Zero-dependency RSS 2.0 / RDF & Atom feed parser extracting title, snippet,
  /// URL, formatted publication date, and editorial image URL.
  @visibleForTesting
  static List<RawRssItem> parseRssOrAtomFeed(String xml, {int maxItems = 3}) {
    final List<RawRssItem> out = [];
    final blockRegex = RegExp(
      r'<(?:item|entry)(?:\s[^>]*)?>([\s\S]*?)<\/(?:item|entry)>',
      caseSensitive: false,
    );

    for (final match in blockRegex.allMatches(xml)) {
      if (out.length >= maxItems) break;
      final block = match.group(1) ?? '';

      final title = _extractTagText(block, ['title']);
      if (title.isEmpty) continue;

      String link = _extractTagText(block, ['link']);
      if (link.isEmpty) {
        final hrefMatch = RegExp(
          "<link[^>]+href=[\"']([^\"']+)[\"']",
          caseSensitive: false,
        ).firstMatch(block);
        link = _decodeXmlEntities(hrefMatch?.group(1) ?? '').trim();
      }

      final imageUrl = _extractImageUrlFromBlock(block);
      final rawDate = _extractTagText(
        block,
        ['pubDate', 'published', 'updated', 'dc:date'],
      );
      final formattedDate = formatPubDate(rawDate);

      var rawSnippet = _extractTagText(
        block,
        ['description', 'summary', 'content:encoded', 'content'],
      );
      if (rawSnippet.length > 320) {
        rawSnippet = '${rawSnippet.substring(0, 317).trim()}...';
      }

      out.add(RawRssItem(
        title: title,
        snippet: rawSnippet,
        url: link,
        publishedAt: formattedDate,
        imageUrl: imageUrl,
      ));
    }
    return out;
  }

  static String _extractImageUrlFromBlock(String block) {
    final patterns = [
      RegExp(
        '''<media:content[^>]+url=["']([^"']+)["']''',
        caseSensitive: false,
      ),
      RegExp(
        '''<media:thumbnail[^>]+url=["']([^"']+)["']''',
        caseSensitive: false,
      ),
      RegExp(
        '''<enclosure[^>]+type=["']image/[^"']+["'][^>]+url=["']([^"']+)["']''',
        caseSensitive: false,
      ),
      RegExp(
        '''<enclosure[^>]+url=["']([^"']+\\.(?:jpg|jpeg|png|webp)[^"']*)["']''',
        caseSensitive: false,
      ),
    ];
    for (final rx in patterns) {
      final m = rx.firstMatch(block);
      final url = _decodeXmlEntities(m?.group(1) ?? '').trim();
      if (url.startsWith('http://') || url.startsWith('https://')) {
        return url;
      }
    }

    // Fallback: inspect decoded inline <img src="https://..."> inside description/content
    final decoded = _decodeXmlEntities(block);
    final imgMatch = RegExp(
      '''<img[^>]+src=["'](https?://[^"']+)["']''',
      caseSensitive: false,
    ).firstMatch(decoded);
    final imgUrl = (imgMatch?.group(1) ?? '').trim();
    if (imgUrl.isNotEmpty &&
        !imgUrl.contains('pixel') &&
        !imgUrl.contains('1x1') &&
        !imgUrl.endsWith('.svg')) {
      return imgUrl;
    }
    return '';
  }

  @visibleForTesting
  static String formatPubDate(String raw) {
    final s = raw.trim();
    if (s.isEmpty) return '';
    // Try ISO-8601 first
    final iso = DateTime.tryParse(s);
    if (iso != null) {
      return DateFormat('EEE, dd MMM yyyy HH:mm').format(iso.toLocal());
    }
    // Try RFC-822 / RSS pubDate (e.g. "Fri, 04 Dec 2026 02:12:00 +0000" or GMT)
    try {
      final rfc = HttpDate.parse(s);
      return DateFormat('EEE, dd MMM yyyy HH:mm').format(rfc.toLocal());
    } catch (_) {}
    // Fallback: strip trailing seconds/timezone cleanly from RFC string
    final cleaned = s.replaceFirst(RegExp(r':\d\d\s+(?:GMT|UTC|[+-]\d{4})$'), '');
    return cleaned.length > 26 ? cleaned.substring(0, 26) : cleaned;
  }

  static String _extractTagText(String block, List<String> tags) {
    for (final tag in tags) {
      final escapedTag = RegExp.escape(tag);
      final regex = RegExp(
        '<$escapedTag(?:\\s[^>]*)?>([\\s\\S]*?)<\\/$escapedTag>',
        caseSensitive: false,
      );
      final m = regex.firstMatch(block);
      if (m != null) {
        var val = m.group(1) ?? '';
        val = val.replaceAll(RegExp(r'<!\[CDATA\['), '').replaceAll(']]>', '');
        // Decode entities BEFORE stripping HTML so double-escaped tags like &lt;p&gt; get cleaned
        val = _decodeXmlEntities(val);
        val = val.replaceAll(RegExp(r'<[^>]*>'), ' ');
        val = _decodeXmlEntities(val).replaceAll(RegExp(r'\s+'), ' ').trim();
        if (val.isNotEmpty) return val;
      }
    }
    return '';
  }

  static String _decodeXmlEntities(String input) {
    var out = input
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll('&apos;', "'")
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&ndash;', '–')
        .replaceAll('&mdash;', '—')
        .replaceAll('&hellip;', '...')
        .replaceAll('&lsquo;', '‘')
        .replaceAll('&rsquo;', '’')
        .replaceAll('&ldquo;', '“')
        .replaceAll('&rdquo;', '”');

    out = out.replaceAllMapped(RegExp(r'&#(\d+);'), (m) {
      final code = int.tryParse(m.group(1)!);
      if (code != null && code > 0 && code <= 0x10FFFF) {
        return String.fromCharCode(code);
      }
      return m.group(0)!;
    });

    out = out.replaceAllMapped(RegExp(r'&#x([0-9a-fA-F]+);'), (m) {
      final code = int.tryParse(m.group(1)!, radix: 16);
      if (code != null && code > 0 && code <= 0x10FFFF) {
        return String.fromCharCode(code);
      }
      return m.group(0)!;
    });

    return out;
  }

  /// Extracts a JSON object cleanly even if the model wraps it in markdown fences.
  @visibleForTesting
  static Map<String, dynamic>? parseGroqDigestJson(String raw) {
    var text = raw.trim();
    text = text
        .replaceAll(RegExp(r'^```(?:json)?\s*', caseSensitive: false), '')
        .replaceAll(RegExp(r'\s*```$'), '')
        .trim();
    final start = text.indexOf('{');
    final end = text.lastIndexOf('}');
    if (start < 0 || end <= start) return null;
    try {
      final decoded = jsonDecode(text.substring(start, end + 1));
      if (decoded is Map<String, dynamic>) return decoded;
    } catch (_) {}
    return null;
  }

  Future<List<PressCard>?> _summarizeWithGroqOnceDaily(
    List<PressCard> cards,
  ) async {
    final inputList = [
      for (final c in cards)
        {
          'slot_id': c.slotId,
          'column': c.columnLabel,
          'source': c.sourceName,
          'title': c.title,
          'snippet': c.summary,
        }
    ];

    const systemPrompt =
        'You are the editor of The Morning Press for a computer science student and engineer. '
        'For each story, write: '
        '(1) "summary": a crisp, informative 2-sentence brief (max 42 words) explaining what actually happened — never output raw RSS boilerplate or say "Comments". '
        '(2) "takeaway": ONE sharp, practical takeaway sentence (max 20 words) highlighting why it matters. '
        'Return strict JSON only: {"briefs": {"<slot_id>": {"summary": "...", "takeaway": "..."}}}.';

    for (final model in digestModels) {
      try {
        final reply = await GroqService.instance.runOneShotPrompt(
          systemPrompt: systemPrompt,
          userPrompt: jsonEncode({'items': inputList}),
          modelOverride: model,
          jsonMode: true,
          maxTokens: 1100,
        );
        if (reply == null || reply.isEmpty) continue;

        final decoded = parseGroqDigestJson(reply);
        if (decoded == null) continue;
        final briefs = decoded['briefs'];
        if (briefs is! Map) continue;

        int updatedCount = 0;
        final enriched = cards.map((c) {
          final entry = briefs[c.slotId];
          if (entry is Map) {
            final s = entry['summary']?.toString().trim() ?? '';
            final t = entry['takeaway']?.toString().trim() ?? '';
            if (s.isNotEmpty) {
              updatedCount++;
              return c.copyWith(summary: s, takeaway: t);
            }
          } else if (entry is String && entry.trim().isNotEmpty) {
            updatedCount++;
            return c.copyWith(summary: entry.trim());
          }
          return c;
        }).toList();

        if (updatedCount > 0) return enriched;
      } catch (e) {
        debugPrint('MorningPress Groq ($model) failed: $e');
      }
    }
    return null;
  }
}
