import 'dart:math';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../ai/committee.dart';
import '../ai/llm.dart';
import '../analysis/auto_analysis.dart';
import '../analysis/indicators.dart';
import '../data/brvm_api.dart';
import '../data/models.dart';
import '../data/social.dart';
import '../portfolio/portfolio.dart';
import '../state.dart';
import 'ai_screen.dart';
import 'buy_plan_screen.dart';
import 'fmt.dart';
import 'widgets.dart';
import 'portfolio_screen.dart';
import 'discipline_screen.dart';
import 'social_screen.dart';
import 'tools_screen.dart';
import 'watch_screen.dart';

class StockScreen extends StatefulWidget {
  final String symbol;
  const StockScreen({super.key, required this.symbol});
  @override
  State<StockScreen> createState() => _StockScreenState();
}

class _StockScreenState extends State<StockScreen> {
  static const periods = {'1M': 30, '3M': 91, '6M': 182, '1A': 365, '3A': 1095, '5A': 1826, 'Max': 4000};
  String period = '1A';
  List<Candle> candles = [];
  bool loading = true;
  String? error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      loading = true;
      error = null;
    });
    try {
      // on charge toujours au moins 1 an pour MM200 / perf 1A
      final d = max(periods[period]!, 400);
      candles = await BrvmApi.instance.fetchHistory(widget.symbol, days: d);
    } catch (e) {
      error = '$e';
    }
    if (mounted) setState(() => loading = false);
  }

  String get _socialQuery => SocialApi.queryFor(widget.symbol, MarketStore.instance.market?.bySymbol(widget.symbol)?.name);

  String _context(Indicators ind) =>
      '${buildStockContext(quote: MarketStore.instance.market?.bySymbol(widget.symbol), symbol: widget.symbol, ind: ind, candles: candles, dividends: MarketStore.instance.dividends, market: MarketStore.instance.market, pf: PortfolioStore.instance.summary())}\n${cachedSocial(_socialQuery)?.toPrompt() ?? ''}';

  @override
  Widget build(BuildContext context) => ListenableBuilder(listenable: MarketStore.instance, builder: (context, _) => _buildStock(context));

  Widget _buildStock(BuildContext context) {
    final st = MarketStore.instance;
    final q = st.market?.bySymbol(widget.symbol);
    final ind = Indicators.compute(candles, lastDividend: st.lastDividend(widget.symbol, priceDate: candles.lastOrNull?.date));
    final cut = DateTime.now().subtract(Duration(days: periods[period]!));
    final shown = candles.where((c) => c.date.isAfter(cut)).toList();
    final divs = st.dividends.where((d) => d.symbol == widget.symbol).toList();
    final fav = PortfolioStore.instance.watchlist.contains(widget.symbol);

    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            TickerAvatar(widget.symbol, q?.sector ?? '', radius: 16),
            const SizedBox(width: 10),
            Flexible(child: Text(widget.symbol, overflow: TextOverflow.ellipsis)),
          ],
        ),
        actions: [
          IconButton(
            tooltip: fav ? 'Retirer des favoris' : 'Ajouter aux favoris',
            icon: Icon(fav ? Icons.star : Icons.star_border),
            onPressed: () async {
              await PortfolioStore.instance.toggleWatch(widget.symbol);
              setState(() {});
            },
          ),
          IconButton(icon: const Icon(Icons.add_alert), tooltip: 'Alerte de prix', onPressed: () => _alertDialog(q)),
          PopupMenuButton<String>(
            onSelected: (v) {
              switch (v) {
                case 'wish':
                  final ex = PortfolioStore.instance.wishlist.where((w) => w.symbol == widget.symbol).firstOrNull;
                  showWishDialog(context, widget.symbol, existing: ex);
                case 'tx':
                  showTxDialog(context, symbol: widget.symbol, price: q?.close);
                case 'sim':
                  showOrderDialog(context, symbol: widget.symbol);
                case 'bt':
                  Navigator.push(context, MaterialPageRoute(builder: (_) => BacktestScreen(symbol: widget.symbol)));
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(
                value: 'wish',
                child: ListTile(leading: Icon(Icons.flag), title: Text('Ajouter à la wishlist')),
              ),
              PopupMenuItem(
                value: 'tx',
                child: ListTile(leading: Icon(Icons.add_shopping_cart), title: Text('Saisir une opération réelle')),
              ),
              PopupMenuItem(
                value: 'sim',
                child: ListTile(leading: Icon(Icons.science), title: Text('Ordre simulé (virtuel)')),
              ),
              PopupMenuItem(
                value: 'bt',
                child: ListTile(leading: Icon(Icons.history), title: Text('Et si j\'avais investi…')),
              ),
            ],
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.all(12),
          children: [
            if (q != null) ...[
              Text(q.name, style: Theme.of(context).textTheme.titleMedium),
              Text('${q.sector} · ${q.country}', style: Theme.of(context).textTheme.labelMedium),
              const SizedBox(height: 4),
              Row(
                children: [
                  Text(fcfa(q.close), style: Theme.of(context).textTheme.headlineSmall),
                  const SizedBox(width: 10),
                  Text(pct(q.changePct), style: TextStyle(color: changeColor(q.changePct), fontSize: 16)),
                ],
              ),
              Text('Ouverture ${n0(q.open)} · Veille ${n0(q.previous)} · Volume ${n0(q.volume)} · Valeur ${bigF(q.volume * q.close)}'),
              const SizedBox(height: 10),
              // Parcours principal : fiche → plan d'achat → cible + alerte
              Builder(
                builder: (context) {
                  final w = PortfolioStore.instance.wishlist.where((w) => w.symbol == widget.symbol).firstOrNull;
                  return FilledButton.icon(
                    key: const ValueKey('prepare_buy'),
                    icon: Icon(w == null ? Icons.shopping_cart_checkout : Icons.edit_note),
                    label: Text(w == null ? 'Préparer un achat' : 'Mon plan : achat à ${n0(w.targetPrice)} FCFA'),
                    onPressed: () async {
                      await Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => BuyPlanScreen(symbol: widget.symbol, avgVolume20: candles.isEmpty ? null : ind.avgVolume20),
                        ),
                      );
                      if (mounted) setState(() {});
                    },
                  );
                },
              ),
            ],
            const SizedBox(height: 10),
            // Périodes : chips défilantes (8 segments ne tiennent pas en grande police)
            SizedBox(
              height: 36,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  for (final p in periods.keys)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        label: Text(p),
                        selected: period == p,
                        showCheckmark: false,
                        visualDensity: const VisualDensity(horizontal: -2, vertical: -4),
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        onSelected: (_) {
                          setState(() => period = p);
                          _load();
                        },
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            SizedBox(
              height: 240,
              child: loading
                  ? const Center(child: CircularProgressIndicator())
                  : error != null
                  ? Center(child: Text(error!))
                  : shown.length < 2
                  ? const Center(child: Text('Historique indisponible'))
                  : _Chart(candles: candles, shown: shown),
            ),
            const Wrap(
              spacing: 12,
              children: [_Legend(Colors.blue, 'Cours'), _Legend(Colors.orange, 'MM20'), _Legend(Colors.purple, 'MM50')],
            ),
            const SizedBox(height: 12),
            if (candles.isNotEmpty)
              _AutoCard(AutoAnalysis.build(ind, dh: st.divHistory[widget.symbol], marketMedianYield: st.medianYield, q: q)),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.travel_explore),
                    label: Text(
                      cachedSocial(_socialQuery) == null
                          ? 'Buzz 30 j'
                          : 'Buzz : ${cachedSocial(_socialQuery)!.posts.length} · ton ${cachedSocial(_socialQuery)!.index}',
                    ),
                    onPressed: () async {
                      await Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => Scaffold(
                            appBar: AppBar(title: Text('Buzz · ${widget.symbol}')),
                            body: SocialView(initialQuery: _socialQuery),
                          ),
                        ),
                      );
                      if (mounted) setState(() {});
                    },
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.straighten),
                    label: const Text('Taille', maxLines: 1),
                    onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => Scaffold(
                          appBar: AppBar(title: Text('Taille de position · ${widget.symbol}')),
                          body: SizingCalculator(symbol: widget.symbol),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (candles.isNotEmpty) _IndicatorsCard(ind),
            const SizedBox(height: 12),
            if (LlmConfig.instance.ready.isEmpty)
              const Text(
                '💡 Analyse IA optionnelle : ajoute une clé (Claude, GPT, Gemini, Grok) ou Ollama dans Outils › Réglages.',
                style: TextStyle(fontSize: 12, color: Colors.grey),
              )
            else
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      icon: const Icon(Icons.groups),
                      label: const Text('Comité IA'),
                      onPressed: candles.isEmpty
                          ? null
                          : () => Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => CommitteeScreen(title: widget.symbol, context: _context(ind)),
                              ),
                            ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.chat),
                      label: const Text('Discuter du titre'),
                      onPressed: candles.isEmpty
                          ? null
                          : () => Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => ChatScreen(title: widget.symbol, extraContext: _context(ind)),
                              ),
                            ),
                    ),
                  ),
                ],
              ),
            const SizedBox(height: 12),
            Text('Dividendes', style: Theme.of(context).textTheme.titleMedium),
            if (st.divHistory[widget.symbol] != null)
              Builder(
                builder: (context) {
                  final dh = st.divHistory[widget.symbol]!;
                  final ys = dh.amount.keys.toList()..sort();
                  return Card(
                    child: Padding(
                      padding: const EdgeInsets.all(10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 16,
                            runSpacing: 6,
                            children: [
                              for (final y in ys)
                                Column(
                                  children: [
                                    Text('Ex. $y', style: const TextStyle(fontSize: 11, color: Colors.grey)),
                                    Text(n0(dh.amount[y]), style: const TextStyle(fontWeight: FontWeight.w600)),
                                    Text(pct(dh.yieldPct[y]), style: const TextStyle(fontSize: 11, color: Colors.green)),
                                  ],
                                ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text('Croissance annuelle moyenne : ${pct(dh.growth, d: 1)} · versé ${dh.paidYears}/${ys.length} ans'),
                        ],
                      ),
                    ),
                  );
                },
              ),
            if (divs.isEmpty) const Text('Aucun dividende dans le calendrier de l\'exercice en cours.'),
            for (final d in divs)
              ListTile(
                dense: true,
                title: Text('${n0(d.netAmount)} FCFA net · rendement ${pct(d.yieldPct)}'),
                subtitle: Text('Détachement ${dmy(d.exDate)} · Paiement ${dmy(d.payDate)}'),
                trailing: Text(d.status),
              ),
            const SizedBox(height: 8),
            const Text(
              'Sources : BRVM (séances et calendrier officiel), Sika Finance (historiques). '
              'Score et analyses = aide à la décision, pas un conseil en investissement.',
              style: TextStyle(fontSize: 11, color: Colors.grey),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _alertDialog(Quote? q) async {
    final ctrl = TextEditingController(text: q?.close.toStringAsFixed(0) ?? '');
    var above = true;
    await showDialog(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: Text('Alerte ${widget.symbol}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: 12,
            children: [
              SegmentedButton<bool>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: true, label: Text('Au-dessus')),
                  ButtonSegment(value: false, label: Text('En dessous')),
                ],
                selected: {above},
                onSelectionChanged: (s) => set(() => above = s.first),
              ),
              TextField(
                controller: ctrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Prix (FCFA)'),
              ),
              const SizedBox(height: 8),
              const Text('Vérifiée à chaque rafraîchissement du marché.', style: TextStyle(fontSize: 12)),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c), child: const Text('Annuler')),
            FilledButton(
              onPressed: () {
                final p = double.tryParse(ctrl.text.replaceAll(' ', '').replaceAll(',', '.'));
                if (p != null) PortfolioStore.instance.addAlert(Alert(widget.symbol, p, above));
                Navigator.pop(c);
              },
              child: const Text('Créer'),
            ),
          ],
        ),
      ),
    );
  }
}

