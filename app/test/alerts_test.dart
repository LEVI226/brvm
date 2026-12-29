import 'package:brvm_decision/alerts/channels.dart';
import 'package:brvm_decision/alerts/engine.dart';
import 'package:brvm_decision/data/brvm_api.dart';
import 'package:brvm_decision/data/models.dart';
import 'package:brvm_decision/data/resources.dart';
import 'package:brvm_decision/data/youtube.dart';
import 'package:brvm_decision/portfolio/portfolio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

final at = DateTime.utc(2026, 11, 27, 11);
MarketSnapshot snap(List<Quote> q, {bool closed = false}) => MarketSnapshot(
  session: 'Vendredi, 27 novembre, 2026',
  closed: closed,
  quotedAt: at,
  sessionDate: DateTime.utc(2026, 11, 27),
  quotes: q,
  indices: [IndexValue('BRVM-C', 453.34, -0.05)],
  tradedValue: 1,
  equityCap: 1,
  bondCap: 1,
  fetchedAt: at,
);

Quote q(String s, double close, double chg, [String name = '']) => Quote(
  symbol: s,
  name: name.isEmpty ? 'SOCIETE $s' : name,
  volume: 100,
  previous: close,
  open: close,
  close: close,
  changePct: chg,
  sector: '',
);

const feed = '''<?xml version="1.0" encoding="UTF-8"?>
<feed xmlns:yt="http://www.youtube.com/xml/schemas/2015" xmlns:media="http://search.yahoo.com/mrss/" xmlns="http://www.w3.org/2005/Atom">
 <yt:channelId>UCaiyaVDfL2Csb0-10G4s4EQ</yt:channelId>
 <title>BRVM TV</title>
 <author><name>BRVM TV</name></author>
 <entry>
  <id>yt:video:abc123DEF45</id>
  <yt:videoId>abc123DEF45</yt:videoId>
  <yt:channelId>UCaiyaVDfL2Csb0-10G4s4EQ</yt:channelId>
  <title>Rebond timide à la BRVM | BOA Burkina Faso (+7,50%) &amp; co</title>
  <published>2026-11-27T18:00:00+00:00</published>
  <media:group><media:community><media:statistics views="1234"/></media:community></media:group>
 </entry>
</feed>''';

