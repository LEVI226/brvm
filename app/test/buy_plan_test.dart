import 'package:brvm_decision/analysis/buy_plan.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Dernier 4000, limite 4050, vendeur 4120 : aucun prix d’exécution promis', () {
    const vendeur = 4120;
    final p = BuyPlan.compute(lastPrice: 4000, entry: 4050, budget: 100000, feePct: 1);
    expect(p.entry, lessThan(vendeur));
    expect(p.thresholdReached, isTrue);
    expect(p.executionLabel, contains('non vérifiable'));
    for (final invalid in [0.0, double.nan, double.infinity]) {
      final missing = BuyPlan.compute(lastPrice: invalid, entry: 4050, budget: 100000, feePct: 1);
      expect(missing.thresholdReached, isFalse);
      expect(missing.vsLastPct, isNull);
    }
    expect(p.warnings.join(' '), isNot(contains('serait exécuté')));
  });
  test('Quantité = budget / (prix + frais), arrondie vers le bas', () {
    final p = BuyPlan.compute(lastPrice: 20000, entry: 19000, budget: 200000, feePct: 1.2);
    expect(p.qty, 10); // 200000 / 19228 = 10,4
    expect(p.gross, 190000);
    expect(p.fees, closeTo(2280, .01));
    expect(p.total, closeTo(192280, .01));
    expect(p.vsLastPct, closeTo(-5, .01));
    expect(p.thresholdReached, isFalse);
    expect(p.ok, isTrue);
  });

  test('Risque, gain/risque et dépassement du risque par trade', () {
    final p = BuyPlan.compute(
      lastPrice: 1000,
      entry: 1000,
      budget: 100000,
      feePct: 1,
      stop: 900,
      target: 1150,
      capital: 500000,
      riskPct: 1,
    );
    expect(p.qty, 99);
    expect(p.rewardRisk, closeTo(1.5, .001));
    expect(p.riskAmount, closeTo(99 * 100 + 2 * 990, .01));
    expect(p.warnings.any((w) => w.contains('Gain/risque 1.5 < 2')), isTrue);
    expect(p.warnings.any((w) => w.contains('du capital > 1')), isTrue);
  });

  test('Erreurs bloquantes : stop au-dessus, objectif en dessous, budget insuffisant', () {
    expect(BuyPlan.compute(lastPrice: 100, entry: 100, budget: 1000, feePct: 1, stop: 110).errors.single, contains('stop'));
    expect(BuyPlan.compute(lastPrice: 100, entry: 100, budget: 1000, feePct: 1, target: 90).errors.single, contains('objectif'));
    expect(BuyPlan.compute(lastPrice: 100, entry: 100, budget: 50, feePct: 1).errors.single, contains('101 FCFA'));
  });

  test('Limite BRVM ±7,5 % et liquidité', () {
    final p = BuyPlan.compute(lastPrice: 1000, entry: 900, budget: 100000, feePct: 0, lastSessionVolume: 20, avgVolume20: 100);
    expect(p.warnings.any((w) => w.contains('±7,5 %')), isTrue);
    expect(p.warnings.any((w) => w.contains('volume de la dernière séance')), isTrue);
    expect(p.warnings.any((w) => w.contains('volume moyen')), isTrue);
  });

  test('Dividende : source officielle / estimée / indisponible (le chiffre qui fait foi)', () {
    final off = BuyPlan.compute(lastPrice: 1000, entry: 800, budget: 10000, feePct: 0, dividend: 80, dividendSource: FigureSource.official);
    expect(off.yieldAtEntry, closeTo(10, .001)); // au prix visé, pas au cours
    expect(off.dividendSource, FigureSource.official);
    final none = BuyPlan.compute(
      lastPrice: 1000,
      entry: 800,
      budget: 10000,
      feePct: 0,
      dividend: null,
      dividendSource: FigureSource.estimated,
    );
    expect(none.dividendSource, FigureSource.unavailable);
    expect(none.yieldAtEntry, isNull);
  });
}
