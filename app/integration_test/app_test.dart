// Test bout-en-bout sur appareil/émulateur :
//   flutter test integration_test -d emulator-5554
import 'package:brvm_decision/main.dart' as app;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

Future<void> waitFor(WidgetTester t, Finder f, {Duration timeout = const Duration(seconds: 60)}) async {
  final end = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(end)) {
    await t.pump(const Duration(milliseconds: 300));
    if (f.evaluate().isNotEmpty) return;
  }
  throw TestFailure('Introuvable après ${timeout.inSeconds}s : $f');
}

Future<void> settle(WidgetTester t, [int ms = 1200]) async {
  for (var i = 0; i < ms ~/ 100; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('parcours : marché → fiche → onglets → discipline → ordre simulé', (t) async {
    app.main();
    await waitFor(t, find.text('BRVM Composite'));
    expect(find.text('Marché BRVM'), findsWidgets);

    // Fiche titre via la recherche
    await t.enterText(find.byType(TextField).first, 'SNTS');
    await settle(t);
    await t.tap(find.widgetWithText(ListTile, 'SNTS').first);
    await waitFor(t, find.textContaining('Analyse automatique'), timeout: const Duration(seconds: 90));
    expect(find.textContaining('SONATEL'), findsWidgets);
    await t.binding.handlePopRoute();
    await settle(t);

    // Navigation des 5 onglets
    for (final label in ['Suivi', 'Portefeuille', 'Actus', 'Outils']) {
      await t.tap(find.text(label).last);
      await settle(t, 800);
    }
    expect(find.text('Outils & simulateurs'), findsWidgets);

    // Discipline Market Wizards
    await t.tap(find.textContaining('Discipline'));
    await settle(t);
    expect(find.textContaining('contrôle du risque'), findsWidgets);
    await t.binding.handlePopRoute();
    await settle(t);

    // Portefeuille virtuel : ouverture du dialogue d'ordre et checklist
    await t.tap(find.text('Portefeuille virtuel'));
    await settle(t);
    final start = find.text('Démarrer la simulation');
    if (start.evaluate().isNotEmpty) {
      await t.tap(start);
      await settle(t, 600);
      await t.tap(find.text('Réinitialiser'));
      await settle(t);
    }
    await t.tap(find.text('Ordre simulé'));
    await settle(t);
    expect(find.text('Checklist Market Wizards'), findsOneWidget);
    expect(find.textContaining('/100'), findsWidgets);
    await t.tap(find.text('Annuler'));
    await settle(t);
  }, timeout: const Timeout(Duration(minutes: 5)));
}
