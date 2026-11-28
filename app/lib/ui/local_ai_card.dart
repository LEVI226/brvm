import 'package:flutter/material.dart';

import '../ai/on_device.dart';

/// Réglages › IA sur le téléphone : télécharger / supprimer un modèle embarqué.
class LocalAiCard extends StatelessWidget {
  final void Function()? onTest;
  final String? testResult;
  const LocalAiCard({super.key, this.onTest, this.testResult});

  @override
  Widget build(BuildContext context) {
    final ai = OnDeviceAi.instance;
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: ai,
      builder: (context, _) => Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 10,
            children: [
              Row(
                children: [
                  Icon(Icons.phone_android, color: cs.primary),
                  const SizedBox(width: 8),
                  Expanded(child: Text('IA sur le téléphone', style: t.titleMedium)),
                  if (ai.ready)
                    Chip(
                      label: const Text('Prête'),
                      avatar: Icon(Icons.check_circle, size: 18, color: cs.primary),
                    ),
                ],
              ),
              Text(
                'Gratuite, sans clé ni crédit, et fonctionne hors-ligne : le modèle tourne sur ton téléphone '
                'et rien ne sort de l\'appareil. Plus lente qu\'une IA en ligne.',
                style: t.bodySmall,
              ),
              if (!OnDeviceAi.supported)
                Text('Disponible uniquement sur Android 11+ (téléphone arm64).', style: t.bodySmall?.copyWith(color: cs.error))
              else if (ai.downloading) ...[
                LinearProgressIndicator(value: (ai.progress ?? 0) / 100),
                Row(
                  children: [
                    Expanded(child: Text('Téléchargement… ${ai.progress ?? 0} %  (garde l\'app ouverte, Wi-Fi conseillé)')),
                    TextButton(onPressed: ai.cancel, child: const Text('Annuler')),
                  ],
                ),
              ] else if (ai.ready) ...[
                Text('Modèle : ${localModelById(ai.installed!).label} (${localModelById(ai.installed!).size})'),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Utiliser la puce graphique (GPU)'),
                  subtitle: const Text('Plus rapide sur la plupart des téléphones. Si l\'app se ferme pendant une réponse, désactive-le.'),
                  value: ai.useGpu,
                  onChanged: ai.setGpu,
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (onTest != null)
                      FilledButton.tonalIcon(onPressed: onTest, icon: const Icon(Icons.play_arrow), label: const Text('Tester')),
                    OutlinedButton.icon(
                      onPressed: () async {
                        final ok = await showDialog<bool>(
                          context: context,
                          builder: (c) => AlertDialog(
                            title: const Text('Supprimer le modèle ?'),
                            content: const Text('Libère l\'espace sur le téléphone. Tu pourras le retélécharger.'),
                            actions: [
                              TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Garder')),
                              FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Supprimer')),
                            ],
                          ),
                        );
                        if (ok == true) await ai.remove();
                      },
                      icon: const Icon(Icons.delete_outline),
                      label: const Text('Supprimer'),
                    ),
                  ],
                ),
              ] else
                for (final m in localModels)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(m.label),
                    subtitle: Text('${m.size} · ${m.note}'),
                    trailing: IconButton.filledTonal(
                      tooltip: 'Télécharger ${m.label}',
                      onPressed: () => ai.download(m),
                      icon: const Icon(Icons.download),
                    ),
                  ),
              if (ai.error != null) Text(ai.error!, style: t.bodySmall?.copyWith(color: cs.error)),
              if (testResult != null) Text(testResult!),
            ],
          ),
        ),
      ),
    );
  }
}
