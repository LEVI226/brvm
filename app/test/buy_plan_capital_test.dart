import 'package:brvm_decision/data/models.dart';
import 'package:brvm_decision/portfolio/portfolio.dart';
import 'package:brvm_decision/state.dart';
import 'package:brvm_decision/ui/buy_plan_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final mode in ['vide', 'partiel', 'ancien', 'complet', 'espèces']) {
    testWidgets('Plan : capital $mode, pas de substitution par le budget', (
      t,
    ) async {
      final now = DateTime.now().toUtc();
      final day = mode == 'ancien'
          ? now.subtract(const Duration(days: 1))
          : now;
      final q = Quote(
        symbol: 'TEST',
        name: 'Fictif',
        volume: 50,
        previous: 1000,
        open: 1000,
        close: 1000,
        changePct: 0,
      );
      MarketStore.instance.debugSet(
        MarketSnapshot(
          session: '',
          sessionDate: day,
          closed: true,
          quotes: [q],
          indices: [],
          fetchedAt: now,
        ),
      );
      final txs = PortfolioStore.instance.txs..clear();
      if (mode != 'vide') {
        txs.add(Tx(id: '1', type: TxType.depot, date: day, price: 100000));
      }
      if (['partiel', 'ancien', 'complet'].contains(mode)) {
        txs.add(
          Tx(
            id: '2',
            type: TxType.achat,
            date: day.add(const Duration(seconds: 1)),
            price: 800,
            qty: 10,
            symbol: mode == 'partiel' ? 'ABSENT' : 'TEST',
          ),
        );
      }
      addTearDown(() {
        txs.clear();
        MarketStore.instance.debugSet(null);
      });
      await t.pumpWidget(
        const MaterialApp(home: BuyPlanScreen(symbol: 'TEST')),
      );
      await t.scrollUntilVisible(
        find.text('Perte estimée au stop'),
        240,
        scrollable: find.byType(Scrollable).first,
      );
      final row = find
          .ancestor(
            of: find.text('Perte estimée au stop'),
            matching: find.byType(Row),
          )
          .first;
      final text = t
          .widgetList<RichText>(
            find.descendant(of: row, matching: find.byType(RichText)),
          )
          .map((w) => w.text.toPlainText())
          .join(' ');
      expect(text, contains('FCFA'));
      final known = mode == 'complet' || mode == 'espèces';
      expect(text.contains('% du capital'), known);
      if (known) {
        expect(
          find.textContaining('Base : capital du portefeuille réel'),
          findsOneWidget,
        );
        final basis = t
            .widget<Text>(
              find.textContaining('Base : capital du portefeuille réel'),
            )
            .data!
            .replaceAll(RegExp(r'\s'), '');
        expect(basis, contains(mode == 'complet' ? '102000' : '100000'));
      } else {
        expect(find.textContaining('Pourcentage indisponible'), findsOneWidget);
        expect(find.textContaining('titres au plus'), findsNothing);
      }
    });
  }
}
