import 'package:brvm_decision/analysis/indicators.dart';
import 'package:brvm_decision/analysis/simulators.dart';
import 'package:brvm_decision/data/brvm_api.dart';
import 'package:brvm_decision/data/models.dart';
import 'package:brvm_decision/portfolio/portfolio.dart';
import 'package:brvm_decision/state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  SharedPreferences.setMockInitialValues({});
  final api = BrvmApi.instance;

  group('LIVE sources', () {
    test('brvm.org : cours + indices + secteurs', () async {
      final m = await api.fetchMarket();
      print('séance: ${m.session} | ${m.quotes.length} titres | '
          '${m.indices.map((i) => '${i.name}=${i.value}').join(' ')} | cap ${m.equityCap}');
      final withSector = m.quotes.where((q) => q.sector.isNotEmpty).length;
      print('titres avec secteur: $withSector');
      expect(m.quotes.length, greaterThanOrEqualTo(45));
      expect(m.indices.any((i) => i.name == 'BRVM-C'), isTrue);
      expect(withSector, greaterThanOrEqualTo(40));
      final snts = m.bySymbol('SNTS')!;
      expect(snts.close, greaterThan(0));
    }, tags: 'live', timeout: const Timeout(Duration(minutes: 3)));

    test('sikafinance : historique 2 ans SNTS + BRVM-C', () async {
      final h = await api.fetchHistory('SNTS', days: 730);
      final c = await api.fetchHistory('BRVM-C', days: 400);
      print('SNTS ${h.length} séances ${h.first.date} → ${h.last.date} last=${h.last.close}');
      print('BRVM-C ${c.length} séances last=${c.last.close}');
      expect(h.length, greaterThan(400));
      final ind = Indicators.compute(h);
      print(ind.toPrompt());
      expect(ind.rsi14, isNotNull);
      expect(ind.sma200, isNotNull);
    }, tags: 'live', timeout: const Timeout(Duration(minutes: 3)));

    test('brvm.org : calendrier officiel avec détachement et avis', () async {
      final dividends = await api.fetchDividends(paidSince: DateTime(2025, 1, 1));
      expect(dividends.length, greaterThan(10));
      final sonatel = dividends.firstWhere((d) => d.symbol == 'SNTS');
      expect(sonatel.exDate, isNotNull);
      expect(sonatel.payDate, isNotNull);
      expect(sonatel.netAmount, greaterThan(0));
      expect(sonatel.noticeUrl, startsWith('https://www.brvm.org/'));
      expect(dividends.any((d) => d.payDate!.year == 2025 && d.exDate != null), isTrue);
    }, tags: 'live', timeout: const Timeout(Duration(minutes: 3)));

    test('brvm.org : BOC + AG', () async {
      final boc = await api.fetchBoc();
      final ag = await api.fetchAg();
      expect(boc, isNotEmpty);
      expect(ag, isNotEmpty);
    }, tags: 'live', timeout: const Timeout(Duration(minutes: 3)));
  });

  test('LIVE actus : Sika, avis BRVM, annonces, détachements sika', () async {
    final news = await api.fetchSikaNews();
    final avis = await api.fetchAvis(pages: 2);
    final com = await api.fetchAnnonces('communiques');
    final pay = await api.fetchAnnonces('notations-financieres');
    final (up, hist) = await api.fetchSikaDividends();
    print('sika news ${news.length}: ${news.first.title} (${news.first.date})');
    print('avis ${avis.length}: ${avis.first.title} | ops: ${avis.where((n) => n.isOperation).map((n) => n.title).take(4).join(' ## ')}');
    print('communiqués ${com.length}: ${com.first.company} – ${com.first.title}');
    print('notations ${pay.length}: ${pay.isEmpty ? '' : '${pay.first.company} – ${pay.first.title}'}');
    print('à venir ${up.length}: ${up.map((u) => '${u.symbol} ${u.amount} ${u.exDate}').join(', ')}');
    final snts = hist.firstWhere((h) => h.symbol == 'SNTS');
    print('historique ${hist.length} sociétés; SNTS ${snts.amount} croissance ${snts.growth}');
    expect(news, isNotEmpty);
    expect(avis.length, greaterThanOrEqualTo(15));
    expect(com, isNotEmpty);
    expect(hist.length, greaterThan(30));
  }, tags: 'live', timeout: const Timeout(Duration(minutes: 3)));

  test('rendement Sonatel : dividende officiel sur la base du cours après fractionnement', () {
    final store = MarketStore.instance;
    final previous = store.dividends;
    addTearDown(() => store.dividends = previous);
    final published = Dividend(symbol: 'SNTS', company: 'Sonatel', netAmount: 1740,
        exDate: DateTime(2026, 5, 22), payDate: DateTime(2026, 5, 26), status: 'BRVM');
    store.dividends = [published, Dividend(symbol: 'ORAC', company: 'Orange CI', netAmount: 800,
        exDate: DateTime(2026, 6, 5), status: 'BRVM')];
    final before = DateTime(2026, 10, 23);
    final effective = DateTime(2026, 10, 26);
    expect(store.lastDividend('SNTS', priceDate: before), 1740);
    final candle = Candle(effective, 4000, 4000, 4000, 4000, 100);
    final amount = store.lastDividend('SNTS', priceDate: candle.date);
    expect(amount, 174);
    expect(Indicators.compute([candle], lastDividend: amount).divYield, closeTo(4.35, 1e-9));
    expect(store.lastDividend('ORAC', priceDate: effective), 800);
    expect(published.netAmount, 1740);
  });

  test('rendement Sonatel : dividendes déjà en base fractionnée', () {
    final store = MarketStore.instance;
    final previousDividends = store.dividends;
    final previousHistory = store.divHistory;
    addTearDown(() {
      store.dividends = previousDividends;
      store.divHistory = previousHistory;
    });
    final exDate = DateTime(2027, 5, 26);
    store.dividends = [Dividend(symbol: 'SNTS', company: 'Sonatel', netAmount: 180,
        exDate: exDate, status: 'BRVM')];
    expect(store.lastDividend('SNTS', priceDate: exDate), 180);
    store.dividends = [];
    store.divHistory = {'SNTS': DividendHistory('SNTS', 'Sonatel', {2025: 174}, {})};
    expect(store.lastDividend('SNTS', priceDate: DateTime(2026, 11, 27)), 174);
  });

  test('backtest DCA + projection', () {
    final c = [
      for (var i = 0; i < 730; i++)
        Candle(DateTime(2024, 1, 1).add(Duration(days: i)), 1000, 1000, 1000, 1000.0 + i, 100)
    ];
    final r = Backtest.run(c, initial: 100000, monthly: 10000, feePct: 1, dividendsByYear: {2024: 50}, reinvest: true);
    print('investi ${r.invested} final ${r.finalValue.toStringAsFixed(0)} cagr ${r.cagr?.toStringAsFixed(2)} div ${r.dividends}');
    expect(r.invested, 100000 + 23 * 10000);
    expect(r.finalValue, greaterThan(r.invested));
    expect(r.dividends, greaterThan(0));
    final p = Projection.run(initial: 0, monthly: 10000, priceGrowthPct: 0, dividendYieldPct: 0, years: 2);
    expect(p.last.value, closeTo(240000, 1e-6));
  });

  test('backtest : dividende estimé sur les titres déjà détenus', () {
    final june = Candle(DateTime(2025, 6, 30), 100, 100, 100, 100, 10);
    final july = Candle(DateTime(2025, 7, 2), 100, 100, 100, 100, 10);
    final result = Backtest.run([june, july], initial: 100, monthly: 100,
        feePct: 0, dividendsByYear: {2024: 10});
    expect(result.dividends, 10);
    expect(result.officialPayments, 0);
    expect(result.estimatedPayments, 1);
    final estimate = result.dividendCredits.single;
    expect(estimate.exDate, DateTime(2025, 7, 1));
    expect(estimate.payDate, DateTime(2025, 7, 1));
    expect(estimate.creditDate, july.date);
    expect(estimate.eligibleShares, 1);
    expect(estimate.receivedAmount, 10);
    expect(estimate.isOfficial, isFalse);
    final startsInJuly = Backtest.run([july], initial: 100,
        feePct: 0, dividendsByYear: {2024: 10});
    expect(startsInJuly.dividends, 0);
  });

  test('backtest : droits au détachement, crédit au paiement et priorité BRVM', () {
    Candle session(int month, int day) =>
        Candle(DateTime(2026, month, day), 100, 100, 100, 100, 10);
    final candles = [session(5, 29), session(6, 1), session(6, 3),
      session(6, 5), session(7, 1)];
    final notice = Dividend(symbol: 'ORAC', company: 'Orange CI', netAmount: 10,
        fiscalYear: 2025, exDate: DateTime(2026, 6, 1),
        payDate: DateTime(2026, 6, 5), status: 'BRVM');
    final result = Backtest.run(candles, initial: 100, monthly: 100, feePct: 0,
        dividendsByYear: {2025: 90}, officialDividends: [notice, notice], reinvest: false);
    expect(result.points.map((p) => p.value), [100, 200, 200, 210, 310]);
    expect(result.dividends, 10);
    expect(result.officialPayments, 1);
    expect(result.estimatedPayments, 0);
    final credit = result.dividendCredits.single;
    expect(credit.exDate, DateTime(2026, 6, 1));
    expect(credit.payDate, DateTime(2026, 6, 5));
    expect(credit.creditDate, DateTime(2026, 6, 5));
    expect(credit.eligibleShares, 1);
    expect(credit.receivedAmount, result.dividends);
    expect(credit.isOfficial, isTrue);
    final late = Backtest.run(candles.skip(2).toList(), initial: 100, feePct: 0,
        dividendsByYear: {2025: 90}, officialDividends: [notice]);
    expect(late.dividends, 0);
    expect(late.dividendCredits, isEmpty);
  });

  test('backtest : le mode BRVM uniquement conserve les avis et exclut les estimations', () {
    final candles = [
      for (final date in [DateTime(2025, 6, 30), DateTime(2025, 7, 1),
        DateTime(2026, 5, 21), DateTime(2026, 5, 22), DateTime(2026, 5, 26)])
        Candle(date, 100, 100, 100, 100, 10),
    ];
    final official = Dividend(symbol: 'ORAC', company: 'Orange CI', netAmount: 20,
        fiscalYear: 2025, exDate: DateTime(2026, 5, 22),
        payDate: DateTime(2026, 5, 26), status: 'BRVM');
    final result = Backtest.run(candles, initial: 100, feePct: 0,
        dividendsByYear: {2024: 100, 2025: 20}, officialDividends: [official],
        includeEstimatedDividends: false);
    expect(result.dividendCredits.single.isOfficial, isTrue);
    expect(result.dividends, 20);
    expect(result.shares, 1);
    expect(result.finalValue, 120);
  });

  test('backtest : montant Sonatel officiel ajusté et réinvesti au paiement', () {
    final ex = DateTime(2026, 5, 22);
    final payment = DateTime(2026, 5, 26);
    final candles = [for (final date in [DateTime(2026, 5, 21), ex, payment])
      Candle(date, 174, 174, 174, 174, 100)];
    final result = Backtest.run(candles, initial: 174, feePct: 0,
        priceBasisDate: DateTime(2026, 11, 27), officialDividends: [
      Dividend(symbol: 'SNTS', company: 'Sonatel', netAmount: 1740,
          exDate: ex, payDate: payment, status: 'BRVM'),
    ], dividendsByYear: {2025: 174});
    expect(result.points.map((p) => p.value), [174, 174, 348]);
    expect(result.dividends, 174);
    expect(result.shares, 2);
  });

  test('backtest : pire baisse calculable avec un premier apport mensuel', () {
    final result = Backtest.run([
      Candle(DateTime(2025, 1, 2), 100, 100, 100, 100, 10),
      Candle(DateTime(2025, 2, 3), 100, 100, 100, 100, 10),
      Candle(DateTime(2025, 2, 4), 90, 90, 90, 90, 10),
    ], initial: 0, monthly: 100, feePct: 0);
    expect(result.maxDrawdown, closeTo(-10, 1e-9));
  });

  test('portefeuille : trésorerie séparée de la performance', () {
    final d = DateTime(2026, 1, 1);
    final s = PortfolioStore.computeSummary([
      Tx(id: '1', type: TxType.depot, date: d, price: 1000000),
      Tx(id: '2', type: TxType.achat, date: d, symbol: 'SNTS', qty: 100, price: 4000, fees: 4000),
      Tx(id: '3', type: TxType.vente, date: d, symbol: 'SNTS', qty: 50, price: 4500, fees: 2000),
      Tx(id: '4', type: TxType.dividende, date: d, symbol: 'SNTS', price: 50 * 1500),
      Tx(id: '5', type: TxType.depot, date: d, price: 500000),
    ]);
    final p = s.positions['SNTS']!;
    expect(p.qty, 50);
    expect(p.pru, 4040); // (400000+4000)/100
    expect(s.realized, closeTo(225000 - 2000 - 202000, 1e-6)); // 21 000
    expect(s.cash, 1000000 - 404000 + 223000 + 75000 + 500000);
    final prices = {'SNTS': 3500.0};
    // le dépôt de 500 000 n'est PAS un gain
    expect(s.totalGain(prices), closeTo(21000 + 75000 + (3500 - 4040) * 50, 1e-6));
  });

  test('indicateurs : RSI / SMA sur série synthétique', () {
    final c = [
      for (var i = 0; i < 260; i++)
        Candle(DateTime(2025, 1, 1).add(Duration(days: i)), 100.0 + i, 100.0 + i, 100.0 + i, 100.0 + i, 1000)
    ];
    final ind = Indicators.compute(c);
    expect(ind.rsi14, 100);
    expect(ind.sma20, closeTo(349.5, 1e-9));
    expect(ind.score, greaterThan(50));
  });
}
