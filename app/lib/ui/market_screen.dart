import 'package:flutter/material.dart';

import '../data/models.dart';
import '../portfolio/portfolio.dart';
import '../state.dart';
import 'fmt.dart';
import 'stock_screen.dart';
import 'theme.dart';
import 'widgets.dart';

enum SortBy { symbol, change, volume, value }

/// Ouvre une fiche titre ; en mode tablette, [onSelect] l'affiche dans le
/// panneau de droite au lieu de pousser une page.
typedef SelectSymbol = void Function(String symbol);

class MarketScreen extends StatefulWidget {
  final SelectSymbol? onSelect;
  final String? selected;
  const MarketScreen({super.key, this.onSelect, this.selected});
  @override
  State<MarketScreen> createState() => _MarketScreenState();
}

class _MarketScreenState extends State<MarketScreen> {
  final search = TextEditingController();
  String sector = '';
  bool onlyWatch = false;
  SortBy sort = SortBy.change;

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  void _open(String s) =>
      widget.onSelect != null ? widget.onSelect!(s) : Navigator.push(context, MaterialPageRoute(builder: (_) => StockScreen(symbol: s)));

  static const _sortLabels = {SortBy.change: 'Variation', SortBy.value: 'Valeur échangée', SortBy.volume: 'Volume', SortBy.symbol: 'A → Z'};

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([MarketStore.instance, PortfolioStore.instance, search]),
      builder: (context, _) {
        final st = MarketStore.instance;
        final m = st.market;
        final query = search.text;
        final wl = PortfolioStore.instance.watchlist;
        final alerts = [
          ...PortfolioStore.instance.triggeredAlerts(st.prices),
          for (final w in PortfolioStore.instance.wishlist)
            if ((st.prices[w.symbol] ?? double.infinity) <= w.targetPrice)
              'Wishlist : ${w.symbol} à ${n0(st.prices[w.symbol])} ≤ cible ${n0(w.targetPrice)}',
        ];
        final positions = PortfolioStore.instance.summary().positions;
        final dets = st.nextDetachments
            .where(
              (d) =>
                  (wl.contains(d.symbol) || positions.containsKey(d.symbol)) &&
                  (d.exDate == null || d.exDate!.difference(DateTime.now()).inDays <= 21),
            )
            .toList();
        var list = [...?m?.quotes];
        if (query.isNotEmpty) {
          final q = query.toLowerCase();
          list = list.where((e) => e.symbol.toLowerCase().contains(q) || e.name.toLowerCase().contains(q)).toList();
        }
        if (sector.isNotEmpty) list = list.where((e) => e.sector == sector).toList();
        if (onlyWatch) list = list.where((e) => wl.contains(e.symbol)).toList();
        switch (sort) {
          case SortBy.symbol:
            list.sort((a, b) => a.symbol.compareTo(b.symbol));
          case SortBy.change:
            list.sort((a, b) => b.changePct.compareTo(a.changePct));
          case SortBy.volume:
            list.sort((a, b) => b.volume.compareTo(a.volume));
          case SortBy.value:
            list.sort((a, b) => (b.volume * b.close).compareTo(a.volume * a.close));
        }
        final sectors = {...?m?.quotes.map((e) => e.sector).where((s) => s.isNotEmpty)}.toList()..sort();

        return RefreshIndicator(
          onRefresh: st.refresh,
          child: CustomScrollView(
            slivers: [
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      AnimatedSwitcher(
                        duration: motion(context, 200),
                        child: st.loading ? const LinearProgressIndicator(minHeight: 2) : const SizedBox(height: 2),
                      ),
                      if (st.error != null)
                        _Banner(
                          icon: st.offline ? Icons.cloud_off : Icons.error_outline,
                          color: Theme.of(context).colorScheme.error,
                          text: friendlyError(st.error!, offline: st.offline),
                          detail: st.error,
                        ),
                      for (final d in dets)
                        _Banner(
                          icon: Icons.payments,
                          color: Brand.up,
                          text:
                              '${d.symbol} détache ${n0(d.amount)} FCFA ${d.exDate == null ? '(date à préciser)' : 'le ${dmy(d.exDate)}'}',
                          onTap: () => _open(d.symbol),
                        ),
                      for (final a in alerts) _Banner(icon: Icons.notifications_active, color: Colors.amber.shade800, text: a),
                      if (m != null) _MarketHero(m, st.indexHistory),
                      const SizedBox(height: 10),
                      TextField(
                        controller: search,
                        decoration: InputDecoration(
                          prefixIcon: const Icon(Icons.search),
                          hintText: 'Symbole ou nom',
                          suffixIcon: query.isEmpty
                              ? null
                              : IconButton(tooltip: 'Effacer', icon: const Icon(Icons.close), onPressed: search.clear),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          FilterChip(
                            avatar: Icon(onlyWatch ? Icons.star : Icons.star_border, size: 18, color: Colors.amber.shade700),
                            label: Text('Favoris (${wl.length})'),
                            selected: onlyWatch,
                            showCheckmark: false,
                            onSelected: (v) => setState(() => onlyWatch = v),
                          ),
                          _MenuChip<String>(
                            icon: Icons.category_outlined,
                            label: sector.isEmpty ? 'Secteur' : sector,
                            active: sector.isNotEmpty,
                            values: {'': 'Tous les secteurs', for (final s in sectors) s: s},
                            onSelected: (v) => setState(() => sector = v),
                          ),
                          _MenuChip<SortBy>(
                            icon: Icons.sort,
                            label: _sortLabels[sort]!,
                            active: true,
                            values: _sortLabels,
                            onSelected: (v) => setState(() => sort = v),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                    ],
                  ),
                ),
              ),
              if (m == null && st.loading) const SliverToBoxAdapter(child: Skeleton()),
              if (m == null && !st.loading)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: EmptyState(
                    icon: Icons.cloud_off,
                    title: 'Aucune donnée de marché',
                    subtitle: 'Vérifie ta connexion puis réessaie.',
                    action: FilledButton.icon(onPressed: st.refresh, icon: const Icon(Icons.refresh), label: const Text('Réessayer')),
                  ),
                ),
              if (m != null && m.quotes.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: EmptyState(
                    icon: Icons.event_busy,
                    title: 'Aucune cotation publiée',
                    subtitle: 'La BRVM n’a pas encore publié de cours pour cette séance.',
                    action: OutlinedButton.icon(onPressed: st.refresh, icon: const Icon(Icons.refresh), label: const Text('Actualiser')),
                  ),
                )
              else if (m != null && list.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: EmptyState(
                    icon: Icons.search_off,
                    title: 'Aucun titre ne correspond',
                    subtitle: 'Modifie la recherche ou les filtres.',
                    action: TextButton(
                      onPressed: () {
                        search.clear();
                        setState(() {
                          sector = '';
                          onlyWatch = false;
                        });
                      },
                      child: const Text('Tout afficher'),
                    ),
                  ),
                ),
              SliverList.builder(
                itemCount: list.length,
                itemBuilder: (c, i) =>
                    _QuoteTile(list[i], wl.contains(list[i].symbol), selected: widget.selected == list[i].symbol, onTap: _open),
              ),
              const SliverToBoxAdapter(child: SizedBox(height: 24)),
            ],
          ),
        );
      },
    );
  }
}

