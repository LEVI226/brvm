import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:brvm_decision/ui/theme.dart';
import 'package:brvm_decision/ui/explorer_screen.dart';

void main() {
  test('Identité sobre : mêmes avatars pour tous les secteurs', () {
    expect(Brand.sector('Télécommunications'), Brand.sector('Services Financiers'));
  });
  testWidgets('Explorer conserve actualités et outils à 320 dp, texte agrandi', (t) async {
    await t.binding.setSurfaceSize(const Size(320, 711));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(
      MaterialApp(
        theme: Brand.theme(Brightness.dark),
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(1.3)),
          child: const Scaffold(body: ExplorerScreen()),
        ),
      ),
    );
    expect(find.text('Actualités et calendrier'), findsOneWidget);
    await t.ensureVisible(find.text('Outils et simulateurs'));
    await t.pumpAndSettle();
    await t.tap(find.text('Outils et simulateurs'));
    await t.pumpAndSettle();
    await t.scrollUntilVisible(find.text('Calculateur d\'ordre'), 150);
    expect(find.text('Calculateur d\'ordre'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
