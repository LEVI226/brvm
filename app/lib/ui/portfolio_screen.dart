import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../ai/committee.dart';
import '../ai/llm.dart';
import '../analysis/discipline.dart';
import '../data/social.dart';
import '../portfolio/portfolio.dart';
import '../state.dart';
import 'ai_screen.dart';
import 'social_screen.dart' show cachedSocial;
import 'fmt.dart';
import 'theme.dart';
import 'stock_screen.dart';

/// Ordre simulé au dernier cours (portefeuille virtuel), avec plan de trade
/// et checklist « Market Wizards » à l'achat.
Future<void> showOrderDialog(BuildContext context, {String? symbol, bool buy = true}) async {
  final store = PortfolioStore.virtual;
  final symbols = (MarketStore.instance.market?.quotes.map((q) => q.symbol).toList() ?? [])..sort();
  String sym = symbol ?? (symbols.isNotEmpty ? symbols.first : '');
  final qty = TextEditingController(text: '10');
  double? lastPrice() {
    final p = MarketStore.instance.market?.bySymbol(sym)?.close;
    return p != null && p.isFinite && p > 0 ? p : null;
  }

  final stop = TextEditingController();
  final target = TextEditingController();
  void resetPrices() {
    final p = lastPrice();
    stop.text = p == null ? '' : (p * .93).toStringAsFixed(0);
    target.text = p == null ? '' : (p * 1.15).toStringAsFixed(0);
  }

  resetPrices();
  final thesis = TextEditingController();
  bool assume = false;
  String? err;
  double? pv(TextEditingController c) => double.tryParse(c.text.replaceAll(' ', '').replaceAll(',', '.'));
  await showDialog(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, set) {
        final px = lastPrice();
        final input = double.tryParse(qty.text.replaceAll(' ', ''));
        final q = input != null && input.isFinite && input > 0 && (input * (px ?? 1)).isFinite ? input : 0.0;
        final amount = px == null ? null : q * px;
        final fees = amount == null ? null : amount * (store.feePct / 100);
        final s = store.summary();
        final capital = s.totalValue(_valuationPrices());
        final quote = MarketStore.instance.market?.bySymbol(sym);
        final vol = quote?.volume ?? double.infinity;
        final liq = quote == null
            ? null
            : vol <= 0
            ? 'Aucun titre $sym échangé à la dernière séance : un ordre réel risquerait de ne pas être exécuté.'
            : q > vol
            ? 'Seulement ${n0(vol)} titres échangés à la dernière séance : réduis la quantité (max ${n0(vol)}).'
            : q > vol * .2
            ? 'Ta quantité représente ${(q / vol * 100).toStringAsFixed(0)} % du volume de la dernière séance : exécution probablement étalée sur plusieurs jours.'
            : null;
        final wish = PortfolioStore.instance.wishlist.where((w) => w.symbol == sym).firstOrNull;
        final soc = cachedSocial(SocialApi.queryFor(sym, quote?.name));
        final check = px == null
            ? null
            : PreTradeCheck.evaluate(
                entry: px,
                stop: pv(stop),
                target: pv(target),
                amount: q * px,
                capital: capital,
                riskPct: JournalStore.instance.riskPct,
                dayChangePct: quote?.changePct,
                wishTarget: wish?.targetPrice,
                buzz7d: soc?.buzz.$1,
                buzzPrev7d: soc?.buzz.$2,
                hasThesis: thesis.text.trim().length >= 10,
              );
        final sc = check == null
            ? Colors.grey
            : check.score >= 70
            ? Colors.green
            : check.score >= 50
            ? Colors.orange
            : Colors.red;
        return AlertDialog(
          title: const Text('Ordre simulé (argent fictif)'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 10,
              children: [
                SegmentedButton<bool>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(value: true, label: Text('Acheter')),
                    ButtonSegment(value: false, label: Text('Vendre')),
                  ],
                  selected: {buy},
                  onSelectionChanged: (v) => set(() => buy = v.first),
                ),
                DropdownButton<String>(
                  isExpanded: true,
                  value: symbols.contains(sym) ? sym : null,
                  items: [for (final s in symbols) DropdownMenuItem(value: s, child: Text(s))],
                  onChanged: (v) => set(() {
                    sym = v!;
                    resetPrices();
                  }),
                ),
                TextField(
                  key: const ValueKey('qty'),
                  controller: qty,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Quantité'),
                  onChanged: (_) => set(() {}),
                ),
                Wrap(
                  children: [
                    if (buy && px != null)
                      TextButton.icon(
                        icon: const Icon(Icons.auto_fix_high, size: 18),
                        onPressed: () => set(() {
                          final r = PositionSizing.compute(
                            capital: capital,
                            riskPct: JournalStore.instance.riskPct,
                            entry: px,
                            stop: pv(stop) ?? 0,
                            feePct: store.feePct,
                          );
                          final maxCash = (s.cash / (px * (1 + store.feePct / 100))).floor();
                          qty.text = '${r.qty < maxCash ? r.qty : maxCash}';
                        }),
                        label: Text('Taille auto (risque ${JournalStore.instance.riskPct} %)'),
                      ),
                  ],
                ),
                if (buy) ...[
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: stop,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(labelText: 'Stop'),
                          onChanged: (_) => set(() {}),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: target,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(labelText: 'Objectif'),
                          onChanged: (_) => set(() {}),
                        ),
                      ),
                    ],
                  ),
                  TextField(
                    controller: thesis,
                    minLines: 1,
                    maxLines: 3,
                    decoration: const InputDecoration(labelText: 'Ta thèse', hintText: 'Pourquoi ce titre, maintenant ?'),
                    onChanged: (_) => set(() {}),
                  ),
                ],
                const SizedBox(height: 8),
                const Text('Hypothèse de simulation', style: TextStyle(fontWeight: FontWeight.bold)),
                if (px == null)
                  const Text('Cours indisponible : simulation impossible.')
                else ...[
                  Text('Dernier cours publié : ${fcfa(px)} · ${MarketStore.instance.market!.session}'),
                  const Text('Exécution supposée en une fois, sans garantie de prix ni d’exécution. Aucun ordre réel ne sera transmis.'),
                  if (liq != null) Text(liq, style: TextStyle(color: q > vol ? Colors.red : Colors.orange, fontSize: 12)),
                  if (fees != null && fees.isFinite && (amount! + fees).isFinite) ...[
                    Text('Montant : ${fcfa(amount)}'),
                    Text('Frais simulés (${store.feePct.toStringAsFixed(2)} %) : ${fcfa(fees)}'),
                    Text('Total : ${fcfa(buy ? amount + fees : amount - fees)}', style: const TextStyle(fontWeight: FontWeight.bold)),
                  ],
                ],
                Text('Liquidités virtuelles : ${fcfa(s.cash)}'),
                if (!buy) Text('Détenus : ${n0(s.positions[sym]?.qty ?? 0)}'),
                if (buy && check != null) ...[
                  const Divider(),
                  Row(
                    children: [
                      const Expanded(
                        child: Text('Checklist Market Wizards', style: TextStyle(fontWeight: FontWeight.bold)),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '${check.score}/100',
                        style: TextStyle(color: sc, fontWeight: FontWeight.bold),
                      ),
                    ],
                  ),
                  for (final o in check.ok)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      leading: const Icon(Icons.check_circle_outline),
                      title: Text(o, style: const TextStyle(fontSize: 12)),
                    ),
                  for (final o in check.ko)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      leading: const Icon(Icons.info_outline),
                      title: Text(o, style: const TextStyle(fontSize: 12)),
                    ),
                  if (check.score < 50)
                    CheckboxListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      value: assume,
                      onChanged: (v) => set(() => assume = v ?? false),
                      title: const Text('J\'assume ce trade malgré la checklist', style: TextStyle(fontSize: 12)),
                    ),
                ],
                if (err != null) Text(err!, style: const TextStyle(color: Colors.red)),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c), child: const Text('Annuler')),
            FilledButton(
              onPressed:
                  px == null ||
                      check == null ||
                      fees == null ||
                      !fees.isFinite ||
                      !(amount! + fees).isFinite ||
                      q <= 0 ||
                      q > vol ||
                      (buy && check.score < 50 && !assume)
                  ? null
                  : () async {
                      final e = await store.simulateOrder(sym, q, px, buy: buy);
                      if (e != null) {
                        set(() => err = e);
                        return;
                      }
                      if (buy) {
                        await JournalStore.instance.add(
                          TradePlan(
                            id: store.txs.last.id,
                            symbol: sym,
                            date: DateTime.now(),
                            entry: px,
                            stop: pv(stop) ?? 0,
                            target: pv(target) ?? 0,
                            qty: q,
                            thesis: thesis.text.trim(),
                            disciplineScore: check.score,
                            virtual: true,
                          ),
                        );
                      }
                      if (c.mounted) Navigator.pop(c);
                    },
              child: Text(buy ? 'Achat virtuel' : 'Vente virtuelle'),
            ),
          ],
        );
      },
    ),
  );
}

