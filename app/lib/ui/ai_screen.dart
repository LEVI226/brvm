import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';

import '../ai/committee.dart';
import '../ai/llm.dart';
import '../ai/on_device.dart';
import '../portfolio/portfolio.dart';
import '../state.dart';

const _sysChat =
    "Tu es un assistant d'aide à la décision pour un investisseur particulier sur la BRVM (UEMOA, FCFA). "
    "Réponds en français, de façon concise, structurée et chiffrée, en t'appuyant sur les données fournies "
    "dans le contexte. N'invente aucun chiffre ; signale les données manquantes. Rappelle les risques "
    "(liquidité, limites de variation, risque pays). Ce n'est pas un conseil en investissement réglementé.";

class Md extends StatelessWidget {
  final String text;
  const Md(this.text, {super.key});
  @override
  Widget build(BuildContext context) => MarkdownBody(
    data: text,
    selectable: true,
    // Une image distante pourrait transmettre des données encodées dans son URL.
    imageBuilder: (_, _, _) => const SizedBox.shrink(),
  );
}

String _recipient(Provider p) {
  if (p != Provider.custom) return providerLabels[p]!;
  final uri = Uri.tryParse(LlmConfig.instance.customBaseUrl);
  return 'Compatible · ${uri?.host ?? "?"}${uri?.scheme == "http" ? " (HTTP non chiffré)" : ""}';
}

String _positions(PortfolioStore store) => portfolioContext(store.summary(), const {}, includePositions: true);

Widget _consent(bool selected, ValueChanged<bool>? change, PortfolioStore store) =>
    FilterChip(label: Text('Inclure les positions · ${store.label}'), selected: selected, onSelected: change);

Widget providerPicker(Provider value, ValueChanged<Provider> onChanged) {
  final ready = LlmConfig.instance.ready;
  if (ready.isEmpty) {
    return const Chip(avatar: Icon(Icons.key_off_outlined, size: 18), label: Text('Pas de clé IA'));
  }
  // Largeur bornée + texte tronqué : le nom de modèle peut être très long
  return ConstrainedBox(
    constraints: const BoxConstraints(maxWidth: 260),
    child: DropdownButton<Provider>(
      isDense: true,
      isExpanded: true,
      value: ready.contains(value) ? value : ready.first,
      items: [
        for (final p in ready)
          DropdownMenuItem(
            value: p,
            child: Text(
              p == Provider.local
                  ? 'Téléphone · ${localModelById(OnDeviceAi.instance.installed ?? '').label}'
                  : '${providerLabels[p]!.split(' ').first} · ${LlmConfig.instance.models[p]}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
      ],
      onChanged: (v) => v == null ? null : onChanged(v),
    ),
  );
}

// ======================================================= Comité d'investissement
class CommitteeScreen extends StatefulWidget {
  final String title, context;
  final String? question;
  final PortfolioStore? store;
  const CommitteeScreen({super.key, required this.title, required this.context, this.question, this.store});
  @override
  State<CommitteeScreen> createState() => _CommitteeScreenState();
}

class _CommitteeScreenState extends State<CommitteeScreen> {
  late Set<Provider> selected = LlmConfig.instance.ready.toSet();
  final members = <MemberOpinion>[];
  String? verdict;
  String? error;
  bool running = false;
  bool includePositions = false;
  PortfolioStore get store => widget.store ?? PortfolioStore.instance;
  String get data => includePositions ? '${widget.context}\n${_positions(store)}' : widget.context;
  List<Provider> get recipients {
    final cfg = LlmConfig.instance;
    final list = cfg.ready.where(selected.contains).toList();
    if (list.remove(cfg.defaultProvider)) list.insert(0, cfg.defaultProvider);
    return list;
  }

  Future<void> _run() async {
    final payload = data;
    final provs = recipients;
    setState(() {
      includePositions = false;
      running = true;
      members.clear();
      verdict = null;
      error = null;
    });
    try {
      final r = await Committee.run(
        payload,
        provs,
        question: widget.question ?? 'Faut-il acheter, renforcer, conserver, alléger ou éviter ce titre ?',
        onMember: (m) => mounted ? setState(() => members.add(m)) : null,
      );
      verdict = r.verdict;
    } catch (e) {
      error = '$e';
    }
    if (mounted) setState(() => running = false);
  }

  @override
  Widget build(BuildContext context) {
    final ready = LlmConfig.instance.ready;
    return Scaffold(
      appBar: AppBar(title: Text('Comité IA · ${widget.title}')),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          const Text(
            '4 membres (Value, Dividendes, Technique, Risque) répartis sur les modèles choisis, puis un président tranche.',
          ),
          const SizedBox(height: 6),
          if (ready.isEmpty) const Text('⚠️ Aucune clé API configurée : va dans Réglages.', style: TextStyle(color: Colors.red)),
          Wrap(
            spacing: 6,
            children: [
              for (final p in ready)
                FilterChip(
                  label: Text(providerLabels[p]!.split(' ').first),
                  selected: selected.contains(p),
                  onSelected: running
                      ? null
                      : (v) => setState(() {
                          includePositions = false;
                          v ? selected.add(p) : selected.remove(p);
                        }),
                ),
            ],
          ),
          if (recipients.isNotEmpty)
            Text(
              'Question et contexte ci-dessous → ${recipients.map(_recipient).join(', ')}. '
              'Avis transmis au président : ${_recipient(recipients.first)}.',
            ),
          Align(
            alignment: Alignment.centerLeft,
            child: _consent(includePositions, running ? null : (v) => setState(() => includePositions = v), store),
          ),
          const Text('Pour ce comité uniquement : symboles, quantités et PRU si activé.'),
          const SizedBox(height: 8),
          FilledButton.icon(
            onPressed: running || recipients.isEmpty ? null : _run,
            icon: running
                ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.play_arrow),
            label: Text(running ? 'Délibération…' : 'Lancer le comité'),
          ),
          ExpansionTile(
            title: const Text('Aperçu du prochain envoi'),
            children: [
              SelectableText(
                '${widget.question ?? "Faut-il acheter, renforcer, conserver, alléger ou éviter ce titre ?"}\n$data',
                style: const TextStyle(fontSize: 11, fontFamily: 'monospace'),
              ),
            ],
          ),
          if (error != null) Text(error!, style: const TextStyle(color: Colors.red)),
          if (verdict != null)
            Card(
              color: Theme.of(context).colorScheme.primaryContainer,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Text('🏁 Verdict du président', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                        const Spacer(),
                        IconButton(
                          icon: const Icon(Icons.copy),
                          onPressed: () => Clipboard.setData(ClipboardData(text: verdict!)),
                        ),
                      ],
                    ),
                    Md(verdict!),
                  ],
                ),
              ),
            ),
          for (final m in members)
            Card(
              child: ExpansionTile(
                initiallyExpanded: verdict == null,
                leading: Text(m.persona.emoji, style: const TextStyle(fontSize: 22)),
                title: Text(m.persona.name),
                subtitle: Text(providerLabels[m.provider]!),
                childrenPadding: const EdgeInsets.all(12),
                children: [m.error ? Text(m.text, style: const TextStyle(color: Colors.red)) : Md(m.text)],
              ),
            ),
        ],
      ),
    );
  }
}

