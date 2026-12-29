import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'on_device.dart';

enum Provider { claude, openai, gemini, grok, custom, local }

const providerLabels = {
  Provider.claude: 'Claude (Anthropic)',
  Provider.openai: 'OpenAI',
  Provider.gemini: 'Gemini (Google)',
  Provider.grok: 'Grok (xAI)',
  Provider.custom: 'Compatible OpenAI (Ollama, OpenRouter, DeepSeek…)',
  Provider.local: 'Sur le téléphone (hors-ligne, gratuit)',
};

/// Modèles par défaut — modifiables dans Réglages (bouton « Lister » pour
/// récupérer la liste réelle exposée par chaque fournisseur avec ta clé).
const defaultModels = {
  Provider.claude: 'claude-sonnet-4-5',
  Provider.openai: 'gpt-5-mini',
  Provider.gemini: 'gemini-2.5-flash',
  Provider.grok: 'grok-4',
  Provider.custom: 'qwen3.5:9b',
  Provider.local: 'gemma-4-e2b-it',
};

class ChatMsg {
  final String role; // user | assistant
  final String content;
  ChatMsg(this.role, this.content);
}

class LlmConfig extends ChangeNotifier {
  LlmConfig._() {
    // l'IA embarquée devient « prête » après téléchargement : rafraîchir les sélecteurs
    OnDeviceAi.instance.addListener(notifyListeners);
  }
  static final LlmConfig instance = LlmConfig._();
  final _secure = const FlutterSecureStorage();

  final Map<Provider, String> keys = {};
  final Map<Provider, String> models = Map.of(defaultModels);
  String customBaseUrl = ''; // ex: http://192.168.1.10:11434/v1 (Ollama sur le PC)
  Provider defaultProvider = Provider.claude;

  bool isReady(Provider p) => switch (p) {
    Provider.custom => customBaseUrl.isNotEmpty,
    Provider.local => OnDeviceAi.instance.ready,
    _ => (keys[p] ?? '').isNotEmpty,
  };
  List<Provider> get ready => Provider.values.where(isReady).toList();

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    for (final p in Provider.values) {
      try {
        keys[p] = await _secure.read(key: 'key_${p.name}') ?? '';
      } catch (_) {
        keys[p] = '';
      }
      models[p] = prefs.getString('model_${p.name}') ?? defaultModels[p]!;
    }
    customBaseUrl = prefs.getString('custom_base') ?? customBaseUrl;
    defaultProvider = Provider.values.byName(prefs.getString('default_provider') ?? 'claude');
    notifyListeners();
  }

  Future<void> save() async {
    final prefs = await SharedPreferences.getInstance();
    for (final p in Provider.values) {
      await _secure.write(key: 'key_${p.name}', value: keys[p] ?? '');
      await prefs.setString('model_${p.name}', models[p]!);
    }
    await prefs.setString('custom_base', customBaseUrl);
    await prefs.setString('default_provider', defaultProvider.name);
    notifyListeners();
  }
}

// Seuls les diagnostics construits localement peuvent sortir du client.
class _AiError implements Exception {
  final String message;
  _AiError(this.message);
  @override
  String toString() => message;
}

class LlmClient {
  static Future<T> _protect<T>(Future<T> Function() action) async {
    try {
      return await action();
    } on _AiError {
      rethrow;
    } catch (_) {
      // URI, en-têtes, corps et erreurs de décodage peuvent contenir des secrets.
      throw _AiError('Échec de la requête IA. Vérifie la connexion et le modèle.');
    }
  }

  static final _http = http.Client();

  static Future<String> chat(Provider p, String system, List<ChatMsg> msgs, {double temperature = 0.4, int maxTokens = 2000}) =>
      _protect(() => _chat(p, system, msgs, temperature, maxTokens));

