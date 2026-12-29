import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'alerts/engine.dart';
import 'analysis/buy_plan.dart';
import 'data/brvm_api.dart';
import 'data/corporate_actions.dart';
import 'data/models.dart';

class MarketStore extends ChangeNotifier {
  MarketStore._();
  static final MarketStore instance = MarketStore._();

  MarketSnapshot? market;
  List<Dividend> dividends = [];

  /// BRVM-C sur ~3 mois pour le graphe d'en-tête.
  List<Candle> indexHistory = [];
  List<UpcomingDividend> upcoming = [];
  Map<String, DividendHistory> divHistory = {};
  List<NewsItem> news = [];
  bool newsLoading = false;
  String? newsError;
  DateTime? newsAt;
  bool loading = false;
  String? error;
  bool offline = false;
  Timer? _timer;
  int refreshMinutes = 15;

  /// Rendement médian de la cote (dernier exercice, sikafinance).
  double? get medianYield {
    final ys =
        divHistory.values
            .map((d) => d.yieldPct.entries.where((e) => e.value != null).toList())
            .where((l) => l.isNotEmpty)
            .map((l) => (l..sort((a, b) => a.key.compareTo(b.key))).last.value!)
            .toList()
          ..sort();
    return ys.isEmpty ? null : ys[ys.length ~/ 2];
  }

  Map<String, double> get prices => {for (final q in market?.quotes ?? <Quote>[]) q.symbol: q.close};

  static DateTime? quoteDate(MarketSnapshot? snapshot, String symbol) {
    if (snapshot == null || snapshot.bySymbol(symbol) == null) return null;
    return snapshot.sessionDate ?? snapshot.quotedAt?.toUtc();
  }

  /// Sépare le montant de la source de celui comparable au cours choisi.
  ({double? amount, double? comparable, FigureSource source}) dividendFigure(String sym, {required DateTime? priceDate}) {
    final official = dividends.where((d) => d.symbol == sym && d.netAmount != null).toList()
      ..sort((a, b) => (b.exDate ?? DateTime(1900)).compareTo(a.exDate ?? DateTime(1900)));
    final latest = official.firstOrNull;
    if (latest != null) {
      return (amount: latest.netAmount, comparable: officialDividendOnPriceBasis(latest, priceDate), source: FigureSource.official);
    }
    final est = divHistory[sym]?.last;
    return (amount: est, comparable: estimatedDividendOnPriceBasis(sym, est, priceDate),
        source: est == null ? FigureSource.unavailable : FigureSource.estimated);
  }

  double? lastDividend(String sym, {DateTime? priceDate}) =>
      dividendFigure(sym, priceDate: priceDate ?? quoteDate(market, sym)).comparable;

  Future<void> init() async {
    final p = await SharedPreferences.getInstance();
    BrvmApi.instance.proxy = p.getString('proxy') ?? (kIsWeb ? 'https://corsproxy.io/?url=' : '');
    refreshMinutes = p.getInt('refresh_min') ?? 15;
    try {
      market = await BrvmApi.instance.cachedMarket();
    } catch (_) {
      // Un cache illisible ne doit pas empêcher le chargement réseau.
      market = null;
    }
    offline = market != null;
    notifyListeners();
    await refresh();
    _schedule();
  }

  void _schedule() {
    _timer?.cancel();
    if (refreshMinutes > 0) {
      _timer = Timer.periodic(Duration(minutes: refreshMinutes), (_) => refresh());
    }
  }

  Future<void> setSettings({required String proxy, required int minutes}) async {
    final p = await SharedPreferences.getInstance();
    await p.setString('proxy', proxy);
    await p.setInt('refresh_min', minutes);
    BrvmApi.instance.proxy = proxy;
    refreshMinutes = minutes;
    _schedule();
    notifyListeners();
  }

  /// Injection de données de test (dev uniquement, voir lib/dev/fixtures.dart).
  void debugSet(MarketSnapshot? m, {String? error}) {
    market = m;
    this.error = error;
    offline = error != null;
    loading = false;
    notifyListeners();
  }

