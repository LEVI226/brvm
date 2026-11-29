import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_edge_ai/flutter_edge_ai.dart';
import 'package:flutter_edge_ai_litertlm/flutter_edge_ai_litertlm.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Un modèle téléchargeable qui tourne SUR le téléphone (aucune clé, aucun réseau
/// une fois installé). Catalogue figé par flutter_edge_ai (fichiers épinglés
/// sur un commit Hugging Face et vérifiés par SHA-256).
class LocalModel {
  final String id;
  final String label;
  final String size;
  final String note;
  final LiteRtLmVariant variant;
  const LocalModel(this.id, this.label, this.size, this.note, this.variant);
}

final localModels = <LocalModel>[
  LocalModel(
    'gemma-4-e2b-it',
    'Gemma 4 E2B (Google)',
    '2,6 Go',
    'Conseillé : répond juste sur les cours (testé). Téléphone récent, 6 Go de RAM conseillés.',
    LiteRtLmModels.gemma4E2bIt.generic,
  ),
  LocalModel(
    'qwen3-0.6b',
    'Qwen3 0.6B (dépannage)',
    '345 Mo',
    'Petit et rapide, mais se trompe souvent sur les chiffres : à vérifier toujours.',
    LiteRtLmModels.qwen3_0_6b.dynamicInt4,
  ),
];

LocalModel localModelById(String id) => localModels.firstWhere((m) => m.id == id, orElse: () => localModels.first);

/// Moteur IA embarqué (LiteRT-LM). Android arm64, Android 11+.
class OnDeviceAi extends ChangeNotifier {
  OnDeviceAi._();
  static final OnDeviceAi instance = OnDeviceAi._();

  static bool get supported => !kIsWeb && Platform.isAndroid;

  bool _init = false;
  String? installed; // id du modèle prêt sur l'appareil
  int? progress; // 0-100 pendant le téléchargement
  String? error;
  CancelToken? _cancel;
  InferenceModel? _model;
  String? _modelFor;

  /// Processeur (sûr partout) ou GPU (plus rapide, mais certains pilotes plantent).
  bool useGpu = false;

  bool get ready => installed != null;

  Future<void> setGpu(bool v) async {
    useGpu = v;
    await _close();
    (await SharedPreferences.getInstance()).setBool('local_ai_gpu', v);
    notifyListeners();
  }

  bool get downloading => progress != null;

  Future<void> _ensureInit() async {
    if (_init) return;
    await FlutterEdgeAi.initialize(inferenceEngines: const [LiteRtLmEngine()]);
    _init = true;
  }

  /// Lecture rapide au démarrage (pas de chargement du modèle).
  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    installed = p.getString('local_ai_model');
    useGpu = p.getBool('local_ai_gpu') ?? false;
    notifyListeners();
  }

  Future<void> download(LocalModel m) async {
    if (downloading) return;
    error = null;
    progress = 0;
    notifyListeners();
    _cancel = CancelToken();
    try {
      await _ensureInit();
      await FlutterEdgeAi.installModelFromCatalog(m.variant, foreground: true)
          .withProgress((v) {
            progress = v;
            notifyListeners();
          })
          .withCancelToken(_cancel!)
          .install();
      installed = m.id;
      (await SharedPreferences.getInstance()).setString('local_ai_model', m.id);
    } catch (e) {
      error = _cancel?.isCancelled == true ? 'Téléchargement annulé.' : 'Téléchargement impossible : $e';
    } finally {
      progress = null;
      _cancel = null;
      notifyListeners();
    }
  }

  void cancel() => _cancel?.cancel('annulé');

  Future<void> remove() async {
    final id = installed;
    if (id == null) return;
    await _close();
    try {
      await _ensureInit();
      await FlutterEdgeAi.uninstallModel(localModelById(id).variant.file.installFilename);
    } catch (_) {}
    installed = null;
    (await SharedPreferences.getInstance()).remove('local_ai_model');
    notifyListeners();
  }

  Future<void> _close() async {
    final m = _model;
    _model = null;
    _modelFor = null;
    if (m != null) await m.close();
  }

  Future<InferenceModel> _active() async {
    final id = installed;
    if (id == null) throw Exception('Aucun modèle téléchargé sur le téléphone (Réglages › IA sur le téléphone).');
    if (_model != null && _modelFor == id) return _model!;
    await _ensureInit();
    await _close();
    final v = localModelById(id).variant;
    // ré-active le modèle déjà présent (pas de nouveau téléchargement)
    await FlutterEdgeAi.installModelFromCatalog(v).install();
    _model = await FlutterEdgeAi.getActiveModel(
      defaults: v.runtimeDefaults,
      maxTokens: 4096,
      preferredBackend: useGpu ? PreferredBackend.gpu : PreferredBackend.cpu,
    );
    _modelFor = id;
    return _model!;
  }

  Future<String> chat(String system, List<({String role, String content})> msgs, {int maxTokens = 800}) async {
    final model = await _active();
    final chat = await model.openChat(systemInstruction: system, maxOutputTokens: maxTokens, temperature: 0.4);
    try {
      for (var i = 0; i < msgs.length - 1; i++) {
        // historique : on le rejoue comme contexte texte (modèle sans mémoire entre sessions)
        await chat.addQueryChunk(Message.text(text: msgs[i].content, isUser: msgs[i].role == 'user'));
      }
      await chat.addQueryChunk(Message.text(text: msgs.last.content, isUser: true));
      final out = StringBuffer();
      await for (final r in chat.generateChatResponseAsync()) {
        if (r is TextResponse) out.write(r.token);
      }
      final s = out.toString().replaceAll(RegExp(r'<think>[\s\S]*?</think>'), '').trim();
      if (s.isEmpty) throw Exception('réponse vide du modèle local');
      return s;
    } finally {
      await chat.close();
    }
  }
}
