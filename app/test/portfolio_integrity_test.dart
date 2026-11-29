import 'package:brvm_decision/portfolio/portfolio.dart';
import 'package:flutter_test/flutter_test.dart';

Tx tx(TxType t, String d, {String s = '', double q = 0, required double p, double f = 0}) =>
    Tx(id: '$t$d$s$q', type: t, date: DateTime.parse(d), symbol: s, qty: q, price: p, fees: f);

void main() {
  test('Vente de plus que détenu : seul le détenu est crédité + incohérence signalée', () {
    // Cas de l'audit : 1 000 déposés, 1 action à 100, vente de 2 à 200 → l'ancien calcul donnait 1 300
    final s = PortfolioStore.computeSummary([
      tx(TxType.depot, '2026-11-01', p: 1000),
      tx(TxType.achat, '2026-11-02', s: 'SNTS', q: 1, p: 100),
      tx(TxType.vente, '2026-11-03', s: 'SNTS', q: 2, p: 200),
    ]);
    expect(s.cash, 1100); // 1000 - 100 + 1×200
    expect(s.realized, 100);
    expect(s.issues, hasLength(1));
    expect(s.issues.first.symbol, 'SNTS');
    expect(s.issues.first.message, contains('2 SNTS'));
    expect(s.issues.first.message, contains('1 détenue'));
    expect(s.issues.first.message, contains('03/11/2026'));
  });

  test('Vente d\'un titre jamais acheté : rien crédité, signalé', () {
    final s = PortfolioStore.computeSummary([
      tx(TxType.depot, '2026-11-01', p: 1000),
      tx(TxType.vente, '2026-11-03', s: 'ORAC', q: 5, p: 100),
    ]);
    expect(s.cash, 1000);
    expect(s.issues.single.message, contains('aucune détenue'));
  });

  test('Liquidités négatives signalées (achat sans dépôt suffisant)', () {
    final s = PortfolioStore.computeSummary([
      tx(TxType.depot, '2026-11-01', p: 100),
      tx(TxType.achat, '2026-11-02', s: 'SNTS', q: 1, p: 250),
    ]);
    expect(s.issues.single.message, contains('Liquidités négatives'));
  });

  test('Portefeuille cohérent : aucune alerte', () {
    final s = PortfolioStore.computeSummary([
      tx(TxType.depot, '2026-11-01', p: 1000),
      tx(TxType.achat, '2026-11-02', s: 'SNTS', q: 2, p: 100),
      tx(TxType.vente, '2026-11-03', s: 'SNTS', q: 2, p: 150, f: 3),
    ]);
    expect(s.cash, 1097);
    expect(s.issues, isEmpty);
  });

  test('checkTx : refuse à la saisie une vente supérieure au détenu à cette date', () {
    final txs = [
      tx(TxType.depot, '2026-11-01', p: 1000),
      tx(TxType.achat, '2026-11-05', s: 'SNTS', q: 3, p: 100),
    ];
    // vente datée AVANT l'achat → rien de détenu à cette date
    expect(PortfolioStore.checkTx(txs, tx(TxType.vente, '2026-11-04', s: 'SNTS', q: 1, p: 120)), contains('aucune détenue'));
    expect(PortfolioStore.checkTx(txs, tx(TxType.vente, '2026-11-06', s: 'SNTS', q: 4, p: 120)), contains('3 détenues'));
    expect(PortfolioStore.checkTx(txs, tx(TxType.vente, '2026-11-06', s: 'SNTS', q: 3, p: 120)), isNull);
    // une vente qui casserait une vente ultérieure déjà saisie
    final later = [...txs, tx(TxType.vente, '2026-11-10', s: 'SNTS', q: 3, p: 130)];
    expect(PortfolioStore.checkTx(later, tx(TxType.vente, '2026-11-06', s: 'SNTS', q: 1, p: 120)), isNotNull);
  });
}