class _Banner extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String text;
  final VoidCallback? onTap;
  final String? detail;
  const _Banner({required this.icon, required this.color, required this.text, this.onTap, this.detail});
  @override
  Widget build(BuildContext context) => Card(
    color: color.withValues(alpha: .10),
    child: ListTile(
      dense: true,
      leading: Icon(icon, color: color),
      title: Text(text, maxLines: 3, overflow: TextOverflow.ellipsis),
      trailing: onTap == null && detail == null ? null : Icon(detail != null ? Icons.info_outline : Icons.chevron_right),
      onTap:
          onTap ??
          (detail == null
              ? null
              : () => showDialog<void>(
                  context: context,
                  builder: (c) => AlertDialog(
                    title: const Text('Détail technique'),
                    content: SelectableText(detail!),
                    actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Fermer'))],
                  ),
                )),
    ),
  );
}

/// Traduit une exception brute en phrase compréhensible.
String friendlyError(String e, {bool offline = false}) {
  final l = e.toLowerCase();
  final head = offline ? 'Hors-ligne : cours de la dernière séance en cache. ' : '';
  if (l.contains('host lookup') || l.contains('socketexception') || l.contains('network is unreachable')) {
    return '${head}Pas de connexion internet.';
  }
  if (l.contains('timeout') || l.contains('timed out')) return '${head}Le site de la BRVM met trop de temps à répondre.';
  if (RegExp(r'http (4|5)\d\d').hasMatch(l)) return '${head}Le site source a refusé la requête. Réessaie plus tard.';
  return '${head}Mise à jour impossible pour le moment.';
}

