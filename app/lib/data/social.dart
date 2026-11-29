import 'dart:convert';

import 'package:html_unescape/html_unescape_small.dart';
import 'package:http/http.dart' as http;

import '../ai/llm.dart';
import 'brvm_api.dart';

/// Un message « social » : article de presse, vidéo YouTube ou post X.
class SocialPost {
  final String source; // Presse, YouTube, X
  final String outlet; // média / chaîne / compte
  final String title;
  final String text;
  final String url;
  final DateTime? date;
  final int? views;
  late final double sentiment = Sentiment.score('$title $text');
  SocialPost({required this.source, required this.outlet, required this.title, this.text = '', required this.url, this.date, this.views});
}

class SocialReport {
  final String query;
  final List<SocialPost> posts;
  final Map<String, String> errors; // source -> erreur
  final String? xSummary; // synthèse X via Grok (optionnelle)
  final List<String> xCitations;
  SocialReport(this.query, this.posts, this.errors, {this.xSummary, this.xCitations = const []});

  int get positives => posts.where((p) => p.sentiment > 0.15).length;
  int get negatives => posts.where((p) => p.sentiment < -0.15).length;
  int get neutrals => posts.length - positives - negatives;

  /// -100..100 : moyenne des sentiments
  int get index => posts.isEmpty ? 0 : (posts.map((p) => p.sentiment).reduce((a, b) => a + b) / posts.length * 100).round();

  /// mentions sur 7 jours vs 7 jours précédents
  (int, int) get buzz {
    final now = DateTime.now();
    final a = posts.where((p) => p.date != null && now.difference(p.date!).inDays < 7).length;
    final b = posts.where((p) => p.date != null && now.difference(p.date!).inDays >= 7 && now.difference(p.date!).inDays < 14).length;
    return (a, b);
  }

  Map<String, int> get byOutlet {
    final m = <String, int>{};
    for (final p in posts) {
      m[p.outlet] = (m[p.outlet] ?? 0) + 1;
    }
    return Map.fromEntries(m.entries.toList()..sort((a, b) => b.value.compareTo(a.value)));
  }

  String toPrompt() => [
    'Buzz social/presse 30 jours pour "$query": ${posts.length} mentions, indice de ton $index/100 '
        '($positives positives, $negatives négatives), 7j: ${buzz.$1} vs 7j précédents: ${buzz.$2}',
    for (final p in posts.take(25)) '- [${p.source}/${p.outlet}] ${p.date?.toIso8601String().substring(0, 10) ?? ''} ${p.title}',
    if (xSummary != null) 'Synthèse X (Grok): $xSummary',
  ].join('\n');
}

/// Sentiment lexical FR/EN orienté marchés — local, sans IA, transparent.
class Sentiment {
  static const _pos = [
    'hausse',
    'progresse',
    'progression',
    'bond',
    'rebond',
    'record',
    'bénéfice',
    'benefice',
    'croissance',
    'hausse du dividende',
    'dividende en hausse',
    'performance',
    'surperform',
    'gagne',
    'gain',
    'envol',
    'grimpe',
    'solide',
    'renforce',
    'succès',
    'succes',
    'sursouscri',
    'excédent',
    'amélior',
    'amelior',
    'résultat net en hausse',
    'propulse',
    'relief',
    'à contre-courant',
    'acquisition',
    'expansion',
    'investissement',
    'notation relevée',
    'relève',
    'positive',
    'optimis',
    'rally',
    'surge',
    'profit',
    'beat',
    'upgrade',
  ];
  static const _neg = [
    'baisse',
    'recul',
    'repli',
    'chute',
    'plonge',
    'perte',
    'pertes',
    'déficit',
    'deficit',
    'dégrad',
    'degrad',
    'suspension',
    'suspendu',
    'sanction',
    'crise',
    'risque',
    'inquiét',
    'inquiet',
    'sous pression',
    'pression',
    'effondr',
    'dévisse',
    'devisse',
    'radiation',
    'litige',
    'fraude',
    'retard',
    'défaut',
    'defaut',
    'abaisse',
    'négative',
    'negative',
    'morose',
    'tension',
    'perdu',
    'perdus',
    'decline',
    'loss',
    'downgrade',
    'plunge',
    'drop',
    'warning',
  ];

  /// Renvoie un score dans [-1, 1].
  static double score(String text) {
    final t = text.toLowerCase();
    var p = 0, n = 0;
    for (final w in _pos) {
      if (t.contains(w)) p++;
    }
    for (final w in _neg) {
      if (t.contains(w)) n++;
    }
    if (p + n == 0) return 0;
    return (p - n) / (p + n);
  }
}

class SocialApi {
  SocialApi._();
  static final SocialApi instance = SocialApi._();
  final _client = http.Client();
  static final _unesc = HtmlUnescape();
  static const _ua = {
    'User-Agent': 'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 Chrome/130 Mobile Safari/537.36',
    'Accept-Language': 'fr-FR,fr;q=0.9',
  };

  /// YouTube sert une page mobile sans ytInitialData aux UA mobiles :
  /// on se présente comme un navigateur de bureau.
  static const _desktopUa = {
    'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0 Safari/537.36',
    'Accept-Language': 'fr-FR,fr;q=0.9',
  };