Future<void> showTxDialog(BuildContext context, {String? symbol, double? price, PortfolioStore? store}) async {
  final target = store ?? PortfolioStore.instance;
  var type = symbol == null ? TxType.depot : TxType.achat;
  final sym = TextEditingController(text: symbol ?? '');
  final qty = TextEditingController();
  final px = TextEditingController(text: price?.toStringAsFixed(0) ?? '');
  final fees = TextEditingController(text: '0');
  var date = DateTime.now();
  double? p(TextEditingController c) => double.tryParse(c.text.replaceAll(' ', '').replaceAll(',', '.'));
  final symbols = (MarketStore.instance.market?.quotes.map((q) => q.symbol).toList() ?? [])..sort();

  String? err;
  const hints = {
    TxType.depot: 'Argent versé sur ton compte-titres (SGI).',
    TxType.retrait: 'Argent retiré du compte-titres.',
    TxType.achat: 'Achat d\'actions : quantité × prix + frais de courtage.',
    TxType.vente: 'Vente d\'actions : quantité × prix − frais.',
    TxType.dividende: 'Dividende net encaissé (après IRVM).',
  };

  await showDialog(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, set) {
        final needsSym = type == TxType.achat || type == TxType.vente || type == TxType.dividende;
        final needsQty = type == TxType.achat || type == TxType.vente;
        final needsFees = type != TxType.depot;
        final q = p(qty) ?? 0, pr = p(px) ?? 0, fe = p(fees) ?? 0;
        final total = needsQty ? q * pr + (type == TxType.achat ? fe : -fe) : pr - (needsFees ? fe : 0);
        final cs = Theme.of(c).colorScheme;
        return AlertDialog(
          title: const Text('Nouvelle opération'),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 12,
                children: [
                  DropdownButtonFormField<TxType>(
                    initialValue: type,
                    decoration: const InputDecoration(labelText: 'Type d\'opération'),
                    items: [for (final t in TxType.values) DropdownMenuItem(value: t, child: Text(txLabels[t]!))],
                    onChanged: (v) => set(() {
                      type = v!;
                      err = null;
                    }),
                  ),
                  Text(hints[type]!, style: Theme.of(c).textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
                  if (needsSym)
                    Autocomplete<String>(
                      initialValue: TextEditingValue(text: sym.text),
                      optionsBuilder: (v) => symbols.where((s) => s.startsWith(v.text.toUpperCase())),
                      onSelected: (s) => set(() => sym.text = s),
                      fieldViewBuilder: (c, ctrl, f, _) => TextField(
                        controller: ctrl,
                        focusNode: f,
                        textCapitalization: TextCapitalization.characters,
                        onChanged: (v) => sym.text = v.trim().toUpperCase(),
                        decoration: const InputDecoration(labelText: 'Titre', hintText: 'ex. SNTS'),
                      ),
                    ),
                  if (needsQty)
                    Row(
                      spacing: 10,
                      children: [
                        Expanded(
                          child: TextField(
                            controller: qty,
                            keyboardType: TextInputType.number,
                            onChanged: (_) => set(() {}),
                            decoration: const InputDecoration(labelText: 'Quantité'),
                          ),
                        ),
                        Expanded(
                          child: TextField(
                            controller: px,
                            keyboardType: TextInputType.number,
                            onChanged: (_) => set(() {}),
                            decoration: const InputDecoration(labelText: 'Prix', suffixText: 'F'),
                          ),
                        ),
                      ],
                    )
                  else
                    TextField(
                      controller: px,
                      keyboardType: TextInputType.number,
                      onChanged: (_) => set(() {}),
                      decoration: const InputDecoration(labelText: 'Montant', suffixText: 'FCFA'),
                    ),
                  if (needsFees)
                    TextField(
                      controller: fees,
                      keyboardType: TextInputType.number,
                      onChanged: (_) => set(() {}),
                      decoration: InputDecoration(
                        labelText: type == TxType.dividende ? 'Impôt retenu (IRVM)' : 'Frais',
                        suffixText: 'FCFA',
                        helperText: type == TxType.dividende ? 'Laisse 0 si tu saisis déjà le montant net' : null,
                      ),
                    ),
                  Row(
                    children: [
                      Icon(Icons.event, size: 18, color: cs.onSurfaceVariant),
                      const SizedBox(width: 8),
                      Expanded(child: Text(dmy(date), maxLines: 1, softWrap: false)),
                      TextButton(
                        onPressed: () async {
                          final d = await showDatePicker(
                            context: c,
                            firstDate: DateTime(2000),
                            lastDate: DateTime.now(),
                            initialDate: date,
                          );
                          if (d != null) set(() => date = d);
                        },
                        child: const Text('Modifier'),
                      ),
                    ],
                  ),
                  if (pr > 0)
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: cs.secondaryContainer.withValues(alpha: .5),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              type == TxType.achat ? 'Total débité' : 'Total',
                              style: const TextStyle(fontWeight: FontWeight.w600),
                            ),
                          ),
                          Text(fcfa(total), style: const TextStyle(fontWeight: FontWeight.w800)),
                        ],
                      ),
                    ),
                  if (err != null)
                    Text(
                      err!,
                      style: TextStyle(color: cs.error, fontWeight: FontWeight.w600),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c), child: const Text('Annuler')),
            FilledButton(
              onPressed: () {
                final price = p(px);
                final e = needsSym && sym.text.trim().isEmpty
                    ? 'Choisis un titre.'
                    : needsQty && (p(qty) ?? 0) <= 0
                    ? 'Saisis une quantité.'
                    : price == null || price <= 0
                    ? (needsQty ? 'Saisis le prix unitaire.' : 'Saisis le montant.')
                    : null;
                if (e != null) return set(() => err = e);
                final t = Tx(
                  id: DateTime.now().microsecondsSinceEpoch.toString(),
                  type: type,
                  date: date,
                  symbol: needsSym ? sym.text.trim().toUpperCase() : '',
                  qty: needsQty ? p(qty)! : 0,
                  price: price!,
                  fees: needsFees ? (p(fees) ?? 0) : 0,
                );
                // Intégrité : pas de vente au-delà du détenu, pas de liquidités négatives
                final bad = PortfolioStore.checkTx(target.txs, t);
                if (bad != null) return set(() => err = bad);
                target.addTx(t);
                Navigator.pop(c);
              },
              child: const Text('Enregistrer'),
            ),
          ],
        );
      },
    ),
  );
}