class _MenuChip<T> extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool active;
  final Map<T, String> values;
  final ValueChanged<T> onSelected;
  const _MenuChip({required this.icon, required this.label, required this.active, required this.values, required this.onSelected});
  @override
  Widget build(BuildContext context) => PopupMenuButton<T>(
    tooltip: label,
    onSelected: onSelected,
    itemBuilder: (_) => [for (final e in values.entries) PopupMenuItem(value: e.key, child: Text(e.value))],
    child: Chip(
      avatar: Icon(icon, size: 18),
      label: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(child: Text(label, overflow: TextOverflow.ellipsis)),
          const Icon(Icons.arrow_drop_down, size: 18),
        ],
      ),
      backgroundColor: active ? Theme.of(context).colorScheme.secondaryContainer : null,
    ),
  );
}

/// En-tête : BRVM Composite en grand + mini-graphe 3 mois + largeur du marché.
class _MarketHero extends StatelessWidget {
  final MarketSnapshot m;
  final List<Candle> hist;
  const _MarketHero(this.m, this.hist);
  @override
  Widget build(BuildContext context) {
    final c = m.indices.where((i) => i.name == 'BRVM-C').firstOrNull;
    final others = m.indices.where((i) => i.name != 'BRVM-C').toList();
    final up = m.quotes.where((q) => q.changePct > 0).length;
    final down = m.quotes.where((q) => q.changePct < 0).length;
    final flat = m.quotes.length - up - down;
    final perf3m = hist.length > 1 ? (hist.last.close / hist.first.close - 1) * 100 : null;
    // Écran étroit ou grande police : bandeau compact (l'audit : il mangeait la liste des titres)
    final compact = MediaQuery.sizeOf(context).width / MediaQuery.textScalerOf(context).scale(1) < 340;
    return Semantics(
      container: true,
      label: 'BRVM Composite ${c?.value.toStringAsFixed(2)}, variation ${pct(c?.changePct)}',
      child: Container(
        margin: const EdgeInsets.only(top: 6),
        decoration: BoxDecoration(gradient: Brand.heroGradient, borderRadius: BorderRadius.circular(20)),
        padding: compact ? const EdgeInsets.fromLTRB(14, 10, 14, 10) : const EdgeInsets.fromLTRB(16, 14, 16, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(m.closed ? Icons.nightlight_round : Icons.circle, size: 10, color: m.closed ? Colors.white70 : Brand.gold),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    '${m.closed ? 'Fermée' : 'Ouverte'} · cours du ${lastSession(hist, m)} · màj ${m.fetchedAt.hour.toString().padLeft(2, '0')}:${m.fetchedAt.minute.toString().padLeft(2, '0')}',
                    style: const TextStyle(color: Colors.white70, fontSize: 12),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'BRVM Composite',
                        style: TextStyle(color: Colors.white70, fontWeight: FontWeight.w600),
                      ),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: c == null
                            ? const Text(
                                '—',
                                style: TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.w800),
                              )
                            : AnimatedPrice(
                                c.value,
                                format: n2,
                                style: TextStyle(color: Colors.white, fontSize: compact ? 26 : 34, fontWeight: FontWeight.w800),
                              ),
                      ),
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          _HeroPill(pct(c?.changePct), c?.changePct),
                          if (perf3m != null)
                            Text('3 mois ${pct(perf3m, d: 1)}', style: const TextStyle(color: Colors.white70, fontSize: 12)),
                        ],
                      ),
                    ],
                  ),
                ),
                if (hist.length > 5 && !compact)
                  Flexible(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 130),
                      child: SizedBox(
                        height: 60,
                        width: double.infinity,
                        child: ExcludeSemantics(child: Sparkline(hist.map((e) => e.close).toList(), color: Brand.gold, strokeWidth: 2.4)),
                      ),
                    ),
                  ),
              ],
            ),
            SizedBox(height: compact ? 8 : 12),
            if (compact)
              // une seule ligne défilante au lieu de 4 blocs empilés
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(spacing: 16, children: [for (final i in others) _HeroStat(i.name, pct(i.changePct))]),
              )
            else
              Wrap(
                spacing: 18,
                runSpacing: 6,
                children: [
                  for (final i in others) _HeroStat(i.name, '${n2(i.value)}  ${pct(i.changePct)}'),
                  _HeroStat('Échangé', bigF(m.tradedValue)),
                  _HeroStat('Capitalisation', bigF(m.equityCap)),
                ],
              ),
            SizedBox(height: compact ? 6 : 10),
            BreadthBar(up, flat, down),
            const SizedBox(height: 4),
            Text(
              compact ? '↑$up · =$flat · ↓$down' : '$up hausses · $flat stables · $down baisses',
              style: const TextStyle(color: Colors.white70, fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }
}