  Future<String> _get(String url, {bool desktop = false}) async {
    Object? last;
    for (var i = 0; i < 3; i++) {
      try {
        final p = BrvmApi.instance.proxy;
        final r = await _client
            .get(Uri.parse(p.isEmpty ? url : '$p${Uri.encodeComponent(url)}'), headers: desktop ? _desktopUa : _ua)
            .timeout(const Duration(seconds: 30));
        if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
        return utf8.decode(r.bodyBytes, allowMalformed: true);
      } catch (e) {
        last = e;
        await Future.delayed(Duration(milliseconds: 700 * (1 << i)));
      }
    }
    throw Exception('$last');
  }

  /// Requête pertinente pour un titre : nom court de la société + BRVM.
  static String queryFor(String symbol, String? name) {
    if (name == null || name.isEmpty) return '$symbol BRVM';
    const stop = {
      'COTE',
      "D'IVOIRE",
      'IVOIRE',
      'SENEGAL',
      'BENIN',
      'BURKINA',
      'FASO',
      'MALI',
      'NIGER',
      'TOGO',
      'CI',
      'SA',
      'DU',
      'DE',
      'LA',
      'LE',
      'ET',
    };
    final words = name.replaceAll('’', "'").split(RegExp(r'\s+')).where((w) => !stop.contains(w.toUpperCase())).take(3).join(' ');
    return '"$words" BRVM';
  }

  Future<SocialReport> search(String query, {bool youtube = true, bool press = true, bool x = true}) async {
    final errors = <String, String>{};
    final posts = <SocialPost>[];
    Future<void> run(String name, Future<List<SocialPost>> Function() f) async {
      try {
        posts.addAll(await f());
      } catch (e) {
        errors[name] = '$e';
      }
    }

    String? xs;
    var cites = <String>[];
    await Future.wait([
      if (press) run('Google Actualités', () => googleNews(query)),
      if (press) run('Bing Actualités', () => bingNews(query)),
      if (youtube) run('YouTube', () => youtubeSearch(query)),
      if (x && LlmConfig.instance.isReady(Provider.grok))
        () async {
          try {
            final (s, c) = await xViaGrok(query);
            xs = s;
            cites = c;
          } catch (e) {
            errors['X (Grok)'] = '$e';
          }
        }(),
    ]);
    // dédoublonnage par titre normalisé
    final seen = <String>{};
    final cut = DateTime.now().subtract(const Duration(days: 31));
    final out =
        posts
            .where((p) => p.date == null || p.date!.isAfter(cut))
            .where((p) => seen.add(p.title.toLowerCase().replaceAll(RegExp(r'\W'), '')))
            .toList()
          ..sort((a, b) => (b.date ?? DateTime(1900)).compareTo(a.date ?? DateTime(1900)));
    return SocialReport(query, out, errors, xSummary: xs, xCitations: cites);
  }

  // ---------------------------------------------------------------- presse
  Future<List<SocialPost>> googleNews(String q) async {
    final h = await _get('https://news.google.com/rss/search?q=${Uri.encodeQueryComponent('$q when:30d')}&hl=fr&gl=CI&ceid=CI:fr');
    return parseRss(h, 'Presse');
  }

  Future<List<SocialPost>> bingNews(String q) async {
    final h = await _get('https://www.bing.com/news/search?q=${Uri.encodeQueryComponent(q)}&format=rss&setlang=fr&qft=interval%3d%228%22');
    return parseRss(h, 'Presse');
  }

  static String _t(String s) => _unesc0(s).replaceAll(RegExp('[\u200b\u200e\u200f\ufeff]'), '');
  static String _unesc0(String s) => _unesc
      .convert(_unesc.convert(s.replaceAll(RegExp(r'<!\[CDATA\[|\]\]>'), '')).replaceAll(RegExp(r'<[^>]+>'), ' '))
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  static List<SocialPost> parseRss(String h, String source) {
    final out = <SocialPost>[];
    for (final m in RegExp(r'<item>(.*?)</item>', dotAll: true).allMatches(h)) {
      final it = m.group(1)!;
      String tag(String t) => RegExp('<$t[^>]*>(.*?)</$t>', dotAll: true).firstMatch(it)?.group(1) ?? '';
      var title = _t(tag('title'));
      var outlet = _t(tag('source'));
      if (outlet.isEmpty) outlet = _t(tag('News:Source'));
      // Google suffixe « - Média »
      final dash = title.lastIndexOf(' - ');
      if (dash > 20 && (outlet.isEmpty || title.substring(dash + 3) == outlet)) {
        outlet = outlet.isEmpty ? title.substring(dash + 3) : outlet;
        title = title.substring(0, dash);
      }
      final desc = _t(tag('description'));
      out.add(
        SocialPost(
          source: source,
          outlet: outlet.isEmpty ? 'Presse' : outlet,
          title: title,
          text: desc.startsWith(title) ? '' : desc,
          url: _t(tag('link')),
          date: _rfc822(tag('pubDate')),
        ),
      );
    }
    return out;
  }

