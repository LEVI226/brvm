// Moteur d'alertes : évalue des règles sur les données du jour puis envoie
// les nouvelles alertes sur les canaux choisis. Utilisé au premier plan
// (après un rafraîchissement) et en tâche de fond (Workmanager).
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../data/brvm_api.dart';
import '../data/models.dart';
import '../data/youtube.dart';
import '../portfolio/portfolio.dart';
import 'channels.dart';

import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/common.dart';

import 'queue_web.dart' if (dart.library.io) 'queue_native.dart';

part 'queue.dart';

enum AlertKind { price, wish, move, detach, operation, company, video, summary }

class AlertEvent {
  final String key; // clé de déduplication
  final AlertKind kind;
  final String title, body;
  final String url;

  bool get isPrice => kind == AlertKind.price || kind == AlertKind.wish || kind == AlertKind.move;
  AlertEvent(this.key, this.kind, this.title, this.body, {this.url = ''});

  /// Alertes « importantes » : seules envoyées par SMS si l'option est cochée.
  bool get important => kind == AlertKind.price || kind == AlertKind.wish || kind == AlertKind.operation;

  String get text => '$title\n$body${url.isEmpty ? '' : '\n$url'}';

  Map<String, dynamic> toJson() => {'k': key, 'kind': kind.name, 't': title, 'b': body, 'u': url};
}

class SentRecord {
  final DateTime at;
  final String title, body, channels;
  SentRecord(this.at, this.title, this.body, this.channels);
  Map<String, dynamic> toJson() => {'at': at.toIso8601String(), 't': title, 'b': body, 'c': channels};
  factory SentRecord.fromJson(Map<String, dynamic> j) => SentRecord(DateTime.parse(j['at']), j['t'], j['b'], j['c'] ?? '');
}

class CheckResult {
  final List<AlertEvent> sent;
  final List<String> errors;
  final int videosChecked;
  CheckResult(this.sent, this.errors, this.videosChecked);
}

String _f(num v) {
  final s = v.round().abs().toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ' ');
  return v < 0 ? '-$s' : s;
}

String _p(num v) => '${v > 0 ? '+' : ''}${v.toStringAsFixed(2).replaceAll('.', ',')} %';

String _norm(String s) => s
    .toUpperCase()
    .replaceAll(RegExp('[ÉÈÊË]'), 'E')
    .replaceAll(RegExp('[ÀÂÄ]'), 'A')
    .replaceAll(RegExp('[ÎÏ]'), 'I')
    .replaceAll(RegExp('[ÔÖ]'), 'O')
    .replaceAll(RegExp(r'[^A-Z0-9 ]'), ' ')
    .replaceAll(RegExp(r'\b(SA|S A|CI|COTE D IVOIRE|SOCIETE|STE|DE|DU|LA|LE|DES|ET)\b'), ' ')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

