import 'package:flutter/material.dart';

import 'news_screen.dart';
import 'tools_screen.dart';
import 'order_book_screen.dart';
import 'experience.dart';

class ExplorerScreen extends StatelessWidget {
  const ExplorerScreen({super.key});
  @override
  Widget build(BuildContext context) {
    Widget entry(IconData icon, String title, String subtitle, Widget page) => ListTile(
      contentPadding: const EdgeInsets.symmetric(vertical: 12, horizontal: 0),
      leading: Icon(icon),
      title: Text(title),
      subtitle: Text(subtitle),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => Scaffold(
            appBar: AppBar(title: Text(title), actions: const [ExperienceModeButton()]),
            body: page,
          ),
        ),
      ),
    );
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Text('Approfondir, à votre rythme', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 8),
        const Text('Les informations et outils complémentaires, sans encombrer votre suivi.'),
        const SizedBox(height: 24),
        entry(Icons.event_note_outlined, 'Actualités et calendrier', 'Publications, dividendes et opérations', const NewsScreen()),
        const Divider(),
        entry(Icons.calculate_outlined, 'Outils et simulateurs', 'Frais, portefeuille virtuel et ressources', const ToolsScreen()),
        const Divider(),
        ListTile(
          contentPadding: const EdgeInsets.symmetric(vertical: 12),
          leading: const Icon(Icons.school_outlined),
          title: const Text('Comprendre les ordres'),
          subtitle: const Text('Prix, quantités et liquidité · exemple fictif'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const OrderBookScreen(symbol: 'Pédagogie'))),
        ),
      ],
    );
  }
}
