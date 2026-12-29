import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../alerts/background.dart';
import '../alerts/channels.dart';
import '../alerts/engine.dart';
import '../portfolio/portfolio.dart';
import '../state.dart';
import 'fmt.dart';

/// Alertes : canaux (notification, Telegram, WhatsApp, SMS), déclencheurs,
/// vérification en arrière-plan et historique.
class AlertsScreen extends StatefulWidget {
  const AlertsScreen({super.key});
  @override
  State<AlertsScreen> createState() => _AlertsScreenState();
}

class _AlertsScreenState extends State<AlertsScreen> with WidgetsBindingObserver {
  AlertConfig? cfg;
  int? _appliedMinutes;
  List<SentRecord> history = [];
  String? lastRun;
  List<String> lastErrors = [];
  bool checking = false;
  final tgToken = TextEditingController(), tgChat = TextEditingController();
  final waPhone = TextEditingController(), waKey = TextEditingController();
  final smsTo = TextEditingController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    for (final c in [tgToken, tgChat, waPhone, waKey, smsTo]) {
      c.dispose();
    }
    super.dispose();
  }

  // retour dans l'app : la tâche de fond a pu envoyer des alertes entre-temps
  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed && cfg != null) _reloadHistory();
  }

  Future<void> _reloadHistory() async {
    final p = await SharedPreferences.getInstance();
    await p.reload();
    final records = await AlertEngine.history(p);
    if (!mounted) return;
    setState(() {
      history = records;
      lastRun = p.getString('alert_last_run');
    });
  }

  Future<void> _load() async {
    final p = await SharedPreferences.getInstance();
    await p.reload();
    final c = await AlertConfig.load();
    final records = await AlertEngine.history(p);
    if (!mounted) return;
    tgToken.text = c.tgToken;
    tgChat.text = c.tgChat;
    waPhone.text = c.waPhone;
    waKey.text = c.waKey;
    smsTo.text = c.smsTo;
    _appliedMinutes ??= c.backgroundMinutes;
    setState(() {
      cfg = c;
      history = records;
      lastRun = p.getString('alert_last_run');
      lastErrors = ((jsonDecode(p.getString('alert_last_errors') ?? '[]')) as List).cast<String>();
    });
  }

  Future<void> _save() async {
    final c = cfg!
      ..tgToken = tgToken.text.trim()
      ..tgChat = tgChat.text.trim()
      ..waPhone = waPhone.text.trim()
      ..waKey = waKey.text.trim()
      ..smsTo = smsTo.text.trim();
    await c.save();
    if (c.backgroundMinutes != _appliedMinutes) {
      _appliedMinutes = c.backgroundMinutes;
      await AlertScheduler.apply(c.backgroundMinutes, changed: true);
    }
    if (mounted) setState(() {});
  }

  void _snack(String m, {bool error = false}) {
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(m),
        backgroundColor: error ? Theme.of(context).colorScheme.error : null,
        duration: Duration(seconds: error ? 6 : 3),
      ),
    );
  }

  Future<void> _test(String name, Future<void> Function() f) async {
    await _save();
    try {
      await f();
      _snack('$name : message de test accepté ✓');
    } catch (e) {
      _snack('$e'.replaceFirst('Exception: ', ''), error: true);
    }
  }

  static const _testMsg = '✅ BRVM Décision : les alertes arrivent bien ici.';

  Future<void> _checkNow() async {
    await _save();
    setState(() => checking = true);
    final store = MarketStore.instance;
    final CheckResult r;
    try {
      r = await AlertEngine.run(market: store.offline ? null : store.market);
      await _load();
    } catch (_) {
      if (mounted) _snack('Impossible de vérifier les alertes.', error: true);
      return;
    } finally {
      if (mounted) setState(() => checking = false);
    }
    if (!mounted) return;
    final n = r.sent.length;
    _snack(
      n == 0
          ? 'Aucune acceptation par un canal${r.errors.isEmpty ? '' : ' (${r.errors.length} erreur(s))'}'
          : '$n alerte${n > 1 ? 's' : ''} acceptée${n > 1 ? 's' : ''}',
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = cfg;
    final t = Theme.of(context).textTheme;
    if (c == null) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    Widget section(String s) => Padding(
      padding: const EdgeInsets.fromLTRB(4, 18, 4, 6),
      child: Text(s, style: t.titleMedium),
    );
    Widget sw(String title, String? sub, bool v, ValueChanged<bool> on) => SwitchListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 4),
      title: Text(title),
      subtitle: sub == null ? null : Text(sub),
      value: v,
      onChanged: (x) {
        on(x);
        _save();
      },
    );
    final pfs = PortfolioStore.instance;

    return Scaffold(
      appBar: AppBar(title: const Text('Alertes & notifications')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 32),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Ce qui est surveillé', style: t.titleSmall),
                  ListenableBuilder(
                    listenable: MarketStore.instance,
                    builder: (context, _) {
                      final market = MarketStore.instance.market;
                      if (market == null || MarketStore.instance.offline) {
                        return const Text('Alertes prix en pause : aucun relevé réseau disponible.');
                      }
                      if (market.closed) return const Text('Marché fermé : aucune alerte de prix.');
                      if (!market.quotes.any((q) => market.actionable(q, DateTime.now()))) {
                        return const Text('Alertes prix en pause : aucune cotation récente avec horodatage vérifié.');
                      }
                      return const Text('Seules les cotations récentes et horodatées sont évaluées.');
                    },
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '${pfs.alerts.length} alerte(s) de prix · ${pfs.wishlist.length} cible(s) de wishlist · '
                    '${pfs.watchlist.length} favori(s) · ${pfs.summary().positions.length} position(s)',
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Les alertes de prix se créent depuis la fiche d’un titre ou l’onglet Suivi.',
                    style: t.bodySmall?.copyWith(color: Theme.of(context).colorScheme.outline),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          lastRun == null ? 'Jamais vérifié' : 'Dernière vérification : ${_ago(DateTime.parse(lastRun!))}',
                          style: t.bodySmall,
                        ),
                      ),
                      FilledButton.icon(
                        onPressed: checking ? null : _checkNow,
                        icon: checking
                            ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                            : const Icon(Icons.radar),
                        label: const Text('Vérifier'),
                      ),
                    ],
                  ),
                  if (lastErrors.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        '⚠ ${lastErrors.first.replaceAll('Exception: ', '')}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: t.bodySmall?.copyWith(color: Theme.of(context).colorScheme.error),
                      ),
                    ),
                ],
              ),
            ),
          ),

          section('Quand m’alerter'),
          sw(
            'Prix d’alerte et cibles de wishlist',
            'Une fois par séance tant que le seuil est franchi',
            c.priceAlerts,
            (v) => c.priceAlerts = v,
          ),
          sw('Forte variation d’un titre suivi', 'Favoris, positions et wishlist', c.bigMoves, (v) => c.bigMoves = v),
          if (c.bigMoves)
            _SliderRow('Seuil', '${c.moveThreshold.toStringAsFixed(1).replaceAll('.', ',')} %', c.moveThreshold, 2, 7.5, 11, (v) {
              setState(() => c.moveThreshold = v);
            }, _save),
          sw(
            'Détachements de dividende',
            'Titres suivis : ${c.detachDays} jours avant · toute la cote : 2 jours avant',
            c.detachments,
            (v) => c.detachments = v,
          ),
          if (c.detachments)
            _SliderRow('Prévenir', '${c.detachDays} j avant', c.detachDays.toDouble(), 1, 21, 20, (v) {
              setState(() => c.detachDays = v.round());
            }, _save),
          sw('OPV, introductions, emprunts', 'Nouveaux avis officiels BRVM', c.operations, (v) => c.operations = v),
          sw('Communiqués et AG des sociétés suivies', null, c.companyNews, (v) => c.companyNews = v),
          sw('Nouvelles vidéos YouTube', 'Chaînes suivies (Outils › YouTube)', c.videos, (v) => c.videos = v),
          sw('Résumé de clôture', 'Une fois par séance : indice, palmarès, tes titres', c.dailySummary, (v) => c.dailySummary = v),

          section('Vérification automatique'),
          ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 4),
            title: const Text('Même app fermée'),
            subtitle: const Text('Android peut différer les vérifications. Pas de temps réel garanti.'),
            trailing: DropdownButton<int>(
              value: c.backgroundMinutes,
              items: const [
                DropdownMenuItem(value: 0, child: Text('Désactivée')),
                DropdownMenuItem(value: 15, child: Text('15 min')),
                DropdownMenuItem(value: 30, child: Text('30 min')),
                DropdownMenuItem(value: 60, child: Text('1 h')),
                DropdownMenuItem(value: 180, child: Text('3 h')),
              ],
              onChanged: (v) {
                setState(() => c.backgroundMinutes = v ?? 60);
                _save();
              },
            ),
          ),

          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () async {
                await _save();
                await AlertScheduler.runOnceSoon();
                _snack('Vérification en arrière-plan dans ~10 s : tu peux fermer l’app.');
              },
              icon: const Icon(Icons.schedule_send_outlined),
              label: const Text('Tester en arrière-plan'),
            ),
          ),

          section('Où recevoir les alertes'),
          _ChannelCard(
            icon: Icons.notifications_active_outlined,
            title: 'Notification sur ce téléphone',
            subtitle: 'Gratuit, sans compte',
            enabled: c.local,
            onToggle: (v) async {
              if (v && !await Channels.requestLocalPermission()) {
                _snack('Autorise les notifications dans les réglages Android', error: true);
              }
              setState(() => c.local = v);
              _save();
            },
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  onPressed: () => _test('Notification', () async {
                    await Channels.requestLocalPermission();
                    await Channels.local(1, 'BRVM Décision', _testMsg);
                  }),
                  icon: const Icon(Icons.send),
                  label: const Text('Tester'),
                ),
              ),
            ],
          ),
          _ChannelCard(
            icon: Icons.telegram,
            title: 'Telegram',
            subtitle: 'Gratuit · via ton propre bot',
            enabled: c.telegram,
            onToggle: (v) {
              setState(() => c.telegram = v);
              _save();
            },
            children: [
              const _Steps([
                'Dans Telegram, écris à @BotFather : /newbot, choisis un nom.',
                'Copie le jeton qu’il te donne ci-dessous.',
                'Ouvre ton nouveau bot et envoie-lui /start.',
                'Appuie sur « Trouver ma conversation ».',
              ]),
              TextField(
                controller: tgToken,
                obscureText: true,
                decoration: const InputDecoration(labelText: 'Jeton du bot (123456:ABC…)'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: tgChat,
                decoration: const InputDecoration(labelText: 'Identifiant de conversation (chat_id)'),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: () async {
                      try {
                        final (id, name) = await Channels.telegramFindChat(tgToken.text);
                        tgChat.text = id;
                        await _save();
                        _snack('Conversation trouvée : $name ($id)');
                      } catch (e) {
                        _snack('$e'.replaceFirst('Exception: ', ''), error: true);
                      }
                    },
                    icon: const Icon(Icons.search),
                    label: const Text('Trouver ma conversation'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => _test('Telegram', () => Channels.telegram(tgToken.text, tgChat.text, _testMsg)),
                    icon: const Icon(Icons.send),
                    label: const Text('Tester'),
                  ),
                ],
              ),
            ],
          ),
          _ChannelCard(
            icon: Icons.chat_outlined,
            title: 'WhatsApp',
            subtitle: 'Gratuit · service CallMeBot, messages vers ton propre numéro',
            enabled: c.whatsapp,
            onToggle: (v) {
              setState(() => c.whatsapp = v);
              _save();
            },
            children: [
              const _Steps([
                'Ajoute le contact +34 666 38 75 36 (CallMeBot).',
                'Envoie-lui sur WhatsApp : I allow callmebot to send me messages',
                'Tu reçois une clé (APIKEY) : colle-la ci-dessous avec ton numéro.',
              ]),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () => launchUrl(
                    Uri.parse('https://wa.me/34666387536?text=${Uri.encodeComponent('I allow callmebot to send me messages')}'),
                    mode: LaunchMode.externalApplication,
                  ),
                  icon: const Icon(Icons.open_in_new, size: 18),
                  label: const Text('Ouvrir WhatsApp avec le message prêt'),
                ),
              ),
              TextField(
                controller: waPhone,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(labelText: 'Ton numéro WhatsApp', hintText: '+226 70 00 00 00'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: waKey,
                obscureText: true,
                decoration: const InputDecoration(labelText: 'Clé CallMeBot (APIKEY)'),
              ),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  onPressed: () => _test('WhatsApp', () => Channels.whatsapp(waPhone.text, waKey.text, _testMsg)),
                  icon: const Icon(Icons.send),
                  label: const Text('Tester'),
                ),
              ),
              Text(
                'Service tiers gratuit pour usage personnel : il peut être lent ou indisponible. Telegram est plus fiable.',
                style: t.bodySmall?.copyWith(color: Theme.of(context).colorScheme.outline),
              ),
            ],
          ),
          _ChannelCard(
            icon: Icons.sms_outlined,
            title: 'SMS',
            subtitle: 'Envoyé depuis ta carte SIM : coût d’un SMS de ton forfait',
            enabled: c.sms,
            onToggle: (v) async {
              if (v) {
                final st = await Permission.sms.request();
                if (!st.isGranted) {
                  _snack('Permission SMS refusée', error: true);
                  return;
                }
              }
              setState(() => c.sms = v);
              _save();
            },
            children: [
              TextField(
                controller: smsTo,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(labelText: 'Numéro qui reçoit les SMS', hintText: '+226 70 00 00 00'),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Seulement les alertes importantes'),
                subtitle: const Text('Prix, cibles de wishlist, OPV — pas les vidéos ni les résumés'),
                value: c.smsImportantOnly,
                onChanged: (v) {
                  setState(() => c.smsImportantOnly = v);
                  _save();
                },
              ),
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  onPressed: () => _test('SMS', () async {
                    if (!(await Permission.sms.request()).isGranted) throw Exception('Permission SMS refusée');
                    await Channels.sms(smsTo.text, _testMsg);
                  }),
                  icon: const Icon(Icons.send),
                  label: const Text('Tester'),
                ),
              ),
            ],
          ),

          section('Historique'),
          const Text('Heure de détection · Accepté par un canal ne signifie pas lu. Jusqu’à 3 tentatives par canal.'),
          if (history.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
              child: Text(
                'Aucune alerte détectée pour l’instant.',
                style: t.bodyMedium?.copyWith(color: Theme.of(context).colorScheme.outline),
              ),
            ),
          for (final h in history.take(40))
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 4),
              title: Text(h.title, maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text('${_ago(h.at)} · ${h.channels.isEmpty ? 'ancien statut inconnu' : h.channels}\n${h.body}'),
            ),
        ],
      ),
    );
  }

  static String _ago(DateTime d) {
    final m = DateTime.now().difference(d).inMinutes;
    if (m < 1) return 'à l’instant';
    if (m < 60) return 'il y a $m min';
    if (m < 1440) return 'il y a ${m ~/ 60} h';
    return 'le ${dmy(d)}';
  }
}

