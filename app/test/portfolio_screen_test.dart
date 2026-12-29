import 'dart:convert';

import 'package:brvm_decision/data/models.dart';
import 'package:brvm_decision/portfolio/portfolio.dart';
import 'package:brvm_decision/state.dart';
import 'package:brvm_decision/ui/portfolio_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final store = PortfolioStore.instance;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await store.load();
    MarketStore.instance.market = null;
    await store.addTx(Tx(id: '1', type: TxType.depot, date: DateTime(2025), price: 300));
    await store.addTx(Tx(id: '2', type: TxType.achat, date: DateTime(2025, 2), symbol: 'SNTS', qty: 2, price: 100));
  });
  testWidgets('Couverture nulle : ni gain global ni cours au PRU', (t) async {
    await t.pumpWidget(const MaterialApp(home: PortfolioScreen()));
    expect(find.text('Valorisation partielle'), findsOneWidget);
    expect(find.textContaining('0/1'), findsOneWidget);
    expect(find.textContaining('Gain réel'), findsNothing);
    expect(find.textContaining('cours 100'), findsNothing);
    expect(find.textContaining('Cours indisponible'), findsOneWidget);
  });
  testWidgets('Couverture 1/2, séance dépassée puis hypothèse au dernier cours sur petit écran', (t) async {
    await store.addTx(Tx(id: '3', type: TxType.achat, date: DateTime(2025, 3), symbol: 'ORAC', qty: 1, price: 50));
    void market(DateTime date) {
      MarketStore.instance.market = MarketSnapshot(
        session: 'Séance test',
        closed: true,
        sessionDate: date,
        fetchedAt: date,
        quotes: [Quote(symbol: 'SNTS', name: 'Sonatel', volume: 1000, previous: 100, open: 100, close: 120, changePct: 20)],
        indices: const [],
      );
    }

    market(DateTime.now().toUtc());
    await t.pumpWidget(const MaterialApp(home: PortfolioScreen()));
    expect(find.textContaining('1/2 positions (50,0 %)'), findsOneWidget);
    expect(find.text('290 FCFA'), findsOneWidget);
    market(DateTime.utc(2020));
    await store.load();
    await t.pump();
    expect(find.textContaining('0/2 positions'), findsOneWidget);
    await t.binding.setSurfaceSize(const Size(320, 711));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.3)),
          child: child!,
        ),
        home: Builder(
          builder: (c) => TextButton(
            onPressed: () => showOrderDialog(c, symbol: 'SNTS'),
            child: const Text('go'),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.text('go'));
    await t.pumpAndSettle();
    expect(find.text('Hypothèse de simulation'), findsOneWidget);
    expect(find.textContaining('Dernier cours publié : 120 FCFA'), findsOneWidget);
    expect(find.textContaining('sans garantie'), findsOneWidget);
    expect(find.text('Achat virtuel'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
  testWidgets('Import sur 320 dp : doublon bloqué, annulation puis confirmation explicite', (t) async {
    await t.binding.setSurfaceSize(const Size(320, 711));
    addTearDown(() => t.binding.setSurfaceSize(null));
    final original = store.exportJson();
    final data = jsonDecode(original);
    data['txs'][1] = data['txs'][0];
    final messenger = t.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async => call.method == 'Clipboard.getData' ? {'text': jsonEncode(data)} : null,
    );
    addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await t.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.3)),
          child: child!,
        ),
        home: const PortfolioScreen(),
      ),
    );
    Future<void> open() async {
      final menu = find.byType(PopupMenuButton<String>);
      await t.scrollUntilVisible(menu, 180, scrollable: find.byType(Scrollable).first);
      await t.pumpAndSettle();
      await t.tap(menu);
      await t.pumpAndSettle();
      await t.tap(find.text('Importer (coller JSON)'));
      await t.pumpAndSettle();
      expect(find.text('Aperçu de l’import'), findsOneWidget);
      expect(store.exportJson(), original);
    }

    await open();
    expect(find.textContaining('Doublons : 1'), findsOneWidget);
    expect(find.text('Remplacer'), findsNothing);
    await t.tap(find.text('Annuler'));
    await t.pumpAndSettle();
    data['txs'].removeLast();
    await open();
    await t.tap(find.text('Annuler'));
    await t.pumpAndSettle();
    await open();
    await t.tap(find.text('Remplacer'));
    await t.pumpAndSettle();
    expect(store.txs.single.id, '1');
    expect(t.takeException(), isNull);
  });
  testWidgets('Ordre virtuel sans cours : aucun prix fictif ni validation', (t) async {
    await t.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (c) => TextButton(
            onPressed: () => showOrderDialog(c, symbol: 'SNTS'),
            child: const Text('go'),
          ),
        ),
      ),
    );
    await t.tap(find.text('go'));
    await t.pumpAndSettle();
    expect(find.text('Hypothèse de simulation'), findsOneWidget);
    expect(find.textContaining('Cours indisponible'), findsOneWidget);
    expect(find.textContaining('Cours : 0'), findsNothing);
    expect(t.widget<FilledButton>(find.widgetWithText(FilledButton, 'Achat virtuel')).onPressed, isNull);
  });
}
