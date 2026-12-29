import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:brvm_decision/data/youtube.dart';

import 'alerts_test.dart' show snap, q;

import 'dart:io';
import 'dart:isolate';

import 'package:brvm_decision/alerts/engine.dart';
import 'package:brvm_decision/alerts/channels.dart';
import 'package:flutter_test/flutter_test.dart';

final now = DateTime.utc(2026, 11, 27, 11);
final prices = List.generate(9, (i) => AlertEvent('p$i', AlertKind.price, 'prix $i', ''));
final video = AlertEvent('v', AlertKind.video, 'vidéo', '');

// Ne capturer que le chemin, jamais la connexion FFI du test.
Future<int> isolated(String path) => Isolate.run(() => worker(path));

Future<int> worker(String path) async {
  final queue = AlertQueue.open(path);
  try {
    final result = await queue.dispatch(
      [video],
      AlertConfig(),
      prices: false,
      clock: () => now,
      send: (channel, event, id) async {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      },
    );
    return result.sent.length;
  } finally {
    queue.close();
  }
}

void main() {
  late Directory dir;
  late String path;
  late AlertQueue queue;
  late DateTime time;
  late AlertConfig cfg;
  final calls = <String>[];
  setUp(() {
    dir = Directory.systemTemp.createTempSync('alert-test-');
    path = '${dir.path}/queue.db';
    queue = AlertQueue.open(path);
    time = now;
    cfg = AlertConfig();
    calls.clear();
  });
  tearDown(() {
    queue.close();
    dir.deleteSync(recursive: true);
  });
  Future<CheckResult> run({List<AlertEvent>? events, bool fail = false, bool isPrice = true}) => queue.dispatch(
    events ?? prices,
    cfg,
    prices: isPrice,
    clock: () => time,
    send: (channel, event, id) async {
      calls.add('$channel:${event.key}');
      if (fail || channel == 'Telegram') throw Exception('secret');
    },
  );

  test('un canal désactivé ne monopolise pas le quota suivant', () async {
    cfg
      ..local = false
      ..telegram = true;
    final backlog = [...prices, ...List.generate(8, (i) => AlertEvent('b$i', AlertKind.price, 'prix', ''))];
    await run(events: backlog);
    cfg
      ..local = true
      ..telegram = false;
    time = time.add(const Duration(minutes: 2));
    final extra = AlertEvent('new', AlertKind.move, 'variation', '');
    final result = await run(events: [...backlog, extra]);
    expect(result.sent.single.key, 'new');
  });

  test('expiration entre deux canaux, sans rediffusion à la reprise', () async {
    cfg.telegram = true;
    await queue.dispatch(
      [prices.first],
      cfg,
      prices: true,
      clock: () => time,
      priceUntil: time.add(const Duration(seconds: 2)),
      send: (ch, e, id) async {
        calls.add(ch);
        time = time.add(const Duration(seconds: 3));
      },
    );
    await run(events: [prices.first]);
    expect(calls, ['notif']);
    expect(queue.history(time).single.channels, contains('Telegram : expiré'));
  });

  test('un relevé plus ancien ne peut pas vider le lot suivant', () async {
    await run();
    time = now.subtract(const Duration(minutes: 1));
    await run(events: []);
    expect(calls, hasLength(8));
  });

  test('YouTube bloqué ne retarde ni le prix reçu ni le relevé suivant', () async {
    SharedPreferences.setMockInitialValues({
      'alert_cfg': jsonEncode({'operations': false, 'companyNews': false, 'detachments': false}),
      'alerts': jsonEncode([
        {'s': 'SNTS', 'a': true, 'p': 24000},
      ]),
    });
    final started = Completer<void>();
    final blocked = Completer<(List<YtVideo>, List<String>)>();
    Future<CheckResult> check(double close, bool include) => AlertEngine.run(
      market: snap([q('SNTS', close, 1)]),
      queue: queue,
      clock: () => time,
      includeContent: include,
      sender: (ch, e, id) async {
        calls.add(ch);
      },
      loadVideos: (_) {
        started.complete();
        return blocked.future;
      },
    );
    final first = check(25000, true);
    await started.future.timeout(const Duration(seconds: 3));
    expect(calls, ['notif']);
    await check(26000, false).timeout(const Duration(seconds: 3));
    expect(calls, ['notif', 'notif']);
    blocked.completeError(Exception('hors ligne'));
    expect((await first).errors, contains('YouTube indisponible'));
  });

  test('9 prix : 8 acceptés, 1 en attente persistante, quota vidéo distinct', () async {
    expect((await run(events: [video], isPrice: false)).sent.single.key, 'v');
    expect((await run()).sent, hasLength(8));
    queue.close();
    queue = AlertQueue.open(path);
    expect(queue.history(time).singleWhere((h) => h.title == 'prix 8').channels, contains('attente'));
    expect((await run()).sent.single.key, 'p8');
    expect(calls, hasLength(10));
  });
  test('tous en échec : pas d’acceptation, erreurs comptées, 3 essais maximum', () async {
    for (var i = 0; i < 4; i++) {
      final r = await run(events: [video], isPrice: false, fail: true);
      expect(r.sent, isEmpty);
      expect(r.errors.join(), isNot(contains('secret')));
      time = time.add(const Duration(minutes: 10));
    }
    expect(calls, hasLength(3));
    expect(queue.history(time).single.channels, contains('échec'));
  });
  test('Telegram en panne : ne pas rejouer le local après réouverture', () async {
    cfg.telegram = true;
    await run(events: [video], isPrice: false);
    queue.close();
    queue = AlertQueue.open(path);
    time = time.add(const Duration(minutes: 10));
    await run(events: [], isPrice: false);
    expect(calls, ['notif:v', 'Telegram:v', 'Telegram:v']);
  });
  test('retrait du signal : la neuvième ne doit pas partir', () async {
    await run();
    await run(events: []);
    expect(calls, hasLength(8));
    expect(queue.history(time).singleWhere((h) => h.title == 'prix 8').channels, contains('expir'));
  });
  test('expiration même sans nouvelle donnée', () async {
    await run(events: [video], isPrice: false, fail: true);
    time = time.add(const Duration(days: 2));
    await run(events: [], isPrice: false);
    expect(calls, hasLength(1));
    expect(queue.history(time).single.channels, contains('expir'));
  });
  test('deux isolates concurrents : une seule acceptation', () async {
    final file = path;
    final counts = await Future.wait([isolated(file), isolated(file)]);
    expect(counts.reduce((a, b) => a + b), 1);
  });
}