class _AutoCard extends StatelessWidget {
  final AutoAnalysis a;
  const _AutoCard(this.a);
  @override
  Widget build(BuildContext context) {
    final c = a.score >= 58
        ? Colors.green
        : a.score >= 45
        ? Colors.orange
        : Colors.red;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.rule, size: 20),
                    const SizedBox(width: 6),
                    Text('Analyse automatique', style: Theme.of(context).textTheme.titleSmall),
                  ],
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(color: c.withValues(alpha: .15), borderRadius: BorderRadius.circular(8)),
                  child: Text(
                    '${a.verdict} · ${a.score}',
                    style: TextStyle(color: c, fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(a.explain, style: Theme.of(context).textTheme.bodySmall),
            ),
            const SizedBox(height: 8),
            for (final p in a.positives) Text('✅ $p'),
            for (final p in a.watch) Text('👀 $p'),
            for (final p in a.negatives) Text('⚠️ $p'),
            const SizedBox(height: 6),
            const Text(
              'Règles fixes et transparentes (lib/analysis/auto_analysis.dart). Indicatif, pas un conseil.',
              style: TextStyle(fontSize: 11, color: Colors.grey),
            ),
          ],
        ),
      ),
    );
  }
}

class _Legend extends StatelessWidget {
  final Color c;
  final String t;
  const _Legend(this.c, this.t);
  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(width: 12, height: 3, color: c),
      const SizedBox(width: 4),
      Text(t, style: const TextStyle(fontSize: 12)),
    ],
  );
}

