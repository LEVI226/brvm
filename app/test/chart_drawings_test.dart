import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:brvm_decision/ui/charting/chart_drawings.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  test('tracé ancré, déplacement, suppression, annulation et rechargement isolé par symbole', () async {
    final a = ChartAnchor(DateTime.utc(2026, 1, 2), 123);
    final b = ChartAnchor(DateTime.utc(2026, 2, 2), 150);
    final store = ChartDrawings('SYN/A');
    await store.load();
    for (final kind in DrawingKind.values) {
      await store.add(ChartDrawing(kind, a, b, text: 'Note synthétique'));
    }
    expect(store.drawings.length, 4);
    final reload = ChartDrawings('SYN/A');
    await reload.load();
    expect(reload.drawings.last.text, 'Note synthétique');
    expect(reload.drawings.first.start.date, a.date);
    await reload.replace(0, ChartDrawing(DrawingKind.horizontal, b, b));
    expect(reload.drawings.first.start.price, 150);
    await reload.remove(0);
    expect(reload.drawings.length, 3);
    await reload.undo();
    expect(reload.drawings.length, 4);
    await reload.undo();
    expect(reload.drawings.first.start.price, 123);
    final other = ChartDrawings('SYN/B');
    await other.load();
    expect(other.drawings, isEmpty);
    final again = ChartDrawings('SYN/A');
    await again.load();
    expect(again.drawings.first.start.price, 123);
    await again.add(ChartDrawing(DrawingKind.text, ChartAnchor(a.date, double.nan), b));
    expect(again.drawings.length, 4);
  });
}
