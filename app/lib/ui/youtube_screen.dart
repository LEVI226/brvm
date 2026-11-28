import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/resources.dart';
import '../data/youtube.dart';
import 'widgets.dart';

void _open(String url) => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);

String _ago(DateTime? d) {
  if (d == null) return '';
  final h = DateTime.now().difference(d).inHours;
  if (h < 1) return 'à l’instant';
  if (h < 24) return 'il y a $h h';
  final j = h ~/ 24;
  if (j < 30) return 'il y a $j j';
  return 'il y a ${j ~/ 30} mois';
}

String _views(int? v) => v == null
    ? ''
    : v >= 1000000
    ? ' · ${(v / 1e6).toStringAsFixed(1).replaceAll('.', ',')} M vues'
    : v >= 1000
    ? ' · ${(v / 1e3).toStringAsFixed(1).replaceAll('.', ',')} k vues'
    : ' · $v vues';

/// Chaînes YouTube sur la bourse : fil des dernières vidéos + gestion des abonnements.
class YoutubeScreen extends StatefulWidget {
  const YoutubeScreen({super.key});
  @override
  State<YoutubeScreen> createState() => _YoutubeScreenState();
}

class _YoutubeScreenState extends State<YoutubeScreen> {
  final st = YoutubeStore.instance;
  String filter = ''; // channelId

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => st.load());
  }

  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: 2,
    initialIndex: 0,
    child: ListenableBuilder(
      listenable: st,
      builder: (context, _) => Scaffold(
        appBar: AppBar(
          title: const Text('YouTube bourse'),
          actions: [IconButton(tooltip: 'Actualiser', onPressed: st.loading ? null : st.refresh, icon: const Icon(Icons.refresh))],
          bottom: TabBar(
            tabs: [
              const Tab(text: 'Vidéos'),
              Tab(text: 'Chaînes (${st.followed.length})'),
            ],
          ),
        ),
        body: TabBarView(children: [_videos(context), _channels(context)]),
      ),
    ),
  );

  Widget _videos(BuildContext context) {
    if (st.followed.isEmpty) {
      return EmptyState(
        icon: Icons.subscriptions_outlined,
        title: 'Aucune chaîne suivie',
        subtitle:
            'Choisis des chaînes dans l’onglet « Chaînes » : leurs nouvelles vidéos apparaîtront ici et peuvent déclencher une alerte.',
        action: Builder(
          builder: (c) => FilledButton(onPressed: () => DefaultTabController.of(c).animateTo(1), child: const Text('Choisir des chaînes')),
        ),
      );
    }
    final list = filter.isEmpty ? st.videos : st.videos.where((v) => v.channelId == filter).toList();
    return RefreshIndicator(
      onRefresh: st.refresh,
      child: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: Column(
              children: [
                if (st.loading) const LinearProgressIndicator(minHeight: 2),
                SizedBox(
                  height: 52,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ChoiceChip(
                          label: const Text('Toutes'),
                          selected: filter.isEmpty,
                          onSelected: (_) => setState(() => filter = ''),
                        ),
                      ),
                      for (final c in st.followed)
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: ChoiceChip(
                            label: Text(c.title),
                            selected: filter == c.id,
                            onSelected: (_) => setState(() => filter = c.id),
                          ),
                        ),
                    ],
                  ),
                ),
                if (st.errors.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                    child: Text(
                      '${st.errors.length} chaîne(s) injoignable(s) pour le moment.',
                      style: TextStyle(color: Theme.of(context).colorScheme.error, fontSize: 12),
                    ),
                  ),
              ],
            ),
          ),
          if (list.isEmpty && st.loading) const SliverToBoxAdapter(child: Skeleton(lines: 5)),
          SliverList.builder(
            itemCount: list.length,
            itemBuilder: (c, i) {
              final v = list[i];
              return InkWell(
                onTap: () => _open(v.url),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: Image.network(
                          v.thumb,
                          width: 128,
                          height: 72,
                          fit: BoxFit.cover,
                          semanticLabel: '',
                          errorBuilder: (_, _, _) => Container(
                            width: 128,
                            height: 72,
                            color: Theme.of(context).colorScheme.surfaceContainerHighest,
                            child: const Icon(Icons.play_circle_outline),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              v.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontWeight: FontWeight.w600),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '${v.channelTitle} · ${_ago(v.published)}${_views(v.views)}',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.outline),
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
          const SliverToBoxAdapter(child: SizedBox(height: 24)),
        ],
      ),
    );
  }

  Widget _channels(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final others = YoutubeFeeds.suggested.where((c) => !st.isFollowed(c.id)).toList();
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 32),
      children: [
        _AddChannel(
          onAdd: (c) async {
            await st.follow(c);
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Tu suis maintenant ${c.title}')));
            }
          },
        ),
        if (st.followed.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 16, 4, 4),
            child: Text('Chaînes suivies', style: t.titleMedium),
          ),
          for (final c in st.followed)
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 4),
              leading: const CircleAvatar(child: Icon(Icons.smart_display_outlined)),
              title: Text(c.title),
              subtitle: c.note.isEmpty ? null : Text(c.note),
              onTap: () => _open(c.url),
              trailing: TextButton(onPressed: () => st.unfollow(c.id), child: const Text('Ne plus suivre')),
            ),
        ],
        if (others.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 16, 4, 4),
            child: Text('Suggestions BRVM', style: t.titleMedium),
          ),
          for (final c in others)
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 4),
              leading: const CircleAvatar(child: Icon(Icons.smart_display_outlined)),
              title: Text(c.title),
              subtitle: Text(c.note),
              onTap: () => _open(c.url),
              trailing: FilledButton.tonal(onPressed: () => st.follow(c), child: const Text('Suivre')),
            ),
        ],
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 16, 4, 0),
          child: Text(
            'Ces chaînes partagent des avis personnels, pas des conseils en investissement agréés. '
            'Croise toujours avec les documents officiels (BOC, états financiers).',
            style: t.bodySmall?.copyWith(color: Theme.of(context).colorScheme.outline),
          ),
        ),
      ],
    );
  }
}

