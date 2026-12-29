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
    Future<void> reach(Finder f) async {
      final pos = t
          .state<ScrollableState>(find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down).first)
          .position;
      pos.jumpTo(0);
      await settle(t, 300);
      for (int i = 0; i < 40 && f.evaluate().isEmpty; i++) {
        pos.jumpTo((pos.pixels + 180).clamp(0.0, pos.maxScrollExtent));
        await settle(t, 200);
      }
      expect(f, findsWidgets);
      await t.ensureVisible(f.first);
      await settle(t, 300);
    }

    final sonatel = find.textContaining('SONATEL');
    await reach(sonatel);
    await t.tap(sonatel.first);
    await waitFor(t, find.byTooltip('Alerte de prix'), timeout: const Duration(seconds: 15));
    expect(find.textContaining('SONATEL'), findsWidgets);
    final prepare = find.byKey(const ValueKey('prepare_buy'));
    await reach(prepare);
    await t.tap(prepare);
    await settle(t);
    final status = find.textContaining('Exécution non vérifiable');
    await reach(status);
    expect(status, findsOneWidget);
    final simulate = find.text("Simuler l'achat");
    await reach(simulate);
    await t.tap(simulate);
    await settle(t);
    expect(find.textContaining('Hypothèse de simulation'), findsWidgets);
    await t.tap(find.text('Annuler'));
    await settle(t);
    await t.binding.handlePopRoute();
    await settle(t);
    await t.binding.handlePopRoute();
    await settle(t);

    // Navigation principale et accès aux outils secondaires.
    for (final label in ['Suivi', 'Portefeuille', 'Explorer']) {
      await t.tap(find.descendant(of: find.byType(NavigationBar), matching: find.byTooltip(label)).first);
      await settle(t, 800);
    }
    expect(find.text('Explorer'), findsWidgets);
    await reach(find.text('Outils et simulateurs'));
    await t.tap(find.text('Outils et simulateurs'));
    await settle(t);

    // Discipline Market Wizards
    await reach(find.text('Discipline · Market Wizards'));
    await t.tap(find.text('Discipline · Market Wizards'));
    await settle(t);
    await reach(find.textContaining('contrôle du risque'));
    expect(find.textContaining('contrôle du risque'), findsWidgets);
    await t.binding.handlePopRoute();
    await settle(t);

    // Portefeuille virtuel : ouverture du dialogue d'ordre et checklist
    await reach(find.text('Portefeuille virtuel'));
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
