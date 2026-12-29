import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:brvm_decision/ui/experience.dart';

void main() {
  test('Essentiel par défaut, Avancé persistant sans toucher au portefeuille', () async {
    SharedPreferences.setMockInitialValues({'txs': 'do not alter'});
    final settings = ExperienceSettings();
    await settings.load();
    expect(settings.advanced, isFalse);
    await settings.setAdvanced(true);
    final reloaded = ExperienceSettings();
    await reloaded.load();
    expect(reloaded.advanced, isTrue);
    expect((await SharedPreferences.getInstance()).getString('txs'), 'do not alter');
    await reloaded.setAdvanced(false);
    await settings.load();
    expect(settings.advanced, isFalse);
  });
  testWidgets('Le choix reste accessible à 320 dp et texte 130 %', (t) async {
    SharedPreferences.setMockInitialValues({});
    await ExperienceSettings.instance.load();
    await t.binding.setSurfaceSize(const Size(320, 711));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(1.3)),
          child: Scaffold(appBar: AppBar(actions: const [ExperienceModeButton()])),
        ),
      ),
    );
    await t.tap(find.byTooltip('Mode d’affichage'));
    await t.pumpAndSettle();
    await t.tap(find.text('Avancé'));
    await t.pumpAndSettle();
    expect(ExperienceSettings.instance.advanced, isTrue);
    expect(t.takeException(), isNull);
  });
}