  static Future<String> _chat(Provider p, String system, List<ChatMsg> msgs, double temperature, int maxTokens) async {
    final cfg = LlmConfig.instance;
    if (p == Provider.local) {
      return OnDeviceAi.instance.chat(system, [
        for (final m in msgs) (role: m.role, content: m.content),
      ], maxTokens: maxTokens.clamp(200, 1200));
    }
    final key = cfg.keys[p] ?? '';
    final model = cfg.models[p]!;
    late http.Response r;
    final t = Duration(seconds: p == Provider.custom ? 400 : 150);
    switch (p) {
      case Provider.claude:
        r = await _http
            .post(
              Uri.parse('https://api.anthropic.com/v1/messages'),
              headers: {
                'x-api-key': key,
                'anthropic-version': '2023-06-01',
                'content-type': 'application/json',
                if (kIsWeb) 'anthropic-dangerous-direct-browser-access': 'true',
              },
              body: jsonEncode({
                'model': model,
                'max_tokens': maxTokens,
                'system': system,
                'messages': [
                  for (final m in msgs) {'role': m.role, 'content': m.content},
                ],
              }),
            )
            .timeout(t);
        _check(r, p);
        final j = jsonDecode(utf8.decode(r.bodyBytes));
        return (j['content'] as List).where((c) => c['type'] == 'text').map((c) => c['text']).join('\n');
      case Provider.gemini:
        r = await _http
            .post(
              Uri.parse('https://generativelanguage.googleapis.com/v1beta/models/$model:generateContent'),
              headers: {'content-type': 'application/json', 'x-goog-api-key': key},
              body: jsonEncode({
                'systemInstruction': {
                  'parts': [
                    {'text': system},
                  ],
                },
                'contents': [
                  for (final m in msgs)
                    {
                      'role': m.role == 'assistant' ? 'model' : 'user',
                      'parts': [
                        {'text': m.content},
                      ],
                    },
                ],
                'generationConfig': {'temperature': temperature, 'maxOutputTokens': maxTokens * 2},
              }),
            )
            .timeout(t);
        _check(r, p);
        final j = jsonDecode(utf8.decode(r.bodyBytes));
        final parts = j['candidates']?[0]?['content']?['parts'] as List? ?? [];
        final out = parts.where((e) => e['thought'] != true).map((e) => e['text'] ?? '').join('\n').trim();
        if (out.isEmpty) throw _AiError('Gemini : réponse vide.');
        return out;
      case Provider.local:
        throw StateError('géré plus haut');
      case Provider.openai:
      case Provider.grok:
      case Provider.custom:
        final base = switch (p) {
          Provider.openai => 'https://api.openai.com/v1',
          Provider.grok => 'https://api.x.ai/v1',
          _ => cfg.customBaseUrl.replaceAll(RegExp(r'/+$'), ''),
        };
        r = await _http
            .post(
              Uri.parse('$base/chat/completions'),
              headers: {'content-type': 'application/json', if (key.isNotEmpty) 'authorization': 'Bearer $key'},
              body: jsonEncode({
                'model': model,
                'messages': [
                  {'role': 'system', 'content': system},
                  for (final m in msgs) {'role': m.role, 'content': m.content},
                ],
                // certains modèles de raisonnement OpenAI refusent temperature/max_tokens
                if (p != Provider.openai) 'temperature': temperature,
                if (p == Provider.openai) 'max_completion_tokens': maxTokens * 4,
                if (p != Provider.openai) 'max_tokens': maxTokens,
                // Ollama : coupe le « thinking » de qwen3/deepseek-r1 qui mange tous les tokens
                if (p == Provider.custom && cfg.customBaseUrl.contains(':11434')) 'reasoning_effort': 'none',
              }),
            )
            .timeout(t);
        _check(r, p);
        final j = jsonDecode(utf8.decode(r.bodyBytes));
        final out = (j['choices'][0]['message']['content'] ?? '').toString().trim();
        if (out.isEmpty) {
          throw _AiError('${providerLabels[p]} : réponse vide (modèle de raisonnement à court de tokens ?)');
        }
        return out;
    }
  }

  /// Liste des modèles disponibles pour la clé renseignée.
  static Future<List<String>> listModels(Provider p) => _protect(() => _listModels(p));

  static Future<List<String>> _listModels(Provider p) async {
    final cfg = LlmConfig.instance;
    if (p == Provider.local) return [for (final m in localModels) m.id];
    final key = cfg.keys[p] ?? '';
    late http.Response r;
    switch (p) {
      case Provider.claude:
        r = await _http.get(
          Uri.parse('https://api.anthropic.com/v1/models?limit=100'),
          headers: {
            'x-api-key': key,
            'anthropic-version': '2023-06-01',
            if (kIsWeb) 'anthropic-dangerous-direct-browser-access': 'true',
          },
        );
        _check(r, p);
        return [for (final m in jsonDecode(r.body)['data']) m['id'] as String];
      case Provider.gemini:
        r = await _http.get(
          Uri.parse('https://generativelanguage.googleapis.com/v1beta/models?pageSize=200'),
          headers: {'x-goog-api-key': key},
        );
        _check(r, p);
        return [
          for (final m in jsonDecode(r.body)['models'])
            if ((m['supportedGenerationMethods'] as List?)?.contains('generateContent') ?? true)
              (m['name'] as String).replaceFirst('models/', ''),
        ];
      default:
        final base = switch (p) {
          Provider.openai => 'https://api.openai.com/v1',
          Provider.grok => 'https://api.x.ai/v1',
          _ => cfg.customBaseUrl.replaceAll(RegExp(r'/+$'), ''),
        };
        r = await _http.get(Uri.parse('$base/models'), headers: {if (key.isNotEmpty) 'authorization': 'Bearer $key'});
        _check(r, p);
        return [for (final m in jsonDecode(r.body)['data']) m['id'] as String]..sort();
    }
  }

  static void _check(http.Response r, Provider p) {
    if (r.statusCode >= 300) {
      var msg = utf8.decode(r.bodyBytes);
      var code = '';
      try {
        final j = jsonDecode(msg);
        code = '${j['error']?['code'] ?? j['error']?['type'] ?? j['error']?['status'] ?? ''}';
        msg = (j['error']?['message'] ?? j['error'] ?? msg).toString();
      } catch (_) {}
      throw _AiError('${providerLabels[p]} : ${explainError(r.statusCode, code, msg)}');
    }
  }

  /// Erreur fournisseur → phrase claire en français (sans détail brut).
  static String explainError(int status, String code, String msg) {
    final l = '$code $msg'.toLowerCase();
    if (l.contains('insufficient_quota') || l.contains('credit_balance') || l.contains('no credits') || l.contains('billing')) {
      return 'crédit épuisé sur ce compte. La clé est valide, mais il faut ajouter du crédit chez le fournisseur '
          '(page Billing) ou utiliser une autre IA. [$status]';
    }
    if (status == 401 || status == 403 || l.contains('invalid api key') || l.contains('incorrect api key')) {
      return 'clé refusée (invalide, révoquée ou sans accès à ce modèle). [$status]';
    }
    if (status == 404 || l.contains('model_not_found') || l.contains('does not exist')) {
      return 'modèle introuvable : appuie sur « Lister » pour choisir un modèle disponible. [$status]';
    }
    if (status == 429) return 'trop de requêtes : réessaie dans une minute. [$status]';
    if (status >= 500) return 'service momentanément indisponible, réessaie plus tard. [$status]';
    return 'Requête refusée [HTTP $status].';
  }
}
