import 'package:flutter/material.dart';

import '../analysis/discipline.dart';
import '../analysis/indicators.dart';
import '../data/brvm_api.dart';
import '../portfolio/portfolio.dart';
import '../state.dart';
import 'fmt.dart';
import 'watch_screen.dart' show pickSymbol;

class DisciplineScreen extends StatelessWidget {
  const DisciplineScreen({super.key});
  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: 3,
    child: Scaffold(
      appBar: AppBar(
        title: const Text('Discipline · Market Wizards'),
        bottom: const TabBar(
          isScrollable: true,
          tabAlignment: TabAlignment.start,
          tabs: [
            Tab(text: 'Principes'),
            Tab(text: 'Taille de position'),
            Tab(text: 'Journal'),
          ],
        ),
      ),
      body: const TabBarView(children: [_Principles(), SizingCalculator(), _Journal()]),
    ),
  );
}

class _Principles extends StatelessWidget {
  const _Principles();
  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(12),
    children: [
      const Text(
        'Les 9 points communs des meilleurs traders interviewés par Jack D. Schwager (Market Wizards, 1989), '
        'reformulés et traduits en règles concrètes pour la BRVM.',
        style: TextStyle(fontSize: 13),
      ),
      const SizedBox(height: 8),
      for (final (i, p) in marketWizardsPrinciples.indexed)
        Card(
          child: ListTile(
            leading: const Icon(Icons.menu_book_outlined),
            title: Text('${i + 1}. ${p.title}', style: const TextStyle(fontWeight: FontWeight.bold)),
            subtitle: Text('${p.idea}\n➜ ${p.brvm}'),
            isThreeLine: true,
          ),
        ),
      const Padding(
        padding: EdgeInsets.all(8),
        child: Text(
          '« Il n\'y a pas de Graal » : les styles diffèrent, la discipline et le contrôle du risque sont communs à tous.',
          style: TextStyle(fontStyle: FontStyle.italic),
        ),
      ),
    ],
  );
}

double? _p(TextEditingController c) => double.tryParse(c.text.replaceAll(' ', '').replaceAll(',', '.'));

class SizingCalculator extends StatefulWidget {
  final String? symbol;
  const SizingCalculator({super.key, this.symbol});
  @override
  State<SizingCalculator> createState() => _SizingCalculatorState();
}

class _SizingCalculatorState extends State<SizingCalculator> {
  late String sym = widget.symbol ?? 'SNTS';
  final capital = TextEditingController();
  late final risk = TextEditingController(text: JournalStore.instance.riskPct.toString());
  final entry = TextEditingController();
  final stop = TextEditingController();
  double? avgVol;

  @override
  void initState() {
    super.initState();
    final pf = PortfolioStore.instance.summary();
    final v = pf.totalValue(MarketStore.instance.prices);
    capital.text = (v > 0 ? v : 1000000).toStringAsFixed(0);
    _setSym(sym);
  }

  Future<void> _setSym(String s) async {
    sym = s;
    final px = MarketStore.instance.prices[s] ?? 0;
    entry.text = px.toStringAsFixed(0);
    stop.text = (px * .93).toStringAsFixed(0);
    setState(() {});
    try {
      final h = await BrvmApi.instance.fetchHistory(s, days: 60);
      avgVol = Indicators.compute(h).avgVolume20;
      if (mounted) setState(() {});
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final r = PositionSizing.compute(
      capital: _p(capital) ?? 0,
      riskPct: _p(risk) ?? 1,
      entry: _p(entry) ?? 0,
      stop: _p(stop) ?? 0,
      avgVolume20: avgVol,
    );
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        const Text('Règle du risque fixe : tu décides combien tu acceptes de perdre si le stop est touché, la quantité en découle.'),
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            const Text('Titre : '),
            TextButton(
              onPressed: () async {
                final s = await pickSymbol(context);
                if (s != null) _setSym(s);
              },
              child: Text(sym, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            ),
            if (avgVol != null) Text('vol. moyen 20 j : ${n0(avgVol)}', style: const TextStyle(fontSize: 12)),
          ],
        ),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: capital,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Capital total'),
                onChanged: (_) => setState(() {}),
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(
              width: 120,
              child: TextField(
                controller: risk,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Risque', suffixText: '%'),
                onChanged: (v) {
                  final x = _p(risk);
                  if (x != null) JournalStore.instance.setRisk(x);
                  setState(() {});
                },
              ),
            ),
          ],
        ),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: entry,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Prix d\'entrée'),
                onChanged: (_) => setState(() {}),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: stop,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Stop'),
                onChanged: (_) => setState(() {}),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Wrap(
              spacing: 20,
              runSpacing: 8,
              children: [
                _kv('Quantité', n0(r.qty)),
                _kv('Montant investi', fcfa(r.amount)),
                _kv('Perte max (frais inclus)', fcfa(r.riskAmount), Colors.red),
                _kv('Poids dans le capital', '${r.pctOfCapital.toStringAsFixed(1)} %'),
                _kv('Distance du stop', '${r.stopDistancePct.toStringAsFixed(1)} %'),
              ],
            ),
          ),
        ),
        for (final w in r.warnings) ListTile(contentPadding: EdgeInsets.zero, leading: const Icon(Icons.info_outline), title: Text(w)),
      ],
    );
  }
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

class _Journal extends StatelessWidget {
  const _Journal();
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([JournalStore.instance, MarketStore.instance]),
    builder: (context, _) {
      final plans = JournalStore.instance.plans;
      final prices = MarketStore.instance.prices;
      if (plans.isEmpty) {
        return const Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'Chaque achat passé avec un plan (stop, objectif, thèse) apparaît ici, avec son suivi.',
              textAlign: TextAlign.center,
            ),
          ),
        );
      }
      final avg = plans.map((p) => p.disciplineScore).reduce((a, b) => a + b) / plans.length;
      final stops = plans.where((p) => (prices[p.symbol] ?? double.infinity) <= p.stop).length;
      return ListView(
        padding: const EdgeInsets.all(8),
        children: [
          Card(
            child: ListTile(
              title: Text('Score de discipline moyen : ${avg.toStringAsFixed(0)}/100'),
              subtitle: Text('${plans.length} plans · $stops stop(s) touché(s) à respecter'),
            ),
          ),
          for (final p in plans)
            Card(
              child: ListTile(
                title: Text('${p.symbol} · ${n0(p.qty)} @ ${n0(p.entry)}${p.virtual ? '  (virtuel)' : ''}'),
                subtitle: Text(
                  '${dmy(p.date)} · stop ${n0(p.stop)} · objectif ${n0(p.target)} · R/R ${p.rewardRisk.toStringAsFixed(1)}\n'
                  '${p.status(prices[p.symbol])} · discipline ${p.disciplineScore}/100'
                  '${p.thesis.isNotEmpty ? '\n« ${p.thesis} »' : ''}',
                ),
                isThreeLine: true,
                trailing: IconButton(icon: const Icon(Icons.delete_outline), onPressed: () => JournalStore.instance.remove(p.id)),
              ),
            ),
        ],
      );
    },
  );
}
