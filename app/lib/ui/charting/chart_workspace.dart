import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../data/models.dart';
import 'chart_data.dart';
import 'chart_painter.dart';
import 'chart_drawings.dart';
import 'chart_indicators.dart';
import 'indicator_panel.dart';
import 'annotation_dialog.dart';

class ChartWorkspace extends StatefulWidget {
  final String symbol;
  final List<Candle> candles;
  final bool advanced;
  const ChartWorkspace({super.key, required this.symbol, required this.candles, this.advanced = true});
  @override
  State<ChartWorkspace> createState() => _ChartWorkspaceState();
}

class _ChartWorkspaceState extends State<ChartWorkspace> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;
  late _ChartSession session = _ChartSession(widget.candles, widget.symbol);
  @override
  void didUpdateWidget(covariant ChartWorkspace oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.symbol != widget.symbol) {
      session.dispose();
      session = _ChartSession(widget.candles, widget.symbol);
    } else {
      session.input = widget.candles;
    }
  }

  @override
  void dispose() {
    session.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return _ChartPanel(session: session, symbol: widget.symbol, advanced: widget.advanced);
  }
}

class _ChartSession extends ChangeNotifier {
  List<Candle> input;
  final ChartDrawings drawings;
  bool ready = false;
  _ChartSession(this.input, String symbol) : drawings = ChartDrawings(symbol) {
    drawings.addListener(refresh);
    drawings.load().then((_) {
      if (!_disposed) {
        ready = true;
        refresh();
      }
    });
  }
  bool _disposed = false;
  @override
  void dispose() {
    _disposed = true;
    drawings.removeListener(refresh);
    drawings.dispose();
    super.dispose();
  }

  DrawingKind? tool;
  ChartAnchor? pending;
  int? selectedDrawing;
  bool moving = false;
  ChartGranularity unit = ChartGranularity.day;
  int? durationDays;
  bool candlesticks = false, volume = true;
  final Set<ChartIndicator> indicators = {};
  Map<String, List<double?>> lines(ChartIndicator indicator) {
    final all = aggregateCandles(input, unit);
    final data = chartIndicator(indicator, all.map((c) => c.close).toList());
    final byDate = {for (var i = 0; i < all.length; i++) all[i].date.millisecondsSinceEpoch: i};
    return data.map((key, values) => MapEntry(key, [for (final c in visible) values[byDate[c.date.millisecondsSinceEpoch]!]]));
  }

  double count = 60, offset = 0;
  int? crosshair;
  List<Candle> get series {
    final daily = aggregateCandles(input, ChartGranularity.day);
    final all = aggregateCandles(daily, unit);
    if (durationDays == null || daily.isEmpty) {
      return all;
    }
    final last = daily.last.date;
    final cutoff = DateTime.utc(last.year, last.month, last.day).subtract(Duration(days: durationDays!));
    // Une durée change le cadrage, jamais les OHLC ni le volume d'une période.
    final firstPeriod = switch (unit) {
      ChartGranularity.day => cutoff,
      ChartGranularity.week => cutoff.subtract(Duration(days: cutoff.weekday - 1)),
      ChartGranularity.month => DateTime.utc(cutoff.year, cutoff.month),
    };
    return all.where((c) => !DateTime.utc(c.date.year, c.date.month, c.date.day).isBefore(firstPeriod)).toList();
  }

  List<Candle> get visible {
    final all = series;
    if (all.isEmpty) {
      return [];
    }
    final n = count.round().clamp(math.min(5, all.length), all.length).toInt();
    final end = (all.length - offset.round()).clamp(n, all.length).toInt();
    return all.sublist(end - n, end);
  }

  void refresh() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  void changed() {
    crosshair = null;
    pending = null;
    notifyListeners();
  }

  void reset() {
    count = 60;
    offset = 0;
    changed();
  }

  void zoom(double factor) {
    count = (count / factor).clamp(5, math.max(5, series.length).toDouble());
    changed();
  }

  void pan(double delta) {
    offset = (offset + delta).clamp(0, math.max(0, series.length - math.min(count.round(), series.length)).toDouble());
    changed();
  }
}

class _ChartPanel extends StatefulWidget {
  final _ChartSession session;
  final String symbol;
  final bool fullscreen;
  final bool advanced;
  const _ChartPanel({required this.session, required this.symbol, this.fullscreen = false, this.advanced = true});
  @override
  State<_ChartPanel> createState() => _ChartPanelState();
}

class _ChartPanelState extends State<_ChartPanel> {
  _ChartSession get s => widget.session;
  double initialCount = 60, initialOffset = 0;
  Offset initialFocal = Offset.zero;
  void inspect(Offset p, Size size) {
    final visible = s.visible;
    if (visible.isEmpty) {
      return;
    }
    s.crosshair = ChartGeometry(visible, size).index(p.dx);
    s.refresh();
  }

