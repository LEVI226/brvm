import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../data/models.dart';
import 'chart_drawings.dart';

String chartDate(DateTime d) => '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
String chartNumber(double v) => v.abs() >= 1000000
    ? '${(v / 1000000).toStringAsFixed(1)} M'
    : v.abs() >= 10000
    ? '${(v / 1000).toStringAsFixed(1)} k'
    : v.toStringAsFixed(v == v.roundToDouble() ? 0 : 2);

/// Géométrie unique partagée par le rendu et les gestes (prix hors volumes).
class ChartGeometry {
  final List<Candle> candles;
  final Size size;
  late final Rect price, volume;
  late final double low, high;
  ChartGeometry(this.candles, this.size) {
    price = Rect.fromLTRB(8, 16, math.max(9, size.width - 64), size.height * .70);
    volume = Rect.fromLTRB(price.left, size.height * .78, price.right, size.height - 28);
    final minPrice = candles.isEmpty ? 1.0 : candles.map((c) => c.low).reduce(math.min);
    final maxPrice = candles.isEmpty ? 2.0 : candles.map((c) => c.high).reduce(math.max);
    final pad = math.max((maxPrice - minPrice) * .08, maxPrice.abs() * .01);
    low = minPrice - pad;
    high = maxPrice + pad;
  }
  double x(int i) => price.left + (i + .5) * price.width / math.max(1, candles.length);
  double y(double p) => price.bottom - (p - low) / (high - low) * price.height;
  int index(double x) => ((x - price.left) / price.width * candles.length).floor().clamp(0, math.max(0, candles.length - 1));
  double value(double y) => low + (price.bottom - y.clamp(price.top, price.bottom)) / price.height * (high - low);
  double dateX(DateTime date) {
    if (candles.length < 2) {
      return x(0);
    }
    final time = date.millisecondsSinceEpoch;
    int i = 0;
    while (i < candles.length - 2 && candles[i + 1].date.millisecondsSinceEpoch < time) {
      i++;
    }
    final a = candles[i].date.millisecondsSinceEpoch;
    final b = candles[i + 1].date.millisecondsSinceEpoch;
    return x(i) + (time - a) / math.max(1, b - a) * (x(i + 1) - x(i));
  }

  Offset point(ChartAnchor a) => Offset(dateX(a.date), y(a.price));
}

const fibonacciLevels = [0.0, .236, .382, .5, .618, .786, 1.0];
bool drawingHitTest(ChartDrawing d, Offset p, ChartGeometry g) {
  final a = g.point(d.start), b = g.point(d.end);
  if ((p - a).distance <= 18 || (p - b).distance <= 18) {
    return true;
  }
  if (d.kind == DrawingKind.horizontal) {
    return (p.dy - a.dy).abs() <= 18;
  }
  if (d.kind == DrawingKind.text) {
    return Rect.fromLTWH(a.dx - 10, a.dy - 10, 150, 60).contains(p);
  }
  if (d.kind == DrawingKind.fibonacci) {
    return p.dx >= math.min(a.dx, b.dx) - 18 &&
        p.dx <= math.max(a.dx, b.dx) + 18 &&
        fibonacciLevels.any((v) => (p.dy - (a.dy + (b.dy - a.dy) * v)).abs() <= 18);
  }
  final ab = b - a;
  final length = ab.distanceSquared;
  final t = length == 0 ? 0.0 : (((p.dx - a.dx) * ab.dx + (p.dy - a.dy) * ab.dy) / length).clamp(0.0, 1.0);
  return (p - (a + ab * t)).distance <= 18;
}

