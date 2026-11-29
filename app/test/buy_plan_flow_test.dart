import 'package:brvm_decision/data/models.dart';
import 'package:brvm_decision/portfolio/portfolio.dart';
import 'package:brvm_decision/state.dart';
import 'package:brvm_decision/ui/buy_plan_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('Préparer un achat : plan chiffré → cible + alerte enregistrées, sans débordement (320 dp, 130 %)', (t) async {
    SharedPreferences.setMockInitialValues({});
    await PortfolioStore.instance.load();
    PortfolioStore.instance.wishlist.clear();
    PortfolioStore.instance.alerts.clear();
    MarketStore.instance.market = MarketSnapshot(
      session: 'Vendredi, 27 novembre, 2026 - 15:30',
      closed: true,
      quotes: [Quote(symbol: 'SNTS', name: 'SONATEL SENEGAL', volume: 5000, previous: 25000, open: 25000, close: 25000, changePct: 0)],
      indices: const [],
      fetchedAt: DateTime(2026, 11, 27, 15, 30),
    );

    await t.pumpWidget(MaterialApp(
      home: MediaQuery(
        data: const MediaQueryData(size: Size(320, 711), textScaler: TextScaler.linear(1.3)),
        child: Builder(
          builder: (c) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => Navigator.push(c, MaterialPageRoute(builder: (_) => const BuyPlanScreen(symbol: 'SNTS'))),
                child: const Text('go'),
              ),
            ),
          ),
        ),
      ),
    ));
    await t.tap(find.text('go'));
    await t.pumpAndSettle();

    // prix visé −5 % via la puce, budget 500 000, stop / objectif cohérents
    await t.tap(find.text('−5 %'));
    await t.pump();
    final fields = find.byType(TextField);
    await t.enterText(fields.at(1), '500000');
    await t.enterText(fields.at(2), '22000');
    await t.enterText(fields.at(3), '30000');
    await t.enterText(fields.at(4), 'Rendement solide, achat sur repli');
    await t.pump();

    final scroll = find.byType(Scrollable).first;
    await t.scrollUntilVisible(find.text('Quantité'), 150, scrollable: scroll);
    final qtyText = (find.textContaining(' titres', findRichText: true).evaluate().first.widget as RichText).text.toPlainText().trim();
    final qtyShown = qtyText == '20 titres' ? 1 : 0; // 500000 / (23750 × 1,01) = 20,8
    await t.scrollUntilVisible(find.textContaining('Rendement du dividende'), 150, scrollable: scroll);
    final official = find.textContaining('avis BRVM', findRichText: true).evaluate().length;
    final unavailable = find.textContaining('indisponible', findRichText: true).evaluate().length;

    final save = find.text('Enregistrer le plan');
    await t.scrollUntilVisible(save, 150, scrollable: scroll);
    await t.tap(save);
    await t.pumpAndSettle();
    // ignore: avoid_print
    print('quantité affichée : $qtyText');
    expect(qtyShown, 1);
    expect(official, 0); // pas de dividende chargé → « indisponible »
    expect(unavailable, 1);

    final w = PortfolioStore.instance.wishlist.single;
    expect(w.targetPrice, 23750);
    expect(w.stop, 22000);
    expect(w.objective, 30000);
    expect(w.note, contains('Rendement'));
    final a = PortfolioStore.instance.alerts.single;
    expect((a.symbol, a.price, a.above), ('SNTS', 23750.0, false));
    expect(t.takeException(), isNull); // le framework échoue déjà sur tout débordement
  });
}
