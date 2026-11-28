import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../ai/llm.dart';
import '../data/social.dart';
import 'ai_screen.dart' show Md;
import 'fmt.dart';

/// Cache mémoire des recherches sociales (30 min) pour épargner les sources.
final _cache = <String, (DateTime, SocialReport)>{};

Future<SocialReport> socialSearch(String q, {bool force = false}) async {
  final c = _cache[q];
  if (!force && c != null && DateTime.now().difference(c.$1).inMinutes < 30) return c.$2;
  final r = await SocialApi.instance.search(q);
  _cache[q] = (DateTime.now(), r);
  return r;
}

SocialReport? cachedSocial(String q) => _cache[q]?.$2;

/// Vue « Buzz & sentiment 30 jours » : presse (Google/Bing Actualités),
/// YouTube, et X via Grok si une clé xAI est configurée.
class SocialView extends StatefulWidget {
  final String initialQuery;
  final bool editable;
  final bool autoload;
  const SocialView({super.key, this.initialQuery = 'BRVM', this.editable = true, this.autoload = true});
  @override
  State<SocialView> createState() => _SocialViewState();
}

class _SocialViewState extends State<SocialView> with AutomaticKeepAliveClientMixin {
  late final ctrl = TextEditingController(text: widget.initialQuery);
  SocialReport? rep;
  bool busy = false;
  String? error;
  String filter = '';

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    rep = cachedSocial(widget.initialQuery);
    if (widget.autoload && rep == null) _load();
  }

  Future<void> _load({bool force = false}) async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      rep = await socialSearch(ctrl.text.trim(), force: force);
    } catch (e) {
      error = '$e';
    }
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final r = rep;
    final posts = r == null ? <SocialPost>[] : r.posts.where((p) => filter.isEmpty || p.source == filter).toList();
    return RefreshIndicator(
      onRefresh: () => _load(force: true),
      child: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          if (widget.editable)
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: ctrl,
                    textInputAction: TextInputAction.search,
                    onSubmitted: (_) => _load(),
                    decoration: const InputDecoration(
                      isDense: true,
                      prefixIcon: Icon(Icons.travel_explore),
                      hintText: 'Sujet : BRVM, "Sonatel" BRVM, Orange CI…',
                    ),
                  ),
                ),
                IconButton(icon: const Icon(Icons.search), onPressed: busy ? null : _load),
              ],
            ),
          if (busy) const LinearProgressIndicator(),
          if (r == null && !busy && error == null)
            FilledButton.tonalIcon(
              onPressed: _load,
              icon: const Icon(Icons.travel_explore),
              label: const Text('Analyser le buzz des 30 derniers jours'),
            ),
          if (error != null) Text(error!, style: const TextStyle(color: Colors.red)),
          if (r != null) ...[
            _Summary(r),
            if (r.xSummary != null && r.xSummary!.isNotEmpty)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('𝕏 Ce qui se dit sur X (synthèse Grok)', style: TextStyle(fontWeight: FontWeight.bold)),
                      Md(r.xSummary!),
                      for (final u in r.xCitations.take(8))
                        InkWell(
                          onTap: () => launchUrl(Uri.parse(u), mode: LaunchMode.externalApplication),
                          child: Text(
                            u,
                            style: const TextStyle(fontSize: 11, color: Colors.blue),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                  ),
                ),
              )
            else if (!LlmConfig.instance.isReady(Provider.grok))
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 4),
                child: Text(
                  '𝕏 : ajoute une clé Grok (xAI) dans Réglages pour inclure les posts X. Reddit/Facebook : pas d\'accès public fiable.',
                  style: TextStyle(fontSize: 11, color: Colors.grey),
                ),
              ),
            if (r.errors.isNotEmpty)
              Text(
                'Sources indisponibles : ${r.errors.entries.map((e) => '${e.key} (${e.value.split('\n').first})').join(' · ')}',
                style: const TextStyle(fontSize: 11, color: Colors.orange),
              ),
            Wrap(
              spacing: 6,
              children: [
                for (final s in ['', 'Presse', 'YouTube'])
                  ChoiceChip(
                    label: Text(s.isEmpty ? 'Tout (${r.posts.length})' : '$s (${r.posts.where((p) => p.source == s).length})'),
                    selected: filter == s,
                    onSelected: (_) => setState(() => filter = s),
                  ),
              ],
            ),
            for (final p in posts)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  p.source == 'YouTube' ? Icons.smart_display : Icons.article,
                  color: p.sentiment > .15
                      ? Colors.green
                      : p.sentiment < -.15
                      ? Colors.red
                      : Colors.grey,
                ),
                title: Text(p.title, maxLines: 3, overflow: TextOverflow.ellipsis),
                subtitle: Text(
                  [
                    p.outlet,
                    if (p.date != null) dmy(p.date),
                    if (p.views != null) '${n0(p.views)} vues',
                    p.sentiment > .15
                        ? 'ton positif'
                        : p.sentiment < -.15
                        ? 'ton négatif'
                        : 'neutre',
                  ].join(' · '),
                ),
                onTap: () => launchUrl(Uri.parse(p.url), mode: LaunchMode.externalApplication),
              ),
            const Text(
              'Ton calculé par lexique local (mots « hausse », « chute », « bénéfice », « perte »…), sans IA. '
              'Indicatif : un titre de presse ne fait pas un cours.',
              style: TextStyle(fontSize: 11, color: Colors.grey),
            ),
          ],
        ],
      ),
    );
  }
}

class _Summary extends StatelessWidget {
  final SocialReport r;
  const _Summary(this.r);
  @override
  Widget build(BuildContext context) {
    final i = r.index;
    final c = i > 10
        ? Colors.green
        : i < -10
        ? Colors.red
        : Colors.orange;
    final (a, b) = r.buzz;
    final top = r.byOutlet.entries.take(4).map((e) => '${e.key} (${e.value})').join(', ');
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text('${r.posts.length} mentions / 30 j', style: Theme.of(context).textTheme.titleMedium),
                const Spacer(),
                Text(
                  'Ton ${i > 0 ? '+' : ''}$i',
                  style: TextStyle(color: c, fontSize: 20, fontWeight: FontWeight.bold),
                ),
              ],
            ),
            const SizedBox(height: 6),
            if (r.posts.isNotEmpty)
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: Row(
                  children: [
                    if (r.positives > 0)
                      Expanded(
                        flex: r.positives,
                        child: Container(height: 8, color: Colors.green),
                      ),
                    if (r.neutrals > 0)
                      Expanded(
                        flex: r.neutrals,
                        child: Container(height: 8, color: Colors.grey.shade400),
                      ),
                    if (r.negatives > 0)
                      Expanded(
                        flex: r.negatives,
                        child: Container(height: 8, color: Colors.red),
                      ),
                  ],
                ),
              ),
            const SizedBox(height: 6),
            Text('${r.positives} positives · ${r.neutrals} neutres · ${r.negatives} négatives'),
            Text(
              'Buzz 7 derniers jours : $a mentions (7 j précédents : $b)${a >= 5 && a >= 3 * (b == 0 ? 1 : b) ? '  🔥 emballement' : ''}',
            ),
            if (top.isNotEmpty) Text('Principales sources : $top', style: const TextStyle(fontSize: 12)),
          ],
        ),
      ),
    );
  }
}
