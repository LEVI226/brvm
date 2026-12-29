import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../analysis/buy_plan.dart';
import '../analysis/discipline.dart';
import '../data/models.dart';
import '../portfolio/portfolio.dart';
import '../state.dart';
import 'fmt.dart';
import 'portfolio_screen.dart';

/// Parcours « Préparer un achat » : prix visé → budget → stop/objectif → plan
/// chiffré → enregistrer (cible + alerte) / simuler / saisir l'achat réel.
class BuyPlanScreen extends StatefulWidget {
  final String symbol;
  final double? avgVolume20;
  const BuyPlanScreen({super.key, required this.symbol, this.avgVolume20});
  @override
  State<BuyPlanScreen> createState() => _BuyPlanScreenState();
}

class _BuyPlanScreenState extends State<BuyPlanScreen> {
  final st = MarketStore.instance;
  late final snapshot = st.market;
  late final Quote? q = snapshot?.bySymbol(widget.symbol);
  late final double last = q?.close ?? 0;
  late final WishItem? existing = PortfolioStore.instance.wishlist.where((w) => w.symbol == widget.symbol).firstOrNull;

  late final entry = TextEditingController(text: _n(existing?.targetPrice ?? last * .97));
  late final budget = TextEditingController(text: _n(existing?.budget ?? 200000));
  late final stop = TextEditingController(text: _n(existing?.stop ?? last * .97 * .93));
  late final target = TextEditingController(text: _n(existing?.objective ?? last * .97 * 1.2));
  late final thesis = TextEditingController(text: existing?.note ?? '');
  late double fee = PortfolioStore.virtual.feePct;
  bool alert = true;

  static String _n(double v) => v <= 0 ? '' : v.toStringAsFixed(0);
  double? _v(TextEditingController c) => double.tryParse(c.text.replaceAll(' ', '').replaceAll(',', '.'));

  @override
  void dispose() {
    for (final c in [entry, budget, stop, target, thesis]) {
      c.dispose();
    }
    super.dispose();
  }

  double? get _riskCapital {
    final pf = PortfolioStore.instance.summary();
    if (pf.issues.isNotEmpty) return null;
    var capital = pf.cash;
    for (final position in pf.positions.values.where((p) => p.qty > 0)) {
      final price = st.market?.valuationPrice(position.symbol);
      if (price == null || !price.isFinite || price <= 0) return null;
      capital += position.qty * price;
    }
    return capital.isFinite && capital > 0 ? capital : null;
  }

  BuyPlan _plan(double? capital) {
    final div = _dividend;
    return BuyPlan.compute(
      lastPrice: last,
      entry: _v(entry) ?? 0,
      budget: _v(budget) ?? 0,
      feePct: fee,
      stop: _v(stop),
      target: _v(target),
      capital: capital ?? 0, // Zéro désactive le calcul relatif, jamais de budget de substitution.
      riskPct: JournalStore.instance.riskPct,
      dividend: div.comparable,
      dividendSource: div.source,
      lastSessionVolume: q?.volume,
      avgVolume20: widget.avgVolume20,
    );
  }

  ({double? amount, double? comparable, FigureSource source}) get _dividend =>
      st.dividendFigure(widget.symbol, priceDate: MarketStore.quoteDate(snapshot, widget.symbol));

