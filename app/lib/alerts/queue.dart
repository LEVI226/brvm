part of 'engine.dart';

typedef AlertSender = Future<void> Function(String channel, AlertEvent event, int id);

/// Une connexion par vérification. Aucun appel réseau sous transaction.
class AlertQueue {
  final CommonDatabase _db;
  static const _maxAttempts = 3;
  static const _quota = 8;
  static const _lease = Duration(minutes: 2);

  static Future<AlertQueue> load() async => AlertQueue.open('${(await getApplicationSupportDirectory()).path}/alerts-v1.sqlite');

  AlertQueue.open(String path) : _db = openDatabase(path) {
    try {
      _db.execute('''
        PRAGMA busy_timeout=3000;
        PRAGMA foreign_keys=ON;
        CREATE TABLE IF NOT EXISTS events(
          id INTEGER PRIMARY KEY AUTOINCREMENT, k TEXT UNIQUE NOT NULL,
          payload TEXT NOT NULL, price INTEGER NOT NULL, priority INTEGER NOT NULL,
          detected INTEGER NOT NULL, expires INTEGER NOT NULL);
        CREATE TABLE IF NOT EXISTS delivery(
          event INTEGER REFERENCES events(id) ON DELETE CASCADE, channel TEXT,
          attempts INTEGER DEFAULT 0, errors INTEGER DEFAULT 0, next INTEGER DEFAULT 0,
          accepted INTEGER, PRIMARY KEY(event,channel));
        CREATE TABLE IF NOT EXISTS baseline(k TEXT PRIMARY KEY, at INTEGER NOT NULL);
        CREATE TABLE IF NOT EXISTS watermark(stamp INTEGER NOT NULL);
      ''');
    } catch (_) {
      close();
      rethrow;
    }
  }

  void close() => _db.close();

  static Iterable<String> _channels(AlertConfig cfg, AlertEvent e) sync* {
    if (cfg.local) yield 'notif';
    if (cfg.telegram) yield 'Telegram';
    if (cfg.whatsapp) yield 'WhatsApp';
    if (cfg.sms && (!cfg.smsImportantOnly || e.important)) yield 'SMS';
  }

  static bool _enabled(AlertConfig cfg, AlertKind kind) => switch (kind) {
    AlertKind.price || AlertKind.wish => cfg.priceAlerts,
    AlertKind.move => cfg.bigMoves,
    AlertKind.detach => cfg.detachments,
    AlertKind.company => cfg.companyNews,
    AlertKind.operation => cfg.operations,
    AlertKind.video => cfg.videos,
    AlertKind.summary => cfg.dailySummary,
  };

  static AlertEvent _event(Row row) {
    final j = jsonDecode(row['payload']) as Map<String, dynamic>;
    return AlertEvent(j['k'], AlertKind.values.byName(j['kind']), j['t'], j['b'], url: j['u']);
  }

  // L'insertion et le regroupement de presse sont atomiques entre les deux moteurs Flutter.
  bool _enqueue(
    List<AlertEvent> events,
    AlertConfig cfg,
    DateTime now,
    bool prices,
    DateTime? priceUntil,
    DateTime? observedAt,
    bool seedDocs,
  ) {
    final stamp = now.millisecondsSinceEpoch;
    final cutoff = now.subtract(const Duration(days: 45)).millisecondsSinceEpoch;
    _db.execute('DELETE FROM events WHERE detected < ?', [cutoff]);
    _db.execute('DELETE FROM baseline WHERE at < ?', [cutoff]);
    if (prices) {
      final version = (observedAt ?? now).microsecondsSinceEpoch;
      final last = _db.select('SELECT stamp FROM watermark').firstOrNull?['stamp'] as int?;
      if (last != null && version < last) return false;
      _db.execute('DELETE FROM watermark');
      _db.execute('INSERT INTO watermark VALUES(?)', [version]);
      // Un prix ne se rejoue qu’avec le même signal confirmé par le nouveau relevé.
      final keys = events.map((e) => e.key).toSet();
      for (final row in _db.select('SELECT id,k FROM events WHERE price=1 AND expires>?', [stamp])) {
        if (!keys.contains(row['k'])) {
          _db.execute('UPDATE events SET expires=? WHERE id=?', [stamp, row['id']]);
        }
      }
    }
    final fresh = <String, AlertEvent>{};
    void remember(String key) => _db.execute('INSERT OR IGNORE INTO baseline VALUES(?,?)', [key, stamp]);
    for (final e in events) {
      if (e.isPrice != prices || !_enabled(cfg, e.kind)) continue;
      if (seedDocs && e.key.startsWith('doc:')) {
        remember(e.key);
        continue;
      }
      if (_db.select('SELECT k FROM events WHERE k=? UNION ALL SELECT k FROM baseline WHERE k=?', [e.key, e.key]).isEmpty) {
        fresh[e.key] = e;
      }
    }
    final press = fresh.values.where((e) => e.kind == AlertKind.operation && e.title.contains('Presse')).toList();
    if (press.length > 1) {
      final keys = press.map((e) => e.key).toList()..sort();
      for (final key in keys) {
        remember(key);
        fresh.remove(key);
      }
      final id = 'pressgrp:${jsonEncode(keys)}';
      fresh[id] = AlertEvent(
        id,
        AlertKind.operation,
        '📢 OPV & opérations : ${press.length} articles dans la presse',
        press.take(6).map((e) => '• ${e.body}').join('\n'),
      );
    }
    final utc = now.toUtc();
    for (final e in fresh.values) {
      final expires = prices
          ? priceUntil ?? now.add(const Duration(minutes: 15))
          : e.kind == AlertKind.detach || e.kind == AlertKind.summary
          ? DateTime.utc(utc.year, utc.month, utc.day + 1)
          : now.add(const Duration(days: 1));
      _db.execute('INSERT INTO events(k,payload,price,priority,detected,expires) VALUES(?,?,?,?,?,?)', [
        e.key,
        jsonEncode(e.toJson()),
        prices ? 1 : 0,
        e.important ? 1 : 0,
        stamp,
        expires.millisecondsSinceEpoch,
      ]);
      final id = _db.lastInsertRowId;
      for (final channel in _channels(cfg, e)) {
        _db.execute('INSERT INTO delivery(event,channel) VALUES(?,?)', [id, channel]);
      }
    }
    return true;
  }

