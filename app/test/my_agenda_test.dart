import 'package:brvm_decision/analysis/my_agenda.dart';
import 'package:brvm_decision/data/models.dart';
import 'package:flutter_test/flutter_test.dart';

Detach det(String s, DateTime? ex, {double? amount, String source = 'BRVM'}) =>
    (symbol: s, company: s, exDate: ex, payDate: null, amount: amount, yieldPct: null, source: source, noticeUrl: null);

void main() {
  final now = DateTime(2026, 11, 29);
  final names = {'SNTS': 'SONATEL SENEGAL', 'ORAC': 'ORANGE COTE D\'IVOIRE', 'SGBC': 'SOCIETE GENERALE COTE D\'IVOIRE'};

  test('Seuls mes titres ; échéances puis officiel puis presse', () {
    final items = MyAgenda.build(
      symbols: {'SNTS', 'ORAC'},
      names: names,
      now: now,
      detachments: [
        det('SGBC', DateTime(2026, 12, 2), amount: 1000), // pas à moi
        det('ORAC', DateTime(2026, 12, 10), amount: 1100, source: 'Sika Finance'),
        det('SNTS', DateTime(2026, 12, 1), amount: 1655),
      ],
      news: [
        NewsItem(date: DateTime(2026, 11, 27), title: 'Sonatel : nouveau directeur général', source: 'Presse · Jeune Afrique', url: ''),
        NewsItem(date: DateTime(2026, 11, 20), title: 'Convocation AGO', source: 'Communiqué', url: 'u', company: 'ORANGE COTE D\'IVOIRE'),
        NewsItem(date: DateTime(2026, 11, 28), title: 'SGBC : résultats', source: 'Avis BRVM', url: ''), // pas à moi
        NewsItem(date: DateTime(2026, 9, 1), title: 'Sonatel vieux', source: 'Avis BRVM', url: ''), // trop ancien
      ],
    );
    expect(items.map((i) => i.symbol).toList(), ['SNTS', 'ORAC', 'ORAC', 'SNTS']);
    expect(items[0].title, 'Détachement 1655 FCFA dans 2 j');
    expect(items[0].detail, contains('avis BRVM'));
    expect(items[0].detail, contains('détenir le titre la veille'));
    expect(items[1].detail, contains('(estimé)'));
    expect(items[1].official, isFalse);
    expect(items[2].official, isTrue); // communiqué ORAC reconnu par le nom
    expect(items[3].title, contains('directeur'));
  });

  test('Nom générique ignoré : « SOCIETE GENERALE » se reconnaît par GENERALE, pas SOCIETE', () {
    final items = MyAgenda.build(
      symbols: {'SGBC'},
      names: names,
      now: now,
      detachments: const [],
      news: [
        NewsItem(date: now, title: 'Société Ivoirienne de Banque : AG', source: 'Communiqué', url: ''),
        NewsItem(date: now, title: 'Générale Côte d\'Ivoire publie ses comptes', source: 'Communiqué', url: ''),
      ],
    );
    expect(items, hasLength(1));
    expect(items.single.title, contains('publie'));
  });
}
