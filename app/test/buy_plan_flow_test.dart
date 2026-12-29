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

    t.view.physicalSize = const Size(320, 711);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.3)),
          child: child!,
        ),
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
      ),
    );
    await t.tap(find.text('go'));
    await t.pumpAndSettle();

    // prix visé −5 % via la puce, budget 500 000, stop / objectif cohérents
    await t.ensureVisible(find.text('−5 %'));
    await t.tap(find.text('−5 %'));
    await t.pump();
    final scroll = t.state<ScrollableState>(find.byType(Scrollable).first).position;
    Future<void> reveal(Finder f) async {
      FocusManager.instance.primaryFocus?.unfocus();
      await t.pumpAndSettle();
      scroll.jumpTo(0);
      await t.pump();
      for (var i = 0; i < 55 && f.evaluate().isEmpty; i++) {
        scroll.jumpTo((scroll.pixels + 120).clamp(0.0, scroll.maxScrollExtent));
        await t.pump();
      }
      expect(f, findsOneWidget);
      await t.ensureVisible(f);
      await t.pumpAndSettle();
    }

    for (final item in {
      'Budget': '500000',
      'Stop': '22000',
      'Objectif': '30000',
      'Ta thèse': 'Rendement solide, achat sur repli',
    }.entries) {
      final field = find.byWidgetPredicate((w) => w is TextField && w.decoration?.labelText == item.key);
      await reveal(field);
      await t.enterText(field, item.value);
      await t.pump();
    }
    await reveal(find.textContaining('Exécution non vérifiable'));
    expect(find.textContaining('Seuil non atteint'), findsOneWidget);
    expect(find.textContaining('ne garantit'), findsOneWidget);
    await reveal(find.text('Quantité'));
    final qtyText = (find.textContaining(' titres', findRichText: true).evaluate().first.widget as RichText).text.toPlainText().trim();

    await reveal(find.textContaining('Rendement du dividende'));
    final yieldRow = find.ancestor(of: find.textContaining('Rendement du dividende'), matching: find.byType(Row)).first;
    final label = find
        .descendant(of: yieldRow, matching: find.byType(RichText))
        .evaluate()
        .map((e) => (e.widget as RichText).text.toPlainText())
        .join(' ');

    final save = find.text('Enregistrer le plan');
    await reveal(save);
    await t.tap(save);
    await t.pumpAndSettle();
    expect(qtyText, '20 titres');
    expect(label, isNot(contains('avis BRVM')));
    expect(label, contains('indisponible'));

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