class _ChannelCard extends StatelessWidget {
  final IconData icon;
  final String title, subtitle;
  final bool enabled;
  final ValueChanged<bool> onToggle;
  final List<Widget> children;
  const _ChannelCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.enabled,
    required this.onToggle,
    required this.children,
  });
  @override
  Widget build(BuildContext context) => Card(
    child: Column(
      children: [
        SwitchListTile(
          secondary: Icon(icon, color: enabled ? Theme.of(context).colorScheme.primary : null),
          title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
          subtitle: Text(subtitle),
          value: enabled,
          onChanged: onToggle,
        ),
        if (enabled)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
          ),
      ],
    ),
  );
}

class _Steps extends StatelessWidget {
  final List<String> steps;
  const _Steps(this.steps);
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < steps.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 20,
                  child: Text('${i + 1}.', style: const TextStyle(fontWeight: FontWeight.w700)),
                ),
                Expanded(child: SelectableText(steps[i])),
              ],
            ),
          ),
      ],
    ),
  );
}

class _SliderRow extends StatelessWidget {
  final String label, value;
  final double v, min, max;
  final int divisions;
  final ValueChanged<double> onChanged;
  final VoidCallback onEnd;
  const _SliderRow(this.label, this.value, this.v, this.min, this.max, this.divisions, this.onChanged, this.onEnd);
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(left: 4),
    child: Row(
      children: [
        Text(label),
        Expanded(
          child: Slider(
            value: v.clamp(min, max),
            min: min,
            max: max,
            divisions: divisions,
            label: value,
            onChanged: onChanged,
            onChangeEnd: (_) => onEnd(),
          ),
        ),
        SizedBox(
          width: 72,
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()]),
          ),
        ),
      ],
    ),
  );
}
