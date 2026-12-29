import 'package:brvm_decision/data/models.dart';
import 'package:brvm_decision/state.dart';
import 'package:brvm_decision/analysis/buy_plan.dart';
import 'package:brvm_decision/ui/stock_screen.dart';
import 'package:brvm_decision/ui/fmt.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final store = MarketStore.instance;
  final before = DateTime(2026, 10, 23);
  final after = DateTime(2026, 10, 26);
  MarketSnapshot snapshot(DateTime? session, {DateTime? quotedAt, DateTime? downloaded}) => MarketSnapshot(
    session: '', closed: true, sessionDate: session, quotedAt: quotedAt, fetchedAt: downloaded ?? DateTime(2026, 12),
    quotes: [Quote(symbol: 'SNTS', name: 'Sonatel', volume: 1, previous: 40000, open: 40000, close: 40000, changePct: 0)], indices: [],
  );
  Dividend official(DateTime? ex) => Dividend(symbol: 'SNTS', company: 'Sonatel', netAmount: 1740, exDate: ex, status: 'BRVM');
  setUp(() {
    store.dividends = [official(before)];
    store.divHistory = {'SNTS': DividendHistory('SNTS', 'Sonatel', {2025: 175}, {2025: 9})};
    store.market = snapshot(before);
  });
  test('recharger la même séance après le split ne change pas le dividende comparable', () {
    store.market = snapshot(before, downloaded: before);
    expect(store.lastDividend('SNTS'), 1740);
    store.market = snapshot(before);
    expect(store.lastDividend('SNTS'), 1740);
    store.market = snapshot(after);
    expect(store.lastDividend('SNTS'), 174);
    store.market = snapshot(null, quotedAt: DateTime.utc(2026, 10, 23));
    expect(store.lastDividend('SNTS'), 1740);
  });
  test('sans date du cours ou du détachement, aucune estimation ne remplace l’officiel', () {
    store.market = snapshot(null);
    expect(store.lastDividend('SNTS'), isNull);
    store.dividends = [official(null)];
    final figure = store.dividendFigure('SNTS', priceDate: null);
    expect((figure.amount, figure.comparable, figure.source), (1740, null, FigureSource.official));
    expect(store.lastDividend('SNTS', priceDate: after), isNull);
    expect(store.lastDividend('SNTS', priceDate: before), isNull);
  });
  test('estimation Sika déjà fractionnée : convertir pour une bougie ancienne uniquement', () {
    store.dividends = [];
    expect(store.lastDividend('SNTS', priceDate: before), 1750);
    expect(store.lastDividend('SNTS', priceDate: after), 175);
    store.market = snapshot(null);
    expect(store.lastDividend('SNTS'), isNull);
  });
  testWidgets('même fiche : la bougie rechargée fixe la base, aucun taux Sika de secours', (t) async {
    t.view.physicalSize = const Size(800, 6000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    var day = before;
    await t.pumpWidget(MaterialApp(home: StockScreen(symbol: 'SNTS', historyLoader: (_, _) async => [Candle(day, 40000, 40000, 40000, 40000, 1)])));
    await t.pumpAndSettle();
    await t.tap(find.text('Analyse, dividendes et outils'));
    await t.pumpAndSettle();
    Finder yieldCell(String text) => find.descendant(of: find.ancestor(of: find.text('Rdt dividende'), matching: find.byType(Column)).first, matching: find.text(text));
    expect(yieldCell(pct(4.35)), findsOneWidget);
    day = after;
    await t.tap(find.text('Charger l’historique long'));
    await t.pumpAndSettle();
    expect(yieldCell(pct(.435)), findsOneWidget);
    store.dividends = [official(null)];
    store.debugSet(snapshot(after));
    await t.pumpAndSettle();
    expect(yieldCell(pct(null)), findsOneWidget);
    expect(find.textContaining('Rendement élevé : 9.0'), findsNothing);
    expect(find.textContaining('${n0(1740)} FCFA net publié'), findsOneWidget);
  });
}