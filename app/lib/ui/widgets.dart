import 'dart:math';

import 'package:flutter/material.dart';

import 'fmt.dart';
import 'theme.dart';

/// Prix animé : glisse et clignote vert/rouge quand la valeur change.
class AnimatedPrice extends StatefulWidget {
  final double value;
  final TextStyle? style;
  final String Function(double) format;
  const AnimatedPrice(this.value, {super.key, this.style, this.format = _n0});
  static String _n0(double v) => n0(v);
  @override
  State<AnimatedPrice> createState() => _AnimatedPriceState();
}

class _AnimatedPriceState extends State<AnimatedPrice> {
  double? _prev;
  Color? _flash;

  @override
  void didUpdateWidget(AnimatedPrice old) {
    super.didUpdateWidget(old);
    if (old.value != widget.value) {
      _prev = old.value;
      _flash = widget.value > old.value ? Brand.up : Brand.down;
      Future.delayed(const Duration(milliseconds: 900), () {
        if (mounted) setState(() => _flash = null);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final upMove = _prev == null || widget.value >= _prev!;
    return AnimatedContainer(
      duration: motion(context, 350),
      padding: const EdgeInsets.symmetric(horizontal: 4),
      decoration: BoxDecoration(color: _flash?.withValues(alpha: .18), borderRadius: BorderRadius.circular(6)),
      child: AnimatedSwitcher(
        duration: motion(context, 240),
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeInCubic,
        transitionBuilder: (child, a) => SlideTransition(
          position: Tween(begin: Offset(0, upMove ? .6 : -.6), end: Offset.zero).animate(a),
          child: FadeTransition(opacity: a, child: child),
        ),
        child: Text(
          widget.format(widget.value),
          key: ValueKey(widget.value),
          style: (widget.style ?? const TextStyle()).copyWith(fontFeatures: Brand.tabular),
        ),
      ),
    );
  }
}

/// Pastille de variation colorée.
class ChangePill extends StatelessWidget {
  final double? value;
  final double fontSize;
  const ChangePill(this.value, {super.key, this.fontSize = 12});
  @override
  Widget build(BuildContext context) {
    final c = changeColor(value);
    final icon = value == null || value == 0 ? Icons.remove : (value! > 0 ? Icons.arrow_drop_up : Icons.arrow_drop_down);
    return AnimatedContainer(
      duration: const Duration(milliseconds: 300),
      padding: const EdgeInsets.fromLTRB(2, 2, 8, 2),
      decoration: BoxDecoration(color: c.withValues(alpha: .14), borderRadius: BorderRadius.circular(8)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: fontSize + 6, color: c),
          Text(
            pct(value).replaceAll('+', ''),
            style: TextStyle(color: c, fontSize: fontSize, fontWeight: FontWeight.w700, fontFeatures: Brand.tabular),
          ),
        ],
      ),
    );
  }
}

/// Mini-graphe léger (CustomPainter) pour listes et en-têtes.
class Sparkline extends StatelessWidget {
  final List<double> values;
  final Color? color;
  final double strokeWidth;
  const Sparkline(this.values, {super.key, this.color, this.strokeWidth = 2});
  @override
  Widget build(BuildContext context) {
    final c = color ?? (values.length > 1 && values.last >= values.first ? Brand.up : Brand.down);
    return RepaintBoundary(
      child: CustomPaint(painter: _SparkPainter(values, c, strokeWidth), size: Size.infinite),
    );
  }
}

class _SparkPainter extends CustomPainter {
  final List<double> v;
  final Color c;
  final double w;
  _SparkPainter(this.v, this.c, this.w);
  @override
  void paint(Canvas canvas, Size s) {
    if (v.length < 2) return;
    final lo = v.reduce(min), hi = v.reduce(max);
    final span = hi - lo == 0 ? 1 : hi - lo;
    final path = Path();
    for (var i = 0; i < v.length; i++) {
      final x = i / (v.length - 1) * s.width;
      final y = s.height - (v[i] - lo) / span * (s.height - w) - w / 2;
      i == 0 ? path.moveTo(x, y) : path.lineTo(x, y);
    }
    final fill = Path.from(path)
      ..lineTo(s.width, s.height)
      ..lineTo(0, s.height)
      ..close();
    canvas.drawPath(
      fill,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [c.withValues(alpha: .35), c.withValues(alpha: 0)],
        ).createShader(Offset.zero & s),
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = c
        ..style = PaintingStyle.stroke
        ..strokeWidth = w
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_SparkPainter o) => o.v != v || o.c != c;
}

/// Jauge circulaire animée 0..100 (scores).
class ScoreGauge extends StatelessWidget {
  final int score;
  final double size;
  final String? label;
  const ScoreGauge(this.score, {super.key, this.size = 64, this.label});
  static Color colorFor(int s) => s >= 65
      ? Brand.up
      : s >= 45
      ? const Color(0xFFF59E0B)
      : Brand.down;
  @override
  Widget build(BuildContext context) => Semantics(
    label: '${label ?? 'Score'} $score sur 100',
    child: TweenAnimationBuilder<double>(
      // Démarre à 60 % de la valeur : la jauge « s'installe » au lieu de
      // remonter depuis zéro à chaque affichage (vue très souvent).
      tween: Tween(begin: score * .6, end: score.toDouble()),
      duration: motion(context, 450),
      curve: Curves.easeOutCubic,
      builder: (c, v, _) => SizedBox(
        width: size,
        height: size,
        child: Stack(
          alignment: Alignment.center,
          children: [
            SizedBox.expand(
              child: CircularProgressIndicator(
                value: v / 100,
                strokeWidth: size / 9,
                strokeCap: StrokeCap.round,
                backgroundColor: colorFor(score).withValues(alpha: .15),
                color: colorFor(v.round()),
              ),
            ),
            Text(
              '$score',
              style: TextStyle(fontSize: size / 3.2, fontWeight: FontWeight.w800, fontFeatures: Brand.tabular),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Squelette animé pendant le premier chargement.
class Skeleton extends StatefulWidget {
  final int lines;
  const Skeleton({super.key, this.lines = 8});
  @override
  State<Skeleton> createState() => _SkeletonState();
}

class _SkeletonState extends State<Skeleton> with SingleTickerProviderStateMixin {
  late final c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100))..repeat(reverse: true);
  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Animations désactivées : squelette fixe, pas de pulsation infinie.
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
      c.stop();
      c.value = 1;
    }
  }

  @override
  Widget build(BuildContext context) {
    final base = Theme.of(context).colorScheme.onSurface;
    Widget bar(double w, double h) => Container(
      width: w,
      height: h,
      decoration: BoxDecoration(color: base.withValues(alpha: .08), borderRadius: BorderRadius.circular(6)),
    );
    return Semantics(
      label: 'Chargement',
      child: FadeTransition(
        opacity: Tween(begin: .45, end: 1.0).animate(c),
        child: Column(
          children: [
            for (var i = 0; i < widget.lines; i++)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                child: Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(color: base.withValues(alpha: .08), shape: BoxShape.circle),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [bar(80, 12), const SizedBox(height: 6), bar(180, 10)],
                      ),
                    ),
                    bar(60, 14),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// État vide illustré.
class EmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? subtitle;
  final Widget? action;
  const EmptyState({super.key, required this.icon, required this.title, this.subtitle, this.action});
  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: motion(context, 280),
        curve: Curves.easeOutCubic,
        builder: (c, v, child) => Opacity(
          opacity: v,
          child: Transform.translate(offset: Offset(0, 8 * (1 - v)), child: child),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircleAvatar(
              radius: 36,
              backgroundColor: Theme.of(context).colorScheme.primaryContainer,
              child: Icon(icon, size: 36, color: Theme.of(context).colorScheme.onPrimaryContainer),
            ),
            const SizedBox(height: 16),
            Text(title, textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleMedium),
            if (subtitle != null) ...[
              const SizedBox(height: 6),
              Text(subtitle!, textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodyMedium),
            ],
            if (action != null) ...[const SizedBox(height: 16), action!],
          ],
        ),
      ),
    ),
  );
}

/// Avatar de titre (initiales colorées par secteur) partagé via Hero.
class TickerAvatar extends StatelessWidget {
  final String symbol;
  final String sector;
  final double radius;
  const TickerAvatar(this.symbol, this.sector, {super.key, this.radius = 20});
  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final c = Brand.sector(sector);
    return Hero(
      tag: 'avatar-$symbol',
      child: CircleAvatar(
        radius: radius,
        backgroundColor: c.withValues(alpha: dark ? .28 : .15),
        child: Text(
          symbol.length > 4 ? symbol.substring(0, 4) : symbol,
          style: TextStyle(fontSize: radius * .5, fontWeight: FontWeight.w800, color: dark ? Color.lerp(c, Colors.white, .55) : c),
        ),
      ),
    );
  }
}

/// Barre de répartition hausses / stables / baisses.
class BreadthBar extends StatelessWidget {
  final int up, flat, down;
  const BreadthBar(this.up, this.flat, this.down, {super.key});
  @override
  Widget build(BuildContext context) => Semantics(
    label: '$up hausses, $flat stables, $down baisses',
    child: ClipRRect(
      borderRadius: BorderRadius.circular(4),
      child: SizedBox(
        height: 6,
        child: Row(
          children: [
            if (up > 0)
              Expanded(
                flex: up,
                child: Container(color: Brand.up),
              ),
            if (flat > 0)
              Expanded(
                flex: flat,
                child: Container(color: Brand.flat),
              ),
            if (down > 0)
              Expanded(
                flex: down,
                child: Container(color: Brand.down),
              ),
          ],
        ),
      ),
    ),
  );
}
