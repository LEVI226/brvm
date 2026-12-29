import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'chart_painter.dart' show chartNumber;

/// Un sous-panneau conserve l'alignement temporel du graphique principal.
class IndicatorPanel extends StatelessWidget {
  final String title;
  final Map<String, List<double?>> series;
  final bool rsi;
  const IndicatorPanel({super.key, required this.title, required this.series, this.rsi = false});
  @override
  Widget build(BuildContext context) {
    final hasData = series.values.any((s) => s.any((v) => v != null && v.isFinite));
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, style: Theme.of(context).textTheme.titleSmall),
          if (!hasData) const Text('Historique insuffisant pour amorcer cet indicateur.'),
          if (hasData) ...[
            Semantics(
              label:
                  '$title. ${series.entries.map((e) => '${e.key} : ${e.value.lastOrNull == null ? 'indisponible' : chartNumber(e.value.last!)}').join('. ')}',
              child: SizedBox(height: 108, child: CustomPaint(painter: _IndicatorPainter(series, Theme.of(context).colorScheme, rsi))),
            ),
            Wrap(
              spacing: 12,
              children: [
                for (final entry in series.entries)
                  Text(
                    '${entry.key} : ${entry.value.lastOrNull == null ? 'N/D' : chartNumber(entry.value.last!)}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _IndicatorPainter extends CustomPainter {
  final Map<String, List<double?>> series;
  final ColorScheme colors;
  final bool rsi;
  _IndicatorPainter(this.series, this.colors, this.rsi);
  @override
  void paint(Canvas canvas, Size size) {
    final values = series.values.expand((v) => v).whereType<double>().where((v) => v.isFinite).toList();
    if (values.isEmpty) return;
    final minValue = rsi ? 0.0 : math.min(0.0, values.reduce(math.min));
    final maxValue = rsi ? 100.0 : math.max(0.0, values.reduce(math.max));
    final span = math.max(1e-9, maxValue - minValue);
    final left = 8.0, right = math.max(9.0, size.width - 64);
    double y(double v) => size.height - 8 - (v - minValue) / span * (size.height - 16);
    final grid = Paint()
      ..color = colors.outlineVariant
      ..strokeWidth = .7;
    for (final v in rsi ? [30.0, 70.0] : [0.0]) {
      canvas.drawLine(Offset(left, y(v)), Offset(right, y(v)), grid);
      final text = TextPainter(
        text: TextSpan(
          text: chartNumber(v),
          style: TextStyle(fontSize: 10, color: colors.onSurfaceVariant),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      text.paint(canvas, Offset(right + 4, y(v) - 6));
    }
    canvas.save();
    canvas.clipRect(Rect.fromLTRB(left, 0, right, size.height));
    var lineIndex = 0;
    for (final entry in series.entries) {
      final values = entry.value;
      double x(int i) => left + (i + .5) * (right - left) / math.max(1, values.length);
      final pen = Paint()
        ..color = lineIndex == 0 ? colors.primary : colors.onSurfaceVariant
        ..strokeWidth = lineIndex == 0 ? 1.8 : 1.1
        ..style = PaintingStyle.stroke;
      if (entry.key == 'Histogramme') {
        for (var i = 0; i < values.length; i++) {
          final v = values[i];
          if (v == null || !v.isFinite) continue;
          canvas.drawLine(
            Offset(x(i), y(0)),
            Offset(x(i), y(v)),
            Paint()
              ..color = colors.onSurfaceVariant.withValues(alpha: .45)
              ..strokeWidth = 2,
          );
        }
      } else {
        final path = Path();
        var started = false;
        for (var i = 0; i < values.length; i++) {
          final v = values[i];
          if (v == null || !v.isFinite) {
            started = false;
            continue;
          }
          if (!started) {
            path.moveTo(x(i), y(v));
            started = true;
          } else {
            path.lineTo(x(i), y(v));
          }
        }
        canvas.drawPath(path, pen);
      }
      lineIndex++;
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _IndicatorPainter oldDelegate) => true;
}