// ======================================================= Chat
class ChatScreen extends StatefulWidget {
  final String title;
  final String? extraContext;
  final bool embedded;
  const ChatScreen({super.key, required this.title, this.extraContext, this.embedded = false});
  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final msgs = <ChatMsg>[];
  final ctrl = TextEditingController();
  Provider provider = LlmConfig.instance.defaultProvider;
  bool busy = false;
  bool includeMarket = true, includePortfolio = false;
  final history = <ChatMsg>[];
  Provider? get recipient {
    final ready = LlmConfig.instance.ready;
    return ready.contains(provider) ? provider : ready.firstOrNull;
  }

  void resetSharing() {
    history.clear();
    includePortfolio = false;
  }

  static const suggestions = [
    'Quels sont les 5 titres au meilleur rendement dividende et lesquels semblent soutenables ?',
    'Compare les banques cotées sur la séance du jour.',
    'Construis un portefeuille de rendement diversifié avec 1 000 000 FCFA.',
    'Quels risques principaux vois-tu sur mon portefeuille ?',
  ];

  String _context(bool share) {
    final st = MarketStore.instance;
    final b = StringBuffer();
    if (widget.extraContext != null) b.writeln(widget.extraContext);
    if (includeMarket && st.market != null && widget.extraContext == null) b.writeln(marketContext(st.market!));
    if (includeMarket && st.dividends.isNotEmpty && widget.extraContext == null) {
      b.writeln('### Calendrier dividendes récent');
      for (final d in st.dividends.take(60)) {
        b.writeln(
          '${d.symbol} net ${d.netAmount} FCFA rdt ${d.yieldPct}% détach. ${d.exDate?.toIso8601String().substring(0, 10)} ${d.status}',
        );
      }
    }
    if (share) b.writeln(_positions(PortfolioStore.instance));
    return b.toString();
  }