class AlertEngine {
  /// Évaluation pure (testable) : renvoie toutes les alertes candidates du moment.
  static List<AlertEvent> evaluate({
    required AlertConfig cfg,
    MarketSnapshot? market,
    List<Alert> priceAlerts = const [],
    List<WishItem> wishlist = const [],
    Set<String> followed = const {}, // watchlist + positions + wishlist
    List<UpcomingDividend> upcoming = const [],
    List<NewsItem> avis = const [],
    List<NewsItem> annonces = const [],
    List<YtVideo> videos = const [],
    Map<String, double> positionsValue = const {},
    DateTime? now,
  }) {
    final t = now ?? DateTime.now();
    final out = <AlertEvent>[];
    final px = {for (final q in market?.quotes ?? <Quote>[]) q.symbol: q};
    // Ne jamais utiliser l’heure de téléchargement pour dédupliquer.
    final session = (market?.sessionDate ?? market?.quotedAt?.toUtc())?.toIso8601String().substring(0, 10);
    String sess(Quote q) => '$session:${q.close}:${q.changePct}';

    if (cfg.priceAlerts && market != null) {
      for (final a in priceAlerts) {
        final q = px[a.symbol];
        if (q == null || !market.actionable(q, t) || !a.price.isFinite || a.price <= 0) {
          continue;
        }
        final hit = a.above ? q.close >= a.price : q.close <= a.price;
        if (hit) {
          out.add(
            AlertEvent(
              'px:${a.symbol}:${a.above}:${a.price}:${sess(q)}',
              AlertKind.price,
              '🔔 ${a.symbol} ${a.above ? '≥' : '≤'} ${_f(a.price)} FCFA',
              '${q.name} cote ${_f(q.close)} FCFA (${_p(q.changePct)}). Seuil d\'alerte atteint.',
            ),
          );
        }
      }
      for (final w in wishlist) {
        final q = px[w.symbol];
        if (q == null || !market.actionable(q, t) || !w.targetPrice.isFinite || w.targetPrice <= 0 || q.close > w.targetPrice) {
          continue;
        }
        final qty = w.budget > 0 ? (w.budget / q.close).floor() : 0;
        out.add(
          AlertEvent(
            'wish:${w.symbol}:${w.targetPrice}:${sess(q)}',
            AlertKind.wish,
            '🎯 ${w.symbol} sous ton prix cible',
            '${_f(q.close)} FCFA ≤ cible ${_f(w.targetPrice)} FCFA.${qty > 0 ? ' Budget ${_f(w.budget)} FCFA ≈ $qty titres.' : ''}'
                '${w.note.isEmpty ? '' : '\nThèse : ${w.note}'}',
          ),
        );
      }
    }

    if (cfg.bigMoves && market != null) {
      for (final s in followed) {
        final q = px[s];
        if (q == null || !market.actionable(q, t) || !q.changePct.isFinite || q.changePct.abs() < cfg.moveThreshold) {
          continue;
        }
        out.add(
          AlertEvent(
            'mv:$s:${sess(q)}',
            AlertKind.move,
            '${q.changePct > 0 ? '📈' : '📉'} $s ${_p(q.changePct)}',
            '${q.name} : ${_f(q.close)} FCFA, volume ${_f(q.volume)}.'
                '${positionsValue[s] != null ? ' Tu détiens ce titre (${_f(positionsValue[s]!)} FCFA).' : ''}',
          ),
        );
      }
    }

    if (cfg.detachments) {
      for (final d in upcoming) {
        if (d.exDate == null) continue;
        final days = DateTime(d.exDate!.year, d.exDate!.month, d.exDate!.day).difference(DateTime(t.year, t.month, t.day)).inDays;
        if (days < 0 || days > cfg.detachDays) continue;
        final mine = followed.contains(d.symbol);
        if (!mine && days > 2) continue; // toute la cote : seulement J-2
        out.add(
          AlertEvent(
            'det:${d.symbol}:${d.exDate!.toIso8601String().substring(0, 10)}',
            AlertKind.detach,
            '💰 ${d.symbol} détache ${d.amount == null ? 'un dividende' : '${_f(d.amount!)} FCFA'} ${days == 0
                ? "aujourd'hui"
                : days == 1
                ? 'demain'
                : 'dans $days jours'}',
            '${d.company}${d.yieldPct == null ? '' : ' · rendement ${d.yieldPct!.toStringAsFixed(1).replaceAll('.', ',')} %'}. '
                'Il faut détenir le titre avant la date de détachement (${d.exDate!.day.toString().padLeft(2, '0')}/${d.exDate!.month.toString().padLeft(2, '0')}).',
          ),
        );
      }
    }

    if (cfg.operations) {
      for (final n in avis.where((n) => n.isOperation)) {
        out.add(
          AlertEvent(
            'doc:${n.url.isEmpty ? n.title : n.url}',
            AlertKind.operation,
            n.source.startsWith('Presse') ? '📢 Presse : OPV / opération sur titres' : '📢 ${n.source} : opération sur titres',
            '${n.company.isEmpty ? '' : '${n.company} — '}${n.title}',
            url: n.url,
          ),
        );
      }
    }

    if (cfg.companyNews && followed.isNotEmpty) {
      final names = {
        for (final s in followed)
          if (px[s] != null) s: _norm(px[s]!.name),
      };
      for (final n in annonces) {
        final c = _norm('${n.company} ${n.title}');
        final sym = names.entries
            .where(
              (e) =>
                  e.value.length >= 4 &&
                  (c.contains(e.value) || c.contains(e.value.split(' ').first) && e.value.split(' ').first.length >= 5),
            )
            .map((e) => e.key)
            .firstOrNull;
        if (sym == null) continue;
        out.add(AlertEvent('doc:${n.url.isEmpty ? n.title : n.url}', AlertKind.company, '🏢 $sym : ${n.source}', n.title, url: n.url));
      }
    }

    if (cfg.videos) {
      for (final v in videos) {
        if (v.published != null && t.difference(v.published!).inDays > 3) {
          continue;
        }
        out.add(AlertEvent('yt:${v.id}', AlertKind.video, '▶️ ${v.channelTitle}', v.title, url: v.url));
      }
    }

