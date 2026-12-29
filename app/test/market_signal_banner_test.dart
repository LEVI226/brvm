import 'package:brvm_decision/data/models.dart';
import 'package:brvm_decision/portfolio/portfolio.dart';
import 'package:brvm_decision/state.dart';
import 'package:brvm_decision/ui/market_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final (scenario, closed, age, offline, hit) in [
    ('séance ouverte, seuils atteints à égalité', false, Duration.zero, false, true),
    ('séance fermée', true, Duration.zero, false, true),
    ('cours ancien téléchargé maintenant', false, const Duration(hours: 1), false, true),
    ('cache hors ligne encore frais', false, Duration.zero, true, true),
    ('séance ouverte, seuils non atteints', false, Duration.zero, false, false),
  ]) {
    testWidgets('Marché : $scenario', (tester) async {
      final store = MarketStore.instance;
      final portfolio = PortfolioStore.instance;
      final previousMarket = store.market;
      final previousOffline = store.offline;
      final alert = Alert('SNTS', hit ? 900 : 901, true);
      final wish = WishItem('SNTS', hit ? 900 : 899, 0);
      addTearDown(() {
        store.market = previousMarket;
        store.offline = previousOffline;
        portfolio.alerts.remove(alert);
        portfolio.wishlist.remove(wish);
      });
      portfolio.alerts.add(alert);
      portfolio.wishlist.add(wish);
      final now = DateTime.now().toUtc();
      store.offline = offline;
      store.market = MarketSnapshot(
        session: '',
        closed: closed,
        fetchedAt: now,
        sessionDate: now,
        quotedAt: now.subtract(age),
        indices: [],
        quotes: [Quote(symbol: 'SNTS', name: 'Sonatel', close: 900, previous: 900, open: 900, changePct: 0, volume: 10)],
      );
      await tester.pumpWidget(const MaterialApp(home: Scaffold(body: MarketScreen())));
      final expected = hit && !closed && !offline && age == Duration.zero ? findsOneWidget : findsNothing;
      expect(find.text('Sonatel'), findsOneWidget);
      expect(find.text('900'), findsOneWidget);
      expect(find.textContaining('SNTS ≥'), expected);
      expect(find.textContaining('Wishlist : SNTS'), expected);
    });
  }
}
