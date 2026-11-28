// Test bout-en-bout de l'IA embarquée sur un vrai appareil / émulateur arm64 :
//   flutter drive --driver=test_driver/integration_test.dart \
//     --target=integration_test/on_device_test.dart -d emulator-5554 [--dart-define=LOCAL_MODEL=gemma-4-e2b-it]
import 'package:brvm_decision/ai/llm.dart';
import 'package:brvm_decision/ai/on_device.dart';
import 'package:brvm_decision/data/brvm_api.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  const id = String.fromEnvironment('LOCAL_MODEL', defaultValue: 'qwen3-0.6b');

  testWidgets('IA embarquée : téléchargement, réponse, contexte marché', (t) async {
    final ai = OnDeviceAi.instance;
    await ai.load();
    if (ai.installed != id) {
      var last = -10;
      ai.addListener(() {
        final p = ai.progress ?? 0;
        if (p >= last + 10) {
          last = p;
          debugPrint('LOCAL-DL $p %');
        }
      });
      final sw = Stopwatch()..start();
      await ai.download(localModelById(id));
      debugPrint('LOCAL-DL fini en ${sw.elapsed.inSeconds}s, erreur=${ai.error}');
    }
    expect(ai.installed, id, reason: ai.error ?? '');
    expect(LlmConfig.instance.isReady(Provider.local), isTrue);

    var sw = Stopwatch()..start();
    final hi = await LlmClient.chat(Provider.local, 'Réponds en un mot.', [ChatMsg('user', 'Dis OK')], maxTokens: 20);
    debugPrint('LOCAL-OK (${sw.elapsed.inMilliseconds} ms, chargement compris) : $hi');
    expect(hi.trim(), isNotEmpty);

    final m = await BrvmApi.instance.fetchMarket(withSectors: false);
    final top = [...m.quotes]..sort((a, b) => b.changePct.compareTo(a.changePct));
    final ctx = top.take(8).map((q) => '${q.symbol} ${q.name}: ${q.close} FCFA (${q.changePct}%)').join('\n');
    sw = Stopwatch()..start();
    final r = await LlmClient.chat(
      Provider.local,
      'Tu es un analyste de la BRVM. Réponds en français, en 2 phrases.\n# DONNÉES DU JOUR\n$ctx',
      [ChatMsg('user', 'Quelle action a le plus monté aujourd\'hui, et de combien ?')],
      maxTokens: 200,
    );
    debugPrint('LOCAL-MARCHE (${sw.elapsed.inMilliseconds} ms) attendu=${top.first.symbol} ${top.first.changePct}%\n$r');
    expect(r.length, greaterThan(20));
  }, timeout: const Timeout(Duration(minutes: 40)));
}
