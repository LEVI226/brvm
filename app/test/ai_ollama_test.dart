@Tags(['live', 'ollama'])
library;

// Test bout-en-bout du pipeline IA (comité) avec Ollama local, compatible OpenAI.
// Lancer : flutter test test/ai_ollama_test.dart  (Ollama doit tourner sur :11434)
import 'package:brvm_decision/ai/committee.dart';
import 'package:brvm_decision/ai/llm.dart';
import 'package:brvm_decision/analysis/indicators.dart';
import 'package:brvm_decision/data/brvm_api.dart';
import 'package:brvm_decision/portfolio/portfolio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  SharedPreferences.setMockInitialValues({});
  test('comité IA sur ORAC via Ollama', () async {
    final cfg = LlmConfig.instance;
    cfg.customBaseUrl = 'http://localhost:11434/v1';
    cfg.models[Provider.custom] = 'qwen-fast-64k:latest';
    final models = await LlmClient.listModels(Provider.custom);
    print('modèles: ${models.take(4).join(', ')}');

    final api = BrvmApi.instance;
    final m = await api.fetchMarket();
    final h = await api.fetchHistory('ORAC', days: 400);
    final ind = Indicators.compute(h, lastDividend: 704);
    final ctx = buildStockContext(
        quote: m.bySymbol('ORAC'), symbol: 'ORAC', ind: ind, candles: h,
        dividends: const [], market: m, pf: PortfolioStore.computeSummary([]));
    final r = await Committee.run(ctx, [Provider.custom],
        onMember: (o) => print('--- ${o.persona.name} ${o.error ? 'ERREUR' : 'ok'} (${o.text.length} car.)'));
    print('=== VERDICT ===\n${r.verdict}');
    expect(r.members.where((x) => !x.error).length, 4);
    expect(r.verdict.length, greaterThan(100));
  }, timeout: const Timeout(Duration(minutes: 15)));
}
