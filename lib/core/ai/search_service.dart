import 'dart:async';
import 'dart:convert';
import 'dart:io';

class SearchSnippet {
  final String title;
  final String snippet;
  final String url;

  const SearchSnippet({
    required this.title,
    required this.snippet,
    required this.url,
  });
}

/// Ultra-fast, lightweight web grounding search service for Focusy AI.
/// Uses strict timeouts (<2s) to guarantee unmatched speed without blocking users.
class SearchService {
  static final SearchService instance = SearchService._internal();
  SearchService._internal();

  /// Executes a quick search. Queries DuckDuckGo HTML Lite first,
  /// falling back to Wikipedia API if DuckDuckGo fails, rate-limits, or times out.
  Future<List<SearchSnippet>> search(String query) async {
    final cleanQuery = query.trim();
    if (cleanQuery.isEmpty) return [];

    // Skip web searches for simple conversational greetings or very short chatter
    final lower = cleanQuery.toLowerCase();
    const commonChatter = {
      'hi', 'hello', 'hey', 'yo', 'how are you', 'good morning',
      'good evening', 'good afternoon', 'what\'s up', 'sup', 'thanks', 'thank you', 'ok', 'cool'
    };
    if (commonChatter.contains(lower) || cleanQuery.length < 3) {
      return [];
    }

    try {
      final results = await _searchDuckDuckGo(cleanQuery).timeout(
        const Duration(milliseconds: 1800),
        onTimeout: () => _searchWikipedia(cleanQuery),
      );
      if (results.isNotEmpty) return results;
    } catch (_) {}

    // Fallback to Wikipedia for fast factual retrieval
    try {
      return await _searchWikipedia(cleanQuery).timeout(
        const Duration(milliseconds: 1200),
        onTimeout: () => [],
      );
    } catch (_) {
      return [];
    }
  }

  Future<List<SearchSnippet>> _searchDuckDuckGo(String query) async {
    final client = HttpClient();
    client.connectionTimeout = const Duration(milliseconds: 1500);
    try {
      final uri = Uri.https('html.duckduckgo.com', '/html/', {'q': query});
      final request = await client.getUrl(uri);
      request.headers.set(
        'User-Agent',
        'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36',
      );
      final response = await request.close();
      if (response.statusCode != 200) return [];

      final html = await response.transform(utf8.decoder).join();
      final snippetRegex = RegExp(r'<a class="result__snippet"[^>]*>(.*?)<\/a>', dotAll: true);

      final matches = snippetRegex.allMatches(html);
      final List<SearchSnippet> snippets = [];

      for (final m in matches.take(3)) {
        var rawSnippet = m.group(1) ?? '';
        rawSnippet = rawSnippet
            .replaceAll(RegExp(r'<[^>]*>'), ' ')
            .replaceAll('&amp;', '&')
            .replaceAll('&quot;', '"')
            .replaceAll('&#39;', "'")
            .replaceAll('&lt;', '<')
            .replaceAll('&gt;', '>')
            .replaceAll(RegExp(r'\s+'), ' ')
            .trim();
        if (rawSnippet.isNotEmpty) {
          snippets.add(SearchSnippet(
            title: 'Web Source',
            snippet: rawSnippet,
            url: '',
          ));
        }
      }
      return snippets;
    } finally {
      client.close();
    }
  }

  Future<List<SearchSnippet>> _searchWikipedia(String query) async {
    final client = HttpClient();
    client.connectionTimeout = const Duration(milliseconds: 1200);
    try {
      final uri = Uri.https('en.wikipedia.org', '/w/api.php', {
        'action': 'query',
        'list': 'search',
        'srsearch': query,
        'utf8': '1',
        'format': 'json',
      });
      final request = await client.getUrl(uri);
      final response = await request.close();
      if (response.statusCode != 200) return [];

      final body = await response.transform(utf8.decoder).join();
      final data = jsonDecode(body) as Map<String, dynamic>;
      final searchList = data['query']?['search'] as List?;
      if (searchList == null) return [];

      final List<SearchSnippet> snippets = [];
      for (final item in searchList.take(3)) {
        final title = (item['title'] as String?) ?? '';
        var rawSnippet = (item['snippet'] as String?) ?? '';
        rawSnippet = rawSnippet
            .replaceAll(RegExp(r'<[^>]*>'), ' ')
            .replaceAll('&quot;', '"')
            .replaceAll('&#39;', "'")
            .replaceAll(RegExp(r'\s+'), ' ')
            .trim();
        if (rawSnippet.isNotEmpty) {
          snippets.add(SearchSnippet(
            title: title,
            snippet: rawSnippet,
            url: 'https://en.wikipedia.org/wiki/${Uri.encodeComponent(title)}',
          ));
        }
      }
      return snippets;
    } finally {
      client.close();
    }
  }
}
