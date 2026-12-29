import 'dart:math' as math;

enum ChartIndicator { sma, ema, rsi, macd, bollinger }

const chartIndicatorLabels = {
  ChartIndicator.sma: 'SMA 20',
  ChartIndicator.ema: 'EMA 20',
  ChartIndicator.rsi: 'RSI 14',
  ChartIndicator.macd: 'MACD 12/26/9',
  ChartIndicator.bollinger: 'Bollinger 20/2',
};

List<double?> _sma(List<double> values, int period) => List.generate(values.length, (i) {
  if (i < period - 1) {
    return null;
  }
  final mean = values.sublist(i - period + 1, i + 1).fold<double>(0, (a, b) => a + b / period);
  return mean.isFinite ? mean : null;
});
List<double?> _ema(List<double?> values, int period) {
  final out = List<double?>.filled(values.length, null);
  final seed = <double>[];
  double? previous;
  final k = 2 / (period + 1);
  for (var i = 0; i < values.length; i++) {
    final value = values[i];
    if (value == null || !value.isFinite) {
      seed.clear();
      previous = null;
      continue;
    }
    if (previous == null) {
      seed.add(value);
      if (seed.length < period) {
        continue;
      }
      previous = seed.fold<double>(0, (a, b) => a + b / period);
    } else {
      previous = value * k + previous * (1 - k);
    }
    out[i] = previous.isFinite ? previous : null;
  }
  return out;
}

/// Périodes en bougies, non en jours calendaires. Les amorçages restent absents.
Map<String, List<double?>> chartIndicator(ChartIndicator indicator, List<double> closes) {
  switch (indicator) {
    case ChartIndicator.sma:
      return {'SMA 20': _sma(closes, 20)};
    case ChartIndicator.ema:
      return {'EMA 20': _ema(closes, 20)};
    case ChartIndicator.bollinger:
      final mean = _sma(closes, 20);
      final upper = List<double?>.filled(closes.length, null), lower = List<double?>.filled(closes.length, null);
      for (var i = 19; i < closes.length; i++) {
        final m = mean[i];
        if (m == null) {
          continue;
        }
        final variance = closes.sublist(i - 19, i + 1).fold<double>(0, (a, b) => a + math.pow(b - m, 2) / 20);
        final sd = math.sqrt(variance);
        if ((m + 2 * sd).isFinite && (m - 2 * sd).isFinite) {
          upper[i] = m + 2 * sd;
          lower[i] = m - 2 * sd;
        }
      }
      return {'Bollinger moyenne': mean, 'Bollinger haute': upper, 'Bollinger basse': lower};
    case ChartIndicator.rsi:
      final out = List<double?>.filled(closes.length, null);
      double gain = 0, loss = 0;
      for (var i = 1; i < closes.length; i++) {
        final change = closes[i] - closes[i - 1];
        final up = math.max(0.0, change), down = math.max(0.0, -change);
        if (i <= 14) {
          gain += up / 14;
          loss += down / 14;
        } else {
          gain = gain * 13 / 14 + up / 14;
          loss = loss * 13 / 14 + down / 14;
        }
        if (i >= 14) {
          out[i] = gain == 0 && loss == 0
              ? 50
              : loss == 0
              ? 100
              : 100 - 100 / (1 + gain / loss);
        }
      }
      return {'RSI 14': out};
    case ChartIndicator.macd:
      final fast = _ema(closes, 12), slow = _ema(closes, 26);
      final line = List<double?>.generate(closes.length, (i) => fast[i] == null || slow[i] == null ? null : fast[i]! - slow[i]!);
      final signal = _ema(line, 9);
      return {
        'MACD 12/26': line,
        'Signal 9': signal,
        'Histogramme': List.generate(closes.length, (i) => line[i] == null || signal[i] == null ? null : line[i]! - signal[i]!),
      };
  }
}
