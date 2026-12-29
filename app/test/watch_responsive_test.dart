import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:brvm_decision/portfolio/portfolio.dart';
import 'package:brvm_decision/state.dart';
import 'package:brvm_decision/data/models.dart';
import 'package:brvm_decision/ui/watch_screen.dart';
import 'package:brvm_decision/ui/theme.dart';

void main() {
  testWidgets('Plans à 320dp/130% : seuil historique sans promesse de zone achetable', (t) async {
    SharedPreferences.setMockInitialValues({});
    await PortfolioStore.instance.load();
    PortfolioStore.instance.wishlist.add(WishItem('LONGSYM', 110, 100000, priority: 1, note: 'Hypothèse pédagogique'));
    MarketStore.instance.debugSet(
      MarketSnapshot(
        session: 'Exemple historique',
        closed: true,
        quotes: [Quote(symbol: 'LONGSYM', name: 'Entreprise synthétique', volume: 10, previous: 100, open: 100, close: 100, changePct: 0)],
        indices: const [],
        fetchedAt: DateTime.utc(2026, 12, 28),
      ),
    );
    t.view.physicalSize = const Size(320, 711);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      MaterialApp(
        theme: Brand.theme(Brightness.light),
        builder: (c, w) => MediaQuery(
          data: MediaQuery.of(c).copyWith(textScaler: const TextScaler.linear(1.3)),
          child: w!,
        ),
        home: const Scaffold(body: WatchScreen()),
      ),
    );
    await t.tap(find.text('Plans'));
    await t.pumpAndSettle();
    expect(find.text('Seuil atteint'), findsOneWidget);
    expect(find.textContaining('Exécution non vérifiable'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