  static const toolLabels = {
    DrawingKind.horizontal: 'Horizontale',
    DrawingKind.trend: 'Tendance',
    DrawingKind.fibonacci: 'Fibonacci',
    DrawingKind.text: 'Texte',
  };
  Future<String?> textPrompt([String initial = '']) => showDialog<String>(
    context: context,
    builder: (_) => AnnotationDialog(initial: initial),
  );

  Future<void> tapChart(Offset p, Size size) async {
    final visible = s.visible;
    if (visible.isEmpty || !s.ready) {
      return;
    }
    final g = ChartGeometry(visible, size);
    if (!g.price.contains(p)) {
      inspect(p, size);
      return;
    }
    final anchor = ChartAnchor(visible[g.index(p.dx)].date, g.value(p.dy));
    final selected = s.selectedDrawing;
    if (s.moving && selected != null && selected < s.drawings.drawings.length) {
      final d = s.drawings.drawings[selected];
      final deltaTime = anchor.date.difference(d.start.date);
      final deltaPrice = anchor.price - d.start.price;
      await s.drawings.replace(
        selected,
        ChartDrawing(d.kind, anchor, ChartAnchor(d.end.date.add(deltaTime), d.end.price + deltaPrice), text: d.text),
      );
      s.moving = false;
      s.refresh();
      return;
    }
    final tool = s.tool;
    if (tool != null) {
      String text = '';
      if (tool == DrawingKind.text) {
        final result = await textPrompt();
        if (!mounted || result == null) {
          return;
        }
        text = result;
      }
      if ((tool == DrawingKind.trend || tool == DrawingKind.fibonacci) && s.pending == null) {
        s.pending = anchor;
        s.refresh();
        return;
      }
      final start = s.pending ?? anchor;
      await s.drawings.add(ChartDrawing(tool, start, anchor, text: text));
      s.selectedDrawing = s.drawings.drawings.length - 1;
      s.pending = null;
      s.tool = null;
      s.refresh();
      return;
    }
    // Sélection tactile : poignées et traits avec tolérance de 18 dp.
    s.selectedDrawing = null;
    for (var i = s.drawings.drawings.length - 1; i >= 0; i--) {
      if (drawingHitTest(s.drawings.drawings[i], p, g)) {
        s.selectedDrawing = i;
        break;
      }
    }
    inspect(p, size);
  }

