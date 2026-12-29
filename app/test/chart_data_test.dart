import 'package:flutter_test/flutter_test.dart';
import 'package:brvm_decision/data/models.dart';
import 'package:brvm_decision/ui/charting/chart_data.dart';

void main() {
  test('Une séance dupliquée ne double pas le volume ; des doublons contradictoires sont exclus', () {
    final d = DateTime.utc(2026, 1, 2);
    final a = Candle(d, 100, 110, 95, 105, 10);
    expect(aggregateCandles([a, a], ChartGranularity.day).single.volume, 10);
    expect(aggregateCandles([a, Candle(d, 100, 110, 95, 106, 10)], ChartGranularity.day), isEmpty);
  });
  test('OHLC synthétiques : agrège sans inventer de séances et rejette les invalides', () {
    final input = [
      Candle(DateTime.utc(2026, 2, 2), 15, 20, 14, 18, 30),
      Candle(DateTime.utc(2026, 1, 30), 12, 17, 11, 15, 20),
      Candle(DateTime.utc(2026, 1, 26), 10, 14, 9, 12, 10),
      Candle(DateTime.utc(2026, 1, 27), 10, 8, 9, 12, 10),
      Candle(DateTime.utc(2026, 1, 28), double.nan, 14, 9, 12, 10),
      Candle(DateTime.utc(2026, 1, 29), 10, 14, 9, 12, double.infinity),
    ];
    final day = aggregateCandles(input, ChartGranularity.day);
    expect(day.length, 3);
    expect(day.first.date, DateTime.utc(2026, 1, 26));
    for (final unit in [ChartGranularity.week, ChartGranularity.month]) {
      final out = aggregateCandles(input, unit);
      expect(out.length, 2);
      expect([out.first.open, out.first.high, out.first.low, out.first.close, out.first.volume], [10, 17, 9, 15, 30]);
    }
    expect(aggregateCandles([], ChartGranularity.month), isEmpty);
    expect(aggregateCandles([input.first], ChartGranularity.day).single.close, 18);
  });
}
