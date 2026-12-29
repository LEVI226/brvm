import 'dart:convert';
import 'dart:math';

import 'package:html_unescape/html_unescape_small.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'models.dart';
import 'social.dart';

/// Sources publiques :
///  - brvm.org            : cours du jour, indices, secteurs, dividendes, BOC, AG
///  - sikafinance.com     : historique OHLCV quotidien (fenêtres de 89 jours max)
/// Sur Android/iOS/Windows aucun proxy n'est nécessaire. Sur Flutter Web, les
/// navigateurs bloquent ces sites (CORS) : renseigner un proxy dans Réglages.
class BrvmApi {
  BrvmApi._();
  static final BrvmApi instance = BrvmApi._();

  static const sectors = {
    194: 'Consommation de Base',
    195: 'Consommation Discrétionnaire',
    196: 'Energie',
    197: 'Industriels',
    198: 'Services Financiers',
    199: 'Services Publics',
    200: 'Télécommunications',
  };
  static const _country = {'C': 'ci', 'S': 'sn', 'B': 'bj', 'F': 'bf', 'T': 'tg', 'M': 'ml', 'N': 'ne'};
  static const indexTickers = {'BRVM-C': 'BRVMC', 'BRVM-30': 'BRVM30'};

  String proxy = ''; // ex: https://corsproxy.io/?url=
  final _client = http.Client();
  static const _ua = {'User-Agent': 'Mozilla/5.0 BRVM-Decision/1.0'};

  Uri _u(String url) => Uri.parse(proxy.isEmpty ? url : '$proxy${Uri.encodeComponent(url)}');

