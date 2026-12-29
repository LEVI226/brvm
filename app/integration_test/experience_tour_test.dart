// Visite Android déterministe. Données explicitement synthétiques, aucun ordre réel.
// TOUR_DIR=build/refonte/petit flutter drive --driver=test_driver/integration_test.dart --target=integration_test/experience_tour_test.dart -d emulator-5554
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:brvm_decision/main.dart' as app;
import 'package:brvm_decision/data/models.dart';
import 'package:brvm_decision/portfolio/portfolio.dart';
import 'package:brvm_decision/analysis/discipline.dart';
import 'package:brvm_decision/state.dart';
import 'package:brvm_decision/ui/experience.dart';
import 'local_capture_bridge.dart';

Future<void> frames(WidgetTester t, [int ms = 600]) async {
  for (var i = 0; i < ms ~/ 100; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

Future<void> reach(WidgetTester t, Finder target) async {
  final scrollables = find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down);
  if (scrollables.evaluate().isNotEmpty) {
    final position = t.state<ScrollableState>(scrollables.first).position;
    position.jumpTo(0);
    await frames(t, 200);
    for (var i = 0; i < 65 && target.evaluate().isEmpty; i++) {
      position.jumpTo((position.pixels + 180).clamp(0.0, position.maxScrollExtent));
      await frames(t, 100);
    }
  }
  expect(target, findsWidgets);
  await t.ensureVisible(target.first);
  await frames(t, 400);
}

Future<void> tap(WidgetTester t, String label) async {
  final f = find.text(label);
  await reach(t, f);
  await t.tap(f.first);
  await frames(t);
}

Future<void> nav(WidgetTester t, String label) async {
  final bar = find.byType(NavigationBar);
  final f = bar.evaluate().isNotEmpty
      ? find.descendant(of: bar, matching: find.byTooltip(label))
      : find.descendant(of: find.byType(NavigationRail), matching: find.text(label));
  await t.tap(f.first);
  await frames(t);
}

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('Refonte : navigation, modes, bougies, tracés, carnet et pédagogie', (t) async {
    final localCapture = LocalCaptureBridge();
    await localCapture.start();
    await initializeDateFormatting('fr_FR');
    final now = DateTime.now().toUtc();
    final history = List.generate(100, (i) {
      final p = 100 + math.sin(i / 6) * 8 + i * .2;
      return Candle(
        DateTime.utc(now.year, now.month, now.day).subtract(Duration(days: 99 - i)),
        p,
        p + 3,
        p - 3,
        p + 1,
        100 + i.toDouble(),
      );
    });
    SharedPreferences.setMockInitialValues({
      'hist_DEMO': jsonEncode(history.map((c) => c.toJson()).toList()),
      'hist_DEMO_day': '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}',
      'hist_DEMO_start_reached': true,
    });
    await ExperienceSettings.instance.load();
    await PortfolioStore.instance.load();
    await PortfolioStore.virtual.load();
    await JournalStore.instance.load();
    PortfolioStore.instance.watchlist.add('DEMO');
    PortfolioStore.instance.wishlist.add(WishItem('DEMO', 130, 100000, priority: 1, note: 'Scénario synthétique de contrôle UX'));
    MarketStore.instance.newsAt = DateTime.now();
    MarketStore.instance.indexHistory = history;
    MarketStore.instance.debugSet(
      MarketSnapshot(
        session: 'Scénario de test fictif',
        source: 'Données fictives · contrôle interface',
        dissemination: 'Sans flux de marché',
        sessionDate: now,
        closed: true,
        quotes: [
          Quote(
            symbol: 'DEMO',
            name: 'ENTREPRISE FICTIVE — TEST INTERFACE',
            volume: 199,
            previous: history.last.open,
            open: history.last.open,
            close: history.last.close,
            changePct: 1,
            sector: 'Démonstration',
          ),
        ],
        indices: [IndexValue('BRVM-C', 400, 1)],
        fetchedAt: now,
      ),
    );
    await t.pumpWidget(const app.BrvmApp());
    await frames(t, 1000);
    await binding.convertFlutterSurfaceToImage();
    final captures = <String>[];
    Future<void> shot(String name) async {
      await frames(t, 500);
      expect(t.takeException(), isNull);
      final bytes = await binding.takeScreenshot(name);
      await localCapture.screenshot(name, bytes);
      captures.add(name);
    }

    await shot('01_marche_fictif');
    await reach(t, find.textContaining('ENTREPRISE FICTIVE'));
    await t.tap(find.textContaining('ENTREPRISE FICTIVE').first);
    await frames(t, 1200);
    await shot('02_fiche_essentiel');
    await t.tap(find.byTooltip('Mode d’affichage'));
    await frames(t);
    await t.tap(find.text('Avancé'));
    await frames(t);
    expect(ExperienceSettings.instance.advanced, isTrue);
    await reach(t, find.text('Bougies'));
    await t.tap(find.text('Bougies'));
    await frames(t);
    await reach(t, find.byKey(const ValueKey('chart-surface')));
    await shot('03_bougies');
    await reach(t, find.byTooltip('Plein écran'));
    await t.tap(find.byTooltip('Plein écran'));
    await frames(t);
    expect(find.text('Graphique · DEMO'), findsOneWidget);
    await shot('04_plein_ecran');
    await tap(t, 'Horizontale');
    await reach(t, find.byKey(const ValueKey('chart-surface')));
    final surface = find.byKey(const ValueKey('chart-surface'));
    await t.tapAt(t.getTopLeft(surface) + const Offset(70, 100));
    await frames(t);
    await reach(t, find.textContaining('1 tracé local'));
    await shot('05_trace_local');
    await tap(t, 'Indicateurs');
    await tap(t, 'RSI 14');
    await reach(t, find.byKey(const ValueKey('indicator-rsi')));
    await shot('06_rsi');
    await t.binding.handlePopRoute();
    await frames(t);
    await tap(t, 'Achats et ventes');
    expect(find.text('Carnet indisponible'), findsOneWidget);
    await shot('07_carnet_indisponible');
    await tap(t, 'Ouvrir la démonstration');
    await shot('08_demo_fictive');
    await tap(t, 'Expliquer le résultat');
    await reach(t, find.textContaining('Couverture complète'));
    await shot('09_achat_explique');
    await tap(t, 'Vendre');
    await reach(t, find.byKey(const ValueKey('book-limit')));
    await t.enterText(find.byKey(const ValueKey('book-limit')), '85');
    FocusManager.instance.primaryFocus?.unfocus();
    await frames(t);
    await tap(t, 'Expliquer le résultat');
    await reach(t, find.textContaining('Couverture complète'));
    await shot('10_vente_expliquee');
    await t.binding.handlePopRoute();
    await frames(t);
    await t.binding.handlePopRoute();
    await frames(t);
    await nav(t, 'Suivi');
    await shot('11_favoris');
    await tap(t, 'Plans');
    await shot('12_plans');
    await tap(t, 'Alertes');
    await shot('13_alertes_prix');
    await nav(t, 'Portefeuille');
    await shot('14_portefeuille_vide');
    await nav(t, 'Explorer');
    await shot('15_explorer');
    await tap(t, 'Actualités et calendrier');
    await shot('16_agenda_vide');
    await tap(t, 'Actus');
    await shot('17_actus_vides');
    await t.binding.handlePopRoute();
    await frames(t);
    await tap(t, 'Outils et simulateurs');
    await shot('18_outils');
    await tap(t, 'Calculateur d\'ordre');
    await shot('19_calculateur');
    await t.binding.handlePopRoute();
    await frames(t);
    await tap(t, 'Réglages');
    await shot('20_reglages');
    await t.binding.handlePopRoute();
    await frames(t);
    await tap(t, 'Assistant IA');
    await shot('21_ia_sans_cle');
    await t.binding.handlePopRoute();
    await frames(t);
    await t.binding.handlePopRoute();
    await frames(t);
    await nav(t, 'Marché');
    await t.tap(find.byTooltip('Mode d’affichage'));
    await frames(t);
    await t.tap(find.text('Essentiel'));
    await frames(t);
    expect(ExperienceSettings.instance.advanced, isFalse);
    binding.reportData = {...?binding.reportData, 'visited': captures, 'fixture': 'Synthétique, non financière', 'problems': <String>[]};
    await localCapture.finish({
      'status': 'assertions_passed',
      'visited': captures,
      'fixture': 'Synthétique, non financière',
      'problems': <String>[],
      'physicalWidth': t.view.physicalSize.width,
      'viewportWidth': t.view.physicalSize.width / t.view.devicePixelRatio,
      'devicePixelRatio': t.view.devicePixelRatio,
      'fontScale': MediaQuery.textScalerOf(t.element(find.byType(Scaffold).first)).scale(1),
    });
  }, timeout: const Timeout(Duration(minutes: 5)));
}
