import 'package:brvm_decision/ui/ai_screen.dart';
import 'package:brvm_decision/ui/settings_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<List<String>> render(WidgetTester t, Widget w) async {
  SharedPreferences.setMockInitialValues({});
  final errors = <String>[];
  final prev = FlutterError.onError;
  FlutterError.onError = (d) => errors.add(d.toString().split('\n').take(8).join('\n'));
  await t.pumpWidget(MaterialApp(
    home: MediaQuery(
      data: const MediaQueryData(size: Size(320, 711), textScaler: TextScaler.linear(1.3)),
      child: Scaffold(body: w),
    ),
  ));
  await t.pump(const Duration(seconds: 1));
  FlutterError.onError = prev;
  return errors;
}

void main() {
  testWidgets('Réglages : aucun débordement en 320 dp / 130 %', (t) async {
    expect(await render(t, const SettingsScreen()), isEmpty);
  });

  testWidgets('Assistant IA sans clé : aucun débordement en 320 dp / 130 %', (t) async {
    SharedPreferences.setMockInitialValues({});
    t.view.physicalSize = const Size(840, 1868);
    t.view.devicePixelRatio = 2.625;
    addTearDown(t.view.reset);
    final errors = <String>[];
    final prev = FlutterError.onError;
    FlutterError.onError = (d) => errors.add(d.toString());
    await t.pumpWidget(MaterialApp(
      home: MediaQuery(
        data: const MediaQueryData(size: Size(320, 711), textScaler: TextScaler.linear(1.3)),
        child: const ChatScreen(title: 'Marché'),
      ),
    ));
    await t.pump(const Duration(seconds: 1));
    FlutterError.onError = prev;
    for (final e in errors) {
      // ignore: avoid_print
      print(e.split('\n').take(30).join('\n'));
    }
    expect(errors, isEmpty);
  });
}