  Future<CheckResult> dispatch(
    List<AlertEvent> events,
    AlertConfig cfg, {
    required bool prices,
    required AlertSender send,
    DateTime Function() clock = DateTime.now,
    DateTime? priceUntil,
    DateTime? observedAt,
    bool seedDocs = false,
    bool Function(AlertEvent, DateTime)? valid,
  }) async {
    final now = clock();
    final stamp = now.millisecondsSinceEpoch;
    _db.execute('BEGIN IMMEDIATE');
    late final List<Row> batch;
    try {
      if (!_enqueue(events, cfg, now, prices, priceUntil, observedAt, seedDocs)) {
        _db.execute('ROLLBACK');
        return CheckResult([], [], 0);
      }
      batch = _db
          .select(
            '''SELECT e.*, MIN(d.attempts) AS tries, GROUP_CONCAT(d.channel) AS due FROM events e JOIN delivery d ON e.id=d.event
        WHERE e.price=? AND e.expires>? AND d.accepted IS NULL AND d.attempts<? AND d.next<=?
        GROUP BY e.id ORDER BY tries, e.priority DESC, e.id''',
            [prices ? 1 : 0, stamp, _maxAttempts, stamp],
          )
          .where((row) {
            final e = _event(row);
            final due = (row['due'] as String).split(',');
            return _enabled(cfg, e.kind) && _channels(cfg, e).any(due.contains);
          })
          .take(_quota)
          .toList();
      _db.execute('COMMIT');
    } catch (_) {
      _db.execute('ROLLBACK');
      rethrow;
    }
    final accepted = <AlertEvent>[];
    final errors = <String>[];
    for (final row in batch) {
      final e = _event(row);

      final id = row['id'] as int;
      var ok = false;
      for (final channel in _channels(cfg, e)) {
        final t = clock();
        if (valid != null && !valid(e, t)) break;
        final lease = t.add(_lease).millisecondsSinceEpoch;
        // Compare-and-set SQLite : même après lecture simultanée, un seul propriétaire.
        _db.execute(
          '''UPDATE delivery SET attempts=attempts+1, next=?
          WHERE event=? AND channel=? AND accepted IS NULL AND attempts<? AND next<=?
          AND EXISTS(SELECT 1 FROM events WHERE id=? AND expires>?)''',
          [lease, id, channel, _maxAttempts, stamp, id, t.millisecondsSinceEpoch],
        );
        if (_db.updatedRows != 1) continue;
        try {
          await send(channel, e, 1000001 + id).timeout(const Duration(seconds: 45));
        } catch (_) {
          // Ne jamais journaliser une exception HTTP : son URL peut contenir un jeton.
          errors.add('$channel : échec de la tentative');
          _db.execute('UPDATE delivery SET errors=errors+1,next=? WHERE event=? AND channel=? AND next=?', [
            clock().add(const Duration(minutes: 1)).millisecondsSinceEpoch,
            id,
            channel,
            lease,
          ]);
          continue;
        }
        _db.execute('UPDATE delivery SET accepted=? WHERE event=? AND channel=? AND next=?', [
          clock().millisecondsSinceEpoch,
          id,
          channel,
          lease,
        ]);
        ok = true;
      }
      if (ok) accepted.add(e);
    }
    return CheckResult(accepted, errors, 0);
  }

  List<SentRecord> history(DateTime now) {
    final stamp = now.millisecondsSinceEpoch;
    final rows = _db.select('''SELECT e.*,d.channel,d.attempts,d.errors,d.accepted,d.next FROM
        (SELECT * FROM events ORDER BY id DESC LIMIT 150) e LEFT JOIN delivery d ON d.event=e.id ORDER BY e.id DESC''');
    final states = <int, List<String>>{};
    final entries = <int, Row>{};
    for (final row in rows) {
      final id = row['id'] as int;
      entries[id] = row;
      final channel = row['channel'];
      final state = row['accepted'] != null
          ? 'accepté'
          : row['expires'] <= stamp
          ? 'expiré'
          : channel == null
          ? 'détecté sans canal'
          : row['errors'] >= _maxAttempts
          ? 'échec'
          : row['attempts'] >= _maxAttempts && row['next'] <= stamp
          ? 'échec non confirmé'
          : 'en attente';
      (states[id] ??= []).add(channel == null ? state : '$channel : $state${row['errors'] == 0 ? '' : ' (${row['errors']} erreur(s))'}');
    }
    return entries.values.map((r) {
      final e = _event(r);
      return SentRecord(DateTime.fromMillisecondsSinceEpoch(r['detected']), e.title, e.body, states[r['id']]!.join(' · '));
    }).toList();
  }
}