  Widget drawingToolbar(bool hasData) {
    final selected = s.selectedDrawing;
    final rows = s.drawings.drawings;
    final validSelection = selected != null && selected < rows.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 12),
        Text('Tracés', style: Theme.of(context).textTheme.titleSmall),
        Text('${rows.length} tracé local · ${widget.symbol}', style: Theme.of(context).textTheme.bodySmall),
        if (!s.ready) const LinearProgressIndicator(),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final tool in DrawingKind.values)
              ChoiceChip(
                label: Text(toolLabels[tool]!),
                selected: s.tool == tool,
                onSelected: !hasData || !s.ready
                    ? null
                    : (v) {
                        s.tool = v ? tool : null;
                        s.pending = null;
                        s.moving = false;
                        s.refresh();
                      },
              ),
          ],
        ),
        if (s.moving)
          const Text('Touchez la nouvelle position du premier point.')
        else if (s.tool != null)
          Text(s.pending != null ? 'Touchez le second point.' : 'Touchez le graphique pour placer le premier point.'),
        if (rows.isNotEmpty)
          DropdownButton<int>(
            isExpanded: true,
            hint: const Text('Sélectionner un tracé'),
            value: validSelection ? selected : null,
            items: [
              for (var i = 0; i < rows.length; i++)
                DropdownMenuItem(
                  value: i,
                  child: Text(
                    '${i + 1}. ${toolLabels[rows[i].kind]} · ${chartNumber(rows[i].start.price)}',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: (v) {
              s.selectedDrawing = v;
              s.tool = null;
              s.pending = null;
              s.refresh();
            },
          ),
        Wrap(
          spacing: 8,
          children: [
            IconButton(
              tooltip: 'Déplacer le tracé',
              onPressed: validSelection
                  ? () {
                      s.moving = true;
                      s.tool = null;
                      s.refresh();
                    }
                  : null,
              icon: const Icon(Icons.open_with),
            ),
            IconButton(
              tooltip: 'Supprimer le tracé',
              onPressed: validSelection
                  ? () {
                      s.drawings.remove(selected);
                      s.selectedDrawing = null;
                      s.moving = false;
                    }
                  : null,
              icon: const Icon(Icons.delete_outline),
            ),
            IconButton(
              tooltip: 'Annuler la modification',
              onPressed: s.drawings.canUndo
                  ? () {
                      s.drawings.undo();
                      s.selectedDrawing = null;
                      s.pending = null;
                      s.moving = false;
                    }
                  : null,
              icon: const Icon(Icons.undo),
            ),
            if (validSelection && rows[selected].kind == DrawingKind.text)
              IconButton(
                tooltip: 'Modifier le texte',
                onPressed: () async {
                  final d = rows[selected];
                  final text = await textPrompt(d.text);
                  if (text != null && mounted) {
                    await s.drawings.replace(selected, ChartDrawing(d.kind, d.start, d.end, text: text));
                  }
                },
                icon: const Icon(Icons.edit_outlined),
              ),
            if (s.tool != null || s.moving)
              TextButton(
                onPressed: () {
                  s.tool = null;
                  s.pending = null;
                  s.moving = false;
                  s.refresh();
                },
                child: const Text('Quitter l’outil'),
              ),
          ],
        ),
        if (s.drawings.error != null) TextButton(onPressed: s.drawings.retrySave, child: Text('${s.drawings.error} Réessayer')),
        const SizedBox(height: 12),
      ],
    );
  }

  Future<void> fullscreen() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => Scaffold(
          appBar: AppBar(title: Text('Graphique · ${widget.symbol}')),
          body: SafeArea(
            child: SingleChildScrollView(
              child: _ChartPanel(session: s, symbol: widget.symbol, fullscreen: true),
            ),
          ),
        ),
      ),
    );
  }

  Widget select<T>(String title, T value, Map<T, String> values, ValueChanged<T> change) => SizedBox(
    width: 168,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: Theme.of(context).textTheme.labelMedium),
        DropdownButton<T>(
          isExpanded: true,
          value: value,
          items: values.entries
              .map(
                (e) => DropdownMenuItem(
                  value: e.key,
                  child: Text(e.value, maxLines: 1, overflow: TextOverflow.ellipsis),
                ),
              )
              .toList(),
          onChanged: (v) {
            if (v != null) {
              change(v);
            }
          },
        ),
      ],
    ),
  );
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: s,
    builder: (context, _) {
      final visible = s.visible;
      final selected = s.crosshair != null && s.crosshair! < visible.length ? visible[s.crosshair!] : null;
      return Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 12,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text('${widget.symbol} · FCFA', style: Theme.of(context).textTheme.titleMedium),
                if (!widget.fullscreen) IconButton(tooltip: 'Plein écran', onPressed: fullscreen, icon: const Icon(Icons.fullscreen)),
              ],
            ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                ChoiceChip(
                  label: const Text('Courbe'),
                  selected: !s.candlesticks,
                  onSelected: (_) {
                    s.candlesticks = false;
                    s.changed();
                  },
                ),
                ChoiceChip(
                  label: const Text('Bougies'),
                  selected: s.candlesticks,
                  onSelected: (_) {
                    s.candlesticks = true;
                    s.changed();
                  },
                ),
                FilterChip(
                  label: const Text('Volumes'),
                  selected: s.volume,
                  onSelected: (v) {
                    s.volume = v;
                    s.changed();
                  },
                ),
              ],
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 16,
              runSpacing: 4,
              children: [
                select<int>('Durée affichée', s.durationDays ?? 0, const {0: 'Tout', 30: '1 mois', 90: '3 mois', 365: '1 an'}, (v) {
                  s.durationDays = v == 0 ? null : v;
                  s.reset();
                }),
                select<ChartGranularity>(
                  'Taille des bougies',
                  s.unit,
                  const {ChartGranularity.day: 'Jour', ChartGranularity.week: 'Semaine', ChartGranularity.month: 'Mois'},
                  (v) {
                    s.unit = v;
                    s.reset();
                  },
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (visible.isEmpty)
              const SizedBox(
                height: 220,
                child: Center(
                  child: Text('Historique OHLC valide indisponible.\nAucune donnée reconstituée.', textAlign: TextAlign.center),
                ),
              )
            else
              LayoutBuilder(
                builder: (context, constraints) {
                  final size = Size(constraints.maxWidth, widget.fullscreen ? 360 : 300);
                  return Semantics(
                    label:
                        'Graphique ${widget.symbol}, ${visible.length} bougies. Toucher pour lire les cours ; pincer pour zoomer, glisser pour défiler.',
                    child: GestureDetector(
                      key: const ValueKey('chart-surface'),
                      behavior: HitTestBehavior.opaque,
                      onTapUp: (d) => tapChart(d.localPosition, size),
                      onLongPressStart: (d) => inspect(d.localPosition, size),
                      onLongPressMoveUpdate: (d) => inspect(d.localPosition, size),
                      onScaleStart: (d) {
                        initialCount = s.count;
                        initialOffset = s.offset;
                        initialFocal = d.localFocalPoint;
                      },
                      onScaleUpdate: (d) {
                        s.count = (initialCount / d.scale).clamp(5, math.max(5, s.series.length).toDouble());
                        s.offset = (initialOffset - (d.localFocalPoint.dx - initialFocal.dx) / size.width * initialCount).clamp(
                          0,
                          math.max(0, s.series.length - math.min(s.count.round(), s.series.length)).toDouble(),
                        );
                        s.changed();
                      },
                      child: CustomPaint(
                        size: size,
                        painter: ChartPainter(
                          candles: visible,
                          candlesticks: s.candlesticks,
                          showVolume: s.volume,
                          crosshair: s.crosshair,
                          drawings: s.drawings.drawings,
                          selectedDrawing: s.selectedDrawing,
                          pending: s.pending,
                          overlays: {
                            for (final indicator in s.indicators)
                              if (indicator != ChartIndicator.rsi && indicator != ChartIndicator.macd) ...s.lines(indicator),
                          },
                          colors: Theme.of(context).colorScheme,
                          textScale: MediaQuery.textScalerOf(context).scale(1),
                          fontFamily: Theme.of(context).textTheme.bodySmall?.fontFamily,
                        ),
                      ),
                    ),
                  );
                },
              ),
            if (selected != null)
              Semantics(
                liveRegion: true,
                child: Text(
                  '${chartDate(selected.date)}\nO : ${chartNumber(selected.open)}   H : ${chartNumber(selected.high)}\nB : ${chartNumber(selected.low)}   C : ${chartNumber(selected.close)} FCFA\nVolume : ${chartNumber(selected.volume)} titres',
                ),
              ),
            Text(
              '${visible.length} séances visibles · ${s.series.length} bougies disponibles',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            Wrap(
              spacing: 8,
              children: [
                IconButton(
                  tooltip: 'Historique précédent',
                  onPressed: visible.isEmpty ? null : () => s.pan(math.max(1.0, s.count / 2)),
                  icon: const Icon(Icons.chevron_left),
                ),
                IconButton(
                  tooltip: 'Historique suivant',
                  onPressed: visible.isEmpty ? null : () => s.pan(-math.max(1.0, s.count / 2)),
                  icon: const Icon(Icons.chevron_right),
                ),
                IconButton(tooltip: 'Zoom avant', onPressed: visible.isEmpty ? null : () => s.zoom(1.5), icon: const Icon(Icons.zoom_in)),
                IconButton(
                  tooltip: 'Zoom arrière',
                  onPressed: visible.isEmpty ? null : () => s.zoom(1 / 1.5),
                  icon: const Icon(Icons.zoom_out),
                ),
                IconButton(tooltip: 'Réinitialiser la vue', onPressed: s.reset, icon: const Icon(Icons.restart_alt)),
              ],
            ),
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: const Text('Indicateurs'),
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final indicator in ChartIndicator.values)
                      FilterChip(
                        label: Text(chartIndicatorLabels[indicator]!),
                        selected: s.indicators.contains(indicator),
                        onSelected: (v) {
                          v ? s.indicators.add(indicator) : s.indicators.remove(indicator);
                          s.refresh();
                        },
                      ),
                  ],
                ),
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    'Périodes en bougies. Amorçage sur tout l’historique disponible, sans ajustement ni signal d’achat automatique.',
                  ),
                ),
              ],
            ),
            if (s.indicators.contains(ChartIndicator.rsi))
              IndicatorPanel(key: const ValueKey('indicator-rsi'), title: 'RSI 14', series: s.lines(ChartIndicator.rsi), rsi: true),
            if (s.indicators.contains(ChartIndicator.macd))
              IndicatorPanel(key: const ValueKey('indicator-macd'), title: 'MACD 12/26/9', series: s.lines(ChartIndicator.macd)),
            for (final indicator in s.indicators)
              if (indicator != ChartIndicator.rsi && indicator != ChartIndicator.macd)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Text(
                    s
                        .lines(indicator)
                        .entries
                        .map((e) => '${e.key} : ${e.value.lastOrNull == null ? 'historique insuffisant' : chartNumber(e.value.last!)}')
                        .join(' · '),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
            ExpansionTile(
              key: ValueKey('drawing-tools-${widget.advanced}'),
              tilePadding: EdgeInsets.zero,
              initiallyExpanded: widget.advanced || widget.fullscreen,
              title: const Text('Outils de dessin'),
              children: [drawingToolbar(visible.isNotEmpty)],
            ),
            const Text('Toucher : cours · Glisser : historique · Pincer : zoom', style: TextStyle(fontSize: 12)),
            const SizedBox(height: 8),
            Text(
              'OHLC non ajustés · séances fournies uniquement. Bougie haussière creuse, baissière pleine. Pas d’intraday.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      );
    },
  );
}
