import 'package:brvm_decision/analysis/discipline.dart';
import 'package:brvm_decision/data/social.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  SharedPreferences.setMockInitialValues({});

  test('LIVE social : presse + YouTube sur 30 jours', () async {
    final r = await SocialApi.instance.search('BRVM');
    print('${r.posts.length} mentions, ton ${r.index}, +${r.positives}/-${r.negatives}, buzz7j ${r.buzz}, erreurs ${r.errors}');
    print('sources: ${r.byOutlet.entries.take(6).map((e) => '${e.key}:${e.value}').join(', ')}');
    for (final p in r.posts.take(6)) {
      print('  [${p.source}] ${p.date?.toIso8601String().substring(0, 10)} ${p.outlet} | ${p.title} | s=${p.sentiment.toStringAsFixed(2)}');
    }
    expect(r.posts.where((p) => p.source == 'Presse').length, greaterThan(10));
    expect(r.posts.where((p) => p.source == 'YouTube').length, greaterThan(3));
    final q = SocialApi.queryFor('SNTS', 'SONATEL SENEGAL');
    final s = await SocialApi.instance.search(q, youtube: false);
    print('$q -> ${s.posts.length} mentions, ton ${s.index}');
    expect(s.posts, isNotEmpty);
  }, tags: 'live', timeout: const Timeout(Duration(minutes: 3)));

  test('sentiment lexical + dates relatives', () {
    expect(Sentiment.score('BRVM : chute de 4 % et pertes record'), lessThan(0));
    expect(Sentiment.score('Bénéfice en hausse, dividende en hausse'), greaterThan(0));
    final now = DateTime(2026, 11, 28, 12);
    expect(SocialApi.relativeDate('il y a 2 sem.', now: now), DateTime(2026, 11, 14, 12));
    expect(SocialApi.relativeDate('il y a 18 h', now: now), DateTime(2026, 11, 27, 18));
  });

  test('Market Wizards : taille de position + checklist', () {
    final r = PositionSizing.compute(capital: 1000000, riskPct: 1, entry: 10000, stop: 9300, feePct: 1);
    // perte/titre = 700 + 2*100 = 900 → 10 000 / 900 = 11 titres
    expect(r.qty, 11);
    expect(r.riskAmount, closeTo(9900, 1e-6));
    final good = PreTradeCheck.evaluate(
        entry: 10000, stop: 9300, target: 11500, amount: 110000, capital: 1000000, riskPct: 1, dayChangePct: 1, hasThesis: true, wishTarget: 10000);
    final bad = PreTradeCheck.evaluate(entry: 10000, amount: 500000, capital: 1000000, riskPct: 1, dayChangePct: 7.5);
    print('good ${good.score} ${good.ok} | bad ${bad.score} ${bad.ko}');
    expect(good.score, greaterThanOrEqualTo(85));
    expect(bad.score, lessThan(30));
  });
}
