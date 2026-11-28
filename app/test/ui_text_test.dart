import 'package:brvm_decision/ai/llm.dart';
import 'package:brvm_decision/ui/fmt.dart';
import 'package:brvm_decision/ui/market_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

void main() {
  setUpAll(() => initializeDateFormatting('fr_FR'));

  test('n2 : séparateur de milliers, virgule décimale', () {
    expect(n2(12345.67).replaceAll(RegExp(r'\s'), ' '), '12 345,67');
    expect(n2(null), '—');
  });

  test('friendlyError : jamais d’exception brute à l’écran', () {
    const raw = "Réseau : ClientException with SocketException: Failed host lookup: 'www.brvm.org' (OS Error, errno = 7)";
    final s = friendlyError(raw, offline: true);
    expect(s, contains('Pas de connexion internet'));
    expect(s, isNot(contains('Exception')));
    expect(friendlyError('Exception: HTTP 503 https://x'), contains('refusé'));
    expect(friendlyError('TimeoutException after 0:00:20'), contains('trop de temps'));
    expect(friendlyError('bizarre'), 'Mise à jour impossible pour le moment.');
  });

  test('IA : erreurs fournisseur expliquées en français', () {
    expect(LlmClient.explainError(429, 'credit_balance_exhausted', 'You have no credits remaining.'), contains('crédit épuisé'));
    expect(LlmClient.explainError(429, 'rate_limit_exceeded', 'Rate limit'), contains('trop de requêtes'));
    expect(LlmClient.explainError(401, 'invalid_api_key', 'Incorrect API key'), contains('clé refusée'));
    expect(LlmClient.explainError(404, 'model_not_found', 'x'), contains('Lister'));
  });
}
