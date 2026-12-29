import 'dart:convert';

import 'package:brvm_decision/portfolio/portfolio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final store = PortfolioStore.instance;
  final deposit = Tx(id: 'a', type: TxType.depot, date: DateTime(2025), price: 500);
  final buy = Tx(id: 'b', type: TxType.achat, date: DateTime(2025, 2), symbol: 'SNTS', qty: 2, price: 100);
  final sell = Tx(id: 'c', type: TxType.vente, date: DateTime(2025, 3), symbol: 'SNTS', qty: 1, price: 120);
  Map<String, dynamic> backup() => {
    'txs': [deposit.toJson(), buy.toJson(), sell.toJson()],
    'watchlist': ['SNTS'],
    'alerts': [Alert('SNTS', 110, true).toJson()],
    'wishlist': [WishItem('ORAC', 100, 500, added: DateTime(2025), stop: 80, objective: 150).toJson()],
  };
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await store.load();
    await store.addTx(Tx(id: 'original', type: TxType.depot, date: DateTime(2024), price: 300));
    await store.toggleWatch('ORAC');
    await store.addAlert(Alert('ORAC', 90, false));
    await store.saveWish(WishItem('SNTS', 80, 200));
  });

  test('Ligne invalide au milieu : ni mutation, ni notification, ni écriture', () async {
    final before = store.exportJson();
    var changes = 0;
    void count() => changes++;
    store.addListener(count);
    addTearDown(() => store.removeListener(count));
    final data = backup();
    data['txs'][1]['t'] = 'inconnu';
    await expectLater(store.importJson(jsonEncode(data)), throwsA(anything));
    expect(store.exportJson(), before);
    expect(changes, 0);
    await store.load();
    expect(store.exportJson(), before);
  });

  test('Schéma, dates, doublons et chronologie invalides bloquent le remplacement', () async {
    final before = store.exportJson();
    for (final bad in [
      '{',
      '[]',
      '{}',
      jsonEncode(backup()..remove('alerts')),
      jsonEncode(backup()..['txs'][1]['q'] = -1),
      jsonEncode(backup()..['txs'][1]['p'] = 0),
      jsonEncode(backup()..['txs'][1]['f'] = -3),
      jsonEncode(backup()..['txs'][1]['s'] = ' '),
      jsonEncode(backup()..['txs'][1]['d'] = '2025-02-30'),
      jsonEncode(backup()..['txs'][2]['d'] = '2025-01-15'),
      jsonEncode(backup()..['txs'][1]['id'] = 'a'),
      jsonEncode(backup()..['txs'][1]['q'] = 6),
      jsonEncode(backup()..['watchlist'].add('SNTS')),
      jsonEncode(backup()..['alerts'][0]['a'] = 1),
      jsonEncode(backup()..['wishlist'][0]['a'] = 'hier'),
      jsonEncode(backup()..['wishlist'][0]['p'] = 6),
      jsonEncode(backup()).replaceFirst('500.0', '1e999'),
    ]) {
      await expectLater(store.importJson(bad), throwsFormatException);
      expect(store.exportJson(), before);
    }
  });

  test('Double import sans cumul puis restauration après effacement', () async {
    final json = jsonEncode(backup());
    await store.importJson(json);
    final first = store.exportJson();
    await store.importJson(json);
    expect(store.exportJson(), first);
    expect(store.txs, hasLength(3));
    expect(store.summary().cash, 420);
    SharedPreferences.setMockInitialValues({});
    await store.load();
    await store.importJson(first);
    await store.load();
    expect(store.exportJson(), first);
    expect(store.wishlist.single.objective, 150);
  });

  test('Pas de PRU de substitution ni de moins-value fictive', () {
    final summary = PortfolioStore.computeSummary([
      deposit,
      buy,
      Tx(id: 'd', type: TxType.achat, date: DateTime(2025, 3), symbol: 'ORAC', qty: 1, price: 50),
    ]);
    for (final px in [null, 0.0, -2.0, double.nan, double.infinity]) {
      final prices = {'SNTS': 120.0, 'ORAC': ?px};
      expect(summary.marketValue(prices), 240);
      expect(summary.unrealized(prices), 40);
      expect(summary.totalGain(prices), 40);
    }
  });

  test('Simulation : cours invalide refusé sans opération', () async {
    final v = PortfolioStore.virtual;
    await v.resetVirtual(500);
    for (final price in [0.0, -1.0, double.nan, double.infinity]) {
      expect(await v.simulateOrder('SNTS', 1, price, buy: true), isNotNull);
      expect(v.txs, hasLength(1));
    }
  });
}
