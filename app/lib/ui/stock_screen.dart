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
import 'experience.dart';
import 'order_book_screen.dart';
import 'charting/chart_workspace.dart';
import 'charting/chart_data.dart';
import 'widgets.dart';
import 'portfolio_screen.dart';
import 'discipline_screen.dart';
import 'social_screen.dart';
import 'tools_screen.dart';
import 'watch_screen.dart';

String quoteOrigin(MarketSnapshot m) {
  String stamp(DateTime d) => '${dmy(d)} ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')} UTC';
  final at = m.quotedAt?.toUtc();
  final date = at != null
      ? stamp(at)
      : m.sessionDate != null
      ? dmy(m.sessionDate)
      : 'date inconnue';
  return '${m.source} · ${m.dissemination}\nCours : $date\nTéléchargé le ${stamp(m.fetchedAt.toUtc())}';
}

class StockScreen extends StatefulWidget {
  final String symbol;
  final Future<List<Candle>> Function(String symbol, int days)? historyLoader;
  const StockScreen({super.key, required this.symbol, this.historyLoader});
  @override
  State<StockScreen> createState() => _StockScreenState();
}

class _StockScreenState extends State<StockScreen> {
  List<Candle> candles = [];
  int _generation = 0;
  bool loading = true;
  String? error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({int days = 400}) async {
    setState(() {
      loading = true;
      error = null;
    });
    final generation = ++_generation;
    try {
      // on charge toujours au moins 1 an pour MM200 / perf 1A
      final loaded = await (widget.historyLoader?.call(widget.symbol, days) ?? BrvmApi.instance.fetchHistory(widget.symbol, days: days));
      if (!mounted || generation != _generation) return;
      candles = aggregateCandles(loaded, ChartGranularity.day);
    } catch (_) {
      if (!mounted || generation != _generation) return;
      error = 'Historique indisponible. Tirez vers le bas pour réessayer.';
    }
    if (mounted && generation == _generation) setState(() => loading = false);
  }

  String get _socialQuery => SocialApi.queryFor(widget.symbol, MarketStore.instance.market?.bySymbol(widget.symbol)?.name);

  String _context(Indicators ind) =>
      '${buildStockContext(quote: MarketStore.instance.market?.bySymbol(widget.symbol), symbol: widget.symbol, ind: ind, candles: candles, dividends: MarketStore.instance.dividends, market: MarketStore.instance.market)}\n${cachedSocial(_socialQuery)?.toPrompt() ?? ''}';

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([MarketStore.instance, PortfolioStore.instance, ExperienceSettings.instance]),
    builder: (context, _) => _buildStock(context),
  );

  Widget _buildStock(BuildContext context) {
    final st = MarketStore.instance;
    final q = st.market?.bySymbol(widget.symbol);
    final dividend = st.dividendFigure(widget.symbol, priceDate: candles.lastOrNull?.date);
    final ind = Indicators.compute(candles, lastDividend: dividend.comparable);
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
          const ExperienceModeButton(),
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
            if (st.market case final market?) ...[
              if (q == null) Text(market.statusOf(widget.symbol).label),
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: Text(
                  market.quotedAt != null
                      ? 'Cours du ${dmy(market.quotedAt)}'
                      : market.sessionDate != null
                      ? 'Séance du ${dmy(market.sessionDate)}'
                      : 'Cours : date non établie',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                children: [
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(quoteOrigin(market), style: Theme.of(context).textTheme.bodySmall),
                  ),
                ],
              ),
              const SizedBox(height: 6),
            ],
            if (q != null) ...[
              Text(q.name, style: Theme.of(context).textTheme.titleMedium),
              Text('${q.sector} · ${q.country}', style: Theme.of(context).textTheme.labelMedium),
              const SizedBox(height: 4),
              Wrap(
                spacing: 10,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(fcfa(q.close), style: Theme.of(context).textTheme.headlineSmall),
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
            if (loading)
              const SizedBox(height: 260, child: Center(child: CircularProgressIndicator()))
            else if (error != null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 24),
                child: Column(
                  children: [
                    Text(error!),
                    TextButton(onPressed: _load, child: const Text('Réessayer')),
                  ],
                ),
              )
            else
              ChartWorkspace(symbol: widget.symbol, candles: candles, advanced: ExperienceSettings.instance.advanced),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              key: const ValueKey('open-order-book'),
              icon: const Icon(Icons.receipt_long_outlined),
              label: const Text('Achats et ventes'),
              onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => OrderBookScreen(symbol: widget.symbol))),
            ),
            const SizedBox(height: 12),
            ExpansionTile(
              key: ValueKey('stock-details-${ExperienceSettings.instance.advanced}'),
              initiallyExpanded: ExperienceSettings.instance.advanced,
              tilePadding: EdgeInsets.zero,
              title: const Text('Analyse, dividendes et outils'),
              children: [
                TextButton.icon(
                  onPressed: () => _load(days: 4000),
                  icon: const Icon(Icons.history),
                  label: const Text('Charger l’historique long'),
                ),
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
                    'Analyse IA facultative. Configuration dans Explorer › Outils et simulateurs › Réglages.',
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
                    title: Text('${n0(d.netAmount)} FCFA net publié${d.yieldPct == null ? '' : ' · rendement publié ${pct(d.yieldPct)}'}'),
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
            for (final p in a.positives)
              ListTile(contentPadding: EdgeInsets.zero, leading: const Icon(Icons.check_circle_outline), title: Text(p)),
            for (final p in a.watch)
              ListTile(contentPadding: EdgeInsets.zero, leading: const Icon(Icons.visibility_outlined), title: Text(p)),
            for (final p in a.negatives) ListTile(contentPadding: EdgeInsets.zero, leading: const Icon(Icons.info_outline), title: Text(p)),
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
