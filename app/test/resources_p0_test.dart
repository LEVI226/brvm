import 'package:brvm_decision/data/resources.dart';
import 'package:brvm_decision/ui/youtube_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('Ressources : 18 liens préservés et 9 officiels accessibles à 320 dp', (t) async {
    t.view.physicalSize = const Size(320, 711);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final all = resourceGroups.expand((g) => g.items);
    expect(all, hasLength(27));
    final added = resourceGroups
        .where((g) => ['Rapports et dividendes', 'Marché et frais', 'Protection des investisseurs'].contains(g.title))
        .expand((g) => g.items);
    expect(added.map((r) => r.url).toSet(), hasLength(9));
    await t.pumpWidget(
      const MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(size: Size(320, 711), textScaler: TextScaler.linear(1.3)),
          child: ResourcesScreen(),
        ),
      ),
    );
    for (final r in added) {
      expect(Uri.parse(r.url).scheme, 'https');
      await t.scrollUntilVisible(find.text(r.title), 200);
      await t.pumpAndSettle();
      expect(find.text(r.title).hitTestable(), findsOneWidget);
    }
    expect(t.takeException(), isNull);
  });
}
