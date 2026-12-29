import 'dart:math';

class Quote {
  final String symbol;
  final String name;
  final double volume;
  final double previous;
  final double open;
  final double close;
  final double changePct;
  String sector;

  Quote({
    required this.symbol,
    required this.name,
    required this.volume,
    required this.previous,
    required this.open,
    required this.close,
    required this.changePct,
    this.sector = '',
  });

  String get country =>
      const {'C': "Côte d'Ivoire", 'S': 'Sénégal', 'B': 'Bénin', 'F': 'Burkina Faso', 'T': 'Togo', 'M': 'Mali', 'N': 'Niger'}[symbol
          .substring(symbol.length - 1)] ??
      '?';

  Map<String, dynamic> toJson() => {
    's': symbol,
    'n': name,
    'v': volume,
    'p': previous,
    'o': open,
    'c': close,
    'x': changePct,
    'sec': sector,
  };

  factory Quote.fromJson(Map<String, dynamic> j) => Quote(
    symbol: j['s'],
    name: j['n'],
    volume: (j['v'] as num).toDouble(),
    previous: (j['p'] as num).toDouble(),
    open: (j['o'] as num).toDouble(),
    close: (j['c'] as num).toDouble(),
    changePct: (j['x'] as num).toDouble(),
    sector: j['sec'] ?? '',
  );
}

class IndexValue {
  final String name;
  final double value;
  final double? changePct;
  IndexValue(this.name, this.value, this.changePct);
}

enum QuoteStatus {
  traded('Échange constaté'),
  noTrade('Aucun échange'),
  suspended('Cotation suspendue'),
  missing('Donnée indisponible');

  final String label;
  const QuoteStatus(this.label);
}

class MarketSnapshot {
  final Map<String, QuoteStatus> excluded;
  final String source, dissemination;
  final DateTime? sessionDate, quotedAt;
  static const alertValidity = Duration(minutes: 30);

  QuoteStatus statusOf(String symbol) => excluded[symbol] ?? (bySymbol(symbol) == null ? QuoteStatus.missing : QuoteStatus.traded);

  // Une séance est une date civile à Abidjan (UTC), pas un instant local.
  bool _currentSession(DateTime now) {
    final day = sessionDate;
    final utc = now.toUtc();
    final stamp = quotedAt?.toUtc();
    bool today(DateTime d) => d.year == utc.year && d.month == utc.month && d.day == utc.day;
    return (day != null || stamp != null) &&
        (day == null || today(day)) &&
        (stamp == null || (today(stamp) && !stamp.isAfter(now) && !stamp.isAfter(fetchedAt)));
  }

  bool actionable(Quote q, DateTime now) {
    final stamp = quotedAt;
    return !closed &&
        stamp != null &&
        _currentSession(now) &&
        !fetchedAt.isAfter(now) &&
        now.difference(stamp) <= alertValidity &&
        bySymbol(q.symbol) == q;
  }

  // Une clôture de séance datée reste valorisable, sans autoriser d'alerte.
  double? valuationPrice(String symbol) {
    final now = DateTime.now();
    if (!_currentSession(now) || fetchedAt.isAfter(now)) return null;
    if (!closed && (quotedAt == null || now.difference(quotedAt!) > alertValidity)) return null;
    return bySymbol(symbol)?.close;
  }

  final String session;
  final bool closed;
  final List<Quote> quotes;
  final List<IndexValue> indices; // BRVM-C, BRVM-30, BRVM-PRES
  final double? tradedValue;
  final double? equityCap;
  final double? bondCap;
  final DateTime fetchedAt;

  MarketSnapshot({
    required this.session,
    Map<String, QuoteStatus> excluded = const {},
    this.source = 'BRVM',
    this.dissemination = 'Délai inconnu',
    this.sessionDate,
    this.quotedAt,
    required this.closed,
    required List<Quote> quotes,
    required this.indices,
    this.tradedValue,
    this.equityCap,
    this.bondCap,
    required this.fetchedAt,
  }) : excluded = Map.of(excluded),
       quotes = [] {
    // Contrôle aussi les anciens caches où les valeurs absentes devenaient 0.
    final seen = <String>{};
    for (final q in quotes) {
      if (q.symbol.isEmpty || !seen.add(q.symbol) || !q.close.isFinite || q.close <= 0 || !q.volume.isFinite || q.volume < 0) {
        this.excluded[q.symbol] = QuoteStatus.missing;
      } else if (q.volume == 0) {
        this.excluded.putIfAbsent(q.symbol, () => QuoteStatus.noTrade);
      }
    }
    this.quotes.addAll(quotes.where((q) => !this.excluded.containsKey(q.symbol)));
  }