    if (cfg.dailySummary &&
        market != null &&
        market.closed &&
        session == t.toUtc().toIso8601String().substring(0, 10) &&
        market.quotes.isNotEmpty) {
      final sorted = [...market.quotes]..sort((a, b) => b.changePct.compareTo(a.changePct));
      final c = market.indices.where((i) => i.name == 'BRVM-C').firstOrNull;
      final mine = followed.where(px.containsKey).map((s) => '$s ${_p(px[s]!.changePct)}').take(6).join(' · ');
      out.add(
        AlertEvent(
          'sum:$session:${c?.value}:${c?.changePct}:${market.tradedValue}',
          AlertKind.summary,
          '📊 Clôture BRVM',
          '${c == null ? '' : 'BRVM-C ${c.value.toStringAsFixed(2).replaceAll('.', ',')} (${_p(c.changePct ?? 0)})\n'}'
              'Hausse : ${sorted.take(3).map((q) => '${q.symbol} ${_p(q.changePct)}').join(', ')}\n'
              'Baisse : ${sorted.reversed.take(3).map((q) => '${q.symbol} ${_p(q.changePct)}').join(', ')}'
              '${mine.isEmpty ? '' : '\nTes titres : $mine'}',
        ),
      );
    }
    return out;
  }

  static Future<void> _send(AlertConfig c, String channel, AlertEvent e, int id) async {
    switch (channel) {
      case 'notif':
        if (!await Channels.localAllowed()) {
          throw StateError('Notifications bloquées');
        }
        final group = switch (e.kind) {
          AlertKind.video => 'videos',
          AlertKind.summary => 'resume',
          _ => e.isPrice ? 'alertes' : 'marche',
        };
        await Channels.local(id, e.title, e.body, channel: group);
      case 'Telegram':
        if (c.tgToken.isEmpty || c.tgChat.isEmpty) {
          throw StateError('Configuration incomplète');
        }
        await Channels.telegram(c.tgToken, c.tgChat, e.text);
      case 'WhatsApp':
        if (c.waPhone.isEmpty || c.waKey.isEmpty) {
          throw StateError('Configuration incomplète');
        }
        await Channels.whatsapp(c.waPhone, c.waKey, e.text);
      case 'SMS':
        if (c.smsTo.isEmpty) throw StateError('Configuration incomplète');
        await Channels.sms(c.smsTo, '${e.title}\n${e.body}');
    }
  }

  static Future<List<SentRecord>> history(SharedPreferences prefs) async {
    final legacy = (jsonDecode(prefs.getString('alert_history') ?? '[]') as List).map((e) => SentRecord.fromJson(e));
    try {
      final queue = await AlertQueue.load();
      try {
        return [...queue.history(DateTime.now()), ...legacy];
      } finally {
        queue.close();
      }
    } catch (_) {
      return legacy.toList();
    }
  }

  /// Les prix passent à chaque relevé, sans verrou Dart partagé avec les contenus.
  /// Seul le chargement des contenus est espacé au premier plan.
  static Future<CheckResult> run({
    MarketSnapshot? market,
    bool dryRun = false,
    bool includeContent = true,
    AlertQueue? queue,
    AlertSender? sender,
    DateTime Function() clock = DateTime.now,
    Future<(List<YtVideo>, List<String>)> Function(List<YtChannel>) loadVideos = YoutubeFeeds.fetchAll,
  }) async {
    final p = await SharedPreferences.getInstance();
    await p.reload();
    final cfg = await AlertConfig.load();
    final errors = <String>[];
    final accepted = <AlertEvent>[];
    final api = BrvmApi.instance;
    if (market == null) {
      try {
        market = await api.fetchMarket(withSectors: false);
      } catch (_) {
        errors.add('Cours indisponibles');
      }
    }
    List<T> list<T>(String key, T Function(dynamic) f) {
      try {
        return (jsonDecode(p.getString(key) ?? '[]') as List).map(f).toList();
      } catch (_) {
        errors.add('Données locales invalides : $key');
        return [];
      }
    }

    final priceAlerts = list('alerts', (e) => Alert.fromJson(e));
    final wish = list('wishlist', (e) => WishItem.fromJson(e));
    final txs = list('txs', (e) => Tx.fromJson(e));
    final positions = PortfolioStore.computeSummary(txs).positions;
    final followed = {...p.getStringList('watchlist') ?? <String>[], ...positions.keys, ...wish.map((w) => w.symbol)};
    final store = dryRun ? null : queue ?? await AlertQueue.load();
    final deliver = sender ?? (String ch, AlertEvent e, int id) => _send(cfg, ch, e, id);
    final snap = market;
    var videosChecked = 0;
    try {
      if (snap != null) {
        final candidates = evaluate(
          cfg: cfg,
          market: snap,
          now: clock(),
          priceAlerts: priceAlerts,
          wishlist: wish,
          followed: followed,
          positionsValue: {
            for (final e in positions.entries)
              if (snap.bySymbol(e.key) case final q?) e.key: e.value.qty * q.close,
          },
        ).where((e) => e.isPrice).toList();
        if (dryRun) {
          accepted.addAll(candidates);
        } else {
          final result = await store!.dispatch(
            candidates,
            cfg,
            prices: true,
            send: deliver,
            clock: clock,
            priceUntil: snap.quotedAt?.add(MarketSnapshot.alertValidity),
            observedAt: snap.closed || snap.quotedAt == null || snap.quotedAt!.isAfter(clock())
                ? (snap.fetchedAt.isAfter(clock()) ? clock() : snap.fetchedAt)
                : snap.quotedAt,
            valid: (e, t) {
              final q = snap.bySymbol(e.key.split(':')[1]);
              return q != null && snap.actionable(q, t);
            },
          );
          accepted.addAll(result.sent);
          errors.addAll(result.errors);
          await p.setString('alert_last_run', clock().toIso8601String());
        }
      }
      if (includeContent) {
        var upcoming = <UpcomingDividend>[];
        if (cfg.detachments) {
          try {
            upcoming = (await api.fetchSikaDividends()).$1;
          } catch (_) {
            errors.add('Dividendes indisponibles');
          }
        }
        // Avis / communiqués / vidéos : au plus une fois par heure (sites lents).
        final lastDocs = DateTime.fromMillisecondsSinceEpoch(p.getInt('alert_docs_ts') ?? 0);
        final docsDue = clock().difference(lastDocs).inMinutes >= 55;
        var avis = <NewsItem>[], annonces = <NewsItem>[];
        var videos = <YtVideo>[];

        if (docsDue) {
          if (cfg.operations) {
            try {
              avis = await api.fetchAvis(pages: 1);
            } catch (_) {
              errors.add('Avis BRVM indisponibles');
            }
            try {
              avis.addAll(await api.fetchPressOperations(days: 14));
            } catch (_) {
              errors.add('Presse indisponible');
            }
          }
          if (cfg.companyNews && followed.isNotEmpty) {
            for (final t in ['communiques', 'convocations-assemblees-generales']) {
              try {
                annonces.addAll(await api.fetchAnnonces(t));
              } catch (_) {
                errors.add('Annonces indisponibles');
              }
            }
          }
          if (cfg.videos) {
            try {
              final chans = await YoutubeFeeds.loadFollowed();
              final (v, e) = await loadVideos(chans);
              videos = v;
              videosChecked = chans.length;
              if (e.isNotEmpty) errors.add('YouTube indisponible');
            } catch (_) {
              errors.add('YouTube indisponible');
            }
          }
        }

        final seen = (p.getStringList('yt_seen') ?? []).toSet();
        final legacy = jsonDecode(p.getString('alert_sent') ?? '{}') as Map;
        final content =
            evaluate(
                  cfg: cfg,
                  market: snap,
                  followed: followed,
                  upcoming: upcoming,
                  avis: avis,
                  annonces: annonces,
                  videos: videos,
                  now: clock(),
                )
                .where((e) => !e.isPrice && !legacy.containsKey(e.key) && !(e.kind == AlertKind.video && seen.contains(e.key.substring(3))))
                .toList();
        final seed = !(p.getBool('alert_docs_seeded') ?? false);
        if (dryRun) {
          accepted.addAll(content.where((e) => !seed || !e.key.startsWith('doc:')));
        } else {
          final r = await store!.dispatch(content, cfg, prices: false, send: deliver, clock: clock, seedDocs: seed);
          accepted.addAll(r.sent);
          errors.addAll(r.errors);
          if (docsDue) {
            await p.setInt('alert_docs_ts', clock().millisecondsSinceEpoch);
            if (avis.isNotEmpty || annonces.isNotEmpty) {
              await p.setBool('alert_docs_seeded', true);
            }
          }
        }
      }
      if (!dryRun) {
        await p.setString('alert_last_errors', jsonEncode(errors.take(10).toList()));
      }
      return CheckResult(accepted, errors, videosChecked);
    } finally {
      if (queue == null) store?.close();
    }
  }
}
