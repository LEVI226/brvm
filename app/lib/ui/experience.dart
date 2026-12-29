import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// La préférence ne change que la présentation, jamais les règles financières.
class ExperienceSettings extends ChangeNotifier {
  static final instance = ExperienceSettings();
  static const _key = 'experience_advanced_v1';
  bool _advanced = false;
  bool get advanced => _advanced;
  Future<void> load() async {
    _advanced = (await SharedPreferences.getInstance()).getBool(_key) ?? false;
    notifyListeners();
  }

  Future<void> setAdvanced(bool value) async {
    final ok = await (await SharedPreferences.getInstance()).setBool(_key, value);
    if (!ok) throw StateError('Préférence non enregistrée');
    _advanced = value;
    notifyListeners();
  }
}

class ExperienceModeButton extends StatelessWidget {
  const ExperienceModeButton({super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: ExperienceSettings.instance,
    builder: (context, _) => PopupMenuButton<bool>(
      tooltip: 'Mode d’affichage',
      icon: Icon(ExperienceSettings.instance.advanced ? Icons.tune : Icons.view_agenda_outlined),
      initialValue: ExperienceSettings.instance.advanced,
      onSelected: (value) async {
        try {
          await ExperienceSettings.instance.setAdvanced(value);
        } catch (_) {
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Impossible de mémoriser le mode. Réessayez.')));
          }
        }
      },
      itemBuilder: (_) => const [
        PopupMenuItem(
          value: false,
          child: ListTile(contentPadding: EdgeInsets.zero, title: Text('Essentiel'), subtitle: Text('Les informations clés')),
        ),
        PopupMenuItem(
          value: true,
          child: ListTile(contentPadding: EdgeInsets.zero, title: Text('Avancé'), subtitle: Text('Analyse et outils détaillés')),
        ),
      ],
    ),
  );
}
