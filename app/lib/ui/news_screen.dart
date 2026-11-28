import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/brvm_api.dart';
import '../data/models.dart';
import '../portfolio/portfolio.dart';
import '../state.dart';
import 'fmt.dart';
import 'social_screen.dart';
import 'stock_screen.dart';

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
        length: 6,
        child: Column(children: [
          const TabBar(isScrollable: true, tabAlignment: TabAlignment.start, tabs: [
            Tab(text: '📰 Actus'),
            Tab(text: '🚀 OPV & opérations'),
            Tab(text: '💰 Détachements'),
            Tab(text: '📢 Annonces'),
            Tab(text: '📄 BOC / AG'),
            Tab(text: '🗣️ Social'),
          ]),
          Expanded(
            child: ListenableBuilder(
              listenable: MarketStore.instance,
              builder: (context, _) {
                final st = MarketStore.instance;
                final all = st.news;
                return TabBarView(children: [
                  _NewsList(all.where((n) => n.source == 'Sika Finance' || n.source == 'Avis BRVM').toList()),
                  _NewsList(all.where((n) => n.isOperation).toList(),
                      header: 'Offres publiques de vente, introductions, premières cotations, emprunts obligataires, '
                          'augmentations de capital, fractionnements, radiations… détectés dans les avis BRVM, '
                          'communiqués des émetteurs et la presse (Google Actualités, 60 jours). '
                          'Une OPV est annoncée dans la presse avant l’avis officiel BRVM, publié seulement à la première cotation.'),
                  const _Detachments(),
                  _NewsList(
                      all.where((n) => n.source != 'Sika Finance' && n.source != 'Avis BRVM' && !n.source.startsWith('Presse')).toList(),
                      filterable: true),
                  const _Docs(),
                  const SocialView(),
                ]);
              },
            ),
          ),
        ]),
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
      for (final s in mySyms) ...[s, ...?st.market?.bySymbol(s)?.name.split(' ').where((w) => w.length > 3).take(1)]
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
    return RefreshIndicator(
      onRefresh: () => st.loadNews(force: true),
      child: ListView(children: [
        if (st.newsLoading) const LinearProgressIndicator(),
        if (st.newsError != null) Padding(padding: const EdgeInsets.all(8), child: Text(st.newsError!, style: const TextStyle(color: Colors.red))),
        if (widget.header != null) Padding(padding: const EdgeInsets.all(12), child: Text(widget.header!, style: const TextStyle(fontSize: 12))),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
            SizedBox(
              width: 180,
              child: TextField(
                  decoration: const InputDecoration(isDense: true, prefixIcon: Icon(Icons.search), hintText: 'Filtrer'),
                  onChanged: (v) => setState(() => q = v)),
            ),
            FilterChip(label: const Text('Mes titres'), selected: mine, onSelected: (v) => setState(() => mine = v)),
            if (widget.filterable)
              DropdownButton<String>(
                value: type,
                items: [
                  const DropdownMenuItem(value: '', child: Text('Tous types')),
                  for (final t in BrvmApi.annonceTypes.values) DropdownMenuItem(value: t, child: Text(t)),
                ],
                onChanged: (v) => setState(() => type = v ?? ''),
              ),
          ]),
        ),
        if (items.isEmpty && !st.newsLoading) const Padding(padding: EdgeInsets.all(24), child: Text('Rien à afficher.')),
        for (final n in items)
          ListTile(
            leading: Icon(
              n.isOperation
                  ? Icons.rocket_launch
                  : n.isDividend
                      ? Icons.payments
                      : n.url.endsWith('.pdf')
                          ? Icons.picture_as_pdf
                          : Icons.article,
              color: n.isOperation ? Colors.deepPurple : null,
            ),
            title: Text(n.title, maxLines: 3, overflow: TextOverflow.ellipsis),
            subtitle: Text([
              dmy(n.date),
              n.source,
              if (n.company.isNotEmpty) n.company,
            ].join(' · ') + (n.summary.isNotEmpty ? '\n${n.summary}' : ''), maxLines: 3, overflow: TextOverflow.ellipsis),
            onTap: n.url.isEmpty ? null : () => launchUrl(Uri.parse(n.url), mode: LaunchMode.externalApplication),
          ),
        const SizedBox(height: 24),
      ]),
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

  Widget? noticeButton(String? url) => url == null ? null : IconButton(
      tooltip: 'Ouvrir l’avis BRVM',
      onPressed: () => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication),
      icon: const Icon(Icons.picture_as_pdf_outlined));

  @override
  Widget build(BuildContext context) {
    final st = MarketStore.instance;
    final mine = {...PortfolioStore.instance.watchlist, ...PortfolioStore.instance.summary().positions.keys};
    final today = DateTime.now();
    final t0 = DateTime(today.year, today.month, today.day);
    Widget body;
    if (view == 0) {
      final up = st.nextDetachments;
      body = Column(children: [
        if (up.isEmpty) const Padding(padding: EdgeInsets.all(24), child: Text('Aucun détachement annoncé pour le moment.')),
        for (final d in up)
          ListTile(
            leading: CircleAvatar(
              child: Text(d.exDate == null ? '?' : 'J-${d.exDate!.difference(t0).inDays}', style: const TextStyle(fontSize: 11)),
            ),
            title: Text('${d.symbol.isEmpty ? '' : '${d.symbol} · '}${d.company}${mine.contains(d.symbol) ? '  ★' : ''}'),
            subtitle: Text('Détachement ${d.exDate == null ? 'à préciser' : dmy(d.exDate)}'
                '${d.payDate != null ? ' · paiement ${dmy(d.payDate)}' : ''}\n'
                '${d.source} · ${netAmount(d.amount)}'),
            isThreeLine: true,
            trailing: noticeButton(d.noticeUrl),
            onTap: d.symbol.isEmpty ? null : () => Navigator.push(context, MaterialPageRoute(builder: (_) => StockScreen(symbol: d.symbol))),
          ),
      ]);
    } else if (view == 1) {
      body = Column(children: [
        if (st.dividends.isEmpty)
          Padding(padding: const EdgeInsets.all(16), child: Text(
              st.loading ? 'Chargement du calendrier BRVM…' : 'Calendrier BRVM indisponible.')),
        TextButton.icon(
          onPressed: () => launchUrl(Uri.parse(BrvmApi.dividendCalendarUrl), mode: LaunchMode.externalApplication),
          icon: const Icon(Icons.open_in_new),
          label: const Text('Calendrier officiel BRVM'),
        ),
        for (final d in st.dividends)
          ListTile(
            dense: true,
            title: Text('${d.symbol.isEmpty ? '' : '${d.symbol} · '}${d.company}${mine.contains(d.symbol) ? '  ★' : ''}'),
            subtitle: Text('Détachement ${dmy(d.exDate)} · Paiement ${dmy(d.payDate)}\n'
                '${netAmount(d.netAmount)} net${d.fiscalYear == null ? '' : ' · Exercice ${d.fiscalYear}'}'),
            isThreeLine: true,
            trailing: noticeButton(d.noticeUrl),
            onTap: d.symbol.isEmpty ? null : () => Navigator.push(context, MaterialPageRoute(builder: (_) => StockScreen(symbol: d.symbol))),
          ),
      ]);
    } else {
      final h = st.divHistory.values.toList();
      final years = h.isEmpty ? <int>[] : (h.first.amount.keys.toList()..sort());
      final last = years.isEmpty ? 0 : years.last;
      h.sort((a, b) => (b.yieldPct[last] ?? -1).compareTo(a.yieldPct[last] ?? -1));
      body = Column(children: [
        Padding(
          padding: const EdgeInsets.all(8),
          child: Text('Rendements historiques (sikafinance) · médiane ${last > 0 ? last : ''} : ${pct(st.medianYield)}',
              style: const TextStyle(fontSize: 12)),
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
      ]);
    }
    return RefreshIndicator(
      onRefresh: st.refresh,
      child: ListView(children: [
        Padding(
          padding: const EdgeInsets.all(8),
          child: SegmentedButton<int>(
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
      ]),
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
          return Center(child: TextButton(onPressed: () => setState(() => f = _load()), child: Text('Erreur : ${s.error}\nRéessayer')));
        }
        if (!s.hasData) return const Center(child: CircularProgressIndicator());
        Widget tile(DocLink d) => ListTile(
              dense: true,
              leading: const Icon(Icons.picture_as_pdf, color: Colors.red),
              title: Text(d.title, maxLines: 2, overflow: TextOverflow.ellipsis),
              onTap: () => launchUrl(Uri.parse(d.url), mode: LaunchMode.externalApplication),
            );
        return ListView(children: [
          const ListTile(title: Text('Bulletins Officiels de la Cote', style: TextStyle(fontWeight: FontWeight.bold))),
          ...s.data![0].map(tile),
          const ListTile(title: Text('Assemblées générales', style: TextStyle(fontWeight: FontWeight.bold))),
          ...s.data![1].map(tile),
        ]);
      },
    );
  }
}