  Future<void> _send([String? text]) async {
    final t = (text ?? ctrl.text).trim();
    final target = recipient;
    if (t.isEmpty || busy || target == null) return;
    final share = includePortfolio;
    final question = ChatMsg('user', t);
    ctrl.clear();
    setState(() {
      includePortfolio = false;
      msgs.add(question);
      busy = true;
    });
    try {
      final r = await LlmClient.chat(target, '$_sysChat\n\n# CONTEXTE DE DONNÉES\n${_context(share)}', [...history, question]);
      final answer = ChatMsg('assistant', r);
      msgs.add(answer);
      // Le modèle peut citer des positions. Ne jamais rejouer ce tour ni les erreurs.
      if (!share) history.addAll([question, answer]);
    } catch (e) {
      msgs.add(ChatMsg('assistant', '❌ $e'));
    }
    if (mounted) setState(() => busy = false);
  }

  @override
  void initState() {
    super.initState();
    LlmConfig.instance.addListener(_configChanged);
  }

  void _configChanged() => setState(resetSharing);

  @override
  void dispose() {
    LlmConfig.instance.removeListener(_configChanged);
    ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final target = recipient;
    final body = Column(
      children: [
        Flexible(
          flex: 2,
          child: SingleChildScrollView(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                children: [
                  IgnorePointer(
                    ignoring: busy,
                    child: providerPicker(
                      provider,
                      (p) => setState(() {
                        provider = p;
                        resetSharing();
                      }),
                    ),
                  ),
                  if (widget.extraContext == null)
                    FilterChip(
                      label: const Text('Données marché'),
                      selected: includeMarket,
                      onSelected: (v) => setState(() => includeMarket = v),
                    ),
                  _consent(includePortfolio, busy ? null : (v) => setState(() => includePortfolio = v), PortfolioStore.instance),
                  if (msgs.isNotEmpty)
                    IconButton(
                      icon: const Icon(Icons.delete_sweep),
                      onPressed: busy
                          ? null
                          : () => setState(() {
                              msgs.clear();
                              resetSharing();
                            }),
                    ),
                  if (target != null)
                    Text(
                      '${_recipient(target)} : question'
                      '${history.isEmpty ? "" : ", historique hors tours privés"}'
                      '${widget.extraContext != null
                          ? ", fiche titre et actualités"
                          : includeMarket
                          ? ", marché et dividendes"
                          : ""}.'
                      '${includePortfolio ? " Symboles, quantités et PRU pour cet envoi uniquement." : ""}',
                    ),
                ],
              ),
            ),
          ),
        ),
        Expanded(
          flex: 3,
          child: msgs.isEmpty
              ? ListView(
                  padding: const EdgeInsets.all(12),
                  children: [
                    const Text('Les positions ne sont jointes que sur demande, pour un seul envoi.'),
                    const SizedBox(height: 8),
                    if (LlmConfig.instance.ready.isEmpty)
                      Card(
                        child: ListTile(
                          leading: const Icon(Icons.key_outlined),
                          title: const Text('Aucune clé API configurée'),
                          subtitle: const Text(
                            'Ajoute une clé Claude, OpenAI, Gemini, Grok ou ton Ollama local dans Outils › Réglages. '
                            'Le reste de l’app fonctionne sans IA.',
                          ),
                        ),
                      ),
                    // Suggestions : cartes pleine largeur (les chips débordaient sur les phrases longues)
                    for (final s in suggestions)
                      Card(
                        child: ListTile(
                          dense: true,
                          leading: const Icon(Icons.chat_bubble_outline, size: 20),
                          title: Text(s),
                          enabled: LlmConfig.instance.ready.isNotEmpty,
                          onTap: () => _send(s),
                        ),
                      ),
                  ],
                )
              : ListView.builder(
                  padding: const EdgeInsets.all(12),
                  itemCount: msgs.length,
                  itemBuilder: (c, i) {
                    final m = msgs[i];
                    final me = m.role == 'user';
                    return Align(
                      alignment: me ? Alignment.centerRight : Alignment.centerLeft,
                      child: Container(
                        margin: const EdgeInsets.symmetric(vertical: 4),
                        padding: const EdgeInsets.all(10),
                        constraints: const BoxConstraints(maxWidth: 680),
                        decoration: BoxDecoration(
                          color: me
                              ? Theme.of(context).colorScheme.primaryContainer
                              : Theme.of(context).colorScheme.surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: me ? SelectableText(m.content) : Md(m.content),
                      ),
                    );
                  },
                ),
        ),
        if (busy) const LinearProgressIndicator(),
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: ctrl,
                    minLines: 1,
                    maxLines: 4,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => _send(),
                    decoration: const InputDecoration(hintText: 'Ta question…', border: OutlineInputBorder(), isDense: true),
                  ),
                ),
                IconButton(icon: const Icon(Icons.send), onPressed: busy || target == null ? null : _send),
              ],
            ),
          ),
        ),
      ],
    );
    if (widget.embedded) return body;
    return Scaffold(
      appBar: AppBar(title: Text('IA · ${widget.title}')),
      body: body,
    );
  }
}