  Future<void> refresh() async {
    if (loading) return;
    loading = true;
    error = null;
    notifyListeners();
    try {
      market = await BrvmApi.instance.fetchMarket();
      offline = false;
      notifyListeners();
      // Ni le cache ni une erreur de dividendes ne participent à la décision prix.
      final now = DateTime.now();
      final docs = now.difference(_lastAlertCheck).inMinutes >= 10;
      if (docs) _lastAlertCheck = now;
      unawaited(AlertEngine.run(market: market, includeContent: docs).then<void>((_) {}, onError: (_) {}));
    } catch (e) {
      offline = market != null;
      error = '$e';
    }
    try {
      indexHistory = await BrvmApi.instance.fetchHistory('BRVM-C', days: 95);
    } catch (_) {}
    try {
      dividends = await BrvmApi.instance.fetchDividends();
    } catch (e) {
      error ??= 'Dividendes : $e';
    }
    try {
      final (u, h) = await BrvmApi.instance.fetchSikaDividends();
      upcoming = u;
      divHistory = {for (final d in h) d.symbol: d};
    } catch (_) {}
    loading = false;
    notifyListeners();
  }

  DateTime _lastAlertCheck = DateTime(2000);

  /// Détachements à venir (≥ aujourd'hui ou date à préciser), toutes sources fusionnées.
  List<
    ({
      String symbol,
      String company,
      DateTime? exDate,
      DateTime? payDate,
      double? amount,
      double? yieldPct,
      String source,
      String? noticeUrl,
    })
  >
  get nextDetachments {
    final today = DateTime.now();
    final t0 = DateTime(today.year, today.month, today.day);
    final out =
        <
          ({
            String symbol,
            String company,
            DateTime? exDate,
            DateTime? payDate,
            double? amount,
            double? yieldPct,
            String source,
            String? noticeUrl,
          })
        >[];
    final seen = <String>{};
    for (final d in dividends) {
      if (d.exDate != null && !d.exDate!.isBefore(t0)) {
        out.add((
          symbol: d.symbol,
          company: d.company,
          exDate: d.exDate,
          payDate: d.payDate,
          amount: d.netAmount,
          yieldPct: d.yieldPct,
          source: 'BRVM',
          noticeUrl: d.noticeUrl,
        ));
        seen.add(d.symbol);
      }
    }
    for (final u in upcoming) {
      if (seen.contains(u.symbol)) continue;
      if (u.exDate == null || !u.exDate!.isBefore(t0)) {
        out.add((
          symbol: u.symbol,
          company: u.company,
          exDate: u.exDate,
          payDate: null,
          amount: u.amount,
          yieldPct: u.yieldPct,
          source: 'Sika Finance',
          noticeUrl: null,
        ));
      }
    }
    out.sort((a, b) => (a.exDate ?? DateTime(2999)).compareTo(b.exDate ?? DateTime(2999)));
    return out;
  }

  Future<void> loadNews({bool force = false}) async {
    if (newsLoading) return;
    if (!force && newsAt != null && DateTime.now().difference(newsAt!).inMinutes < 30) return;
    newsLoading = true;
    newsError = null;
    notifyListeners();
    final api = BrvmApi.instance;
    final jobs = <Future<List<NewsItem>>>[
      api.fetchSikaNews(),
      api.fetchAvis(pages: 3),
      api.fetchPressOperations(),
      for (final t in BrvmApi.annonceTypes.keys) api.fetchAnnonces(t, pages: t == 'communiques' ? 2 : 1),
    ];
    final all = <NewsItem>[];
    final errors = <String>[];
    for (final r in await Future.wait(
      jobs.map(
        (j) => j.then((v) => v).catchError((e) {
          errors.add('$e');
          return <NewsItem>[];
        }),
      ),
    )) {
      all.addAll(r);
    }
    final seen = <String>{};
    news = all.where((n) => seen.add('${n.title}|${n.url}')).toList()
      ..sort((a, b) => (b.date ?? DateTime(1900)).compareTo(a.date ?? DateTime(1900)));
    if (news.isEmpty && errors.isNotEmpty) newsError = errors.first;
    newsAt = DateTime.now();
    newsLoading = false;
    notifyListeners();
  }
}