  Future<String> _get(String url) => _retry(() async {
    final r = await _client.get(_u(url), headers: _ua).timeout(const Duration(seconds: 40));
    if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode} $url');
    return utf8.decode(r.bodyBytes, allowMalformed: true);
  });

  Future<String> _postJson(String url, Map body) => _retry(() async {
    final r = await _client
        .post(_u(url), headers: {..._ua, 'Content-Type': 'application/json'}, body: jsonEncode(body))
        .timeout(const Duration(seconds: 40));
    if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode} $url');
    return utf8.decode(r.bodyBytes, allowMalformed: true);
  });

  Future<T> _retry<T>(Future<T> Function() f, {int tries = 4}) async {
    Object? last;
    for (var i = 0; i < tries; i++) {
      try {
        return await f();
      } catch (e) {
        last = e;
        await Future.delayed(Duration(milliseconds: 800 * (1 << i)));
      }
    }
    throw Exception('Réseau : $last');
  }

  // ---------------------------------------------------------------- marché
  Future<MarketSnapshot> fetchMarket({bool withSectors = true}) async {
    final h = await _get('https://www.brvm.org/fr/cours-actions/0');
    final snap = parseMarket(h);
    if (withSectors) {
      final prefs = await SharedPreferences.getInstance();
      Map<String, dynamic> map = jsonDecode(prefs.getString('sectors') ?? '{}') as Map<String, dynamic>;
      final stale = DateTime.now().millisecondsSinceEpoch - (prefs.getInt('sectors_ts') ?? 0) > 7 * 86400000;
      if (map.isEmpty || stale) {
        final results = await Future.wait(
          sectors.entries.map((e) async {
            try {
              final page = await _get('https://www.brvm.org/fr/cours-actions/${e.key}');
              return parseQuotes(page).map((q) => MapEntry(q.symbol, e.value));
            } catch (_) {
              return const <MapEntry<String, String>>[];
            }
          }),
        );
        map = {
          for (final r in results)
            for (final e in r) e.key: e.value,
        };
        if (map.isNotEmpty) {
          await prefs.setString('sectors', jsonEncode(map));
          await prefs.setInt('sectors_ts', DateTime.now().millisecondsSinceEpoch);
        }
      }
      for (final q in snap.quotes) {
        q.sector = (map[q.symbol] as String?) ?? '';
      }
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      'last_market',
      jsonEncode({
        'session': snap.session,
        'source': snap.source,
        'dissemination': snap.dissemination,
        'sessionDate': snap.sessionDate?.toIso8601String(),
        'quotedAt': snap.quotedAt?.toUtc().toIso8601String(),
        'excluded': snap.excluded.map((key, value) => MapEntry(key, value.name)),
        'closed': snap.closed,
        'quotes': snap.quotes.map((q) => q.toJson()).toList(),
        'indices': snap.indices.map((i) => [i.name, i.value, i.changePct]).toList(),
        'tv': snap.tradedValue,
        'ec': snap.equityCap,
        'bc': snap.bondCap,
        'ts': snap.fetchedAt.millisecondsSinceEpoch,
      }),
    );
    return snap;
  }

  /// Dernier marché connu (mode hors-ligne).
  Future<MarketSnapshot?> cachedMarket() async {
    final prefs = await SharedPreferences.getInstance();
    final s = prefs.getString('last_market');
    if (s == null) return null;
    final j = jsonDecode(s);
    return MarketSnapshot(
      session: j['sessionDate'] == null ? 'Séance non datée' : (j['session'] ?? ''),
      source: j['source'] ?? 'BRVM',
      dissemination: j['dissemination'] ?? 'Délai inconnu',
      sessionDate: DateTime.tryParse(j['sessionDate'] ?? ''),
      quotedAt: DateTime.tryParse(j['quotedAt'] ?? ''),
      excluded: {
        for (final e in (j['excluded'] as Map? ?? {}).entries)
          e.key as String: QuoteStatus.values.asNameMap()[e.value] ?? QuoteStatus.missing,
      },
      closed: j['closed'] ?? true,
      quotes: (j['quotes'] as List).map((e) => Quote.fromJson(e)).toList(),
      indices: (j['indices'] as List).map((e) => IndexValue(e[0], (e[1] as num).toDouble(), (e[2] as num?)?.toDouble())).toList(),
      tradedValue: (j['tv'] as num?)?.toDouble(),
      equityCap: (j['ec'] as num?)?.toDouble(),
      bondCap: (j['bc'] as num?)?.toDouble(),
      fetchedAt: DateTime.fromMillisecondsSinceEpoch(j['ts']),
    );
  }

  // ------------------------------------------------------------ historique
  static String sikaTicker(String sym) => indexTickers[sym] ?? '$sym.${_country[sym.substring(sym.length - 1)] ?? 'ci'}';

  /// Historique quotidien sur [days] jours, mis en cache localement et
  /// complété de façon incrémentale.
  Future<List<Candle>> fetchHistory(String sym, {int days = 365}) async {
    final prefs = await SharedPreferences.getInstance();
    final key = 'hist_$sym';
    final cached = <int, Candle>{};
    final raw = prefs.getString(key);
    if (raw != null) {
      for (final c in (jsonDecode(raw) as List)) {
        final k = Candle.fromJson(c as List);
        cached[k.date.millisecondsSinceEpoch] = k;
      }
    }
    final today = DateTime.now();
    final wantStart = today.subtract(Duration(days: days));
    DateTime? oldest, newest;
    if (cached.isNotEmpty) {
      final ks = cached.keys.toList()..sort();
      oldest = DateTime.fromMillisecondsSinceEpoch(ks.first);
      newest = DateTime.fromMillisecondsSinceEpoch(ks.last);
    }
    // fenêtres à télécharger
    final ranges = <List<DateTime>>[];
    void addRange(DateTime a, DateTime b) {
      var end = b;
      while (!end.isBefore(a)) {
        var start = end.subtract(const Duration(days: 88));
        if (start.isBefore(a)) start = a;
        ranges.add([start, end]);
        end = start.subtract(const Duration(days: 1));
      }
    }

    final fetchedToday = prefs.getString('${key}_day') == _d(today);
    if (newest == null) {
      addRange(wantStart, today);
    } else {
      if (!fetchedToday) addRange(newest.subtract(const Duration(days: 3)), today);
      if (oldest!.isAfter(wantStart.add(const Duration(days: 7))) && !(prefs.getBool('${key}_start_reached') ?? false)) {
        addRange(wantStart, oldest);
      }
    }
    if (ranges.isNotEmpty) {
      // par lots de 6 requêtes pour ne pas se faire limiter
      final chunks = <List<Candle>>[];
      for (var i = 0; i < ranges.length; i += 6) {
        chunks.addAll(await Future.wait(ranges.sublist(i, min(i + 6, ranges.length)).map((r) => _sikaChunk(sym, r[0], r[1]))));
      }
      var emptyOld = true;
      for (var i = 0; i < chunks.length; i++) {
        for (final c in chunks[i]) {
          cached[c.date.millisecondsSinceEpoch] = c;
        }
        if (ranges[i][0] == wantStart && chunks[i].isNotEmpty) emptyOld = false;
      }
      if (emptyOld && oldest != null) await prefs.setBool('${key}_start_reached', true);
      final list = cached.values.toList()..sort((a, b) => a.date.compareTo(b.date));
      await prefs.setString(key, jsonEncode(list.map((c) => c.toJson()).toList()));
      await prefs.setString('${key}_day', _d(today));
    }
    final list = cached.values.where((c) => !c.date.isBefore(wantStart)).toList()..sort((a, b) => a.date.compareTo(b.date));
    return list;
  }

  static String _d(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  Future<List<Candle>> _sikaChunk(String sym, DateTime a, DateTime b) async {
    final s = await _postJson('https://www.sikafinance.com/api/general/GetHistos', {
      'ticker': sikaTicker(sym),
      'datedeb': _d(a),
      'datefin': _d(b),
      'xperiod': '0',
    });
    return parseSika(s);
  }

  // ------------------------------------------------------------ dividendes
  static const dividendCalendarUrl = 'https://www.brvm.org/fr/esv/paiement-de-dividendes';

  /// Dernier exercice publié, ou historique des paiements depuis [paidSince].
  Future<List<Dividend>> fetchDividends({DateTime? paidSince}) async {
    final rows = <Dividend>[];
    final seenPages = <String>{};
    for (var page = 0; page < (paidSince == null ? 10 : 60); page++) {
      final html = await _get(page == 0 ? dividendCalendarUrl : '$dividendCalendarUrl?page=$page');
      final entries = parseDividends(html);
      if (page == 0 && entries.isEmpty) {
        throw const FormatException('Calendrier officiel BRVM illisible');
      }
      if (entries.isEmpty) break;
      final pageSignature = entries.map((d) => '${d.company}|${d.payDate}').join('\n');
      if (!seenPages.add(pageSignature)) break;
      rows.addAll(entries);
      final earliestYear = paidSince?.year ?? rows.first.payDate!.year;
      if (entries.every((d) => d.payDate!.year < earliestYear)) {
        break;
      }
    }
    final current = rows.map((d) => d.fiscalYear ?? 0).reduce(max);
    final seen = <String>{};
    return rows.where((d) {
      final inCycle = paidSince != null
          ? !d.payDate!.isBefore(paidSince)
          : d.fiscalYear == current || (d.fiscalYear == null && d.payDate!.year == rows.first.payDate!.year);
      return inCycle && seen.add('${d.symbol.isEmpty ? d.company : d.symbol}|${d.exDate}|${d.payDate}');
    }).toList()..sort((a, b) => (b.exDate ?? b.payDate!).compareTo(a.exDate ?? a.payDate!));
  }

  // ------------------------------------------------------------ documents
  Future<List<DocLink>> fetchBoc() async => parsePdfLinks(await _get('https://www.brvm.org/fr/bulletins-officiels-de-la-cote'), 'boc_');
  Future<List<DocLink>> fetchAg() async =>
      parsePdfLinks(await _get('https://www.brvm.org/fr/emetteurs/type-annonces/convocations-assemblees-generales'), 'assemblee');

  // ------------------------------------------------------------ actualités
  /// Avis officiels BRVM (OPV, introductions, premières cotations, splits…).
  Future<List<NewsItem>> fetchAvis({int pages = 2}) async {
    final out = <NewsItem>[];
    for (var p = 0; p < pages; p++) {
      final h = await _get('https://www.brvm.org/fr/marche/avis-et-publications/avis${p > 0 ? '?page=$p' : ''}');
      out.addAll(parseBrvmTable(h, 'Avis BRVM'));
    }
    return out;
  }

  static const annonceTypes = {
    'communiques': 'Communiqué',
    'projets-de-resolution': 'Projet de résolution',
    'convocations-assemblees-generales': 'Assemblée générale',
    'notations-financieres': 'Notation financière',
    'changements-de-dirigeants': 'Changement de dirigeants',
    'franchissements-de-seuil': 'Franchissement de seuil',
  };

  /// Annonces des émetteurs publiées sur brvm.org.
  Future<List<NewsItem>> fetchAnnonces(String type, {int pages = 1}) async {
    final out = <NewsItem>[];
    for (var p = 0; p < pages; p++) {
      final h = await _get('https://www.brvm.org/fr/emetteurs/type-annonces/$type${p > 0 ? '?page=$p' : ''}');
      out.addAll(parseBrvmTable(h, annonceTypes[type] ?? type));
    }
    return out;
  }

  /// OPV / introductions annoncées dans la presse. Indispensable : la BRVM ne
  /// publie son avis qu'à la première cotation, alors que la presse annonce
  /// l'opération (prix, période de souscription) 1 à 2 semaines avant.
  static const pressOpQueries = [
    'OPV BRVM',
    '"offre publique de vente" BRVM',
    'introduction en bourse BRVM',
    'emprunt obligataire souscription UEMOA',
  ];

  Future<List<NewsItem>> fetchPressOperations({int days = 60}) async {
    final out = <NewsItem>[];
    final seen = <String>{};
    await Future.wait(
      pressOpQueries.map((q) async {
        try {
          final h = await _get(
            'https://news.google.com/rss/search?q=${Uri.encodeQueryComponent('$q when:${days}d')}&hl=fr&gl=CI&ceid=CI:fr',
          );
          for (final p in SocialApi.parseRss(h, 'Presse')) {
            final key = p.title.toLowerCase().replaceAll(RegExp(r'[^a-zà-ÿ0-9]'), '');
            if (key.length < 12 || !seen.add(key.substring(0, min(60, key.length)))) continue;
            final title = p.title.endsWith(' - ${p.outlet}') ? p.title.substring(0, p.title.length - p.outlet.length - 3) : p.title;
            out.add(
              NewsItem(
                date: p.date,
                title: title,
                source: 'Presse · ${p.outlet}',
                url: p.url,
                summary: p.text.startsWith(title.substring(0, min(30, title.length))) ? '' : p.text,
              ),
            );
          }
        } catch (_) {}
      }),
    );
    if (out.isEmpty) throw Exception('Presse injoignable');
    return out.where((n) => n.isOperation && isBrvmRelated(n)).toList();
  }

  static final _brvmCtx = RegExp(
    r'BRVM|bourse r[ée]gionale|UEMOA|UMOA|Abidjan|Côte d.Ivoire|Burkina|S[ée]n[ée]gal|B[ée]nin|Togo|Mali|Niger',
    caseSensitive: false,
  );
  static bool isBrvmRelated(NewsItem n) => _brvmCtx.hasMatch('${n.title} ${n.summary} ${n.source}');

  Future<List<NewsItem>> fetchSikaNews() async => parseSikaNews(await _get('https://www.sikafinance.com/marches/actualites_bourse_brvm'));

  /// Détachements à venir + historique 4 ans des dividendes (sikafinance).
  Future<(List<UpcomingDividend>, List<DividendHistory>)> fetchSikaDividends() async =>
      parseSikaDividends(await _get('https://www.sikafinance.com/marches/dividendes'));

  // =============================================================== parseurs
  static List<NewsItem> parseBrvmTable(String h, String source) {
    final out = <NewsItem>[];
    for (final m in RegExp(r'<tr class="(?:odd|even)[^"]*">(.*?)</tr>', dotAll: true).allMatches(h)) {
      final row = m.group(1)!;
      String cell(String cls) {
        final c = RegExp('<td class="views-field views-field-$cls[^"]*"[^>]*>(.*?)</td>', dotAll: true).firstMatch(row);
        return c == null ? '' : txt(c.group(1)!);
      }

      final d = RegExp(r'content="(\d{4}-\d{2}-\d{2})T').firstMatch(row);
      final pdf = RegExp(r'href="(https?://[^"]+)"').firstMatch(row);
      final title = cell('title');
      if (title.isEmpty) continue;
      out.add(
        NewsItem(
          date: d != null ? DateTime.tryParse(d.group(1)!) : null,
          title: title,
          source: source,
          url: pdf?.group(1) ?? '',
          company: cell('og-group-ref'),
        ),
      );
    }
    return out;
  }

  static List<NewsItem> parseSikaNews(String h) {
    final out = <NewsItem>[];
    for (final m in RegExp(r'<li class="news-item">(.*?)</li>', dotAll: true).allMatches(h)) {
      final it = m.group(1)!;
      final t = RegExp(r'class="news-title" href="([^"]+)"[^>]*>(.*?)</a>', dotAll: true).firstMatch(it);
      if (t == null) continue;
      final c = RegExp(r'class="news-chapeau"[^>]*>(.*?)</div>', dotAll: true).firstMatch(it);
      final d = RegExp(r'datetime="([^"]+)"').firstMatch(it);
      out.add(
        NewsItem(
          date: d != null ? DateTime.tryParse(d.group(1)!) : null,
          title: txt(t.group(2)!),
          source: 'Sika Finance',
          url: 'https://www.sikafinance.com${t.group(1)}',
          summary: c != null ? txt(c.group(1)!) : '',
        ),
      );
    }
    return out;
  }

  static (List<UpcomingDividend>, List<DividendHistory>) parseSikaDividends(String h) {
    final up = <UpcomingDividend>[];
    final hist = <DividendHistory>[];
    String sym(String s) => RegExp(r'cotation_([A-Z0-9]+)\.').firstMatch(s)?.group(1) ?? '';
    final t1 = RegExp(r'id="tbdDiv">(.*?)</table>', dotAll: true).firstMatch(h);
    if (t1 != null) {
      for (final r in RegExp(r'<tr>(.*?)</tr>', dotAll: true).allMatches(t1.group(1)!)) {
        final c = RegExp(r'<td[^>]*>(.*?)</td>', dotAll: true).allMatches(r.group(1)!).map((e) => e.group(1)!).toList();
        if (c.length < 4) continue;
        final dm = RegExp(r'(\d{2})/(\d{2})/(\d{4})').firstMatch(txt(c[0]));
        up.add(
          UpcomingDividend(
            sym(c[1]),
            txt(c[1]),
            dm != null ? DateTime(int.parse(dm.group(3)!), int.parse(dm.group(2)!), int.parse(dm.group(1)!)) : null,
            numOf(c[2]),
            numOf(c[3]),
          ),
        );
      }
    }
    final t2 = RegExp(r'id="tblDiv2">(.*?)</table>', dotAll: true).firstMatch(h);
    if (t2 != null) {
      final years = RegExp(r'Div\. (\d{4})').allMatches(t2.group(1)!).map((e) => int.parse(e.group(1)!)).toList();
      for (final r in RegExp(r'<tr>(.*?)</tr>', dotAll: true).allMatches(t2.group(1)!)) {
        final c = RegExp(r'<td[^>]*>(.*?)</td>', dotAll: true).allMatches(r.group(1)!).map((e) => e.group(1)!).toList();
        if (c.length < 1 + years.length * 2) continue;
        final am = <int, double?>{}, yl = <int, double?>{};
        for (var i = 0; i < years.length; i++) {
          am[years[i]] = numOf(c[1 + 2 * i]);
          yl[years[i]] = numOf(c[2 + 2 * i]);
        }
        final s = sym(c[0]);
        if (s.isNotEmpty) hist.add(DividendHistory(s, txt(c[0]), am, yl));
      }
    }
    return (up, hist);
  }

  static final _unesc = HtmlUnescape();
  static String txt(String s) => _unesc.convert(s.replaceAll(RegExp(r'<[^>]+>'), '')).replaceAll('\u00a0', ' ').trim();
  static double? numOf(String s) {
    final t = txt(s).replaceAll('FCFA', '').replaceAll('%', '').replaceAll(RegExp(r'[\s\u202f]'), '').replaceAll(',', '.');
    final value = double.tryParse(t);
    return value != null && value.isFinite ? value : null;
  }

  static double? _price(String raw) {
    final value = txt(raw);
    if (!RegExp(r'^(?:\d+|\d{1,3}(?:[ \u202f]\d{3})+)(?:[.,]\d+)?(?:\s*FCFA)?$').hasMatch(value)) return null;
    return numOf(value);
  }

  static List<Quote> parseQuotes(String h, {Map<String, QuoteStatus>? excluded}) {
    final i = h.lastIndexOf('<table class="table table-hover');
    if (i < 0) return [];
    final end = h.indexOf('</table>', i);
    final body = h.substring(i, end < 0 ? h.length : end);
    final out = <Quote>[];
    for (final row in RegExp(r'<tr\b[^>]*>(.*?)</tr>', dotAll: true).allMatches(body)) {
      final c = RegExp(r'<td[^>]*>(.*?)</td>', dotAll: true).allMatches(row.group(1)!).map((m) => m.group(1)!).toList();
      if (c.isEmpty) continue;
      final symbol = txt(c.first);
      if (!RegExp(r'^[A-Z][A-Z0-9]+$').hasMatch(symbol)) continue;
      final fields = c.skip(2).map(txt).join(' ').toLowerCase();
      final volume = c.length > 2 ? _price(c[2]) : null;
      final close = c.length > 5 ? _price(c[5]) : null;
      final previous = c.length > 3 ? _price(c[3]) : null;
      final open = c.length > 4 ? _price(c[4]) : null;
      final change = c.length > 6 ? numOf(c[6]) : null;
      if (RegExp(r'\bsusp(?:end|ens|\b)').hasMatch(fields)) {
        excluded?[symbol] = QuoteStatus.suspended;
      } else if (volume == 0 || RegExp(r'(?:sans|aucun) [ée]change|non cot[ée]').hasMatch(fields)) {
        excluded?[symbol] = QuoteStatus.noTrade;
      } else if (volume == null ||
          close == null ||
          close <= 0 ||
          previous == null ||
          previous <= 0 ||
          open == null ||
          open <= 0 ||
          change == null) {
        excluded?[symbol] = QuoteStatus.missing;
      } else {
        out.add(Quote(symbol: symbol, name: txt(c[1]), volume: volume, previous: previous, open: open, close: close, changePct: change));
      }
    }
    return out;
  }

  static MarketSnapshot parseMarket(String h) {
    final excluded = <String, QuoteStatus>{};
    final quotes = parseQuotes(h, excluded: excluded);
    final i = h.indexOf('class="activity table');
    final indices = <IndexValue>[];
    double? tv, ec, bc;
    if (i >= 0) {
      final body = h.substring(i, h.indexOf('</table>', i));
      for (final row in RegExp(r'<tr>(.*?)</tr>', dotAll: true).allMatches(body)) {
        final c = RegExp(r'<td[^>]*>(.*?)</td>', dotAll: true).allMatches(row.group(1)!).map((m) => m.group(1)!).toList();
        if (c.length < 2) continue;
        final label = txt(c[0]);
        final v = numOf(c[1]);
        if (label.startsWith('BRVM')) {
          if (v != null && v > 0) indices.add(IndexValue(label, v, c.length > 2 ? numOf(c[2]) : null));
        } else if (label.contains('transactions')) {
          tv = v;
        } else if (label.contains('Actions')) {
          ec = v;
        } else if (label.contains('obligations')) {
          bc = v;
        }
      }
    }
    // Le bandeau et « dernière mise à jour » datent la page, pas les échanges.
    return MarketSnapshot(
      source: 'brvm.org',
      dissemination: 'Page publique · délai inconnu',
      session: 'Séance non datée',
      closed: h.contains('seance-fermee') || !h.contains('seance-ouverte'),
      excluded: excluded,
      quotes: quotes,
      indices: indices,
      tradedValue: tv,
      equityCap: ec,
      bondCap: bc,
      fetchedAt: DateTime.now(),
    );
  }

  static List<Candle> parseSika(String s) {
    final j = jsonDecode(s);
    if (j is! Map || j['lst'] is! List) return [];
    return (j['lst'] as List).map((x) {
      final p = (x['Date'] as String).split('/');
      return Candle(
        DateTime(int.parse(p[2]), int.parse(p[1]), int.parse(p[0])),
        (x['Open'] as num).toDouble(),
        (x['High'] as num).toDouble(),
        (x['Low'] as num).toDouble(),
        (x['Close'] as num).toDouble(),
        (x['Volume'] as num).toDouble(),
      );
    }).toList();
  }

  static List<Dividend> parseDividends(String h) {
    final out = <Dividend>[];
    for (final row in RegExp(r'<tr\b[^>]*>(.*?)</tr>', dotAll: true).allMatches(h)) {
      final cells = {
        for (final cell in RegExp(
          r'<td class="views-field views-field-([^" ]+)[^"]*"[^>]*>(.*?)</td>',
          dotAll: true,
        ).allMatches(row.group(1)!))
          cell.group(1)!: cell.group(2)!,
      };
      final company = txt(cells['field-emetteur-esv'] ?? '');
      if (company.isEmpty || txt(cells['field-body-1'] ?? '').isNotEmpty) continue;

      DateTime? date(String field) {
        final value = RegExp(r'content="(\d{4}-\d{2}-\d{2})T').firstMatch(cells[field] ?? '')?.group(1);
        return value == null ? null : DateTime.tryParse(value);
      }

      final payDate = date('field-date-de-paiement-esv');
      if (payDate == null) continue;
      final href = RegExp(r'href="([^"]+)"').firstMatch(cells['field-avis-dividende-esv'] ?? '')?.group(1);
      final notice = href == null ? null : Uri.parse(dividendCalendarUrl).resolve(_unesc.convert(href));
      final net = txt(cells['field-montant-du-dividende-net'] ?? '').replaceAll(RegExp(r'F\s*CFA|XOF'), '');
      out.add(
        Dividend(
          symbol: _dividendSymbols[company.toUpperCase()] ?? '',
          company: company,
          netAmount: numOf(net),
          exDate: date('field-date-ex-dividende'),
          payDate: payDate,
          status: 'BRVM',
          fiscalYear: date('field-exercice-comptable-esv')?.year,
          noticeUrl: notice?.scheme == 'https' && notice?.host == 'www.brvm.org' ? notice.toString() : null,
        ),
      );
    }
    return out;
  }

  // La colonne Action de la BRVM est souvent vide et certains noms sont anciens.
  static const _dividendSymbols = {
    'BANK OF AFRICA BF': 'BOABF',
    'BANK OF AFRICA BN': 'BOAB',
    'BANK OF AFRICA CI': 'BOAC',
    'BANK OF AFRICA ML': 'BOAM',
    'BANK OF AFRICA SN': 'BOAS',
    'BICI CI': 'BICC',
    'BIIC': 'BICB',
    'BOLLORE TRANSPORT & LOGISTICS': 'SDSC',
    'CFAO MOTORS CI': 'CFAC',
    'CIE CI': 'CIEC',
    'CORIS BANK INTERNATIONAL': 'CBIBF',
    'ECOBANK CI': 'ECOC',
    'ECOBANK TG': 'ETIT',
    'FILTISAC CI': 'FTSC',
    'LNB': 'LNBB',
    'NEI-CEDA CI': 'NEIC',
    'NESTLE CI': 'NTLC',
    'NSBC': 'NSBC',
    'ONATEL BF': 'ONTBF',
    'ORANGE CI': 'ORAC',
    'PALM CI': 'PALC',
    'SAPH CI': 'SPHC',
    'SERVAIR ABIDJAN CI': 'ABJC',
    'SGCI': 'SGBC',
    'SIB': 'SIBC',
    'SICABLE': 'CABC',
    'SITAB': 'STBC',
    'SMB': 'SMBC',
    'SODECI': 'SDCC',
    'SOGB': 'SOGC',
    'SOLIBRA': 'SLBC',
    'SONATEL': 'SNTS',
    'TOTAL': 'TTLC',
    'TOTAL SENEGAL S.A.': 'TTLS',
    'TRACTAFRIC CI': 'PRSC',
    'VIVO ENERGY CI': 'SHEC',
  };

  static List<DocLink> parsePdfLinks(String h, String pattern) {
    final urls = RegExp(
      r'href="(https://www\.brvm\.org/sites/default/files/[^"]+\.pdf)"',
    ).allMatches(h).map((m) => m.group(1)!).where((u) => u.contains(pattern)).toSet().toList()..sort((a, b) => b.compareTo(a));
    return urls.map((u) {
      var name = Uri.decodeComponent(u.split('/').last).replaceAll('.pdf', '');
      final boc = RegExp(r'boc_(\d{4})(\d{2})(\d{2})').firstMatch(name);
      if (boc != null) {
        name = 'BOC du ${boc.group(3)}/${boc.group(2)}/${boc.group(1)}';
      } else {
        name = name.replaceAll('_-_', ' – ').replaceAll('_', ' ');
      }
      return DocLink(name, u);
    }).toList();
  }
}
