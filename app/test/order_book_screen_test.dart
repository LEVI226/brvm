import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:brvm_decision/ui/order_book_screen.dart';
import 'package:brvm_decision/ui/theme.dart';

void main() {
  testWidgets('Carnet non raccordé : état honnête puis démonstration explicitement fictive', (t) async {
    await t.binding.setSurfaceSize(const Size(320, 711));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(
      MaterialApp(
        theme: Brand.theme(Brightness.light),
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(1.3)),
          child: const OrderBookScreen(symbol: 'SNTS'),
        ),
      ),
    );
    expect(find.text('Carnet indisponible'), findsOneWidget);
    expect(find.byKey(const ValueKey('book-quantity')), findsNothing);
    await t.tap(find.text('Ouvrir la démonstration'));
    await t.pumpAndSettle();
    expect(find.textContaining('Démonstration fictive'), findsWidgets);
    await t.scrollUntilVisible(find.byKey(const ValueKey('book-quantity')), 150);
    await t.enterText(find.byKey(const ValueKey('book-quantity')), '-2');
    await t.scrollUntilVisible(find.text('Expliquer le résultat'), 100, scrollable: find.byType(Scrollable).first);
    await t.tap(find.text('Expliquer le résultat'));
    await t.pumpAndSettle();
    expect(find.textContaining('Vérifiez'), findsOneWidget);
    await t.scrollUntilVisible(find.byKey(const ValueKey('book-quantity')), -100, scrollable: find.byType(Scrollable).first);
    await t.enterText(find.byKey(const ValueKey('book-quantity')), '7');
    await t.scrollUntilVisible(find.text('Expliquer le résultat'), 100, scrollable: find.byType(Scrollable).first);
    await t.tap(find.text('Expliquer le résultat'));
    await t.pumpAndSettle();
    await t.scrollUntilVisible(find.textContaining('Couverture complète'), 100);
    expect(find.textContaining('Couverture complète'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