class _AddChannel extends StatefulWidget {
  final Future<void> Function(YtChannel) onAdd;
  const _AddChannel({required this.onAdd});
  @override
  State<_AddChannel> createState() => _AddChannelState();
}

class _AddChannelState extends State<_AddChannel> {
  final ctl = TextEditingController();
  bool busy = false;
  String? error;

  Future<void> _go() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final c = await YoutubeFeeds.resolve(ctl.text);
      await widget.onAdd(c);
      ctl.clear();
    } catch (e) {
      error = '$e'.replaceAll('Exception: ', '');
    }
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) => TextField(
    controller: ctl,
    enabled: !busy,
    textInputAction: TextInputAction.done,
    onSubmitted: (_) => _go(),
    decoration: InputDecoration(
      labelText: 'Ajouter une chaîne',
      hintText: '@pseudo ou lien youtube.com/…',
      errorText: error,
      prefixIcon: const Icon(Icons.add_link),
      suffixIcon: busy
          ? const Padding(
              padding: EdgeInsets.all(12),
              child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)),
            )
          : IconButton(tooltip: 'Ajouter', onPressed: _go, icon: const Icon(Icons.arrow_forward)),
    ),
  );
}

/// Ressources en ligne vérifiées.
class ResourcesScreen extends StatelessWidget {
  const ResourcesScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Ressources en ligne')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 32),
        children: [
          for (final g in resourceGroups) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 16, 4, 4),
              child: Text(g.title, style: t.titleMedium),
            ),
            Card(
              child: Column(
                children: [
                  for (final r in g.items)
                    ListTile(
                      title: Text(r.title, style: const TextStyle(fontWeight: FontWeight.w600)),
                      subtitle: Text('${r.desc}\n${Uri.parse(r.url).host.replaceFirst('www.', '')}'),
                      isThreeLine: true,
                      trailing: const Icon(Icons.open_in_new, size: 20),
                      onTap: () => _open(r.url),
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
