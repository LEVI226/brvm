import 'dart:convert';

import 'package:brvm_decision/ai/committee.dart';
import 'package:brvm_decision/ai/llm.dart';
import 'package:brvm_decision/analysis/indicators.dart';
import 'package:brvm_decision/portfolio/portfolio.dart';
import 'package:brvm_decision/ui/ai_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  final bodies = <String>[];
  final store = PortfolioStore.instance;
  final cfg = LlmConfig.instance;
  final client = MockClient((request) async {
    if (request.method == 'GET') return http.Response('{"data":[]}', 200);
    final body = utf8.decode(request.bodyBytes);
    bodies.add(body);
    if (body.contains('failure-test')) throw http.ClientException('fake-secret PRU 76543');
    final reply = body.contains('76543') ? 'echo-prive' : 'ok';
    return http.Response('{"choices":[{"message":{"content":"$reply"}}]}', 200);
  });
  setUpAll(() async {
    cfg.keys[Provider.openai] = 'fake-secret';
    // Initialise le client partagé dans la zone sans réseau.
    await http.runWithClient(() => LlmClient.listModels(Provider.openai), () => client);
    store.txs.addAll([
      Tx(id: 'd', type: TxType.depot, date: DateTime(2025), price: 9876543),
      Tx(id: 'a', type: TxType.achat, date: DateTime(2025, 2), symbol: 'TEST', qty: 3, price: 76543),
    ]);
  });
  tearDownAll(() {
    store.txs.clear();
    cfg.keys.clear();
    client.close();
  });
  setUp(bodies.clear);
  String stock() => buildStockContext(
    quote: null,
    symbol: 'TEST',
    ind: Indicators(last: 4000, avgVolume20: 1, score: 30, signals: []),
    candles: [],
    dividends: [],
    market: null,
    pf: store.summary(),
  );
  void publicOnly(String body) {
    for (final marker in ['76543', '9876543', 'Trésorerie', 'Position actuelle', 'echo-prive', 'fake-secret']) {
      expect(body, isNot(contains(marker)));
    }
  }

  Future<void> ask(WidgetTester tester) async {
    await tester.enterText(find.byType(TextField), 'Question');
    await tester.tap(find.byIcon(Icons.send));
    await tester.pumpAndSettle();
  }

  Future<void> share(WidgetTester tester) async {
    await tester.tap(find.textContaining('Inclure les positions').first);
    await tester.pumpAndSettle();
  }

  for (final detail in [false, true]) {
    testWidgets('Chat : opt-in par envoi, sans reprise privée (fiche : $detail)', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: ChatScreen(title: 'TEST', extraContext: detail ? stock() : null),
        ),
      );
      await ask(tester);
      publicOnly(bodies.single);
      expect(bodies.single, contains(defaultModels[Provider.openai]!));
      if (detail) expect(bodies.single, contains('Titre TEST'));
      await share(tester);
      await ask(tester);
      expect(bodies.last, contains('76543'));
      expect(bodies.last, isNot(contains('9876543')));
      await ask(tester);
      expect(bodies, hasLength(3));
      publicOnly(bodies.last);
    });
  }
  for (final detail in [false, true]) {
    testWidgets('Comité : membres et président (fiche : $detail)', (tester) async {
      final data = detail ? stock() : '${portfolioContext(store.summary(), {})}\nMarché';
      await tester.pumpWidget(
        MaterialApp(
          home: CommitteeScreen(title: detail ? 'TEST' : 'Portefeuille', context: data),
        ),
      );
      await tester.tap(find.text('Lancer le comité'));
      await tester.pumpAndSettle();
      expect(bodies, hasLength(5));
      bodies.forEach(publicOnly);
      bodies.clear();
      await share(tester);
      await tester.tap(find.text('Lancer le comité'));
      await tester.pumpAndSettle();
      expect(bodies, hasLength(5));
      for (final body in bodies) {
        expect(body, contains('76543'));
        expect(body, isNot(contains('9876543')));
      }
    });
  }
  testWidgets('Comité virtuel : le consentement ne donne pas accès au réel', (tester) async {
    final virtual = PortfolioStore.virtual;
    virtual.txs.addAll([
      Tx(id: 'd', type: TxType.depot, date: DateTime(2025), price: 50000),
      Tx(id: 'v', type: TxType.achat, date: DateTime(2025, 2), symbol: 'VIRT', qty: 2, price: 1234),
    ]);
    addTearDown(virtual.txs.clear);
    await tester.pumpWidget(
      MaterialApp(
        home: CommitteeScreen(title: 'Portefeuille', context: 'Marché', store: virtual),
      ),
    );
    await share(tester);
    await tester.tap(find.text('Lancer le comité'));
    await tester.pumpAndSettle();
    expect(bodies, hasLength(5));
    for (final body in bodies) {
      publicOnly(body);
      expect(body, contains('VIRT'));
    }
  });

  testWidgets('Erreur de transport masquée et non rejouée', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: ChatScreen(title: 'TEST')));
    await tester.enterText(find.byType(TextField), 'failure-test');
    await tester.tap(find.byIcon(Icons.send));
    await tester.pumpAndSettle();
    expect(find.textContaining('fake-secret', findRichText: true), findsNothing);
    await ask(tester);
    expect(bodies, hasLength(2));
    publicOnly(bodies.last);
    expect(bodies.last, isNot(contains('failure-test')));
  });

  test('Erreur HTTP non reconnue : aucun écho brut', () {
    expect(LlmClient.explainError(400, '', 'fake-secret PRU 76543'), isNot(contains('fake-secret')));
  });
}
