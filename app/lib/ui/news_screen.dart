import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../analysis/my_agenda.dart';
import '../data/brvm_api.dart';
import '../data/models.dart';
import '../portfolio/portfolio.dart';
import '../state.dart';
import 'fmt.dart';
import 'social_screen.dart';
import 'stock_screen.dart';
import 'theme.dart';
import 'widgets.dart';

/// Actualités, OPV / opérations sur titres, détachements, annonces, documents.
class NewsScreen extends StatefulWidget {
  const NewsScreen({super.key});
  @override
  State<NewsScreen> createState() => _NewsScreenState();
}

class _NewsScreenState extends State<NewsScreen> {
  @override
  void initState() {
    super.initState();
    // après la 1re frame : notifier pendant le build lève une assertion
    WidgetsBinding.instance.addPostFrameCallback((_) => MarketStore.instance.loadNews());
  }

  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: 7,
    child: Column(
      children: [
        const TabBar(
          isScrollable: true,
          tabAlignment: TabAlignment.start,
          tabs: [
            Tab(text: 'Mes titres'),
            Tab(text: 'Actus'),
            Tab(text: 'OPV et opérations'),
            Tab(text: 'Détachements'),
            Tab(text: 'Annonces'),
            Tab(text: 'BOC et AG'),
            Tab(text: 'Social'),
          ],
        ),
        Expanded(
          child: ListenableBuilder(
            listenable: MarketStore.instance,
            builder: (context, _) {
              final st = MarketStore.instance;
              final all = st.news;
              return TabBarView(
                children: [
                  const _MyAgenda(),
                  _NewsList(all.where((n) => n.source == 'Sika Finance' || n.source == 'Avis BRVM').toList()),
                  _NewsList(
                    all.where((n) => n.isOperation).toList(),
                    header:
                        'OPV, introductions, emprunts, fractionnements, radiations… Sources : avis BRVM, émetteurs et presse (60 j). '
                        'La presse annonce une OPV avant l’avis officiel, publié à la 1re cotation.',
                  ),
                  const _Detachments(),
                  _NewsList(
                    all.where((n) => n.source != 'Sika Finance' && n.source != 'Avis BRVM' && !n.source.startsWith('Presse')).toList(),
                    filterable: true,
                  ),
                  const _Docs(),
                  const SocialView(),
                ],
              );
            },
          ),
        ),
      ],
    ),
  );
}

class _NewsList extends StatefulWidget {
  final List<NewsItem> items;
  final String? header;
  final bool filterable;
  const _NewsList(this.items, {this.header, this.filterable = false});
  @override
  State<_NewsList> createState() => _NewsListState();
}

class _NewsListState extends State<_NewsList> {
  String type = '';
  String q = '';
  bool mine = false;

