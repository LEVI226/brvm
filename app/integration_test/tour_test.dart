// Visite guidée bout-en-bout de TOUS les écrans et dialogues, avec capture
// d'écran de chacun et relevé des erreurs de mise en page (débordements…).
//
//   flutter drive --driver=test_driver/integration_test.dart \
//     --target=integration_test/tour_test.dart -d emulator-5554
//   (captures écrites dans $TOUR_DIR, défaut build/tour)
import 'package:brvm_decision/portfolio/portfolio.dart';
import 'package:brvm_decision/main.dart' as app;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

final problems = <String>[];
final visited = <String>[];
late IntegrationTestWidgetsFlutterBinding binding;
late WidgetTester T;
String where = '';

Future<void> pumpFor(int ms) async {
  for (var i = 0; i < ms ~/ 100; i++) {
    await T.pump(const Duration(milliseconds: 100));
  }
}

Future<bool> waitFor(Finder f, {int seconds = 30}) async {
  final end = DateTime.now().add(Duration(seconds: seconds));
  while (DateTime.now().isBefore(end)) {
    await T.pump(const Duration(milliseconds: 250));
    if (f.evaluate().isNotEmpty) return true;
  }
  return false;
}

Future<void> shot(String name) async {
  where = name;
  await pumpFor(700);
  visited.add(name);
  try {
    await binding.takeScreenshot(name);
  } catch (e) {
    problems.add('[$name] capture impossible : $e');
  }
}

/// Tape le premier widget visible portant ce texte (exact, sinon « contient »).
/// Fait défiler la liste jusqu'à rendre [f] visible (listes paresseuses).
Future<bool> reveal(Finder f) async {
  final s = find.byType(Scrollable);
  if (s.evaluate().isEmpty) return false;
  for (final dy in [300.0, -300.0]) {
    try {
      await T.scrollUntilVisible(f, dy, scrollable: s.hitTestable().first, maxScrolls: 25);
      return true;
    } catch (_) {}
  }
  return false;
}

Future<bool> tapText(String text, {bool contains = false, bool last = false, int wait = 8}) async {
  var f = contains ? find.textContaining(text) : find.text(text);
  if (f.evaluate().isEmpty && !await waitFor(f, seconds: 2)) await reveal(f);
  if (!await waitFor(f, seconds: wait)) {
    if (!contains) return tapText(text, contains: true, last: last, wait: 2);
    problems.add('[$where] introuvable : « $text »');
    return false;
  }
  f = last ? f.last : f.first;
  try {
    await T.ensureVisible(f);
    await pumpFor(200);
    await T.tap(f, warnIfMissed: false);
  } catch (e) {
    problems.add('[$where] tap « $text » : $e');
    return false;
  }
  await pumpFor(900);
  return true;
}

Future<bool> tapTooltip(String tip) async {
  final f = find.byTooltip(tip);
  if (!await waitFor(f, seconds: 5)) {
    problems.add('[$where] bouton introuvable : $tip');
    return false;
  }
  await T.tap(f.first, warnIfMissed: false);
  await pumpFor(900);
  return true;
}

Future<void> back() async {
  await T.binding.handlePopRoute();
  await pumpFor(800);
}

Future<void> scroll([double dy = -700]) async {
  final s = find.byType(Scrollable);
  if (s.evaluate().isEmpty) return;
  try {
    await T.drag(s.hitTestable().first, Offset(0, dy), warnIfMissed: false);
  } catch (_) {}
  await pumpFor(700);
}

/// Onglet du bas : par infobulle (le libellé est masqué sur écran étroit).
Future<void> tab(String label) async {
  if (label == 'Actus') {
    await tab('Explorer');
    await tapText('Actualités et calendrier');
    return;
  }
  if (label == 'Outils') {
    if (find.byType(NavigationBar).evaluate().isEmpty) await back();
    await tab('Explorer');
    await tapText('Outils et simulateurs');
    return;
  }
  if (label == 'Wishlist') label = 'Plans';
  final nav = find.descendant(of: find.byType(NavigationBar), matching: find.byTooltip(label));
  if (nav.evaluate().isNotEmpty) {
    await T.tap(nav.first, warnIfMissed: false);
    await pumpFor(900);
    return;
  }
  await tapText(label, last: true);
}

