import 'package:flutter_test/flutter_test.dart';
import 'package:brvm_decision/ui/charting/chart_indicators.dart';

void main() {
  test('indicateurs synthétiques : amorçage explicite, SMA EMA RSI MACD et Bollinger', () {
    final closes = List.generate(50, (i) => i + 1.0);
    expect(chartIndicator(ChartIndicator.sma, closes), contains('SMA 20'));
    final sma = chartIndicator(ChartIndicator.sma, closes)['SMA 20']!;
    expect(sma.take(19), everyElement(isNull));
    expect(sma[19], closeTo(10.5, 1e-9));
    expect(sma.last, closeTo(40.5, 1e-9));
    expect(chartIndicator(ChartIndicator.ema, closes)['EMA 20']!.last, closeTo(40.5, 1e-9));
    expect(chartIndicator(ChartIndicator.rsi, closes)['RSI 14']!.last, 100);
    final macd = chartIndicator(ChartIndicator.macd, closes);
    expect(macd['MACD 12/26']![25], closeTo(7, 1e-9));
    expect(macd['Signal 9']![33], closeTo(7, 1e-9));
    final bands = chartIndicator(ChartIndicator.bollinger, List.filled(30, 100.0));
    expect(bands['Bollinger haute']!.last, 100);
    expect(bands['Bollinger basse']!.last, 100);
    expect(chartIndicator(ChartIndicator.rsi, List.filled(30, 100.0))['RSI 14']!.last, 50);
    for (final indicator in ChartIndicator.values) {
      expect(chartIndicator(indicator, [100]).values.expand((v) => v), everyElement(isNull));
      expect(chartIndicator(indicator, []).values.expand((v) => v), isEmpty);
    }
  });
}