  @override
  Widget build(BuildContext context) {
    final st = MarketStore.instance;
    final mySyms = {
      ...PortfolioStore.instance.watchlist,
      ...PortfolioStore.instance.wishlist.map((w) => w.symbol),
      ...PortfolioStore.instance.summary().positions.keys,
    };
    // noms de sociétés correspondant à mes titres, pour filtrer les annonces
    final myNames = [
      for (final s in mySyms) ...[s, ...?st.market?.bySymbol(s)?.name.split(' ').where((w) => w.length > 3).take(1)],
    ].map((e) => e.toLowerCase()).toList();
    var items = widget.items;
    if (type.isNotEmpty) items = items.where((n) => n.source == type).toList();
    if (q.isNotEmpty) {
      items = items.where((n) => '${n.title} ${n.company} ${n.summary}'.toLowerCase().contains(q.toLowerCase())).toList();
    }
    if (mine) {
      items = items.where((n) {
        final t = '${n.title} ${n.company}'.toLowerCase();
        return myNames.any(t.contains);
      }).toList();
    }
    final cs = Theme.of(context).colorScheme;
    Widget chip(String label, bool on, VoidCallback tap, {IconData? icon}) => Padding(
      padding: const EdgeInsets.only(right: 8),
      child: FilterChip(
        avatar: icon == null ? null : Icon(icon, size: 16),
        label: Text(label),
        selected: on,
        showCheckmark: false,
        visualDensity: const VisualDensity(horizontal: -2, vertical: -4),
        labelStyle: const TextStyle(fontSize: 13),
        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
        onSelected: (_) => tap(),
      ),
    );
    return RefreshIndicator(
      onRefresh: () => st.loadNews(force: true),
      child: ListView(
        padding: EdgeInsets.zero,
        children: [
          if (st.newsLoading) const LinearProgressIndicator(minHeight: 2),
          if (st.newsError != null)
            Padding(
              padding: const EdgeInsets.all(12),
              child: Text(st.newsError!, style: TextStyle(color: cs.error)),
            ),
          if (widget.header != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: Text(widget.header!, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
            ),
          // Recherche pleine largeur, hauteur de chip (44 px) — plus de champ de 180 px trop haut
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
            child: SizedBox(
              child: TextField(
                onChanged: (v) => setState(() => q = v),
                textAlignVertical: TextAlignVertical.center,
                decoration: InputDecoration(
                  hintText: 'Rechercher une société, un mot…',
                  prefixIcon: const Icon(Icons.search, size: 20),
                  prefixIconConstraints: const BoxConstraints(minWidth: 40),
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(22),
                    borderSide: BorderSide(color: cs.outlineVariant),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(22),
                    borderSide: BorderSide(color: cs.outlineVariant),
                  ),
                ),
              ),
            ),
          ),
          SizedBox(
            height: 36,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              children: [
                chip('Mes titres', mine, () => setState(() => mine = !mine), icon: Icons.star_rounded),
                if (widget.filterable) ...[
                  chip('Tout', type.isEmpty, () => setState(() => type = '')),
                  for (final t in BrvmApi.annonceTypes.values) chip(t, type == t, () => setState(() => type = type == t ? '' : t)),
                ],
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: Text(
              '${items.length} élément${items.length > 1 ? 's' : ''}',
              style: Theme.of(context).textTheme.labelSmall?.copyWith(color: cs.outline),
            ),
          ),
          if (items.isEmpty && !st.newsLoading)
            const Padding(
              padding: EdgeInsets.only(top: 24),
              child: EmptyState(icon: Icons.search_off, title: 'Rien à afficher', subtitle: 'Modifie la recherche ou les filtres.'),
            ),
          for (final n in items) _NewsCard(n),
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}

/// Carte d'actualité (inspirée de Daba Finance) : étiquette de catégorie,
/// titre en gras, résumé court, source et bouton de lecture.
class _NewsCard extends StatelessWidget {
  final NewsItem n;
  const _NewsCard(this.n);

  (String, Color, IconData) _tag() {
    if (n.isOperation) {
      final kind = n.source == 'Avis BRVM'
          ? 'officiel'
          : n.source.startsWith('Presse')
          ? 'presse'
          : 'émetteur';
      return ('OPV & opération · $kind', const Color(0xFF7C3AED), Icons.rocket_launch_outlined);
    }
    if (n.isDividend) return ('Dividende', Brand.up, Icons.payments_outlined);
    if (n.source == 'Avis BRVM') return ('Avis officiel', const Color(0xFF0F766E), Icons.verified_outlined);
    if (n.source.startsWith('Presse')) return ('Presse', const Color(0xFF2563EB), Icons.newspaper);
    if (n.source == 'Sika Finance') return ('Actualité', const Color(0xFF2563EB), Icons.article_outlined);
    return (n.source, const Color(0xFFB45309), Icons.campaign_outlined);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    final (label, color, icon) = _tag();
    final pdf = n.url.toLowerCase().endsWith('.pdf');
    final outlet = n.source.startsWith('Presse · ') ? n.source.substring(9) : n.source;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
      child: Material(
        color: cs.surfaceContainerLow,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: n.url.isEmpty ? null : () => launchUrl(Uri.parse(n.url), mode: LaunchMode.externalApplication),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(color: color.withValues(alpha: .12), borderRadius: BorderRadius.circular(8)),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(icon, size: 13, color: color),
                            const SizedBox(width: 4),
                            Flexible(
                              child: Text(
                                label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w700),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      dmy(n.date),
                      style: t.labelSmall?.copyWith(color: cs.outline, fontFeatures: Brand.tabular),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  n.title,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: t.titleSmall?.copyWith(fontWeight: FontWeight.w700, height: 1.3),
                ),
                if (n.summary.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    n.summary,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                  ),
                ],
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        n.company.isNotEmpty ? '${n.company} · $outlet' : outlet,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t.labelSmall?.copyWith(color: cs.onSurfaceVariant),
                      ),
                    ),
                    if (n.url.isNotEmpty)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          border: Border.all(color: cs.outlineVariant),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(pdf ? Icons.picture_as_pdf_outlined : Icons.north_east, size: 13, color: cs.primary),
                            const SizedBox(width: 4),
                            Text(
                              pdf ? 'Ouvrir le PDF' : 'Lire',
                              style: TextStyle(fontSize: 12, color: cs.primary, fontWeight: FontWeight.w600),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Detachments extends StatefulWidget {
  const _Detachments();
  @override
  State<_Detachments> createState() => _DetachmentsState();
}

class _DetachmentsState extends State<_Detachments> {
  int view = 0; // 0 à venir, 1 calendrier exercice, 2 palmarès rendement
  final amountFormat = NumberFormat('0.####', 'fr_FR');

  String netAmount(double? amount) => amount == null ? '—' : '${amountFormat.format(amount)} FCFA';

  Widget? noticeButton(String? url) => url == null
      ? null
      : IconButton(
          tooltip: 'Ouvrir l’avis BRVM',
          onPressed: () => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication),
          icon: const Icon(Icons.picture_as_pdf_outlined),
        );

  @override
  Widget build(BuildContext context) {
    final st = MarketStore.instance;
    final mine = {...PortfolioStore.instance.watchlist, ...PortfolioStore.instance.summary().positions.keys};
    final today = DateTime.now();
    final t0 = DateTime(today.year, today.month, today.day);
    Widget body;
    if (view == 0) {
      final up = st.nextDetachments;
      body = Column(
        children: [
          if (up.isEmpty) const Padding(padding: EdgeInsets.all(24), child: Text('Aucun détachement annoncé pour le moment.')),
          for (final d in up)
            ListTile(
              leading: CircleAvatar(
                child: Text(d.exDate == null ? '?' : 'J-${d.exDate!.difference(t0).inDays}', style: const TextStyle(fontSize: 11)),
              ),
              title: Text('${d.symbol.isEmpty ? '' : '${d.symbol} · '}${d.company}${mine.contains(d.symbol) ? '  ★' : ''}'),
              subtitle: Text(
                'Détachement ${d.exDate == null ? 'à préciser' : dmy(d.exDate)}'
                '${d.payDate != null ? ' · paiement ${dmy(d.payDate)}' : ''}\n'
                '${d.source} · ${netAmount(d.amount)}',
              ),
              isThreeLine: true,
              trailing: noticeButton(d.noticeUrl),
              onTap: d.symbol.isEmpty
                  ? null
                  : () => Navigator.push(context, MaterialPageRoute(builder: (_) => StockScreen(symbol: d.symbol))),
            ),
        ],
      );
    } else if (view == 1) {
      body = Column(
        children: [
          if (st.dividends.isEmpty)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(st.loading ? 'Chargement du calendrier BRVM…' : 'Calendrier BRVM indisponible.'),
            ),
          TextButton.icon(
            onPressed: () => launchUrl(Uri.parse(BrvmApi.dividendCalendarUrl), mode: LaunchMode.externalApplication),
            icon: const Icon(Icons.open_in_new),
            label: const Text('Calendrier officiel BRVM'),
          ),
          for (final d in st.dividends)
            ListTile(
              dense: true,
              title: Text('${d.symbol.isEmpty ? '' : '${d.symbol} · '}${d.company}${mine.contains(d.symbol) ? '  ★' : ''}'),
              subtitle: Text(
                'Détachement ${dmy(d.exDate)} · Paiement ${dmy(d.payDate)}\n'
                '${netAmount(d.netAmount)} net${d.fiscalYear == null ? '' : ' · Exercice ${d.fiscalYear}'}',
              ),
              isThreeLine: true,
              trailing: noticeButton(d.noticeUrl),
              onTap: d.symbol.isEmpty
                  ? null
                  : () => Navigator.push(context, MaterialPageRoute(builder: (_) => StockScreen(symbol: d.symbol))),
            ),
        ],
      );
    } else {
      final h = st.divHistory.values.toList();
      final years = h.isEmpty ? <int>[] : (h.first.amount.keys.toList()..sort());
      final last = years.isEmpty ? 0 : years.last;
      h.sort((a, b) => (b.yieldPct[last] ?? -1).compareTo(a.yieldPct[last] ?? -1));
      body = Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(8),
            child: Text(
              'Rendements historiques (sikafinance) · médiane ${last > 0 ? last : ''} : ${pct(st.medianYield)}',
              style: const TextStyle(fontSize: 12),
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: DataTable(
              columnSpacing: 14,
              headingRowHeight: 36,
              dataRowMinHeight: 32,
              dataRowMaxHeight: 40,
              columns: [
                const DataColumn(label: Text('Titre')),
                for (final y in years) DataColumn(label: Text('Div $y'), numeric: true),
                for (final y in years.reversed.take(1)) DataColumn(label: Text('Rdt $y'), numeric: true),
                const DataColumn(label: Text('Croiss./an'), numeric: true),
              ],
              rows: [
                for (final d in h)
                  DataRow(
                    onSelectChanged: (_) => Navigator.push(context, MaterialPageRoute(builder: (_) => StockScreen(symbol: d.symbol))),
                    cells: [
                      DataCell(Text(d.symbol)),
                      for (final y in years) DataCell(Text(n0(d.amount[y]))),
                      for (final y in years.reversed.take(1)) DataCell(Text(pct(d.yieldPct[y]))),
                      DataCell(Text(pct(d.growth, d: 1), style: TextStyle(color: changeColor(d.growth)))),
                    ],
                  ),
              ],
            ),
          ),
        ],
      );
    }
    return RefreshIndicator(
      onRefresh: st.refresh,
      child: ListView(
        children: [
          Padding(
            padding: const EdgeInsets.all(8),
            child: SegmentedButton<int>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: 0, label: Text('À venir')),
                ButtonSegment(value: 1, label: Text('Exercice')),
                ButtonSegment(value: 2, label: Text('Palmarès')),
              ],
              selected: {view},
              onSelectionChanged: (v) => setState(() => view = v.first),
            ),
          ),
          body,
        ],
      ),
    );
  }
}