  Quote? bySymbol(String s) {
    for (final q in quotes) {
      if (q.symbol == s) return q;
    }
    return null;
  }
}

class Candle {
  final DateTime date;
  final double open, high, low, close, volume;
  Candle(this.date, this.open, this.high, this.low, this.close, this.volume);

  List<dynamic> toJson() => [date.millisecondsSinceEpoch, open, high, low, close, volume];
  factory Candle.fromJson(List<dynamic> j) => Candle(
    DateTime.fromMillisecondsSinceEpoch(j[0] as int),
    (j[1] as num).toDouble(),
    (j[2] as num).toDouble(),
    (j[3] as num).toDouble(),
    (j[4] as num).toDouble(),
    (j[5] as num).toDouble(),
  );
}

class Dividend {
  final String symbol;
  final String company;
  final double? netAmount;
  final double? yieldPct;
  final DateTime? exDate;
  final DateTime? payDate;
  final String status;
  final int? fiscalYear;
  final String? noticeUrl;
  Dividend({
    required this.symbol,
    required this.company,
    this.netAmount,
    this.yieldPct,
    this.exDate,
    this.payDate,
    required this.status,
    this.fiscalYear,
    this.noticeUrl,
  });
}

class NewsItem {
  final DateTime? date;
  final String title;
  final String source; // BRVM Avis, Communiqué, Sika Finance...
  final String url;
  final String company;
  final String summary;
  NewsItem({this.date, required this.title, required this.source, required this.url, this.company = '', this.summary = ''});

  static final _opv = RegExp(
    r"\bOPV\b|offre publique|introduction en bourse|introduction|premi[eè]re cotation|souscription|emprunt obligataire|"
    r"augmentation de capital|appel public|\bIPO\b|\bAPE\b|fractionnement|radiation|privatisation|cession de titres|\bOP[ARE]\b|"
    r"ouvr\w* (?:son|le|leur) capital|c[èe]d\w* \d+[ ,]?\d* ?% de son capital|entr\w* en bourse|"
    r"(?:conqu[êe]te|cotation|cot[ée]e?s?) (?:de|à|sur) la BRVM",
    caseSensitive: false,
  );
  static final _div = RegExp(r'dividende|d[ée]tachement|coupon', caseSensitive: false);

  /// Opérations sur titres : OPV, introductions, emprunts, splits, radiations…
  bool get isOperation => _opv.hasMatch(title) || _opv.hasMatch(summary);
  bool get isDividend => _div.hasMatch(title);
}

/// Dividende à venir (sikafinance) : date peut être nulle (« à préciser »).
class UpcomingDividend {
  final String symbol, company;
  final DateTime? exDate;
  final double? amount, yieldPct;
  UpcomingDividend(this.symbol, this.company, this.exDate, this.amount, this.yieldPct);
}

/// Historique annuel des dividendes (sikafinance, 4 derniers exercices).
class DividendHistory {
  final String symbol, company;
  final Map<int, double?> amount; // exercice -> dividende net
  final Map<int, double?> yieldPct;
  DividendHistory(this.symbol, this.company, this.amount, this.yieldPct);

  /// croissance annuelle moyenne du dividende sur la période (%)
  double? get growth {
    final ys = amount.keys.where((y) => (amount[y] ?? 0) > 0).toList()..sort();
    if (ys.length < 2) return null;
    final a = amount[ys.first]!, b = amount[ys.last]!;
    final n = ys.last - ys.first;
    return (pow(b / a, 1 / n) - 1) * 100;
  }

  int get paidYears => amount.values.where((v) => (v ?? 0) > 0).length;
  double? get last {
    final ys = amount.keys.where((y) => (amount[y] ?? 0) > 0).toList()..sort();
    return ys.isEmpty ? null : amount[ys.last];
  }
}

class DocLink {
  final String title;
  final String url;
  DocLink(this.title, this.url);
}
