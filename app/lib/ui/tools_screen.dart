import 'dart:math';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../ai/llm.dart';
import '../analysis/simulators.dart';
import '../analysis/buy_plan.dart' show FigureSource;
import '../data/brvm_api.dart';
import '../data/models.dart';
import '../portfolio/portfolio.dart';
import '../state.dart';
import 'ai_screen.dart';
import 'alerts_screen.dart';
import 'youtube_screen.dart';
import 'fmt.dart';
import 'portfolio_screen.dart';
import 'discipline_screen.dart';
import 'settings_screen.dart';
import 'social_screen.dart';
import 'watch_screen.dart';

class ToolsScreen extends StatelessWidget {
  const ToolsScreen({super.key});
  @override
  Widget build(BuildContext context) {
    Widget tile(IconData i, String t, String s, Widget Function() page, {Color? c}) => Card(
      child: ListTile(
        leading: Icon(i, color: c ?? Theme.of(context).colorScheme.primary, size: 30),
        title: Text(t, style: const TextStyle(fontWeight: FontWeight.w600)),
        subtitle: Text(s),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => page())),
      ),
    );
    final ai = LlmConfig.instance.ready.isNotEmpty;
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        Text('Simulateurs', style: Theme.of(context).textTheme.titleMedium),
        tile(
          Icons.science,
          'Portefeuille virtuel',
          'Achète / vends avec de l\'argent fictif aux cours réels, frais inclus',
          () => Scaffold(
            appBar: AppBar(title: const Text('Portefeuille virtuel')),
            body: PortfolioScreen(storeOverride: PortfolioStore.virtual),
          ),
        ),
        tile(
          Icons.history,
          'Et si j\'avais investi…',
          'Backtest réel : montant initial + versements mensuels, dividendes, vs BRVM-C',
          () => const BacktestScreen(),
        ),
        tile(
          Icons.trending_up,
          'Projection d\'épargne',
          'Combien j\'aurai dans N ans avec X FCFA/mois et un rendement Y',
          () => const ProjectionScreen(),
        ),
        tile(
          Icons.self_improvement,
          'Discipline · Market Wizards',
          '9 principes, taille de position à risque fixe, journal de trades',
          () => const DisciplineScreen(),
        ),
        tile(
          Icons.travel_explore,
          'Buzz & sentiment',
          'Presse (Google/Bing Actualités), YouTube, X via Grok — 30 derniers jours',
          () => Scaffold(
            appBar: AppBar(title: const Text('Buzz & sentiment')),
            body: const SocialView(),
          ),
        ),
        tile(
          Icons.calculate,
          'Calculateur d\'ordre',
          'Quantité pour un budget, frais, prix de revient, seuil de rentabilité',
          () => const OrderCalcScreen(),
        ),
        const SizedBox(height: 12),
        Text('Rester informé', style: Theme.of(context).textTheme.titleMedium),
        tile(
          Icons.notifications_active_outlined,
          'Alertes & notifications',
          'Prix cibles, OPV, détachements… sur le téléphone, Telegram, WhatsApp ou SMS',
          () => const AlertsScreen(),
        ),
        tile(
          Icons.smart_display_outlined,
          'YouTube bourse',
          'Suis les chaînes BRVM : dernières vidéos, alerte à chaque nouveauté',
          () => const YoutubeScreen(),
        ),
        tile(
          Icons.menu_book_outlined,
          'Ressources en ligne',
          'BRVM, AMF-UMOA, BCEAO, DC/BR, analyses et presse : liens vérifiés',
          () => const ResourcesScreen(),
        ),
        const SizedBox(height: 12),
        Text('Intelligence artificielle (optionnelle)', style: Theme.of(context).textTheme.titleMedium),
        tile(
          Icons.auto_awesome,
          'Assistant IA',
          ai ? 'Claude, GPT, Gemini, Grok ou Ollama' : 'Aucune clé configurée — l\'app fonctionne entièrement sans IA',
          () => const ChatScreen(title: 'Marché'),
          c: ai ? null : Colors.grey,
        ),
        const SizedBox(height: 12),
        tile(
          Icons.settings,
          'Réglages',
          'Clés API, rafraîchissement, données',
          () => Scaffold(
            appBar: AppBar(title: const Text('Réglages')),
            body: const SettingsScreen(),
          ),
        ),
      ],
    );
  }
}