class _Docs extends StatefulWidget {
  const _Docs();
  @override
  State<_Docs> createState() => _DocsState();
}

class _DocsState extends State<_Docs> with AutomaticKeepAliveClientMixin {
  late Future<List<List<DocLink>>> f = _load();
  Future<List<List<DocLink>>> _load() => Future.wait([BrvmApi.instance.fetchBoc(), BrvmApi.instance.fetchAg()]);
  @override
  bool get wantKeepAlive => true;
  @override
  Widget build(BuildContext context) {
    super.build(context);
    return FutureBuilder(
      future: f,
      builder: (c, s) {
        if (s.hasError) {
          return Center(
            child: TextButton(onPressed: () => setState(() => f = _load()), child: Text('Erreur : ${s.error}\nRéessayer')),
          );
        }
        if (!s.hasData) return const Center(child: CircularProgressIndicator());
        Widget tile(DocLink d) => ListTile(
          dense: true,
          leading: const Icon(Icons.picture_as_pdf, color: Colors.red),
          title: Text(d.title, maxLines: 2, overflow: TextOverflow.ellipsis),
          onTap: () => launchUrl(Uri.parse(d.url), mode: LaunchMode.externalApplication),
        );
        return ListView(
          children: [
            const ListTile(
              title: Text('Bulletins Officiels de la Cote', style: TextStyle(fontWeight: FontWeight.bold)),
            ),
            ...s.data![0].map(tile),
            const ListTile(
              title: Text('Assemblées générales', style: TextStyle(fontWeight: FontWeight.bold)),
            ),
            ...s.data![1].map(tile),
          ],
        );
      },
    );
  }
}

