// Captures de widgets Flutter rendus, distinctes d'une validation Android.
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:brvm_decision/data/models.dart';
import 'package:brvm_decision/ui/charting/chart_workspace.dart';
import 'package:brvm_decision/ui/order_book_screen.dart';
import 'package:brvm_decision/ui/explorer_screen.dart';
import 'package:brvm_decision/ui/theme.dart';

void main() {
  testWidgets('Captures réelles Flutter : graphique et pédagogie aux formats étroit et large', (t) async {
    SharedPreferences.setMockInitialValues({});
    await t.runAsync(() async {
      final textFont = FontLoader('VisualTestFont')
        ..addFont(File('C:/Windows/Fonts/segoeui.ttf').readAsBytes().then((v) => ByteData.sublistView(v)));
      await textFont.load();
      final icons = FontLoader('MaterialIcons')
        ..addFont(File('build/unit_test_assets/fonts/MaterialIcons-Regular.otf').readAsBytes().then((v) => ByteData.sublistView(v)));
      await icons.load();
    });
    final data = List.generate(90, (i) {
      final p = 100 + math.sin(i / 7) * 10;
      return Candle(DateTime.utc(2026, 1, 1).add(Duration(days: i)), p, p + 3, p - 3, p + 1, 100 + i.toDouble());
    });
    var key = GlobalKey();
    Future<void> mount(Widget page, Size size, {bool dark = false}) async {
      t.view.physicalSize = size;
      t.view.devicePixelRatio = 1;
      key = GlobalKey();
      final theme = Brand.theme(dark ? Brightness.dark : Brightness.light);
      await t.pumpWidget(
        MaterialApp(
          theme: theme.copyWith(
            textTheme: theme.textTheme.apply(fontFamily: 'VisualTestFont'),
            appBarTheme: theme.appBarTheme.copyWith(
              titleTextStyle: theme.appBarTheme.titleTextStyle?.copyWith(fontFamily: 'VisualTestFont'),
            ),
          ),
          builder: (c, w) => MediaQuery(
            data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(size.width < 400 ? 1.3 : 1)),
            child: RepaintBoundary(key: key, child: w!),
          ),
          home: page,
        ),
      );
      await t.pumpAndSettle();
    }

    Future<void> shot(String name) async {
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      await t.runAsync(() async {
        final image = await boundary.toImage(pixelRatio: 1.5);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        final dir = Directory('build/refonte/widgets')..createSync(recursive: true);
        await File('${dir.path}/$name.png').writeAsBytes(bytes!.buffer.asUint8List());
        image.dispose();
      });
    }

    addTearDown(t.view.reset);
    await mount(
      Scaffold(
        appBar: AppBar(title: const Text('Graphique · EXEMPLE FICTIF')),
        body: SingleChildScrollView(
          child: ChartWorkspace(symbol: 'EXEMPLE FICTIF', candles: data),
        ),
      ),
      const Size(390, 1100),
    );
    await t.tap(find.text('Bougies'));
    await t.pumpAndSettle();
    await shot('01_bougies_390');
    await mount(
      Scaffold(
        appBar: AppBar(title: const Text('Graphique · EXEMPLE FICTIF')),
        body: SingleChildScrollView(
          child: ChartWorkspace(symbol: 'EXEMPLE FICTIF', candles: data, advanced: false),
        ),
      ),
      const Size(320, 711),
      dark: true,
    );
    await shot('02_graphique_320_sombre');
    await mount(const OrderBookScreen(symbol: 'EXEMPLE FICTIF'), const Size(320, 711));
    await shot('03_carnet_indisponible_320');
    await t.tap(find.text('Ouvrir la démonstration'));
    await t.pumpAndSettle();
    await shot('04_demonstration_320');
    final vertical = find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down).first;
    await t.scrollUntilVisible(find.text('Expliquer le résultat'), 150, scrollable: vertical);
    await t.pumpAndSettle();
    await t.tap(find.text('Expliquer le résultat'));
    await t.pumpAndSettle();
    await t.scrollUntilVisible(find.textContaining('Couverture complète'), 100, scrollable: vertical);
    await t.pumpAndSettle();
    await shot('05_achat_explique_320');
    await mount(const Scaffold(body: ExplorerScreen()), const Size(700, 1000));
    await shot('06_explorer_tablette');
  }, skip: !Platform.isWindows);
}
