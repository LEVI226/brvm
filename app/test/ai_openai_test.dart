@Tags(['live', 'openai'])
library;

// Test bout-en-bout de l'IA avec une vraie clé OpenAI (jamais versionnée) :
//   OPENAI_API_KEY=sk-... flutter test test/ai_openai_test.dart
import 'dart:io';

import 'package:brvm_decision/ai/committee.dart';
import 'package:brvm_decision/ai/llm.dart';
import 'package:brvm_decision/analysis/indicators.dart';
import 'package:brvm_decision/data/brvm_api.dart';
import 'package:brvm_decision/portfolio/portfolio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final key = Platform.environment['OPENAI_API_KEY'] ?? '';
  SharedPreferences.setMockInitialValues({});
  setUpAll(() => LlmConfig.instance.keys[Provider.openai] = key);

  test('OpenAI : « Lister » renvoie le modèle par défaut', () async {
    final models = await LlmClient.listModels(Provider.openai);
    print('${models.length} modèles, ex. ${models.where((m) => m.startsWith('gpt-5')).take(5).join(', ')}');
    expect(models, contains(LlmConfig.instance.models[Provider.openai]));
  }, skip: key.isEmpty ? 'OPENAI_API_KEY absente' : false);

  test('OpenAI : chat avec contexte marché réel', () async {
    final m = await BrvmApi.instance.fetchMarket(withSectors: false);
    final r = await LlmClient.chat(
        Provider.openai,
        'Tu es un analyste BRVM. Réponds en français, en 3 phrases maximum.\n'
        '# DONNÉES\n${marketContext(m)}',
        [ChatMsg('user', 'Quelle est la plus forte hausse de la séance et de combien ?')]);
    print(r);
    expect(r.length, greaterThan(40));
  }, skip: key.isEmpty ? 'OPENAI_API_KEY absente' : false, timeout: const Timeout(Duration(minutes: 3)));

  test('OpenAI : comité IA complet sur SNTS (4 membres + verdict)', () async {
    final api = BrvmApi.instance;
    final m = await api.fetchMarket(withSectors: false);
    final h = await api.fetchHistory('SNTS', days: 400);
    final ind = Indicators.compute(h);
    final ctx = buildStockContext(
        quote: m.bySymbol('SNTS'), symbol: 'SNTS', ind: ind, candles: h,
        dividends: const [], market: m, pf: PortfolioStore.computeSummary([]));
    final sw = Stopwatch()..start();
    final r = await Committee.run(ctx, [Provider.openai],
        onMember: (o) => print('--- ${o.persona.name} ${o.error ? 'ERREUR ${o.text}' : 'ok'} (${o.text.length} car.)'));
    print('=== VERDICT (${sw.elapsed.inSeconds}s) ===\n${r.verdict}');
    expect(r.members.where((x) => !x.error).length, r.members.length);
    expect(r.verdict.length, greaterThan(100));
  }, skip: key.isEmpty ? 'OPENAI_API_KEY absente' : false, timeout: const Timeout(Duration(minutes: 10)));
}