void main() {
  binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('visite complète', (t) async {
    T = t;
    app.main();
    await pumpFor(500);
    // Après app.main (qui installe son propre journal) : on relève tout
    final prev = FlutterError.onError;
    FlutterError.onError = (d) {
      final msg = d.exceptionAsString().split('\n').first;
      // widget fautif (fichier:ligne) pour corriger vite
      final src = RegExp(r'file:///\S+?lib/(\S+)').firstMatch(d.toString())?.group(1);
      if (src != null) debugPrint('TOUR-SOURCE [$where] $src');
      problems.add('[$where] ${d.library}: $msg');
      debugPrint('TOUR-ERROR [$where] $msg');
      // on n'appelle pas prev : un débordement ne doit pas arrêter la visite
      if (!msg.contains('overflowed')) prev?.call(d);
    };
    await binding.convertFlutterSurfaceToImage();
    await waitFor(find.text('BRVM Composite'), seconds: 90);
    await pumpFor(3000);

    // ---------------------------------------------------------- Marché
    await shot('01_marche');
    await scroll();
    await shot('02_marche_liste');
    await scroll(700);
    await tapText('Variation', contains: true);
    await shot('03_marche_menu_tri');
    await back();

    // Fiche titre
    await T.enterText(find.byType(TextField).first, 'SNTS');
    await pumpFor(800);
    await tapText('SONATEL', contains: true);
    expect(await waitFor(find.byTooltip('Alerte de prix')), isTrue);
    await shot('04_fiche_haut');
    await tapText('Analyse, dividendes et outils');
    await scroll();
    await shot('05_fiche_milieu');
    await scroll();
    await shot('06_fiche_bas');
    await scroll(3000);
    if (await tapTooltip('Alerte de prix')) {
      await shot('07_dialogue_alerte_prix');
      await tapText('Annuler');
    }
    // Parcours principal : Préparer un achat (fiche → plan → cible + alerte)
    await scroll(3000); // remonter en haut de la fiche
    final prep = find.byKey(const ValueKey('prepare_buy'));
    if (prep.evaluate().isNotEmpty) {
      await T.tap(prep);
      await pumpFor(1200);
      await shot('08_plan_achat');
      await tapText('−5 %');
      await scroll();
      await shot('08b_plan_achat_resultat');
      await scroll();
      expect(await tapText("Simuler l'achat"), isTrue);
      expect(find.textContaining('Hypothèse de simulation'), findsWidgets);
      await shot('08d_simulation');
      await tapText('Annuler');
      await shot('08c_plan_achat_actions');
      await back();
    } else {
      debugPrint('TOUR-PROBLEM [08_plan_achat] bouton « Préparer un achat » introuvable');
    }
    if (!PortfolioStore.instance.watchlist.contains('SNTS')) {
      await tapTooltip('Ajouter aux favoris');
    }
    await pumpFor(500);
    if (!PortfolioStore.instance.watchlist.contains('SNTS')) debugPrint('TOUR-PROBLEM [favori] SNTS non ajouté aux favoris');
    await back();
    await T.enterText(find.byType(TextField).first, '');
    await pumpFor(500);

    // ---------------------------------------------------------- Suivi
    await tab('Suivi');
    await shot('10_watchlist');
    await tab('Wishlist');
    await shot('11_wishlist');
    final fab = find.byType(FloatingActionButton);
    if (fab.evaluate().isNotEmpty) {
      await T.tap(fab.last, warnIfMissed: false);
      await pumpFor(900);
      await shot('12_choisir_titre');
      if (await tapText('ABJC', wait: 3)) {
        await shot('13_dialogue_wishlist');
        await tapText('Annuler');
      } else {
        await back();
      }
    }
    await tab('Alertes');
    await shot('14_alertes_prix');

    // ---------------------------------------------------------- Portefeuille
    await tab('Portefeuille');
    await shot('20_portefeuille');
    await tapText('Opération');
    await shot('21_operation_depot');
    for (final ty in ['Achat', 'Vente', 'Dividende', 'Retrait']) {
      final dd = find.byWidgetPredicate((w) => w is DropdownButtonFormField);
      if (dd.evaluate().isEmpty) {
        problems.add('[$where] liste des types introuvable');
        break;
      }
      await T.tap(dd.first, warnIfMissed: false);
      await pumpFor(700);
      await tapText(ty, last: true);
      await shot('22_operation_${ty.toLowerCase()}');
    }
    await tapText('Enregistrer');
    await shot('23_operation_enregistrer_vide');
    await tapText('Annuler');
    await scroll();
    await shot('24_portefeuille_bas');

    // ---------------------------------------------------------- Actus
    await tab('Actus');
    await pumpFor(2500);
    await shot('29_actus_mes_titres'); // onglet par défaut : échéances de mes titres
    await tapText('Actus');
    await waitFor(find.textContaining('éléments'), seconds: 60);
    await shot('30_actus');
    for (final (i, label) in ['OPV', 'Détachements', 'Annonces', 'BOC', 'Social'].indexed) {
      await tapText(label, contains: true);
      await pumpFor(1500);
      await shot('3${i + 1}_actus_${label.toLowerCase()}');
    }
    await pumpFor(12000); // le buzz se charge tout seul
    await shot('36_social_resultat');

    // ---------------------------------------------------------- Outils
    await tab('Outils');
    await shot('40_outils');
    await scroll();
    await shot('41_outils_bas');
    await scroll(3000);

    Future<void> tool(String label, String name, Future<void> Function() inside) async {
      where = name; // une erreur pendant l'ouverture est attribuée au bon écran
      if (!await tapText(label)) return;
      await pumpFor(1500);
      await shot(name);
      await inside();
      await back();
    }

    await tool('Portefeuille virtuel', '42_virtuel', () async {
      if (await tapText('Démarrer la simulation', wait: 2)) {
        await shot('42b_virtuel_parametres');
        await tapText('Réinitialiser');
      }
      if (await tapText('Ordre simulé', wait: 3)) {
        await shot('43_ordre_simule');
        await scroll();
        await shot('43b_ordre_simule_bas');
        await tapText('Annuler');
      }
    });
    await tool('Et si j\'avais investi…', '44_backtest', () async {
      await tapText('Simuler');
      await pumpFor(15000);
      await shot('44b_backtest_resultat');
      await scroll();
      await shot('44c_backtest_bas');
    });
    await tool('Projection d\'épargne', '45_projection', () async {
      await scroll();
      await shot('45b_projection_bas');
    });
    await tool('Discipline · Market Wizards', '46_discipline', () async {
      await tapText('Taille de position');
      await shot('46b_taille_position');
      await tapText('Journal');
      await shot('46c_journal');
    });
    await tool('Calculateur d\'ordre', '47_calculateur', () async {});
    await tool('Buzz & sentiment', '47b_buzz', () async {});
    await scroll();
    await tool('Alertes & notifications', '48_alertes', () async {
      await scroll();
      await shot('48b_alertes_milieu');
      await scroll();
      await shot('48c_alertes_canaux');
      await scroll();
      await shot('48d_alertes_bas');
    });
    await scroll();
    await tool('YouTube bourse', '49_youtube', () async {
      await tapText('Chaînes', contains: true);
      await shot('49b_youtube_chaines');
    });
    await scroll();
    await tool('Ressources en ligne', '50_ressources', () async {
      for (final group in ['Rapports et dividendes', 'Marché et frais', 'Protection des investisseurs']) {
        final title = find.text(group);
        await reveal(title);
        expect(title, findsOneWidget);
        await T.ensureVisible(title);
        await shot('50_${group.split(' ').first}');
      }
    });
    await scroll();
    await tool('Assistant IA', '51_assistant_ia', () async {});
    await scroll();
    await tool('Réglages', '52_reglages', () async {
      await scroll();
      await shot('52b_reglages_bas');
    });

    // Rapport
    debugPrint('TOUR-VISITED ${visited.length} écrans');
    for (final p in problems.toSet()) {
      debugPrint('TOUR-PROBLEM $p');
    }
    // takeScreenshot range les images dans reportData : on complète sans écraser
    binding.reportData = {...?binding.reportData, 'visited': visited, 'problems': problems.toSet().toList()};
  }, timeout: const Timeout(Duration(minutes: 20)));
}