class _Chart extends StatelessWidget {
  final List<Candle> candles, shown;
  const _Chart({required this.candles, required this.shown});
  @override
  Widget build(BuildContext context) {
    final closes = candles.map((c) => c.close).toList();
    final s20 = Indicators.smaSeries(closes, 20);
    final s50 = Indicators.smaSeries(closes, 50);
    final offset = candles.length - shown.length;
    List<FlSpot> spots(List<double?> s) => [
      for (var i = 0; i < shown.length; i++)
        if (s[offset + i] != null) FlSpot(i.toDouble(), s[offset + i]!),
    ];
    final price = [for (var i = 0; i < shown.length; i++) FlSpot(i.toDouble(), shown[i].close)];
    final minY = shown.map((c) => c.close).reduce(min);
    final maxY = shown.map((c) => c.close).reduce(max);
    final pad = max((maxY - minY) * .08, 1.0);
    LineChartBarData line(List<FlSpot> s, Color c, double w, {bool area = false}) => LineChartBarData(
      spots: s,
      color: c,
      barWidth: w,
      dotData: const FlDotData(show: false),
      isCurved: false,
      belowBarData: BarAreaData(show: area, color: c.withValues(alpha: .08)),
    );
    return LineChart(
      LineChartData(
        minY: minY - pad,
        maxY: maxY + pad,
        gridData: const FlGridData(drawVerticalLine: false),
        borderData: FlBorderData(show: false),
        titlesData: FlTitlesData(
          topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 52,
              getTitlesWidget: (v, m) => Text(n0(v), style: const TextStyle(fontSize: 10)),
            ),
          ),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 22,
              interval: max(1, shown.length / 4).floorToDouble(),
              getTitlesWidget: (v, m) {
                final i = v.toInt();
                if (i < 0 || i >= shown.length) return const SizedBox();
                final d = shown[i].date;
                return Text('${d.day}/${d.month}/${d.year % 100}', style: const TextStyle(fontSize: 10));
              },
            ),
          ),
        ),
        lineTouchData: LineTouchData(
          touchTooltipData: LineTouchTooltipData(
            getTooltipItems: (spots) => spots.map((s) {
              if (s.barIndex != 0) return null;
              final c = shown[s.x.toInt()];
              return LineTooltipItem(
                '${dmy(c.date)}\n${n0(c.close)} FCFA\nVol ${n0(c.volume)}',
                const TextStyle(color: Colors.white, fontSize: 11),
              );
            }).toList(),
          ),
        ),
        lineBarsData: [line(price, Colors.blue, 2, area: true), line(spots(s20), Colors.orange, 1.2), line(spots(s50), Colors.purple, 1.2)],
      ),
    );
  }
}

