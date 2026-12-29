import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:brvm_decision/data/models.dart';
import 'package:brvm_decision/ui/charting/chart_workspace.dart';
import 'package:brvm_decision/ui/charting/chart_data.dart';
import 'package:brvm_decision/ui/charting/chart_painter.dart';

List<Candle> syntheticCandles() => List.generate(
  90,
  (i) => Candle(
    DateTime.utc(2026, 1, 1).add(Duration(days: i)),
    100 + i.toDouble(),
    105 + i.toDouble(),
    98 + i.toDouble(),
    102 + i.toDouble(),
    10 + i.toDouble(),
  ),
);
Widget host(List<Candle> candles) => MaterialApp(
  home: Scaffold(
    body: SingleChildScrollView(
      child: ChartWorkspace(symbol: 'SYN', candles: candles),
    ),
  ),
);
void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  testWidgets('Durée limitée + semaine/mois + RSI : aucun décalage des bougies', (t) async {
    t.view.physicalSize = const Size(390, 2000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final start = DateTime.utc(2026, 1, 1), end = DateTime.utc(2026, 4, 3);
    final data = List.generate(end.difference(start).inDays + 1, (i) => Candle(start.add(Duration(days: i)), 100, 110, 90, 105, 10));
    await t.pumpWidget(host(data));
    await t.pumpAndSettle();
    await t.tap(find.text('Indicateurs'));
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(FilterChip, 'RSI 14'));
    await t.pumpAndSettle();
    await t.tap(find.byWidgetPredicate((w) => w is DropdownButton<int>).first);
    await t.pumpAndSettle();
    await t.tap(find.text('1 mois').last);
    await t.pumpAndSettle();
    for (final label in ['Semaine', 'Mois']) {
      await t.tap(find.byWidgetPredicate((w) => w is DropdownButton<ChartGranularity>).first);
      await t.pumpAndSettle();
      await t.tap(find.text(label).last);
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      if (label == 'Mois') {
        final painter =
            t.widget<CustomPaint>(find.byWidgetPredicate((w) => w is CustomPaint && w.painter is ChartPainter)).painter! as ChartPainter;
        expect(painter.candles.first.date, DateTime.utc(2026, 3, 1));
        expect(painter.candles.first.volume, data.where((c) => c.date.month == 3).fold<double>(0, (s, c) => s + c.volume));
      }
    }
  });
  testWidgets('Annotation texte : saisie, sauvegarde, modification sans minuterie résiduelle', (t) async {
    t.view.physicalSize = const Size(390, 1800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(host(syntheticCandles()));
    await t.pumpAndSettle();
    await t.tap(find.text('Texte'));
    await t.pump();
    final surface = find.byKey(const ValueKey('chart-surface'));
    await t.tapAt(t.getTopLeft(surface) + const Offset(100, 100));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'Support à surveiller');
    await t.tap(find.text('Enregistrer'));
    await t.pumpAndSettle();
    expect(find.textContaining('1 tracé local'), findsOneWidget);
    await t.tap(find.byTooltip('Modifier le texte'));
    await t.pumpAndSettle();
    expect(find.text('Support à surveiller'), findsOneWidget);
    await t.tap(find.text('Annuler'));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
  });
  testWidgets('indicateurs désactivés au départ et activables avec panneau RSI', (t) async {
    t.view.physicalSize = const Size(390, 1600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(host(syntheticCandles()));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('indicator-rsi')), findsNothing);
    await t.tap(find.text('Indicateurs'));
    await t.pumpAndSettle();
    final chip = find.widgetWithText(FilterChip, 'RSI 14');
    expect(t.widget<FilterChip>(chip).selected, isFalse);
    await t.tap(chip);
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('indicator-rsi')), findsOneWidget);
    await t.tap(chip);
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('indicator-rsi')), findsNothing);
  });
  testWidgets('créer, sélectionner, déplacer, supprimer, annuler puis recharger un tracé', (t) async {
    t.view.physicalSize = const Size(390, 1600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(host(syntheticCandles()));
    await t.pumpAndSettle();
    await t.tap(find.text('Horizontale'));
    await t.pump();
    final surface = find.byKey(const ValueKey('chart-surface'));
    await t.tapAt(t.getTopLeft(surface) + const Offset(100, 100));
    await t.pumpAndSettle();
    expect(find.textContaining('1 tracé local'), findsOneWidget);
    await t.tap(find.byTooltip('Déplacer le tracé'));
    await t.pump();
    await t.tapAt(t.getTopLeft(surface) + const Offset(160, 130));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Supprimer le tracé'));
    await t.pumpAndSettle();
    expect(find.textContaining('0 tracé local'), findsOneWidget);
    await t.tap(find.byTooltip('Annuler la modification'));
    await t.pumpAndSettle();
    expect(find.textContaining('1 tracé local'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    await t.pumpWidget(host(syntheticCandles()));
    await t.pumpAndSettle();
    expect(find.textContaining('1 tracé local'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
  testWidgets('320dp 130% : bougies, granularité, durée, zoom, réticule et plein écran', (t) async {
    t.view.physicalSize = const Size(320, 1100);
    t.view.devicePixelRatio = 1;
    t.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await t.pumpWidget(host(syntheticCandles()));
    await t.pumpAndSettle();
    expect(find.text('Durée affichée'), findsOneWidget);
    expect(find.text('Taille des bougies'), findsOneWidget);
    await t.tap(find.text('Bougies'));
    await t.pumpAndSettle();
    final surface = find.byKey(const ValueKey('chart-surface'));
    await t.tapAt(t.getCenter(surface));
    await t.pump();
    expect(find.textContaining('O :'), findsOneWidget);
    await t.tap(find.byTooltip('Zoom avant'));
    await t.pump();
    expect(find.textContaining('séances visibles'), findsOneWidget);
    await t.tap(find.byTooltip('Plein écran'));
    await t.pumpAndSettle();
    expect(find.text('Graphique · SYN'), findsOneWidget);
    await t.pageBack();
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
  });
}
