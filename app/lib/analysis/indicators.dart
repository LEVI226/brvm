import 'dart:math';

import '../data/models.dart';

/// Indicateurs techniques / quantitatifs calculés localement (aucune IA).
class Indicators {
  final double last;
  final double? perf1m, perf3m, perf6m, perf1y, perfYtd;
  final double? sma20, sma50, sma200;
  final double? rsi14;
  final double? volAnn; // volatilité annualisée (%)
  final double? maxDrawdown; // % (négatif)
  final double? high52, low52;
  final double avgVolume20;
  final double? divYield; // % (dernier dividende net / cours)
  final int score; // 0..100 heuristique
  final List<String> signals;

  Indicators({
    required this.last,
    this.perf1m,
    this.perf3m,
    this.perf6m,
    this.perf1y,
    this.perfYtd,
    this.sma20,
    this.sma50,
    this.sma200,
    this.rsi14,
    this.volAnn,
    this.maxDrawdown,
    this.high52,
    this.low52,
    required this.avgVolume20,
    this.divYield,
    required this.score,
    required this.signals,
  });

  static double? sma(List<double> x, int n) =>
      x.length < n ? null : x.sublist(x.length - n).reduce((a, b) => a + b) / n;

  static List<double?> smaSeries(List<double> x, int n) {
    final out = List<double?>.filled(x.length, null);
    double s = 0;
    for (var i = 0; i < x.length; i++) {
      s += x[i];
      if (i >= n) s -= x[i - n];
      if (i >= n - 1) out[i] = s / n;
    }
    return out;
  }

  static double? rsi(List<double> x, [int n = 14]) {
    if (x.length <= n) return null;
    double g = 0, l = 0;
    for (var i = 1; i <= n; i++) {
      final d = x[i] - x[i - 1];
      d >= 0 ? g += d : l -= d;
    }
    g /= n;
    l /= n;
    for (var i = n + 1; i < x.length; i++) {
      final d = x[i] - x[i - 1];
      g = (g * (n - 1) + max(d, 0)) / n;
      l = (l * (n - 1) + max(-d, 0)) / n;
    }
    if (l == 0) return 100;
    return 100 - 100 / (1 + g / l);
  }

  static double? _perfSince(List<Candle> c, DateTime since) {
    if (c.isEmpty || c.first.date.isAfter(since.add(const Duration(days: 7)))) return null;
    final base = c.lastWhere((k) => !k.date.isAfter(since), orElse: () => c.first);
    if (base.close == 0) return null;
    return (c.last.close / base.close - 1) * 100;
  }

  factory Indicators.compute(List<Candle> c, {double? lastDividend}) {
    final closes = c.map((e) => e.close).toList();
    final last = closes.isEmpty ? 0.0 : closes.last;
    final now = c.isEmpty ? DateTime.now() : c.last.date;
    double? vol;
    if (closes.length > 21) {
      final r = <double>[];
      final start = max(1, closes.length - 250);
      for (var i = start; i < closes.length; i++) {
        if (closes[i - 1] > 0) r.add(log(closes[i] / closes[i - 1]));
      }
      final m = r.reduce((a, b) => a + b) / r.length;
      final v = r.map((e) => (e - m) * (e - m)).reduce((a, b) => a + b) / (r.length - 1);
      vol = sqrt(v) * sqrt(250) * 100;
    }
    double? mdd;
    if (closes.isNotEmpty) {
      double peak = closes.first, worst = 0;
      for (final x in closes) {
        peak = max(peak, x);
        worst = min(worst, x / peak - 1);
      }
      mdd = worst * 100;
    }
    final y1 = c.where((e) => e.date.isAfter(now.subtract(const Duration(days: 365))));
    final h52 = y1.isEmpty ? null : y1.map((e) => e.high).reduce(max);
    final l52 = y1.isEmpty ? null : y1.map((e) => e.low).reduce(min);
    final vols = c.map((e) => e.volume).toList();
    final av = vols.isEmpty
        ? 0.0
        : vols.sublist(max(0, vols.length - 20)).reduce((a, b) => a + b) /
            min(20, vols.length);
    final dy = (lastDividend != null && last > 0) ? lastDividend / last * 100 : null;

    final ind = _Partial(
      last: last,
      perf1m: _perfSince(c, now.subtract(const Duration(days: 30))),
      perf3m: _perfSince(c, now.subtract(const Duration(days: 91))),
      perf6m: _perfSince(c, now.subtract(const Duration(days: 182))),
      perf1y: _perfSince(c, now.subtract(const Duration(days: 365))),
      perfYtd: _perfSince(c, DateTime(now.year, 1, 1)),
      sma20: sma(closes, 20),
      sma50: sma(closes, 50),
      sma200: sma(closes, 200),
      rsi14: rsi(closes),
      vol: vol,
      dy: dy,
      av: av,
    );
    final (score, signals) = ind.scoreAndSignals();
    return Indicators(
      last: last,
      perf1m: ind.perf1m,
      perf3m: ind.perf3m,
      perf6m: ind.perf6m,
      perf1y: ind.perf1y,
      perfYtd: ind.perfYtd,
      sma20: ind.sma20,
      sma50: ind.sma50,
      sma200: ind.sma200,
      rsi14: ind.rsi14,
      volAnn: vol,
      maxDrawdown: mdd,
      high52: h52,
      low52: l52,
      avgVolume20: av,
      divYield: dy,
      score: score,
      signals: signals,
    );
  }