class _IndicatorsCard extends StatelessWidget {
  final Indicators i;
  const _IndicatorsCard(this.i);
  @override
  Widget build(BuildContext context) {
    Widget cell(String k, String v, [Color? c]) => SizedBox(
      width: 110,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(k, style: const TextStyle(fontSize: 11, color: Colors.grey)),
          Text(
            v,
            style: TextStyle(fontWeight: FontWeight.w600, color: c),
          ),
        ],
      ),
    );
    final sc = i.score >= 65
        ? Colors.green
        : i.score >= 45
        ? Colors.orange
        : Colors.red;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text('Score quantitatif', style: Theme.of(context).textTheme.titleMedium),
                const Spacer(),
                ScoreGauge(i.score, size: 52, label: 'Score quantitatif'),
              ],
            ),
            Text('Tendance · momentum · RSI · rendement · risque — calculé sur les cours seuls', style: TextStyle(fontSize: 11, color: sc)),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 10,
              children: [
                cell('Perf 1M', pct(i.perf1m), changeColor(i.perf1m)),
                cell('Perf 3M', pct(i.perf3m), changeColor(i.perf3m)),
                cell('Perf 6M', pct(i.perf6m), changeColor(i.perf6m)),
                cell('Perf 1A', pct(i.perf1y), changeColor(i.perf1y)),
                cell('YTD', pct(i.perfYtd), changeColor(i.perfYtd)),
                cell('RSI 14', i.rsi14?.toStringAsFixed(0) ?? '—'),
                cell('MM20', n0(i.sma20)),
                cell('MM50', n0(i.sma50)),
                cell('MM200', n0(i.sma200)),
                cell('Volatilité an.', i.volAnn == null ? '—' : '${i.volAnn!.toStringAsFixed(1).replaceAll('.', ',')} %'),
                cell('Drawdown max', pct(i.maxDrawdown, d: 1)),
                cell('Rdt dividende', pct(i.divYield)),
                cell('+haut 52s', n0(i.high52)),
                cell('+bas 52s', n0(i.low52)),
                cell('Vol. moy. 20j', n0(i.avgVolume20)),
              ],
            ),
            if (i.signals.isNotEmpty) ...[
              const SizedBox(height: 10),
              for (final s in i.signals) Text('• $s', style: const TextStyle(fontSize: 13)),
            ],
          ],
        ),
      ),
    );
  }
}