  Future<void> _save(BuyPlan p) async {
    final store = PortfolioStore.instance;
    await store.saveWish(
      WishItem(
        widget.symbol,
        p.entry,
        _v(budget) ?? 0,
        priority: existing?.priority ?? 1,
        note: thesis.text.trim(),
        added: existing?.added,
        stop: p.stop,
        objective: p.target,
      ),
    );
    var msg = 'Plan enregistré dans ta wishlist';
    if (alert && !p.thresholdReached) {
      final dup = store.alerts.any((a) => a.symbol == widget.symbol && !a.above && (a.price - p.entry).abs() < .5);
      if (!dup) await store.addAlert(Alert(widget.symbol, p.entry, false));
      msg += ' + alerte à ${n0(p.entry)} FCFA';
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final capital = _riskCapital;
    final p = _plan(capital);
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final num = [FilteringTextInputFormatter.allow(RegExp(r'[0-9 ,.]'))];
    Widget field(TextEditingController c, String label, {String? helper, String suffix = 'FCFA'}) => TextField(
      controller: c,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      inputFormatters: num,
      decoration: InputDecoration(labelText: label, suffixText: suffix, helperText: helper, helperMaxLines: 2),
      onChanged: (_) => setState(() {}),
    );
    // Écran étroit ou grande police : champs l'un sous l'autre (sinon le montant est coupé par « FCFA »)
    final narrow = MediaQuery.sizeOf(context).width / MediaQuery.textScalerOf(context).scale(1) < 420;
    Widget pair(List<Widget> two) => narrow
        ? Column(spacing: 12, children: [for (final w in two) (w as Expanded).child])
        : Row(crossAxisAlignment: CrossAxisAlignment.start, spacing: 12, children: two);
    Widget kv(String k, String v, {Color? color, String? tag}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: Text(k)),
          const SizedBox(width: 8),
          Flexible(
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: v,
                    style: TextStyle(fontWeight: FontWeight.w700, color: color),
                  ),
                  if (tag != null)
                    TextSpan(
                      text: '  $tag',
                      style: t.labelSmall?.copyWith(color: cs.onSurfaceVariant),
                    ),
                ],
              ),
              textAlign: TextAlign.end,
            ),
          ),
        ],
      ),
    );

    return Scaffold(
      appBar: AppBar(title: Text('Préparer un achat · ${widget.symbol}', overflow: TextOverflow.ellipsis)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          Text(last > 0 ? 'Dernier cours : ${n0(last)} FCFA' : 'Dernier cours indisponible', style: t.bodyMedium),
          Text('Séance : ${dmy(snapshot?.sessionDate)} · Téléchargé le ${dmy(snapshot?.fetchedAt)}', style: t.bodySmall),
          const SizedBox(height: 12),
          Text('1. Ton prix et ton budget', style: t.titleMedium),
          const SizedBox(height: 8),
          pair([
            Expanded(child: field(entry, 'Prix d\'achat visé', helper: 'Ton ordre à cours limité')),
            Expanded(child: field(budget, 'Budget')),
          ]),
          Wrap(
            spacing: 8,
            children: [
              if (last > 0)
                for (final d in [0.0, 3, 5, 7])
                  ActionChip(
                    label: Text(d == 0 ? 'Au cours' : '−${d.toStringAsFixed(0)} %'),
                    onPressed: () => setState(() => entry.text = _n(last * (1 - d / 100))),
                  ),
            ],
          ),
          const SizedBox(height: 16),
          Text('2. Où tu sors', style: t.titleMedium),
          const SizedBox(height: 8),
          pair([
            Expanded(child: field(stop, 'Stop', helper: 'Si tu te trompes')),
            Expanded(child: field(target, 'Objectif', helper: 'Si tu as raison')),
          ]),
          const SizedBox(height: 8),
          TextField(
            controller: thesis,
            minLines: 1,
            maxLines: 3,
            decoration: const InputDecoration(labelText: 'Ta thèse', hintText: 'Pourquoi ce titre, à ce prix ?'),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 16),
          Text('3. Ton plan', style: t.titleMedium),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('${p.thresholdLabel} · dernier cours publié', style: t.titleSmall),
                  Text(p.executionLabel),
                  const Text('Un stop ne garantit ni la vente ni le prix de sortie.'),
                  const Divider(),
                  kv('Quantité', '${p.qty} titres'),
                  kv('Montant', fcfa(p.gross)),
                  kv('Frais estimés (${fee.toStringAsFixed(2)} %)', fcfa(p.fees)),
                  kv('Total débité', fcfa(p.total)),
                  const Divider(),
                  kv('Écart avec le cours', pct(p.vsLastPct, d: 1), color: changeColor(p.vsLastPct)),
                  if (p.riskAmount != null)
                    kv(
                      'Perte estimée au stop',
                      fcfa(-p.riskAmount!),
                      color: Colors.red,
                      tag: p.riskPctCapital == null ? null : '${p.riskPctCapital!.toStringAsFixed(1)} % du capital',
                    ),
                  if (p.riskAmount != null)
                    Text(capital == null
                        ? 'Pourcentage indisponible : capital réel nul, incomplet ou non vérifiable. Le risque est exprimé en FCFA.'
                        : 'Base : capital du portefeuille réel, ${fcfa(capital)} (liquidités et positions valorisées).'),
                  if (p.target != null && p.qty > 0)
                    kv('Gain estimé à l’objectif', fcfa(p.qty * (p.target! - p.entry) - 2 * p.fees, sign: true), color: Colors.green),
                  if (p.rewardRisk != null)
                    kv('Gain / risque', p.rewardRisk!.toStringAsFixed(1), color: p.rewardRisk! >= 2 ? Colors.green : Colors.orange),
                  if (_dividend.source == FigureSource.official)
                    kv('Dividende net publié par action', fcfa(_dividend.amount), tag: figureLabels[FigureSource.official]),
                  kv(
                    'Rendement du dividende à ce prix',
                    p.yieldAtEntry == null ? (_dividend.amount != null && _dividend.comparable == null ? 'Non comparable' : '—') : '${p.yieldAtEntry!.toStringAsFixed(1)} %',
                    tag: figureLabels[p.dividendSource],
                  ),
                ],
              ),
            ),
          ),
          for (final e in p.errors) _Note(e, Icons.block, cs.error),
          for (final w in p.warnings) _Note(w, Icons.warning_amber_rounded, Colors.orange.shade800),
          if (p.ok && p.warnings.isEmpty) _Note('Ratio gain/risque théorique ≥ 2.', Icons.check_circle, Colors.green),
          const SizedBox(height: 8),
          Text(
            'Frais : estimation (courtage SGI + taxes), ajuste-les dans le portefeuille virtuel. Dividende : l\'avis BRVM fait foi ; '
            '« estimé » = calcul Sika Finance, à confirmer.',
            style: t.bodySmall,
          ),
          if (!p.thresholdReached)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: alert,
              onChanged: (v) => setState(() => alert = v),
              title: Text('M\'alerter quand ${widget.symbol} passe sous ${n0(p.entry)} FCFA'),
            ),
          const SizedBox(height: 8),
          FilledButton.icon(
            onPressed: p.ok ? () => _save(p) : null,
            icon: const Icon(Icons.flag),
            label: Text(existing == null ? 'Enregistrer le plan' : 'Mettre à jour le plan'),
          ),
          const SizedBox(height: 8),
          const Text('Simulation : hypothèse d’achat au dernier cours publié, pas au prix limite. Aucun ordre transmis.'),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: p.ok && last > 0 ? () => showOrderDialog(context, symbol: widget.symbol) : null,
                icon: const Icon(Icons.science_outlined),
                label: const Text('Simuler l\'achat'),
              ),
              OutlinedButton.icon(
                onPressed: p.ok ? () => showTxDialog(context, symbol: widget.symbol, price: p.entry) : null,
                icon: const Icon(Icons.receipt_long_outlined),
                label: const Text('J\'ai acheté'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Note extends StatelessWidget {
  final String text;
  final IconData icon;
  final Color color;
  const _Note(this.text, this.icon, this.color);
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 6),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 18, color: color),
        const SizedBox(width: 8),
        Expanded(
          child: Text(text, style: TextStyle(color: color)),
        ),
      ],
    ),
  );
}
