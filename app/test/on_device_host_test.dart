@Tags(['ondevice'])
library;

// Valide l'intégration LiteRT-LM (même moteur que sur le téléphone) sur le PC :
//   LOCAL_MODEL_FILE=C:/.../Qwen3-0.6B_dynamic_wi4b32_afp32.litertlm flutter test test/on_device_host_test.dart
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_edge_ai/flutter_edge_ai.dart';
import 'package:flutter_edge_ai_litertlm/flutter_edge_ai_litertlm.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final file = Platform.environment['LOCAL_MODEL_FILE'] ?? '';
  final gemma = file.toLowerCase().contains('gemma');
  TestWidgetsFlutterBinding.ensureInitialized();

  test('LiteRT-LM : le modèle local répond en français sur des données BRVM', () async {
    SharedPreferences.setMockInitialValues({});
    final dir = Directory.systemTemp.createTempSync('edge_ai').path;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), (_) async => dir);
    await FlutterEdgeAi.initialize(inferenceEngines: const [LiteRtLmEngine()]);
    final v = gemma ? LiteRtLmModels.gemma4E2bIt.generic : LiteRtLmModels.qwen3_0_6b.dynamicInt4;
    await FlutterEdgeAi.installModel(modelType: v.modelType, fileType: ModelFileType.litertlm).fromFile(file).install();
    final model = await FlutterEdgeAi.getActiveModel(defaults: v.runtimeDefaults, maxTokens: 4096, preferredBackend: PreferredBackend.cpu);
    final chat = await model.openChat(
      systemInstruction: 'Tu es un analyste de la BRVM. Réponds en français, en 2 phrases.\n# DONNÉES DU JOUR\n'
          'SAFC Safca CI: 3115 FCFA (+7.4%)\nORAC Orange CI: 17990 FCFA (+4.6%)\nSIBC SIB CI: 7115 FCFA (-7.4%)',
      maxOutputTokens: 300,
      temperature: 0.3,
    );
    await chat.addQueryChunk(Message.text(text: "Quelle action a le plus monté aujourd'hui, et de combien ?", isUser: true));
    final sw = Stopwatch()..start();
    final out = StringBuffer();
    await for (final r in chat.generateChatResponseAsync()) {
      if (r is TextResponse) out.write(r.token);
    }
    final s = out.toString().replaceAll(RegExp(r'<think>[\s\S]*?</think>'), '').trim();
    print('HOST-LOCAL (${sw.elapsed.inMilliseconds} ms) : $s');
    await chat.close();
    await model.close();
    expect(s, contains('SAFC'));
  }, skip: file.isEmpty ? 'LOCAL_MODEL_FILE absent' : false, timeout: const Timeout(Duration(minutes: 10)));
}
