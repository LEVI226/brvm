import 'dart:math' as math;

import '../../data/models.dart';

enum ChartGranularity { day, week, month }

bool validCandle(Candle c) =>
    [c.open, c.high, c.low, c.close, c.volume].every((v) => v.isFinite) &&
    c.low > 0 &&
    c.high >= c.low &&
    c.open >= c.low &&
    c.open <= c.high &&
    c.close >= c.low &&
    c.close <= c.high &&
    c.volume >= 0;

/// Dates civiles des séances ; aucune interpolation, aucun ajustement.
List<Candle> aggregateCandles(List<Candle> input, ChartGranularity unit) {
  final sessions = <DateTime, Candle>{};
  final conflicting = <DateTime>{};
  for (final c in input.where(validCandle)) {
    final date = DateTime.utc(c.date.year, c.date.month, c.date.day);
    final old = sessions[date];
    if (old != null && (old.open != c.open || old.high != c.high || old.low != c.low || old.close != c.close || old.volume != c.volume)) {
      conflicting.add(date);
    }
    sessions[date] = c;
  }
  final sorted = sessions.entries.where((e) => !conflicting.contains(e.key)).map((e) => e.value).toList()
    ..sort((a, b) => a.date.compareTo(b.date));
  final groups = <DateTime, List<Candle>>{};
  for (final c in sorted) {
    final d = DateTime.utc(c.date.year, c.date.month, c.date.day);
    final key = switch (unit) {
      ChartGranularity.day => d,
      ChartGranularity.week => d.subtract(Duration(days: d.weekday - 1)),
      ChartGranularity.month => DateTime.utc(d.year, d.month),
    };
    (groups[key] ??= []).add(c);
  }
  return groups.entries
      .map((g) {
        final cs = g.value;
        return Candle(
          cs.first.date,
          cs.first.open,
          cs.map((c) => c.high).reduce(math.max),
          cs.map((c) => c.low).reduce(math.min),
          cs.last.close,
          cs.fold<double>(0, (s, c) => s + c.volume),
        );
      })
      .where(validCandle)
      .toList();
}
