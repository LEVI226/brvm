import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:brvm_decision/state.dart';
import 'package:brvm_decision/ui/market_screen.dart';
import 'package:brvm_decision/data/brvm_api.dart';
import 'package:brvm_decision/data/models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

String page(String close, {String volume = '10'}) => '''<div class="header-seance">Samedi, 12 décembre, 2026 - 12:00</div>
<table class="table table-hover"><tr><td>SNTS</td><td>Sonatel</td><td>$volume</td><td>3900</td><td>3950</td><td>$close</td><td>1,2</td></tr></table>''';

void main() {
  testWidgets('marché : cours non daté, téléchargement et suspension distincts', (tester) async {
    final store = MarketStore.instance;
    final before = store.market;
    addTearDown(() => store.market = before);
    store.market = BrvmApi.parseMarket(page('Suspendue'));
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: MarketScreen())));
    expect(find.textContaining('Cours : date inconnue'), findsOneWidget);
    expect(find.textContaining('Téléchargé le'), findsOneWidget);
    expect(find.textContaining('Cotation suspendue'), findsOneWidget);
  });
  final q = BrvmApi.parseQuotes(page('4000')).single;
  final now = DateTime.utc(2026, 12, 11, 12);
  MarketSnapshot snap(DateTime? stamp, {bool closed = false, DateTime? day}) =>
      MarketSnapshot(session: '', closed: closed, quotes: [q], indices: [], fetchedAt: now, quotedAt: stamp, sessionDate: day ?? now);

  test('le bandeau de page ne date ni séance ni cours', () {
    final market = BrvmApi.parseMarket(page('4000'));
    expect(market.quotedAt, isNull);
    expect(market.sessionDate, isNull);
    expect(market.valuationPrice('SNTS'), isNull);
    expect(market.actionable(market.quotes.single, market.fetchedAt), isFalse);
    expect(BrvmApi.parseMarket(page('Suspendue', volume: '0')).statusOf('SNTS'), QuoteStatus.suspended);
    expect(BrvmApi.parseMarket(page('4000', volume: '0')).statusOf('SNTS'), QuoteStatus.noTrade);
    expect(BrvmApi.parseMarket(page('-')).statusOf('SNTS'), QuoteStatus.missing);
  });
  test('ouverture, appartenance et fraîcheur UTC sont requises', () {
    expect(snap(now).actionable(q, now), isTrue);
    expect(snap(now).actionable(BrvmApi.parseQuotes(page('4000').replaceAll('SNTS', 'ZZZZ')).single, now), isFalse);
    expect(snap(now, closed: true).actionable(q, now), isFalse);
    expect(snap(null).actionable(q, now), isFalse);
    expect(snap(now.add(const Duration(minutes: 1))).actionable(q, now), isFalse);
    expect(snap(now.subtract(const Duration(hours: 1))).actionable(q, now), isFalse);
    expect(snap(now, day: now.subtract(const Duration(days: 1))).actionable(q, now), isFalse);
    final current = DateTime.now().toUtc();
    final fresh = MarketSnapshot(
      session: '',
      closed: true,
      quotes: [q],
      indices: [],
      fetchedAt: current,
      sessionDate: current,
      quotedAt: current,
    );
    expect(fresh.valuationPrice('SNTS'), 4000);
    expect(fresh.valuationPrice('UNKNOWN'), isNull);
  });
  test('cache ancien : pas de date inventée, pas de zéro hérité', () async {
    SharedPreferences.setMockInitialValues({
      'last_market': jsonEncode({
        'session': 'dimanche',
        'ts': now.millisecondsSinceEpoch,
        'quotes': [
          q.toJson(),
          {...q.toJson(), 's': 'ORAC', 'c': 0},
        ],
        'indices': [],
      }),
    });
    final market = (await BrvmApi.instance.cachedMarket())!;
    expect(market.quotes.single.close, 4000);
    expect(market.quotedAt, isNull);
    expect(market.valuationPrice('SNTS'), isNull);
    expect(market.statusOf('ORAC'), QuoteStatus.missing);
  });
  test('une ligne douteuse ne crée pas de prix exploitable', () {
    for (final value in ['', '-', 'NaN', 'Infinity', '0', '-1', '12x', '1%2', 'Suspendu']) {
      expect(BrvmApi.parseMarket(page(value)).quotes, isEmpty, reason: value);
    }
    expect(BrvmApi.parseMarket(page('4 000', volume: '0')).quotes, isEmpty);
    expect(BrvmApi.parseMarket(page('4 000')).quotes.single.close, 4000);
  });
}