/// « Mes titres » : échéances (détachements) et infos officielles qui concernent
/// mes favoris, ma wishlist et mes positions — en premier, avant le flux général.
class _MyAgenda extends StatelessWidget {
  const _MyAgenda();
  // Écoute aussi le portefeuille : ajouter un favori doit remplir l'onglet tout de suite
  @override
  Widget build(BuildContext context) => ListenableBuilder(listenable: PortfolioStore.instance, builder: (context, _) => _build(context));

  Widget _build(BuildContext context) {
    final st = MarketStore.instance;
    final pf = PortfolioStore.instance;
    final mine = {...pf.watchlist, ...pf.wishlist.map((w) => w.symbol), ...pf.summary().positions.keys};
    final names = {for (final q in st.market?.quotes ?? <Quote>[]) q.symbol: q.name};
    final items = MyAgenda.build(symbols: mine, names: names, detachments: st.nextDetachments, news: st.news);
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    if (mine.isEmpty) {
      return const EmptyState(
        icon: Icons.star_outline_rounded,
        title: 'Aucun titre suivi',
        subtitle: 'Ajoute des favoris, une wishlist ou des positions : leurs détachements et avis officiels apparaîtront ici.',
      );
    }
    return RefreshIndicator(
      onRefresh: () => st.loadNews(force: true),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
        children: [
          Text(
            '${mine.length} titre${mine.length > 1 ? 's' : ''} suivi${mine.length > 1 ? 's' : ''} : ${(mine.toList()..sort()).join(', ')}',
            style: t.bodySmall,
          ),
          if (st.newsLoading) const Padding(padding: EdgeInsets.only(top: 6), child: LinearProgressIndicator(minHeight: 2)),
          if (items.isEmpty && !st.newsLoading)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Text('Rien d\'annoncé pour tes titres ces 30 derniers jours.', textAlign: TextAlign.center),
            ),
          for (final i in items)
            Card(
              child: ListTile(
                leading: CircleAvatar(
                  backgroundColor: i.upcoming ? cs.primaryContainer : (i.official ? cs.secondaryContainer : cs.surfaceContainerHighest),
                  child: Icon(i.upcoming ? Icons.event : (i.official ? Icons.verified_outlined : Icons.newspaper), size: 20),
                ),
                title: Text('${i.symbol} · ${i.title}', maxLines: 3, overflow: TextOverflow.ellipsis),
                subtitle: Text('${i.date == null ? '' : '${dmy(i.date)} · '}${i.detail}'),
                trailing: i.url == null ? null : const Icon(Icons.open_in_new, size: 18),
                onTap: i.url != null
                    ? () => launchUrl(Uri.parse(i.url!), mode: LaunchMode.externalApplication)
                    : () => Navigator.push(context, MaterialPageRoute(builder: (_) => StockScreen(symbol: i.symbol))),
              ),
            ),
        ],
      ),
    );
  }
}