Map<String, double> _valuationPrices() {
  final snapshot = MarketStore.instance.market;
  if (snapshot == null) return {};
  return {
    for (final quote in snapshot.quotes)
      if (snapshot.valuationPrice(quote.symbol) case final price? when price.isFinite && price > 0) quote.symbol: price,
  };
}

class PortfolioScreen extends StatelessWidget {
  final PortfolioStore? storeOverride;
  const PortfolioScreen({super.key, this.storeOverride});

  Future<void> _import(BuildContext context, PortfolioStore store) async {
    try {
      final text = (await Clipboard.getData(Clipboard.kTextPlain))?.text ?? '';
      if (!context.mounted) return;
      final preview = store.previewImport(text);
      final replace = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          scrollable: true,
          title: const Text('Aperçu de l’import'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 6,
            children: [
              Text(
                preview.valid
                    ? 'Remplacer toutes les opérations, les favoris, les alertes et les envies du portefeuille « ${store.label} » ?'
                    : 'Import bloqué. Le portefeuille « ${store.label} » reste inchangé.',
              ),
              for (final e in preview.counts.entries) Text('${e.key} : ${e.value}'),
              Text('Doublons : ${preview.duplicates.length}'),
              for (final issue in preview.duplicates.take(5)) Text('• $issue'),
              Text('Anomalies : ${preview.anomalies.length}'),
              for (final issue in preview.anomalies.take(5)) Text('• $issue'),
              for (final t in preview.transactions.take(5)) Text('${dmy(t.date)} · ${txLabels[t.type]} ${t.symbol} · ${fcfa(t.gross)}'),
              if (preview.transactions.length > 5) Text('… et ${preview.transactions.length - 5} autre(s) opération(s).'),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Annuler')),
            if (preview.valid) FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Remplacer')),
          ],
        ),
      );
      if (replace != true || !context.mounted) return;
      await store.importJson(text);
      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Import réussi')));
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Import impossible. Vérifie la sauvegarde.')));
      }
    }
  }

  Future<void> _resetDialog(BuildContext context, PortfolioStore store) async {
    final cap = TextEditingController(text: '1000000');
    final fee = TextEditingController(text: store.feePct.toString());
    await showDialog(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Portefeuille virtuel'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              TextField(
                controller: cap,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Capital de départ', suffixText: 'FCFA'),
              ),
              TextField(
                controller: fee,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Frais par ordre',
                  suffixText: '%',
                  helperText: 'Courtage SGI + frais BRVM/DC-BR, souvent ~1 %',
                  helperMaxLines: 2,
                ),
              ),
              const Text('Réinitialiser efface toutes les opérations virtuelles.', style: TextStyle(fontSize: 12)),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () {
              final f = double.tryParse(fee.text.replaceAll(',', '.'));
              if (f != null) store.setFeePct(f);
              Navigator.pop(c);
            },
            child: const Text('Frais seulement'),
          ),
          FilledButton(
            onPressed: () {
              final v = double.tryParse(cap.text.replaceAll(' ', ''));
              final f = double.tryParse(fee.text.replaceAll(',', '.'));
              if (f != null) store.setFeePct(f);
              if (v != null && v > 0) store.resetVirtual(v);
              Navigator.pop(c);
            },
            child: const Text('Réinitialiser'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([storeOverride ?? PortfolioStore.instance, MarketStore.instance]),
      builder: (context, _) {
        final store = storeOverride ?? PortfolioStore.instance;
        final virt = store.isVirtual;
        final prices = _valuationPrices();
        final s = store.summary();
        final mv = s.marketValue(prices);
        final open = s.positions.values.where((p) => p.qty > 0).toList()
          ..sort((a, b) => (b.qty * (prices[b.symbol] ?? 0)).compareTo(a.qty * (prices[a.symbol] ?? 0)));
        final covered = s.covered(prices).length;
        final partial = covered < open.length;
        final gain = partial ? null : s.totalGain(prices);
        final roi = gain != null && s.netDeposits > 0 ? gain / s.netDeposits * 100 : null;

        return Scaffold(
          floatingActionButton: virt
              ? FloatingActionButton.extended(
                  onPressed: store.txs.isEmpty ? () => _resetDialog(context, store) : () => showOrderDialog(context),
                  icon: const Icon(Icons.swap_horiz),
                  label: Text(store.txs.isEmpty ? 'Démarrer la simulation' : 'Ordre simulé'),
                )
              : FloatingActionButton.extended(
                  onPressed: () => showTxDialog(context),
                  icon: const Icon(Icons.add),
                  label: const Text('Opération'),
                ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 90),
            children: [
              if (s.issues.isNotEmpty) _IssuesCard(s.issues),
              if (virt)
                Card(
                  color: Colors.amber.withValues(alpha: .15),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 10, 6, 6),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(Icons.science),
                            const SizedBox(width: 10),
                            const Expanded(
                              child: Text('Simulateur : argent fictif, cours réels', style: TextStyle(fontWeight: FontWeight.w600)),
                            ),
                          ],
                        ),
                        Row(
                          children: [
                            const SizedBox(width: 34),
                            Expanded(child: Text('Frais simulés ${store.feePct.toStringAsFixed(2)} % par ordre')),
                            TextButton(onPressed: () => _resetDialog(context, store), child: const Text('Paramètres')),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(partial ? 'Valorisation partielle' : 'Valeur totale (titres + liquidités)'),
                      if (open.isNotEmpty)
                        Text(
                          'Couverture : $covered/${open.length} positions (${(100 * covered / open.length).toStringAsFixed(1).replaceAll('.', ',')} %)',
                        ),
                      if (partial) const Text('Liquidités et titres avec cours fiable uniquement. Performance globale indisponible.'),
                      Text(fcfa(s.totalValue(prices)), style: Theme.of(context).textTheme.headlineSmall),
                      const SizedBox(height: 6),
                      if (gain != null)
                        Text(
                          '${virt ? 'Gain simulé' : 'Gain réel'} ${fcfa(gain, sign: true)}  (${pct(roi)})',
                          style: TextStyle(color: changeColor(gain), fontWeight: FontWeight.w600),
                        ),
                      const Divider(),
                      // Grille 2 colonnes alignées (le Wrap donnait des colonnes en escalier)
                      LayoutBuilder(
                        builder: (context, box) {
                          final w = (box.maxWidth - 12) / 2;
                          final t = Theme.of(context).textTheme;
                          Widget kv(String k, String v) => SizedBox(
                            width: w,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(k, style: t.labelSmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
                                Text(
                                  v,
                                  style: t.bodyMedium?.copyWith(fontWeight: FontWeight.w600, fontFeatures: Brand.tabular),
                                ),
                              ],
                            ),
                          );
                          return Wrap(
                            spacing: 12,
                            runSpacing: 10,
                            children: [
                              kv('Apports nets', fcfa(s.netDeposits)),
                              kv(partial ? 'Titres couverts' : 'Titres', fcfa(partial && covered == 0 ? null : mv)),
                              kv('Liquidités', fcfa(s.cash)),
                              kv('+/- latentes', fcfa(partial ? null : s.unrealized(prices), sign: true)),
                              kv('+/- réalisées', fcfa(s.realized, sign: true)),
                              kv('Dividendes', fcfa(s.dividends)),
                              kv('Frais payés', fcfa(s.fees)),
                            ],
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.tonalIcon(
                      icon: const Icon(Icons.groups),
                      label: const Text('Revue IA', maxLines: 1, overflow: TextOverflow.ellipsis),
                      onPressed: open.isEmpty || LlmConfig.instance.ready.isEmpty
                          ? null
                          : () {
                              final ctx = MarketStore.instance.market != null ? marketContext(MarketStore.instance.market!) : '';
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => CommitteeScreen(
                                    title: store == PortfolioStore.virtual ? 'Portefeuille virtuel' : 'Portefeuille réel',
                                    store: store,
                                    context: ctx,
                                    question:
                                        'Évalue ce portefeuille : diversification, risques, positions à renforcer/alléger, '
                                        'et propose 3 idées d\'arbitrage concrètes sur la cote BRVM.',
                                  ),
                                ),
                              );
                            },
                    ),
                  ),
                  PopupMenuButton<String>(
                    onSelected: (v) async {
                      if (v == 'export') {
                        await Clipboard.setData(ClipboardData(text: store.exportJson()));
                        if (context.mounted) {
                          ScaffoldMessenger.of(context)
                              .showSnackBar(const SnackBar(content: Text('Sauvegarde JSON copiée dans le presse-papiers')));
                        }
                      } else {
                        await _import(context, store);
                      }
                    },
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'export', child: Text('Exporter (copier JSON)')),
                      PopupMenuItem(value: 'import', child: Text('Importer (coller JSON)')),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text('Positions', style: Theme.of(context).textTheme.titleMedium),
              if (open.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: Text(
                    virt
                        ? 'Touche « Démarrer la simulation » pour te donner un capital fictif, puis passe des ordres simulés. '
                              'Appui long sur une position pour la vendre.'
                        : 'Ajoute un dépôt puis un achat avec le bouton « Opération ».',
                  ),
                ),
              for (final p in open)
                Builder(
                  builder: (context) {
                    final px = prices[p.symbol];
                    final pl = px == null ? null : (px - p.pru) * p.qty;
                    return ListTile(
                      title: Text('${p.symbol} · ${n0(p.qty)} titres'),
                      subtitle: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('PRU ${n0(p.pru)}${p.dividends > 0 ? ' · div. ${n0(p.dividends)}' : ''}'),
                          if (px == null)
                            const Text('Cours indisponible · non valorisé')
                          else ...[
                            Text(
                              'Cours ${n0(px)} · ${fcfa(p.qty * px)}${!partial && mv > 0 ? ' · poids ${(p.qty * px / mv * 100).toStringAsFixed(1)} %' : ''}',
                            ),
                            Text(
                              '${fcfa(pl, sign: true)} (${pct(p.pru > 0 ? (px / p.pru - 1) * 100 : null)})',
                              style: TextStyle(color: changeColor(pl)),
                            ),
                          ],
                        ],
                      ),
                      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => StockScreen(symbol: p.symbol))),
                      onLongPress: virt ? () => showOrderDialog(context, symbol: p.symbol, buy: false) : null,
                    );
                  },
                ),
              if (store.alerts.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text('Alertes de prix', style: Theme.of(context).textTheme.titleMedium),
                for (final a in store.alerts)
                  ListTile(
                    dense: true,
                    leading: const Icon(Icons.notifications),
                    title: Text('${a.symbol} ${a.above ? '≥' : '≤'} ${n0(a.price)} FCFA'),
                    subtitle: Text('Cours actuel ${n0(prices[a.symbol])}'),
                    trailing: IconButton(icon: const Icon(Icons.delete_outline), onPressed: () => store.removeAlert(a)),
                  ),
              ],
              const SizedBox(height: 10),
              Text('Historique des opérations (${store.txs.length})', style: Theme.of(context).textTheme.titleMedium),
              for (final t in store.txs.reversed)
                Dismissible(
                  key: ValueKey(t.id),
                  direction: DismissDirection.endToStart,
                  background: Container(
                    color: Colors.red,
                    alignment: Alignment.centerRight,
                    padding: const EdgeInsets.only(right: 16),
                    child: const Icon(Icons.delete, color: Colors.white),
                  ),
                  onDismissed: (_) => store.removeTx(t.id),
                  child: ListTile(
                    dense: true,
                    title: Text('${txLabels[t.type]} ${t.symbol} ${t.qty > 0 ? '${n0(t.qty)} × ${n0(t.price)}' : ''}'),
                    subtitle: Text('${dmy(t.date)}${t.fees > 0 ? ' · frais ${n0(t.fees)}' : ''}'),
                    trailing: Text(fcfa(t.gross)),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// Bandeau des incohérences de l'historique (saisies anciennes ou import).
class _IssuesCard extends StatelessWidget {
  final List<TxIssue> issues;
  const _IssuesCard(this.issues);
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Card(
      color: cs.errorContainer,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 8,
          children: [
            Row(
              children: [
                Icon(Icons.warning_amber_rounded, color: cs.onErrorContainer),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '${issues.length} incohérence${issues.length > 1 ? 's' : ''} : les chiffres ci-dessous en tiennent compte',
                    style: TextStyle(fontWeight: FontWeight.w700, color: cs.onErrorContainer),
                  ),
                ),
              ],
            ),
            for (final i in issues.take(5)) Text('• ${i.message}', style: TextStyle(color: cs.onErrorContainer)),
            if (issues.length > 5) Text('… et ${issues.length - 5} autre(s).', style: TextStyle(color: cs.onErrorContainer)),
          ],
        ),
      ),
    );
  }
}