  String toPrompt() {
    String f(double? v, [String u = '%']) => v == null ? 'n/d' : '${v.toStringAsFixed(2)}$u';
    return [
      'Dernier cours: ${last.toStringAsFixed(0)} FCFA',
      'Perf 1M ${f(perf1m)} | 3M ${f(perf3m)} | 6M ${f(perf6m)} | 1A ${f(perf1y)} | YTD ${f(perfYtd)}',
      'MM20 ${f(sma20, '')} | MM50 ${f(sma50, '')} | MM200 ${f(sma200, '')}',
      'RSI14 ${f(rsi14, '')} | Volatilité annualisée ${f(volAnn)} | Drawdown max (période) ${f(maxDrawdown)}',
      'Plus haut 52s ${f(high52, '')} | Plus bas 52s ${f(low52, '')} | Volume moyen 20j ${avgVolume20.toStringAsFixed(0)}',
      'Rendement dividende (dernier net) ${f(divYield)}',
      'Score quantitatif local: $score/100 — signaux: ${signals.join('; ')}',
    ].join('\n');
  }
}

class _Partial {
  final double last;
  final double? perf1m, perf3m, perf6m, perf1y, perfYtd, sma20, sma50, sma200, rsi14, vol, dy;
  final double av;
  _Partial({
    required this.last,
    this.perf1m,
    this.perf3m,
    this.perf6m,
    this.perf1y,
    this.perfYtd,
    this.sma20,
    this.sma50,
    this.sma200,
    this.rsi14,
    this.vol,
    this.dy,
    required this.av,
  });

  /// Score heuristique transparent : tendance (30) + momentum (25) +
  /// RSI (15) + rendement (20) + risque (10). Ce n'est PAS un conseil.
  (int, List<String>) scoreAndSignals() {
    final s = <String>[];
    double pts = 0;
    // Tendance
    if (sma50 != null) {
      if (last > sma50!) {
        pts += 15;
        s.add('Cours > MM50 (tendance moyen terme haussière)');
      } else {
        s.add('Cours < MM50 (tendance moyen terme baissière)');
      }
    } else {
      pts += 7;
    }
    if (sma200 != null) {
      if (last > sma200!) {
        pts += 15;
        s.add('Cours > MM200 (tendance long terme haussière)');
      } else {
        s.add('Cours < MM200');
      }
    } else {
      pts += 7;
    }
    // Momentum
    final m = perf3m ?? perf1m;
    if (m != null) pts += (12.5 + m.clamp(-25, 25) / 2).clamp(0, 25);
    // RSI
    if (rsi14 != null) {
      final r = rsi14!;
      if (r > 70) {
        pts += 4;
        s.add('RSI ${r.toStringAsFixed(0)} : surachat');
      } else if (r < 30) {
        pts += 11;
        s.add('RSI ${r.toStringAsFixed(0)} : survente (rebond possible)');
      } else {
        pts += 15;
      }
    }
    // Rendement
    if (dy != null) {
      pts += (dy! * 2.5).clamp(0, 20);
      if (dy! >= 7) s.add('Rendement élevé ${dy!.toStringAsFixed(1)} %');
    } else {
      pts += 6;
    }
    // Risque
    if (vol != null) {
      pts += (10 - (vol! - 15) / 3).clamp(0, 10);
      if (vol! > 35) s.add('Volatilité forte ${vol!.toStringAsFixed(0)} %');
    }
    if (av < 500) s.add('Liquidité faible (volume moyen < 500 titres/j)');
    return (pts.round().clamp(0, 100), s);
  }
}