void main() {
  final cfg = AlertConfig();

  test('YouTube : parseur de flux RSS', () {
    final v = YoutubeFeeds.parseFeed(feed);
    expect(v, hasLength(1));
    expect(v.first.id, 'abc123DEF45');
    expect(v.first.title, contains('& co'));
    expect(v.first.channelTitle, 'BRVM TV');
    expect(v.first.views, 1234);
    expect(v.first.published!.year, 2026);
  });

  test('YouTube : reconnaît UC…, /channel/ et @pseudo', () {
    expect(YoutubeFeeds.directId('UCaiyaVDfL2Csb0-10G4s4EQ'), 'UCaiyaVDfL2Csb0-10G4s4EQ');
    expect(YoutubeFeeds.directId('https://www.youtube.com/channel/UCaiyaVDfL2Csb0-10G4s4EQ/videos'), 'UCaiyaVDfL2Csb0-10G4s4EQ');
    expect(YoutubeFeeds.directId('@BRVMTV'), isNull);
    final (id, t) = YoutubeFeeds.parseChannelPage(
      '<meta property="og:title" content="Les Ateliers de la Bourse">..."externalId":"UCUapEJAc7t99yaOZOPXbLpg"...',
    );
    expect(id, 'UCUapEJAc7t99yaOZOPXbLpg');
    expect(t, 'Les Ateliers de la Bourse');
  });

  test('alertes : prix, wishlist, variation, détachement, OPV, vidéos', () {
    final ev = AlertEngine.evaluate(
      cfg: cfg..dailySummary = true,
      market: snap([q('SNTS', 25000, 1), q('ORAC', 15000, -6.2, 'ORANGE COTE D\'IVOIRE'), q('BOAB', 8000, 0.5)]),
      priceAlerts: [Alert('SNTS', 24000, true), Alert('BOAB', 7000, false)],
      wishlist: [WishItem('ORAC', 15500, 100000, note: 'Dividende')],
      followed: {'ORAC', 'SNTS'},
      upcoming: [
        UpcomingDividend('SNTS', 'SONATEL', DateTime(2026, 11, 30), 1655, 6.6),
        UpcomingDividend('XXXX', 'LOIN', DateTime(2026, 12, 20), 10, 1),
      ],
      avis: [
        NewsItem(title: 'Résultats de l\'OPV SIR', source: 'Avis BRVM', url: 'https://brvm.org/a.pdf'),
        NewsItem(title: 'Séance', source: 'Avis BRVM', url: 'u'),
      ],
      annonces: [
        NewsItem(title: 'Convocation AGO', source: 'Assemblée générale', url: 'https://brvm.org/ag.pdf', company: 'ORANGE COTE D IVOIRE'),
      ],
      videos: YoutubeFeeds.parseFeed(feed),
      now: at,
    );
    final kinds = ev.map((e) => e.kind).toList();
    expect(ev.where((e) => e.kind == AlertKind.price).map((e) => e.title).single, contains('SNTS ≥ 24 000'));
    expect(kinds, contains(AlertKind.wish));
    expect(ev.firstWhere((e) => e.kind == AlertKind.wish).body, contains('6 titres'));
    expect(ev.where((e) => e.kind == AlertKind.move).single.title, contains('ORAC'));
    expect(ev.where((e) => e.kind == AlertKind.detach).single.title, contains('dans 3 jours'));
    expect(ev.where((e) => e.kind == AlertKind.operation), hasLength(1));
    expect(ev.where((e) => e.kind == AlertKind.company).single.title, contains('ORAC'));
    expect(kinds, contains(AlertKind.video));
    expect(AlertEngine.evaluate(cfg: cfg, market: snap([q('SNTS', 25000, 1)], closed: true), now: at).single.kind, AlertKind.summary);
    // clés stables : même séance = même clé (pas de doublon)
    expect(ev.map((e) => e.key).toSet().length, ev.length);
  });

  test('alertes : même cotation, libellé de séance différent → même clé (pas de doublon)', () {
    List<String> keys(String session) => AlertEngine.evaluate(
      cfg: AlertConfig(),
      market: MarketSnapshot(
        session: session,
        closed: false,
        quotedAt: at,
        sessionDate: DateTime.utc(2026, 11, 27),
        quotes: [q('SNTS', 25000, 6)],
        indices: [],
        tradedValue: 1,
        equityCap: 1,
        bondCap: 1,
        fetchedAt: at,
      ),
      now: at,
      priceAlerts: [Alert('SNTS', 24000, true)],
      followed: {'SNTS'},
    ).map((e) => e.key).toList();
    expect(keys('A'), hasLength(2));
    expect(keys('Samedi, 28 novembre, 2026 - 11:30'), keys('Dimanche, 29 novembre, 2026 - 09:12'));
  });

  test('marché fermé : aucun prix, cible ni mouvement même au seuil', () {
    expect(
      AlertEngine.evaluate(
        cfg: AlertConfig(),
        market: snap([q('SNTS', 25000, 6)], closed: true),
        now: at,
        priceAlerts: [Alert('SNTS', 24000, true)],
        wishlist: [WishItem('SNTS', 26000, 0)],
        followed: {'SNTS'},
      ),
      isEmpty,
    );
  });

  test('donnée ancienne ou invalide : aucun signal prix, cible, variation', () {
    for (final close in [0.0, double.nan, double.infinity, 25000.0]) {
      expect(
        AlertEngine.evaluate(
          cfg: AlertConfig(),
          market: snap([q('SNTS', close, 6)]),
          now: close == 25000 ? at.add(const Duration(days: 1)) : at,
          priceAlerts: [Alert('SNTS', 30000, false)],
          wishlist: [WishItem('SNTS', 30000, 50000)],
          followed: {'SNTS'},
        ),
        isEmpty,
      );
    }
  });

  test('alertes : rien quand les déclencheurs sont coupés', () {
    final off = AlertConfig()
      ..priceAlerts = false
      ..bigMoves = false
      ..detachments = false
      ..operations = false
      ..companyNews = false
      ..videos = false;
    expect(
      AlertEngine.evaluate(cfg: off, market: snap([q('SNTS', 25000, 9)]), priceAlerts: [Alert('SNTS', 1, true)], followed: {'SNTS'}),
      isEmpty,
    );
  });

  test('ressources : URLs https bien formées', () {
    for (final g in resourceGroups) {
      for (final r in g.items) {
        expect(Uri.parse(r.url).scheme, 'https', reason: r.url);
      }
    }
  });

  test('OPV : titres de presse détectés (cas Coris Bank CI, nov. 2026)', () {
    for (final t in [
      'BRVM : Coris Holding ramènera sa participation à 64,6 % après l’OPV de Coris Bank CI',
      'Coris Bank Côte d’Ivoire cède 20 % de son capital pour 62,74 milliards FCFA',
      'Bourse régionale des valeurs mobilières : Coris Bank International Côte d’Ivoire ouvre son capital',
      'Après la Côte d’Ivoire, Coris Bank International Bénin se lance à la conquête de la BRVM',
    ]) {
      expect(
        NewsItem(title: t, source: 'Presse', url: '').isOperation,
        isTrue,
        reason: t,
      );
    }
    expect(NewsItem(title: 'Sonatel décroche à la BRVM', source: 'Presse', url: '').isOperation, isFalse);
    expect(NewsItem(title: 'Plan de développement des PME', source: 'Presse', url: '').isOperation, isFalse);
  });

  group('live', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('OPV : la presse remonte l’OPV Coris Bank CI', () async {
      final ops = await BrvmApi.instance.fetchPressOperations();
      expect(ops.where((n) => n.title.toLowerCase().contains('coris')), isNotEmpty, reason: ops.map((n) => n.title).join('\n'));
    }, tags: 'live');

    test('YouTube : flux des chaînes suggérées', () async {
      final (v, errors) = await YoutubeFeeds.fetchAll(YoutubeFeeds.suggested.take(4).toList());
      expect(errors, isEmpty);
      expect(v.length, greaterThan(30));
    }, tags: 'live');

    test('YouTube : résolution d\'un @pseudo', () async {
      final c = await YoutubeFeeds.resolve('https://www.youtube.com/@lesateliersdelabrvm');
      expect(c.id, 'UCUapEJAc7t99yaOZOPXbLpg');
    }, tags: 'live');

    test('Telegram / CallMeBot : erreurs lisibles avec une fausse clé', () async {
      await expectLater(Channels.telegram('123:abc', '1', 'x'), throwsA(predicate((e) => '$e'.contains('Telegram'))));
      await expectLater(Channels.whatsapp('+226****0000', '000', 'x'), throwsA(predicate((e) => '$e'.contains('APIKey is invalid'))));
    }, tags: 'live');

    test(
      'ressources : les liens répondent',
      () async {
        final bad = <String>[];
        for (final g in resourceGroups) {
          for (final r in g.items) {
            try {
              final res = await http.get(Uri.parse(r.url), headers: {'User-Agent': 'Mozilla/5.0'}).timeout(const Duration(seconds: 25));
              if (res.statusCode >= 400 && res.statusCode != 403) {
                bad.add('${r.url} ${res.statusCode}');
              }
            } catch (e) {
              bad.add('${r.url} $e');
            }
          }
        }
        // tolère 2 sites momentanément injoignables (réseau instable)
        expect(bad.length, lessThanOrEqualTo(2), reason: bad.join('\n'));
      },
      tags: 'live',
      timeout: const Timeout(Duration(minutes: 4)),
    );
  });
}