double? _p(TextEditingController c) => double.tryParse(c.text.replaceAll(' ', '').replaceAll(',', '.'));

// ======================================================================= backtest
class BacktestScreen extends StatefulWidget {
  final String? symbol;
  const BacktestScreen({super.key, this.symbol});
  @override
  State<BacktestScreen> createState() => _BacktestScreenState();
}

class _BacktestScreenState extends State<BacktestScreen> {
  late String sym = widget.symbol ?? 'SNTS';
  final initial = TextEditingController(text: '500000');
  final monthly = TextEditingController(text: '50000');
  final fee = TextEditingController(text: '1');
  int years = 3;
  bool divs = true, reinvest = true;
  bool officialOnly = false;
  bool busy = false;
  bool incompleteCalendar = false;
  String? error;
  BacktestResult? res, bench;

  @override
  void dispose() {
    initial.dispose();
    monthly.dispose();
    fee.dispose();
    super.dispose();
  }

  Future<void> _run() async {
    final startingCapital = _p(initial);
    final contribution = _p(monthly);
    final fees = _p(fee);
    bool validAmount(double? value) => value != null && value.isFinite && value >= 0;
    if (!validAmount(startingCapital) || !validAmount(contribution) || !validAmount(fees) || (startingCapital == 0 && contribution == 0)) {
      setState(() {
        res = bench = null;
        error = 'Saisis des montants et des frais valides, avec un capital initial ou un versement positif.';
      });
      return;
    }
    final symbol = sym;
    final days = (years * 365.25).round();
    final includeDividends = divs;
    final includeEstimatedDividends = !officialOnly;
    final reinvestDividends = reinvest;
    final today = DateTime.now();
    final start = DateTime(today.year, today.month, today.day).subtract(Duration(days: days));
    setState(() {
      busy = true;
      error = null;
      incompleteCalendar = false;
      res = bench = null;
    });
    try {
      final api = BrvmApi.instance;
      final store = MarketStore.instance;
      final official = includeDividends
          // Les avis antérieurs au premier achat écartent aussi l'estimation du même exercice.
          ? api
                .fetchDividends(paidSince: DateTime(start.year, 1, 1))
                .then((rows) => (rows, false), onError: (Object _) => (store.dividends, true))
          : Future.value((const <Dividend>[], false));
      final histories = await Future.wait([api.fetchHistory(symbol, days: days), api.fetchHistory('BRVM-C', days: days)]);
      final (officialDividends, calendarUnavailable) = await official;
      if (!mounted) return;
      final c = histories[0].where((k) => !k.date.isBefore(start)).toList();
      final cb = histories[1].where((k) => !k.date.isBefore(c.isEmpty ? start : c.first.date)).toList();
      if (c.length < 20) throw Exception('Historique insuffisant pour $symbol sur cette période');
      incompleteCalendar = calendarUnavailable;
      res = Backtest.run(
        c,
        initial: startingCapital!,
        monthly: contribution!,
        feePct: fees!,
        dividendsByYear: includeDividends ? store.divHistory[symbol]?.amount ?? {} : {},
        includeEstimatedDividends: includeEstimatedDividends,
        officialDividends: officialDividends.where((d) => d.symbol == symbol).toList(),
        priceBasisDate: today,
        reinvest: reinvestDividends,
      );
      // BRVM-C : indice de prix (sans dividendes), même calendrier de versements
      bench = Backtest.run(cb, initial: startingCapital, monthly: contribution, feePct: 0);
    } catch (e) {
      error = '$e';
    }
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final r = res;
    return Scaffold(
      appBar: AppBar(title: const Text('Et si j\'avais investi…')),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          Row(
            children: [
              const Text('Titre : '),
              TextButton(
                onPressed: busy
                    ? null
                    : () async {
                        final s = await pickSymbol(context);
                        if (mounted && s != null) setState(() => sym = s);
                      },
                child: Text(sym, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
              ),
              const Spacer(),
              DropdownButton<int>(
                value: years,
                items: [
                  for (final y in [1, 2, 3, 5, 8, 10]) DropdownMenuItem(value: y, child: Text('$y an${y > 1 ? 's' : ''}')),
                ],
                onChanged: busy ? null : (v) => setState(() => years = v!),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Row(
            spacing: 10,
            children: [
              Expanded(
                child: TextField(
                  controller: initial,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Au départ', suffixText: 'FCFA'),
                ),
              ),
              Expanded(
                child: TextField(
                  controller: monthly,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Par mois', suffixText: 'FCFA'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: 150,
            child: TextField(
              controller: fee,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Frais', suffixText: '%'),
            ),
          ),
          SwitchListTile(
            dense: true,
            title: const Text('Inclure les dividendes'),
            subtitle: officialOnly ? null : const Text('À défaut de dates BRVM, estimation au 1er juillet d’après Sika Finance.'),
            value: divs,
            onChanged: busy
                ? null
                : (v) => setState(() {
                    divs = v;
                    res = bench = null;
                  }),
          ),
          if (divs)
            SwitchListTile(
              dense: true,
              title: const Text('Dividendes officiels BRVM uniquement'),
              value: officialOnly,
              onChanged: busy
                  ? null
                  : (v) => setState(() {
                      officialOnly = v;
                      res = bench = null;
                    }),
            ),
          if (divs)
            SwitchListTile(
              dense: true,
              title: const Text('Réinvestir les dividendes'),
              value: reinvest,
              onChanged: busy ? null : (v) => setState(() => reinvest = v),
            ),
          FilledButton.icon(
            onPressed: busy ? null : _run,
            icon: busy
                ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.play_arrow),
            label: const Text('Simuler'),
          ),
          if (error != null)
            Padding(
              padding: const EdgeInsets.all(8),
              child: Text(error!, style: const TextStyle(color: Colors.red)),
            ),
          if (r != null && r.points.isNotEmpty) ...[
            const SizedBox(height: 12),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Wrap(
                  spacing: 20,
                  runSpacing: 8,
                  children: [
                    _kv('Total investi', fcfa(r.invested)),
                    _kv('Valeur finale', fcfa(r.finalValue)),
                    _kv('Gain', '${fcfa(r.gain, sign: true)} (${pct(r.gainPct, d: 1)})', changeColor(r.gain)),
                    _kv('Rendement annualisé', pct(r.cagr, d: 1), changeColor(r.cagr)),
                    _kv('Dividendes perçus', fcfa(r.dividends)),
                    if (r.dividendCredits.isNotEmpty)
                      _kv('Dates des versements', '${r.officialPayments} BRVM · ${r.estimatedPayments} estimés'),
                    _kv('Frais payés', fcfa(r.fees)),
                    _kv('Titres détenus', n0(r.shares)),
                    _kv('Pire baisse', pct(r.maxDrawdown, d: 1), Colors.red),
                    if (bench != null && bench!.points.isNotEmpty) ...[
                      _kv(
                        'Même plan sur l\'indice BRVM-C',
                        '${fcfa(bench!.finalValue)} (${pct(bench!.gainPct, d: 1)})',
                        changeColor(bench!.gain),
                      ),
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          'Comparaison indicative : le BRVM-C est un indice de prix, il ne compte pas les dividendes et n\'a pas de frais. '
                          '${r.dividends > 0 ? 'Ton calcul, lui, inclut les dividendes : l\'écart avantage le titre.' : 'Ton calcul exclut aussi les dividendes : comparaison à armes égales.'}',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            if (incompleteCalendar)
              Text(
                officialOnly
                    ? 'Historique BRVM indisponible. La simulation utilise les avis déjà chargés.'
                    : 'Historique BRVM indisponible. La simulation utilise les avis déjà chargés et les estimations disponibles.',
              ),
            if (divs && officialOnly && r.dividendCredits.isEmpty)
              const Text('Aucun dividende officiel BRVM crédité sur cette simulation.'),
            if (r.dividendCredits.isNotEmpty) _dividendDetails(context, r.dividendCredits),
            SizedBox(height: 240, child: _simChart(r, bench)),
            const Wrap(
              spacing: 12,
              children: [
                Text('━ Valeur', style: TextStyle(color: Colors.blue)),
                Text('━ Investi', style: TextStyle(color: Colors.grey)),
                Text('━ BRVM-C', style: TextStyle(color: Colors.orange)),
              ],
            ),
            const Text(
              'Simulation sur cours historiques réels ; titres entiers uniquement ; ne préjuge pas des performances futures.',
              style: TextStyle(fontSize: 11, color: Colors.grey),
            ),
          ],
        ],
      ),
    );
  }
}

final _dividendAmountFormat = NumberFormat('#,##0.####', 'fr_FR');

Widget _dividendDetails(BuildContext context, List<BacktestDividendCredit> credits) {
  return Card(
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Détail des dividendes perçus', style: Theme.of(context).textTheme.titleMedium),
          for (final credit in credits.reversed) ...[
            const Divider(),
            Wrap(
              spacing: 16,
              runSpacing: 8,
              children: [
                _kv('Détachement', dmy(credit.exDate)),
                _kv('Paiement', dmy(credit.payDate)),
                _kv('Titres éligibles', n0(credit.eligibleShares)),
                _kv('Montant reçu', '${_dividendAmountFormat.format(credit.receivedAmount)} FCFA'),
              ],
            ),
            const SizedBox(height: 4),
            Text(credit.isOfficial ? 'Dates officielles BRVM' : 'Dates estimées · Sika Finance'),
            if (credit.creditDate != credit.payDate) Text('Crédit simulé le ${dmy(credit.creditDate)}'),
          ],
        ],
      ),
    ),
  );
}

Widget _kv(String k, String v, [Color? c]) => Column(
  crossAxisAlignment: CrossAxisAlignment.start,
  children: [
    Text(k, style: const TextStyle(fontSize: 11, color: Colors.grey)),
    Text(
      v,
      style: TextStyle(fontWeight: FontWeight.w600, color: c),
    ),
  ],
);

Widget _simChart(BacktestResult r, BacktestResult? b) {
  final t0 = r.points.first.date;
  double x(DateTime d) => d.difference(t0).inDays.toDouble();
  List<FlSpot> thin(List<FlSpot> s) {
    if (s.length <= 300) return s;
    final step = s.length / 300;
    return [for (var i = 0.0; i < s.length; i += step) s[i.floor()], s.last];
  }

  LineChartBarData line(List<FlSpot> s, Color c) =>
      LineChartBarData(spots: thin(s), color: c, barWidth: 2, dotData: const FlDotData(show: false));
  return LineChart(
    LineChartData(
      gridData: const FlGridData(drawVerticalLine: false),
      borderData: FlBorderData(show: false),
      lineTouchData: const LineTouchData(enabled: false),
      titlesData: FlTitlesData(
        topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
        rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
        leftTitles: AxisTitles(
          sideTitles: SideTitles(
            showTitles: true,
            reservedSize: 50,
            getTitlesWidget: (v, m) => Text(bigF(v).replaceAll(' FCFA', ''), style: const TextStyle(fontSize: 9)),
          ),
        ),
        bottomTitles: AxisTitles(
          sideTitles: SideTitles(
            showTitles: true,
            reservedSize: 20,
            interval: max(30, x(r.points.last.date) / 4),
            getTitlesWidget: (v, m) {
              final d = t0.add(Duration(days: v.toInt()));
              return Text('${d.month}/${d.year % 100}', style: const TextStyle(fontSize: 10));
            },
          ),
        ),
      ),
      lineBarsData: [
        line([for (final p in r.points) FlSpot(x(p.date), p.invested)], Colors.grey),
        if (b != null && b.points.isNotEmpty) line([for (final p in b.points) FlSpot(x(p.date), p.value)], Colors.orange),
        line([for (final p in r.points) FlSpot(x(p.date), p.value)], Colors.blue),
      ],
    ),
  );
}

// ===================================================================== projection
class ProjectionScreen extends StatefulWidget {
  const ProjectionScreen({super.key});
  @override
  State<ProjectionScreen> createState() => _ProjectionScreenState();
}

class _ProjectionScreenState extends State<ProjectionScreen> {
  final initial = TextEditingController(text: '500000');
  final monthly = TextEditingController(text: '50000');
  final growth = TextEditingController(text: '5');
  final yieldC = TextEditingController(text: '7');
  int years = 10;
  bool reinvest = true;

  @override
  Widget build(BuildContext context) {
    final rows = Projection.run(
      initial: _p(initial) ?? 0,
      monthly: _p(monthly) ?? 0,
      priceGrowthPct: _p(growth) ?? 0,
      dividendYieldPct: _p(yieldC) ?? 0,
      years: years,
      reinvest: reinvest,
    );
    final last = rows.last;
    return Scaffold(
      appBar: AppBar(title: const Text('Projection d\'épargne')),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          Row(
            spacing: 10,
            children: [
              Expanded(
                child: TextField(
                  controller: initial,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Au départ', suffixText: 'FCFA'),
                  onChanged: (_) => setState(() {}),
                ),
              ),
              Expanded(
                child: TextField(
                  controller: monthly,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Par mois', suffixText: 'FCFA'),
                  onChanged: (_) => setState(() {}),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            spacing: 10,
            children: [
              Expanded(
                child: TextField(
                  controller: growth,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Hausse/an', suffixText: '%'),
                  onChanged: (_) => setState(() {}),
                ),
              ),
              Expanded(
                child: TextField(
                  controller: yieldC,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Dividende', suffixText: '%'),
                  onChanged: (_) => setState(() {}),
                ),
              ),
            ],
          ),
          Row(
            children: [
              Text('Durée : $years ans'),
              Expanded(
                child: Slider(value: years.toDouble(), min: 1, max: 30, divisions: 29, onChanged: (v) => setState(() => years = v.round())),
              ),
            ],
          ),
          SwitchListTile(
            dense: true,
            title: const Text('Réinvestir les dividendes'),
            value: reinvest,
            onChanged: (v) => setState(() => reinvest = v),
          ),
          Text('Rendement médian actuel de la cote : ${pct(MarketStore.instance.medianYield)}', style: const TextStyle(fontSize: 12)),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Wrap(
                spacing: 20,
                runSpacing: 8,
                children: [
                  _kv('Total versé', fcfa(last.invested)),
                  _kv('Valeur au bout de $years ans', fcfa(last.value)),
                  _kv('Plus-value', fcfa(last.value - last.invested, sign: true), Colors.green),
                  _kv('Dividende annuel final', fcfa(last.dividendsYear)),
                  _kv('≈ revenu mensuel', fcfa(last.dividendsYear / 12)),
                  _kv('Dividendes cumulés', fcfa(last.dividendsCum)),
                ],
              ),
            ),
          ),
          DataTable(
            columnSpacing: 16,
            columns: const [
              DataColumn(label: Text('An')),
              DataColumn(label: Text('Versé'), numeric: true),
              DataColumn(label: Text('Valeur'), numeric: true),
              DataColumn(label: Text('Div./an'), numeric: true),
            ],
            rows: [
              for (final r in rows)
                DataRow(
                  cells: [
                    DataCell(Text('${r.year}')),
                    DataCell(Text(bigF(r.invested).replaceAll(' FCFA', ''))),
                    DataCell(Text(bigF(r.value).replaceAll(' FCFA', ''))),
                    DataCell(Text(n0(r.dividendsYear))),
                  ],
                ),
            ],
          ),
          const Text(
            'Hypothèses constantes, hors fiscalité additionnelle ; illustration, pas une prévision.',
            style: TextStyle(fontSize: 11, color: Colors.grey),
          ),
        ],
      ),
    );
  }
}

// ================================================================ calculateur ordre
class OrderCalcScreen extends StatefulWidget {
  const OrderCalcScreen({super.key});
  @override
  State<OrderCalcScreen> createState() => _OrderCalcScreenState();
}

class _OrderCalcScreenState extends State<OrderCalcScreen> {
  String sym = 'SNTS';
  final budget = TextEditingController(text: '500000');
  final fee = TextEditingController(text: '1');
  MarketSnapshot? priceSnapshot = MarketStore.instance.market;
  late final price = TextEditingController(text: n0(priceSnapshot?.bySymbol(sym)?.close).replaceAll(RegExp(r'\s'), ''));
  final target = TextEditingController(text: '10');

  @override
  Widget build(BuildContext context) {
    final px = _p(price) ?? 0, b = _p(budget) ?? 0, f = (_p(fee) ?? 1) / 100;
    final q = px > 0 ? (b / (px * (1 + f))).floor() : 0;
    final cost = q * px * (1 + f);
    final pru = q > 0 ? cost / q : 0.0;
    final breakeven = pru / (1 - f); // couvrir aussi les frais de vente
    final tgt = pru * (1 + (_p(target) ?? 0) / 100) / (1 - f);
    final dh = MarketStore.instance.divHistory[sym];
    final figure = MarketStore.instance.dividendFigure(sym, priceDate: MarketStore.quoteDate(priceSnapshot, sym));
    final div = figure.comparable;
    return Scaffold(
      appBar: AppBar(title: const Text('Calculateur d\'ordre')),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          Row(
            children: [
              const Text('Titre : '),
              TextButton(
                onPressed: () async {
                  final s = await pickSymbol(context);
                  if (s != null) {
                    setState(() {
                      sym = s;
                      priceSnapshot = MarketStore.instance.market;
                      price.text = (priceSnapshot?.bySymbol(s)?.close ?? 0).toStringAsFixed(0);
                    });
                  }
                },
                child: Text(sym, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Column(
            spacing: 12,
            children: [
              TextField(
                controller: price,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Prix limite', suffixText: 'FCFA'),
                onChanged: (_) => setState(() {}),
              ),
              TextField(
                controller: budget,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Budget', suffixText: 'FCFA'),
                onChanged: (_) => setState(() {}),
              ),
              Row(
                spacing: 10,
                children: [
                  Expanded(
                    child: TextField(
                      controller: fee,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'Frais par ordre', suffixText: '%'),
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                  Expanded(
                    child: TextField(
                      controller: target,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'Gain net visé', suffixText: '%'),
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Wrap(
                spacing: 20,
                runSpacing: 10,
                children: [
                  _kv('Quantité achetable', n0(q)),
                  _kv('Coût total frais inclus', fcfa(cost)),
                  _kv('Frais d\'achat', fcfa(q * px * f)),
                  _kv('Reste du budget', fcfa(b - cost)),
                  _kv('Prix de revient / titre', fcfa(pru)),
                  _kv('Seuil de rentabilité (vente)', fcfa(breakeven)),
                  _kv('Prix de vente pour +${_p(target) ?? 0} % net', fcfa(tgt)),
                  if (figure.source == FigureSource.official) _kv('Dividende net publié par action', fcfa(figure.amount)),
                  if (div != null) _kv('Dividende annuel estimé', '${fcfa(div * q)} (${pct(pru > 0 ? div / pru * 100 : null)} sur PRU)'),
                  if (figure.amount != null && div == null) _kv('Rendement sur PRU', 'Non comparable'),
                  if (dh != null) _kv('Dividende versé', '${dh.paidYears}/${dh.amount.length} derniers exercices'),
                ],
              ),
            ),
          ),
          const Text(
            'BRVM : variation max ±7,5 %/séance. Préférer les ordres à cours limité sur les titres peu liquides.',
            style: TextStyle(fontSize: 12),
          ),
        ],
      ),
    );
  }
}