class _HeroPill extends StatelessWidget {
  final String t;
  final double? v;
  const _HeroPill(this.t, this.v);
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
    decoration: BoxDecoration(
      color:
          (v == null || v == 0
                  ? Colors.white24
                  : v! > 0
                  ? Brand.up
                  : Brand.down)
              .withValues(alpha: .9),
      borderRadius: BorderRadius.circular(8),
    ),
    child: Text(
      t,
      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontFeatures: Brand.tabular),
    ),
  );
}

class _HeroStat extends StatelessWidget {
  final String k, v;
  const _HeroStat(this.k, this.v);
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(k, style: const TextStyle(color: Colors.white60, fontSize: 11)),
      Text(
        v,
        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontFeatures: Brand.tabular),
      ),
    ],
  );
}

class _QuoteTile extends StatelessWidget {
  final Quote q;
  final bool fav;
  final bool selected;
  final SelectSymbol onTap;
  const _QuoteTile(this.q, this.fav, {required this.onTap, this.selected = false});
  @override
  Widget build(BuildContext context) => Semantics(
    label: '${q.symbol}, ${q.name}, ${n0(q.close)} francs CFA, ${q.changePct >= 0 ? 'hausse' : 'baisse'} de ${pct(q.changePct.abs())}',
    child: Material(
      color: selected ? Theme.of(context).colorScheme.secondaryContainer.withValues(alpha: .5) : Colors.transparent,
      child: InkWell(
        onTap: () => onTap(q.symbol),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 12, 6),
          child: Row(
            children: [
              ExcludeSemantics(child: TickerAvatar(q.symbol, q.sector)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            q.symbol,
                            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          tooltip: fav ? 'Retirer des favoris' : 'Ajouter aux favoris',
                          icon: AnimatedSwitcher(
                            duration: const Duration(milliseconds: 250),
                            switchInCurve: Curves.easeOutCubic,
                            transitionBuilder: (c, a) => FadeTransition(
                              opacity: a,
                              child: ScaleTransition(scale: Tween(begin: .6, end: 1.0).animate(a), child: c),
                            ),
                            child: Icon(
                              fav ? Icons.star_rounded : Icons.star_outline_rounded,
                              key: ValueKey(fav),
                              size: 20,
                              color: fav ? Colors.amber.shade600 : Theme.of(context).colorScheme.outline,
                            ),
                          ),
                          onPressed: () => PortfolioStore.instance.toggleWatch(q.symbol),
                        ),
                      ],
                    ),
                    Text(
                      q.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
                    ),
                    Text(
                      '${q.sector.isEmpty ? '' : '${q.sector} · '}Vol ${n0(q.volume)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.outline),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  AnimatedPrice(q.close, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                  const SizedBox(height: 4),
                  ChangePill(q.changePct),
                ],
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

const _jours = ['lun.', 'mar.', 'mer.', 'jeu.', 'ven.', 'sam.', 'dim.'];

/// Date de la dernière séance réellement cotée (dernier point de l'historique
/// BRVM-C), pas l'heure de consultation : le dimanche on lit « ven. 27/11 ».
String lastSession(List<Candle> hist, MarketSnapshot m) {
  var d = hist.isEmpty ? null : hist.last.date;
  if (d == null) {
    // Historique pas encore chargé : dernier jour ouvré, jamais l'heure de consultation
    // (le dimanche, brvm.org renvoie la date du jour, qui n'est pas une séance).
    d = m.fetchedAt;
    while (d!.weekday > 5) {
      d = d.subtract(const Duration(days: 1));
    }
  }
  return '${_jours[d.weekday - 1]} ${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}';
}
