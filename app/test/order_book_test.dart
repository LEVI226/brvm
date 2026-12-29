import 'package:flutter_test/flutter_test.dart';
import 'package:brvm_decision/analysis/order_book.dart';

void main() {
  final now = DateTime.utc(2026, 12, 28, 12);
  BookSnapshot book({DateTime? stamp, bool demo = true, List<BookLevel>? asks}) => BookSnapshot(
    symbol: 'TEST',
    source: 'Exemple fictif',
    observedAt: stamp ?? now,
    demonstration: demo,
    bids: const [BookLevel(85, 6), BookLevel(90, 4)],
    asks: asks ?? const [BookLevel(110, 3), BookLevel(100, 5)],
  );
  BookEstimate calc({OrderSide side = OrderSide.buy, int quantity = 7, double limit = 110, double fee = 1, BookSnapshot? snapshot}) =>
      estimateBook(snapshot: snapshot ?? book(), side: side, quantity: quantity, limit: limit, feePercent: fee, now: now);
  test('achat : meilleurs vendeurs d’abord, quantité bornée et frais', () {
    final r = calc();
    expect(r.covered, 7);
    expect(r.remaining, 0);
    expect(r.nominal, 720);
    expect(r.fees, closeTo(7.2, 1e-9));
    expect(r.cash, closeTo(727.2, 1e-9));
    expect(r.averagePrice, closeTo(720 / 7, 1e-9));
  });
  test('la limite exclut les niveaux incompatibles et ne comble pas le reliquat', () {
    final r = calc(limit: 105);
    expect(r.covered, 5);
    expect(r.remaining, 2);
    expect(calc(limit: 95).covered, 0);
    expect(calc(limit: 95).averagePrice, isNull);
    expect(calc(quantity: 20).covered, 8);
  });
  test('vente : meilleurs acheteurs d’abord et frais soustraits', () {
    final r = calc(side: OrderSide.sell, quantity: 6, limit: 85);
    expect(r.covered, 6);
    expect(r.nominal, 530);
    expect(r.cash, closeTo(524.7, 1e-9));
    expect(calc(side: OrderSide.sell, quantity: 6, limit: 90).covered, 4);
  });
  test('saisies et niveaux non fiables refusés, jamais assimilés à zéro', () {
    for (final n in [0, -1]) {
      expect(() => calc(quantity: n), throwsArgumentError);
    }
    for (final n in [0.0, double.nan, double.infinity]) {
      expect(() => calc(limit: n), throwsArgumentError);
    }
    for (final n in [-1.0, 100.0, double.nan]) {
      expect(() => calc(fee: n), throwsArgumentError);
    }
    expect(() => calc(snapshot: book(asks: const [BookLevel(0, 1)])), throwsArgumentError);
    expect(() => calc(snapshot: book(asks: const [BookLevel(100, -2)])), throwsArgumentError);
    expect(() => calc(snapshot: book(demo: false, stamp: now.subtract(const Duration(hours: 1)))), throwsArgumentError);
    expect(() => calc(snapshot: book(demo: false, stamp: now.add(const Duration(minutes: 1)))), throwsArgumentError);
  });
  test('aucune mutation du carnet fourni', () {
    final b = book();
    final first = b.asks.first;
    calc(snapshot: b);
    expect(b.asks.first, same(first));
  });
}