class ChartPainter extends CustomPainter {
  final List<Candle> candles;
  final bool candlesticks, showVolume;
  final int? crosshair;
  final ColorScheme colors;
  final double textScale;
  final List<ChartDrawing> drawings;
  final int? selectedDrawing;
  final ChartAnchor? pending;
  final Map<String, List<double?>> overlays;
  final String? fontFamily;
  ChartPainter({
    required this.candles,
    required this.candlesticks,
    required this.showVolume,
    required this.crosshair,
    required this.colors,
    required this.textScale,
    this.drawings = const [],
    this.selectedDrawing,
    this.pending,
    this.overlays = const {},
    this.fontFamily,
  });
  void label(Canvas canvas, String text, Offset p, {Color? color}) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(color: color ?? colors.onSurfaceVariant, fontSize: 10 * textScale, fontFamily: fontFamily),
      ),
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: 130);
    tp.paint(canvas, p);
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (candles.isEmpty) {
      return;
    }
    final g = ChartGeometry(candles, size);
    final grid = Paint()
      ..color = colors.outlineVariant
      ..strokeWidth = .5;
    for (var j = 0; j <= 4; j++) {
      final v = g.low + (g.high - g.low) * j / 4;
      canvas.drawLine(Offset(g.price.left, g.y(v)), Offset(g.price.right, g.y(v)), grid);
      label(canvas, chartNumber(v), Offset(g.price.right + 4, g.y(v) - 6));
    }
    canvas.save();
    canvas.clipRect(g.price.inflate(1));
    final path = Path();
    final width = (g.price.width / candles.length * .65).clamp(1.0, 14.0);
    for (var i = 0; i < candles.length; i++) {
      final c = candles[i];
      final x = g.x(i);
      if (candlesticks) {
        final up = c.close >= c.open;
        final color = up
            ? (colors.brightness == Brightness.dark ? const Color(0xff86efac) : const Color(0xff166534))
            : (colors.brightness == Brightness.dark ? const Color(0xfffca5a5) : const Color(0xffb91c1c));
        final pen = Paint()
          ..color = color
          ..strokeWidth = 1.2;
        canvas.drawLine(Offset(x, g.y(c.low)), Offset(x, g.y(c.high)), pen);
        final body = Rect.fromLTRB(
          x - width / 2,
          math.min(g.y(c.open), g.y(c.close)),
          x + width / 2,
          math.max(g.y(c.open), g.y(c.close)) + 1,
        );
        pen.style = up ? PaintingStyle.stroke : PaintingStyle.fill;
        canvas.drawRect(body, pen);
      } else {
        if (i == 0) {
          path.moveTo(x, g.y(c.close));
        } else {
          path.lineTo(x, g.y(c.close));
        }
      }
    }
    if (!candlesticks) {
      canvas.drawPath(
        path,
        Paint()
          ..color = colors.primary
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
      if (candles.length == 1) {
        canvas.drawCircle(Offset(g.x(0), g.y(candles.first.close)), 3, Paint()..color = colors.primary);
      }
    }
    var overlayIndex = 0;
    for (final line in overlays.values) {
      final overlay = Path();
      var started = false;
      for (var i = 0; i < math.min(line.length, candles.length); i++) {
        final v = line[i];
        if (v == null || !v.isFinite) {
          started = false;
          continue;
        }
        if (!started) {
          overlay.moveTo(g.x(i), g.y(v));
          started = true;
        } else {
          overlay.lineTo(g.x(i), g.y(v));
        }
      }
      final pen = Paint()
        ..color = overlayIndex.isEven ? colors.onSurfaceVariant : colors.primary
        ..style = PaintingStyle.stroke
        ..strokeWidth = overlayIndex.isEven ? 1.0 : 1.6;
      canvas.drawPath(overlay, pen);
      overlayIndex++;
    }
    for (var i = 0; i < drawings.length; i++) {
      final d = drawings[i];
      final a = g.point(d.start), b = g.point(d.end);
      final pen = Paint()
        ..color = colors.tertiary
        ..strokeWidth = i == selectedDrawing ? 2.5 : 1.3;
      switch (d.kind) {
        case DrawingKind.horizontal:
          canvas.drawLine(Offset(g.price.left, a.dy), Offset(g.price.right, a.dy), pen);
          label(canvas, chartNumber(d.start.price), Offset(g.price.left + 4, a.dy - 18), color: colors.tertiary);
        case DrawingKind.trend:
          canvas.drawLine(a, b, pen);
        case DrawingKind.fibonacci:
          for (final level in fibonacciLevels) {
            final y = a.dy + (b.dy - a.dy) * level;
            canvas.drawLine(Offset(a.dx, y), Offset(b.dx, y), pen);
            label(
              canvas,
              '${(level * 100).toStringAsFixed(1)}% · ${chartNumber(d.start.price + (d.end.price - d.start.price) * level)}',
              Offset(math.min(a.dx, b.dx) + 3, y - 16),
              color: colors.tertiary,
            );
          }
        case DrawingKind.text:
          label(canvas, d.text, a, color: colors.tertiary);
      }
      if (i == selectedDrawing) {
        canvas.drawCircle(a, 5, pen);
        if (d.kind == DrawingKind.trend || d.kind == DrawingKind.fibonacci) {
          canvas.drawCircle(b, 5, pen);
        }
      }
    }
    if (pending != null) {
      canvas.drawCircle(g.point(pending!), 5, Paint()..color = colors.tertiary);
    }
    canvas.restore();
    if (showVolume) {
      final maxVolume = candles.map((c) => c.volume).reduce(math.max);
      for (var i = 0; i < candles.length; i++) {
        final h = maxVolume == 0 ? 0.0 : candles[i].volume / maxVolume * g.volume.height;
        canvas.drawRect(
          Rect.fromLTRB(g.x(i) - width / 2, g.volume.bottom - h, g.x(i) + width / 2, g.volume.bottom),
          Paint()..color = colors.primary.withValues(alpha: .55),
        );
      }
      label(canvas, 'Vol.', Offset(g.price.right + 4, g.volume.top));
      label(canvas, chartNumber(maxVolume), Offset(g.price.right + 4, g.volume.top + 15 * textScale));
    }
    label(canvas, chartDate(candles.first.date), Offset(g.price.left, size.height - 21));
    if (candles.length > 1 && g.price.width > 150) {
      label(canvas, chartDate(candles.last.date), Offset(g.price.right - 83 * textScale, size.height - 21));
    }
    final selected = crosshair;
    if (selected != null && selected >= 0 && selected < candles.length) {
      final c = candles[selected];
      final pen = Paint()
        ..color = colors.onSurface
        ..strokeWidth = .8;
      canvas.drawLine(Offset(g.x(selected), g.price.top), Offset(g.x(selected), g.volume.bottom), pen);
      canvas.drawLine(Offset(g.price.left, g.y(c.close)), Offset(g.price.right, g.y(c.close)), pen);
      canvas.drawCircle(Offset(g.x(selected), g.y(c.close)), 4, Paint()..color = colors.primary);
    }
  }

  @override
  bool shouldRepaint(covariant ChartPainter oldDelegate) => true;
}
