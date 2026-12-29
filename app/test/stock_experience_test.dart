import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:brvm_decision/data/models.dart';
import 'package:brvm_decision/state.dart';
import 'package:brvm_decision/ui/stock_screen.dart';
import 'package:brvm_decision/ui/experience.dart';
import 'package:brvm_decision/ui/theme.dart';

void main() {
  testWidgets('Fiche Essentiel : achats/ventes accessibles, analyse repliée, mode réversible', (t) async {
    SharedPreferences.setMockInitialValues({});
    await ExperienceSettings.instance.load();
    MarketStore.instance.market = MarketSnapshot(
      session: 'Exemple',
      closed: true,
      quotes: [Quote(symbol: 'TEST', name: 'Entreprise test', volume: 10, previous: 100, open: 100, close: 100, changePct: 0)],
      indices: const [],
      fetchedAt: DateTime.utc(2026, 12, 28),
    );
    t.view.physicalSize = const Size(320, 711);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(
      MaterialApp(
        theme: Brand.theme(Brightness.light),
        builder: (c, w) => MediaQuery(
          data: MediaQuery.of(c).copyWith(textScaler: const TextScaler.linear(1.3)),
          child: w!,
        ),
        home: StockScreen(symbol: 'TEST', historyLoader: (_, _) async => []),
      ),
    );
    await t.pumpAndSettle();
    await t.scrollUntilVisible(find.text('Achats et ventes'), 130, scrollable: find.byType(Scrollable).first);
    await t.pumpAndSettle();
    await t.tap(find.text('Achats et ventes'));
    await t.pumpAndSettle();
    expect(find.text('Carnet indisponible'), findsOneWidget);
    await t.pageBack();
    await t.pumpAndSettle();
    await t.scrollUntilVisible(find.text('Analyse, dividendes et outils'), 100, scrollable: find.byType(Scrollable).first);
    expect(find.text('Dividendes').hitTestable(), findsNothing);
    await t.tap(find.text('Analyse, dividendes et outils'));
    await t.pumpAndSettle();
    await t.scrollUntilVisible(find.text('Dividendes'), 140, scrollable: find.byType(Scrollable).first);
    expect(find.text('Dividendes'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
