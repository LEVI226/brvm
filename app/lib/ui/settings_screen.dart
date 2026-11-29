import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../ai/llm.dart';
import 'local_ai_card.dart';
import '../core/error_log.dart';
import '../data/brvm_api.dart';
import '../state.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});
  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final cfg = LlmConfig.instance;
  late final keyCtrl = {for (final p in Provider.values) p: TextEditingController(text: cfg.keys[p])};
  late final modelCtrl = {for (final p in Provider.values) p: TextEditingController(text: cfg.models[p])};
  late final baseCtrl = TextEditingController(text: cfg.customBaseUrl);
  late final proxyCtrl = TextEditingController(text: BrvmApi.instance.proxy);
  late int minutes = MarketStore.instance.refreshMinutes;
  final testing = <Provider, String>{};

  Future<void> _save() async {
    for (final p in Provider.values) {
      if (p == Provider.local) continue;
      cfg.keys[p] = keyCtrl[p]!.text.trim();
      cfg.models[p] = modelCtrl[p]!.text.trim().isEmpty ? defaultModels[p]! : modelCtrl[p]!.text.trim();
    }
    cfg.customBaseUrl = baseCtrl.text.trim();
    await cfg.save();
    await MarketStore.instance.setSettings(proxy: proxyCtrl.text.trim(), minutes: minutes);
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Réglages enregistrés')));
  }

  Future<void> _test(Provider p) async {
    await _save();
    setState(() => testing[p] = '…');
    try {
      final r = await LlmClient.chat(p, 'Réponds en un mot.', [ChatMsg('user', 'Dis OK')], maxTokens: 20);
      testing[p] = '✅ ${r.trim()}';
    } catch (e) {
      testing[p] = '❌ $e';
    }
    if (mounted) setState(() {});
  }

  Future<void> _list(Provider p) async {
    await _save();
    try {
      final models = await LlmClient.listModels(p);
      if (!mounted) return;
      final pick = await showDialog<String>(
        context: context,
        builder: (c) => SimpleDialog(
          title: Text('Modèles ${providerLabels[p]}'),
          children: [for (final m in models) SimpleDialogOption(onPressed: () => Navigator.pop(c, m), child: Text(m))],
        ),
      );
      if (pick != null) {
        modelCtrl[p]!.text = pick;
        await _save();
      }
    } catch (e) {
      setState(() => testing[p] = '❌ $e');
    }
  }

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(12),
    children: [
      Text('Fournisseurs IA', style: Theme.of(context).textTheme.titleLarge),
      const Text('Les clés sont stockées chiffrées sur l\'appareil (Keystore/Keychain) et envoyées uniquement au fournisseur choisi.'),
      const SizedBox(height: 8),
      const SizedBox(height: 4),
      DropdownButtonFormField<Provider>(
        initialValue: cfg.defaultProvider,
        isExpanded: true,
        decoration: const InputDecoration(labelText: 'IA par défaut', helperText: 'Préside aussi le comité IA'),
        items: [
          for (final p in Provider.values)
            DropdownMenuItem(
              value: p,
              child: Text(providerLabels[p]!, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
        ],
        onChanged: (v) => cfg.defaultProvider = v!,
      ),
      LocalAiCard(onTest: () => _test(Provider.local), testResult: testing[Provider.local]),
      for (final p in Provider.values.where((p) => p != Provider.local))
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 10,
              children: [
                Text(providerLabels[p]!, style: const TextStyle(fontWeight: FontWeight.bold)),
                if (p == Provider.custom)
                  TextField(
                    controller: baseCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Adresse (Base URL)',
                      hintText: 'http://192.168.1.10:11434/v1',
                      helperText: 'Ollama sur ton PC, OpenRouter : https://openrouter.ai/api/v1',
                      helperMaxLines: 2,
                    ),
                  ),
                TextField(
                  controller: keyCtrl[p],
                  obscureText: true,
                  decoration: InputDecoration(labelText: p == Provider.custom ? 'Clé API (optionnelle)' : 'Clé API'),
                ),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: modelCtrl[p],
                        decoration: const InputDecoration(labelText: 'Modèle'),
                      ),
                    ),
                    IconButton(tooltip: 'Lister les modèles', onPressed: () => _list(p), icon: const Icon(Icons.list_alt)),
                    IconButton(tooltip: 'Tester la clé', onPressed: () => _test(p), icon: const Icon(Icons.play_circle_outline)),
                  ],
                ),
                if (testing[p] != null) Text(testing[p]!, maxLines: 4, overflow: TextOverflow.ellipsis),
              ],
            ),
          ),
        ),
      const SizedBox(height: 12),
      Text('Données', style: Theme.of(context).textTheme.titleLarge),
      DropdownButtonFormField<int>(
        initialValue: minutes,
        isExpanded: true,
        decoration: const InputDecoration(labelText: 'Rafraîchissement automatique'),
        items: const [
          DropdownMenuItem(value: 0, child: Text('Manuel')),
          DropdownMenuItem(value: 5, child: Text('5 min')),
          DropdownMenuItem(value: 15, child: Text('15 min')),
          DropdownMenuItem(value: 60, child: Text('1 h')),
        ],
        onChanged: (v) => minutes = v!,
      ),
      TextField(
        controller: proxyCtrl,
        decoration: InputDecoration(
          labelText: 'Proxy CORS (uniquement version Web)',
          helperText: kIsWeb ? 'Requis dans un navigateur. Ex: https://corsproxy.io/?url=' : 'Laisser vide sur Android/iOS/Windows',
        ),
      ),
      const SizedBox(height: 16),
      FilledButton.icon(onPressed: _save, icon: const Icon(Icons.save), label: const Text('Enregistrer')),
      const SizedBox(height: 16),
      Card(
        child: Column(
          children: [
            ListTile(
              leading: const Icon(Icons.bug_report_outlined),
              title: const Text('Journal des erreurs'),
              subtitle: Text('${ErrorLog.instance.entries.length} erreur(s) enregistrée(s) sur l\'appareil'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ErrorLogScreen())),
            ),
            ListTile(
              leading: const Icon(Icons.info_outline),
              title: const Text('Version'),
              subtitle: Text(ErrorLog.instance.version.isEmpty ? '—' : ErrorLog.instance.version),
            ),
          ],
        ),
      ),
      const SizedBox(height: 24),
      const Text(
        'BRVM Décision — usage personnel. Données publiques brvm.org et sikafinance.com ; '
        'leur exactitude n\'est pas garantie. Les analyses IA et le score sont des aides à la décision, '
        'pas des conseils en investissement.',
        style: TextStyle(fontSize: 12, color: Colors.grey),
      ),
    ],
  );
}
