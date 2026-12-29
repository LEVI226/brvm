import 'package:flutter/material.dart';

import '../portfolio/portfolio.dart';
import '../state.dart';
import 'fmt.dart';
import 'buy_plan_screen.dart';
import 'stock_screen.dart';

/// Watchlist (titres suivis), Wishlist (titres à acheter avec prix cible),
/// alertes de prix.
class WatchScreen extends StatelessWidget {
  const WatchScreen({super.key});

  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: 3,
    child: Column(
      children: [
        const TabBar(
          isScrollable: true,
          tabAlignment: TabAlignment.start,
          tabs: [
            Tab(text: 'Favoris'),
            Tab(text: 'Plans'),
            Tab(text: 'Alertes'),
          ],
        ),
        Expanded(
          child: ListenableBuilder(
            listenable: Listenable.merge([PortfolioStore.instance, MarketStore.instance]),
            builder: (context, _) => const TabBarView(children: [_Watch(), _Wish(), _Alerts()]),
          ),
        ),
      ],
    ),
  );
}

Future<String?> pickSymbol(BuildContext context, {List<String> exclude = const []}) async {
  final quotes = [...?MarketStore.instance.market?.quotes]..sort((a, b) => a.symbol.compareTo(b.symbol));
  String q = '';
  return showDialog<String>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, set) {
        final list = quotes
            .where((e) => !exclude.contains(e.symbol))
            .where((e) => q.isEmpty || e.symbol.contains(q.toUpperCase()) || e.name.toLowerCase().contains(q.toLowerCase()))
            .toList();
        return AlertDialog(
          title: const Text('Choisir un titre'),
          content: SizedBox(
            width: 400,
            height: 460,
            child: Column(
              children: [
                TextField(
                  autofocus: true,
                  decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Symbole ou nom'),
                  onChanged: (v) => set(() => q = v),
                ),
                Expanded(
                  child: ListView(
                    children: [
                      for (final e in list)
                        ListTile(
                          dense: true,
                          title: Text(e.symbol),
                          subtitle: Text(e.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                          trailing: Text(n0(e.close)),
                          onTap: () => Navigator.pop(c, e.symbol),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}

class _Watch extends StatelessWidget {
  const _Watch();
  @override
  Widget build(BuildContext context) {
    final st = MarketStore.instance;
    final store = PortfolioStore.instance;
    final det = {for (final d in st.nextDetachments) d.symbol: d};
    final items = store.watchlist.map((s) => (s, st.market?.bySymbol(s))).toList();
    final up = items.where((e) => (e.$2?.changePct ?? 0) > 0).length;
    final down = items.where((e) => (e.$2?.changePct ?? 0) < 0).length;
    final avg = items.isEmpty ? null : items.map((e) => e.$2?.changePct ?? 0).reduce((a, b) => a + b) / items.length;
    return Scaffold(
      floatingActionButton: FloatingActionButton(
        heroTag: 'addwatch',
        onPressed: () async {
          final s = await pickSymbol(context, exclude: store.watchlist);
          if (s != null) store.toggleWatch(s);
        },
        child: const Icon(Icons.add),
      ),
      body: items.isEmpty
          ? const Center(
              child: Padding(padding: EdgeInsets.all(24), child: Text('Ajoute des titres avec + ou l\'étoile ★ dans Marché.')),
            )
          : ListView(
              padding: const EdgeInsets.only(bottom: 80),
              children: [
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text('${items.length} titres · $up ▲ $down ▼ · variation moyenne ${pct(avg)}'),
                ),
                for (final (s, q) in items)
                  Dismissible(
                    key: ValueKey('w$s'),
                    onDismissed: (_) => store.toggleWatch(s),
                    background: Container(color: Colors.red),
                    child: ListTile(
                      title: Text(s, style: const TextStyle(fontWeight: FontWeight.bold)),
                      subtitle: Text(
                        [
                          q?.name ?? '',
                          if (det[s] != null)
                            'Détachement ${det[s]!.exDate == null ? 'à préciser' : dmy(det[s]!.exDate)} · ${n0(det[s]!.amount)} FCFA',
                        ].join('\n'),
                      ),
                      isThreeLine: det[s] != null,
                      trailing: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(n0(q?.close), style: const TextStyle(fontWeight: FontWeight.w600)),
                          Text(pct(q?.changePct), style: TextStyle(color: changeColor(q?.changePct))),
                        ],
                      ),
                      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => StockScreen(symbol: s))),
                    ),
                  ),
              ],
            ),
    );
  }
}

Future<void> showWishDialog(BuildContext context, String symbol, {WishItem? existing}) async {
  final px = MarketStore.instance.prices[symbol];
  final target = TextEditingController(text: (existing?.targetPrice ?? (px != null ? px * .95 : 0)).toStringAsFixed(0));
  final budget = TextEditingController(text: (existing?.budget ?? 100000).toStringAsFixed(0));
  final note = TextEditingController(text: existing?.note ?? '');
  var prio = existing?.priority ?? 2;
  double? p(TextEditingController c) => double.tryParse(c.text.replaceAll(' ', '').replaceAll(',', '.'));
  await showDialog(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => AlertDialog(
        title: Text('Wishlist · $symbol'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 12,
            children: [
              Text('Cours actuel : ${n0(px)} FCFA'),
              TextField(
                controller: target,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Prix d\'achat cible (FCFA)'),
              ),
              TextField(
                controller: budget,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Budget prévu (FCFA)'),
              ),
              const SizedBox(height: 8),
              SegmentedButton<int>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: 1, label: Text('Haute')),
                  ButtonSegment(value: 2, label: Text('Moy.')),
                  ButtonSegment(value: 3, label: Text('Basse')),
                ],
                selected: {prio},
                onSelectionChanged: (v) => set(() => prio = v.first),
              ),
              TextField(
                controller: note,
                maxLines: 2,
                decoration: const InputDecoration(labelText: 'Pourquoi ce titre ? (thèse)'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Annuler')),
          FilledButton(
            onPressed: () {
              final t = p(target), b = p(budget);
              if (t == null || b == null) return;
              PortfolioStore.instance.saveWish(WishItem(symbol, t, b, priority: prio, note: note.text, added: existing?.added));
              Navigator.pop(c);
            },
            child: const Text('Enregistrer'),
          ),
        ],
      ),
    ),
  );
}

class _Wish extends StatelessWidget {
  const _Wish();
  @override
  Widget build(BuildContext context) {
    final st = MarketStore.instance;
    final store = PortfolioStore.instance;
    final items = [...store.wishlist]
      ..sort((a, b) {
        final pa = st.prices[a.symbol], pb = st.prices[b.symbol];
        final da = pa == null ? 999 : (pa / a.targetPrice - 1), db = pb == null ? 999 : (pb / b.targetPrice - 1);
        return a.priority != b.priority ? a.priority.compareTo(b.priority) : da.compareTo(db);
      });
    final total = items.fold(0.0, (s, w) => s + w.budget);
    final inZone = items.where((w) => (st.prices[w.symbol] ?? double.infinity) <= w.targetPrice).length;
    return Scaffold(
      floatingActionButton: FloatingActionButton(
        heroTag: 'addwish',
        onPressed: () async {
          final s = await pickSymbol(context, exclude: store.wishlist.map((e) => e.symbol).toList());
          if (s != null && context.mounted) showWishDialog(context, s);
        },
        child: const Icon(Icons.add),
      ),
      body: items.isEmpty
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'Vos scénarios d’achat : titres, prix cibles et budgets. '
                  'Un seuil atteint au dernier cours ne garantit pas une exécution.',
                  textAlign: TextAlign.center,
                ),
              ),
            )
          : ListView(
              padding: const EdgeInsets.only(bottom: 80),
              children: [
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text('${items.length} titres · budget total ${fcfa(total)} · $inZone seuils atteints au dernier cours'),
                ),
                for (final w in items)
                  Builder(
                    builder: (context) {
                      final px = st.prices[w.symbol];
                      final gap = px == null ? null : (px / w.targetPrice - 1) * 100;
                      final ok = gap != null && gap <= 0;
                      final qty = px == null || px == 0 ? 0 : (w.budget / (px * 1.01)).floor();
                      final alertOn = store.alerts.any((a) => a.symbol == w.symbol && !a.above && (a.price - w.targetPrice).abs() < .5);
                      final plan = [
                        if (w.stop != null) 'stop ${n0(w.stop)}',
                        if (w.objective != null) 'objectif ${n0(w.objective)}',
                      ].join(' · ');
                      return Card(
                        child: ListTile(
                          title: Wrap(
                            spacing: 8,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(w.symbol, style: const TextStyle(fontWeight: FontWeight.bold)),
                              Text(
                                'Priorité ${switch (w.priority) {
                                  1 => 'haute',
                                  2 => 'moyenne',
                                  _ => 'basse',
                                }}',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                              if (ok) const Text('Seuil atteint'),
                            ],
                          ),
                          subtitle: Text(
                            'Cible ${n0(w.targetPrice)} · cours ${n0(px)} · écart ${pct(gap, d: 1)}\n'
                            'Budget ${fcfa(w.budget)} ≈ $qty titres (frais hypothétiques 1 %)${plan.isEmpty ? '' : ' · $plan'}\n'
                            'Exécution non vérifiable au dernier cours.\n'
                            '${alertOn ? 'Alerte configurée à ${n0(w.targetPrice)}' : 'Pas d\'alerte sur cette cible'}'
                            '${w.note.isNotEmpty ? '\n${w.note}' : ''}',
                          ),
                          isThreeLine: true,
                          trailing: PopupMenuButton<String>(
                            onSelected: (v) {
                              if (v == 'plan') {
                                Navigator.push(context, MaterialPageRoute(builder: (_) => BuyPlanScreen(symbol: w.symbol)));
                              }
                              if (v == 'edit') showWishDialog(context, w.symbol, existing: w);
                              if (v == 'del') store.removeWish(w.symbol);
                              if (v == 'alert') store.addAlert(Alert(w.symbol, w.targetPrice, false));
                              if (v == 'open') Navigator.push(context, MaterialPageRoute(builder: (_) => StockScreen(symbol: w.symbol)));
                            },
                            itemBuilder: (_) => [
                              const PopupMenuItem(value: 'plan', child: Text('Plan d\'achat (stop, objectif, risque)')),
                              const PopupMenuItem(value: 'open', child: Text('Ouvrir la fiche')),
                              const PopupMenuItem(value: 'edit', child: Text('Modifier')),
                              if (!alertOn) const PopupMenuItem(value: 'alert', child: Text('Créer une alerte au prix cible')),
                              const PopupMenuItem(value: 'del', child: Text('Retirer')),
                            ],
                          ),
                          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => StockScreen(symbol: w.symbol))),
                        ),
                      );
                    },
                  ),
              ],
            ),
    );
  }
}

class _Alerts extends StatelessWidget {
  const _Alerts();
  @override
  Widget build(BuildContext context) {
    final store = PortfolioStore.instance;
    final prices = MarketStore.instance.prices;
    if (store.alerts.isEmpty) {
      return const Center(
        child: Padding(padding: EdgeInsets.all(24), child: Text('Crée une alerte depuis une fiche titre (icône 🔔) ou la wishlist.')),
      );
    }
    return ListView(
      children: [
        for (final a in store.alerts)
          Builder(
            builder: (context) {
              final px = prices[a.symbol];
              final hit = px != null && (a.above ? px >= a.price : px <= a.price);
              return ListTile(
                leading: Icon(hit ? Icons.notifications_active : Icons.notifications_none, color: hit ? Colors.orange : null),
                title: Text('${a.symbol} ${a.above ? '≥' : '≤'} ${n0(a.price)} FCFA'),
                subtitle: Text('Cours ${n0(px)}${hit ? ' — DÉCLENCHÉE' : ''}'),
                trailing: IconButton(icon: const Icon(Icons.delete_outline), onPressed: () => store.removeAlert(a)),
              );
            },
          ),
      ],
    );
  }
}
