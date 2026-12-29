import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Rapport de plantage LOCAL (sans Firebase ni serveur) : toutes les
/// exceptions non gérées sont conservées sur l'appareil (50 dernières) et
/// consultables / copiables dans Réglages › Journal des erreurs.
class ErrorLog extends ChangeNotifier {
  ErrorLog._();
  static final ErrorLog instance = ErrorLog._();
  final List<Map<String, String>> entries = [];
  String version = '';

  Future<void> install() async {
    final p = await SharedPreferences.getInstance();
    // Les anciens messages et piles pouvaient contenir des données saisies.
    if (p.containsKey('error_log')) await p.remove('error_log');
    entries
      ..clear()
      ..addAll((jsonDecode(p.getString('error_log_v2') ?? '[]') as List).map((e) => Map<String, String>.from(e)));
    try {
      final info = await PackageInfo.fromPlatform();
      version = '${info.version}+${info.buildNumber}';
    } catch (_) {}
    final prev = FlutterError.onError;
    FlutterError.onError = (d) {
      record(d.exception, d.stack, context: d.context?.toString());
      if (!kReleaseMode) prev?.call(d);
    };
    PlatformDispatcher.instance.onError = (e, s) {
      record(e, s, context: 'async');
      return true; // l'app continue au lieu de crasher
    };
  }

  Future<void> record(Object e, StackTrace? s, {String? context}) async {
    entries.insert(0, {
      'date': DateTime.now().toIso8601String(),
      'version': version,
      'error': e.runtimeType.toString(),
      'context': context == 'async' ? 'async' : 'Flutter',
      'stack': RegExp(r'package:brvm_decision/[a-zA-Z0-9_/]+\.dart:\d+:\d+')
          .allMatches(s?.toString() ?? '')
          .take(12)
          .map((m) => m[0])
          .join('\n'),
    });
    if (entries.length > 50) entries.removeRange(50, entries.length);
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString('error_log_v2', jsonEncode(entries));
    } catch (_) {}
    notifyListeners();
  }

  Future<void> clear() async {
    entries.clear();
    final p = await SharedPreferences.getInstance();
    await p.remove('error_log_v2');
    notifyListeners();
  }

  String asText() => entries.map((e) => '[${e['date']}] v${e['version']} ${e['context']}\n${e['error']}\n${e['stack']}').join('\n\n');
}

class ErrorLogScreen extends StatelessWidget {
  const ErrorLogScreen({super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: ErrorLog.instance,
    builder: (context, _) {
      final log = ErrorLog.instance;
      return Scaffold(
        appBar: AppBar(
          title: const Text('Journal des erreurs'),
          actions: [
            IconButton(
              tooltip: 'Copier',
              icon: const Icon(Icons.copy),
              onPressed: log.entries.isEmpty
                  ? null
                  : () {
                      Clipboard.setData(ClipboardData(text: log.asText()));
                      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Journal copié')));
                    },
            ),
            IconButton(tooltip: 'Vider', icon: const Icon(Icons.delete_sweep), onPressed: log.entries.isEmpty ? null : log.clear),
          ],
        ),
        body: log.entries.isEmpty
            ? const Center(child: Text('Aucune erreur enregistrée 🎉'))
            : ListView(
                children: [
                  for (final e in log.entries)
                    ExpansionTile(
                      leading: const Icon(Icons.bug_report, color: Colors.red),
                      title: Text(e['error'] ?? '', maxLines: 2, overflow: TextOverflow.ellipsis),
                      subtitle: Text('${e['date']?.substring(0, 19).replaceAll('T', ' ')} · v${e['version']} ${e['context']}'),
                      children: [
                        Padding(
                          padding: const EdgeInsets.all(12),
                          child: SelectableText(e['stack'] ?? '', style: const TextStyle(fontFamily: 'monospace', fontSize: 11)),
                        ),
                      ],
                    ),
                ],
              ),
      );
    },
  );
}