  static DateTime? _rfc822(String s) {
    final m = RegExp(r'(\d{1,2}) (\w{3}) (\d{4}) (\d{2}):(\d{2})').firstMatch(s);
    if (m == null) return null;
    const mo = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    final i = mo.indexOf(m.group(2)!);
    if (i < 0) return null;
    return DateTime.utc(int.parse(m.group(3)!), i + 1, int.parse(m.group(1)!), int.parse(m.group(4)!), int.parse(m.group(5)!));
  }

  // ---------------------------------------------------------------- YouTube
  /// Recherche YouTube filtrée « ce mois-ci » (sp=EgIIBA%3D%3D), sans clé.
  Future<List<SocialPost>> youtubeSearch(String q) async => parseYoutube(
    await _get(
      'https://www.youtube.com/results?search_query=${Uri.encodeQueryComponent(q)}&sp=EgIIBA%253D%253D&hl=fr&gl=CI',
      desktop: true,
    ),
  );

  static List<SocialPost> parseYoutube(String h) {
    final i = h.indexOf('var ytInitialData = ');
    if (i < 0) return [];
    final j = h.indexOf(';</script>', i);
    final data = jsonDecode(h.substring(i + 20, j));
    final vids = <Map>[];
    void walk(dynamic o) {
      if (o is Map) {
        if (o['videoRenderer'] is Map) vids.add(o['videoRenderer']);
        o.values.forEach(walk);
      } else if (o is List) {
        o.forEach(walk);
      }
    }

    walk(data);
    String run(dynamic o) => (o?['runs'] as List?)?.map((e) => e['text']).join() ?? (o?['simpleText'] ?? '');
    return [
      for (final v in vids)
        SocialPost(
          source: 'YouTube',
          outlet: run(v['ownerText']),
          title: run(v['title']),
          text: ((v['detailedMetadataSnippets'] as List?)?.isNotEmpty ?? false) ? run(v['detailedMetadataSnippets'][0]['snippetText']) : '',
          url: 'https://www.youtube.com/watch?v=${v['videoId']}',
          date: relativeDate(run(v['publishedTimeText'])),
          views: int.tryParse(run(v['viewCountText']).replaceAll(RegExp(r'[^0-9]'), '')),
        ),
    ];
  }

  /// « il y a 18 h », « il y a 2 sem. », « 3 days ago »…
  static DateTime? relativeDate(String s, {DateTime? now}) {
    final m = RegExp(r'(\d+)\s*(min|h|heure|j|jour|sem|mois|an|minute|hour|day|week|month|year)', caseSensitive: false).firstMatch(s);
    if (m == null) return null;
    final n = int.parse(m.group(1)!);
    final u = m.group(2)!.toLowerCase();
    final d = switch (u) {
      'min' || 'minute' => Duration(minutes: n),
      'h' || 'heure' || 'hour' => Duration(hours: n),
      'j' || 'jour' || 'day' => Duration(days: n),
      'sem' || 'week' => Duration(days: 7 * n),
      'mois' || 'month' => Duration(days: 30 * n),
      _ => Duration(days: 365 * n),
    };
    return (now ?? DateTime.now()).subtract(d);
  }

  // ---------------------------------------------------------------- X
  /// X/Twitter via l'outil x_search de l'API xAI (clé Grok requise).
  Future<(String, List<String>)> xViaGrok(String q) async {
    final cfg = LlmConfig.instance;
    final now = DateTime.now();
    String d(DateTime x) => x.toIso8601String().substring(0, 10);
    final r = await _client
        .post(
          Uri.parse('https://api.x.ai/v1/responses'),
          headers: {'content-type': 'application/json', 'authorization': 'Bearer ${cfg.keys[Provider.grok]}'},
          body: jsonEncode({
            'model': cfg.models[Provider.grok],
            'input':
                'Que disent les gens sur X à propos de $q (Bourse BRVM, UEMOA) ces 30 derniers jours ? '
                'Réponds en français en 6 puces max : thèmes, ton (positif/négatif), comptes influents. Cite les posts.',
            'tools': [
              {'type': 'x_search', 'from_date': d(now.subtract(const Duration(days: 30))), 'to_date': d(now)},
            ],
          }),
        )
        .timeout(const Duration(seconds: 120));
    if (r.statusCode >= 300) throw Exception('xAI HTTP ${r.statusCode}: ${utf8.decode(r.bodyBytes)}');
    final j = jsonDecode(utf8.decode(r.bodyBytes));
    final texts = <String>[];
    final cites = <String>{};
    for (final o in (j['output'] as List? ?? [])) {
      if (o['type'] == 'message') {
        for (final c in (o['content'] as List? ?? [])) {
          if (c['text'] != null) texts.add(c['text']);
          for (final a in (c['annotations'] as List? ?? [])) {
            if (a['url'] != null) cites.add(a['url']);
          }
        }
      }
    }
    for (final c in (j['citations'] as List? ?? [])) {
      cites.add(c is String ? c : (c['url'] ?? '').toString());
    }
    return (texts.join('\n').trim(), cites.where((e) => e.isNotEmpty).toList());
  }
}
