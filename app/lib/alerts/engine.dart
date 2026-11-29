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

enum AlertKind { price, wish, move, detach, operation, company, video, summary }

class AlertEvent {
  final String key; // clé de déduplication
  final AlertKind kind;
  final String title, body;
  final String url;

  /// clés regroupées dans cette alerte (marquées envoyées avec elle)
  final List<String> alsoKeys;
  AlertEvent(this.key, this.kind, this.title, this.body, {this.url = '', this.alsoKeys = const []});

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
    // Clé de séance = les données elles-mêmes (le libellé brvm.org contient
    // l'heure de consultation et change à chaque appel).
    String sess(Quote q) => '${q.close}:${q.changePct}';

    if (cfg.priceAlerts && market != null) {
      for (final a in priceAlerts) {
        final q = px[a.symbol];
        if (q == null) continue;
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
        if (q == null || w.targetPrice <= 0 || q.close > w.targetPrice) continue;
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
        if (q == null || q.changePct.abs() < cfg.moveThreshold) continue;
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
        if (v.published != null && t.difference(v.published!).inDays > 3) continue;
        out.add(AlertEvent('yt:${v.id}', AlertKind.video, '▶️ ${v.channelTitle}', v.title, url: v.url));
      }
    }

    if (cfg.dailySummary && market != null && market.closed && market.quotes.isNotEmpty) {
      final sorted = [...market.quotes]..sort((a, b) => b.changePct.compareTo(a.changePct));
      final c = market.indices.where((i) => i.name == 'BRVM-C').firstOrNull;
      final mine = followed.where(px.containsKey).map((s) => '$s ${_p(px[s]!.changePct)}').take(6).join(' · ');
      out.add(
        AlertEvent(
          'sum:${c?.value}:${c?.changePct}:${market.tradedValue}',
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

  static bool _running = false;

  /// Vérification complète : télécharge, évalue, déduplique, envoie, journalise.
  /// [market] : données déjà chargées au premier plan (évite un 2e téléchargement).
  /// [dryRun] : n'envoie rien, renvoie seulement ce qui serait envoyé.
  static Future<CheckResult> run({MarketSnapshot? market, bool dryRun = false}) async {
    if (_running) return CheckResult([], ['Vérification déjà en cours'], 0);
    _running = true;
    try {
      return await _run(market, dryRun);
    } finally {
      _running = false;
    }
  }

  static Future<CheckResult> _run(MarketSnapshot? market, bool dryRun) async {
    final p = await SharedPreferences.getInstance();
    await p.reload(); // la tâche de fond et l'app partagent ces préférences
    final cfg = await AlertConfig.load();
    final errors = <String>[];
    List<T> list<T>(String key, T Function(dynamic) f) => ((jsonDecode(p.getString(key) ?? '[]')) as List).map(f).toList();

    final priceAlerts = list('alerts', (e) => Alert.fromJson(e));
    final wish = list('wishlist', (e) => WishItem.fromJson(e));
    final txs = list('txs', (e) => Tx.fromJson(e));
    final positions = PortfolioStore.computeSummary(txs).positions;
    final followed = {...p.getStringList('watchlist') ?? <String>[], ...positions.keys, ...wish.map((w) => w.symbol)};

    final api = BrvmApi.instance;
    if (market == null) {
      try {
        market = await api.fetchMarket(withSectors: false);
      } catch (e) {
        errors.add('Cours : $e');
      }
    }
    var upcoming = <UpcomingDividend>[];
    if (cfg.detachments) {
      try {
        upcoming = (await api.fetchSikaDividends()).$1;
      } catch (e) {
        errors.add('Dividendes : $e');
      }
    }
    // Avis / communiqués / vidéos : au plus une fois par heure (sites lents).
    final lastDocs = DateTime.fromMillisecondsSinceEpoch(p.getInt('alert_docs_ts') ?? 0);
    final docsDue = DateTime.now().difference(lastDocs).inMinutes >= 55;
    var avis = <NewsItem>[], annonces = <NewsItem>[];
    var videos = <YtVideo>[];
    var videosChecked = 0;
    if (docsDue) {
      if (cfg.operations) {
        try {
          avis = await api.fetchAvis(pages: 1);
        } catch (e) {
          errors.add('Avis BRVM : $e');
        }
        try {
          avis.addAll(await api.fetchPressOperations(days: 14));
        } catch (e) {
          errors.add('Presse : $e');
        }
      }
      if (cfg.companyNews && followed.isNotEmpty) {
        for (final t in ['communiques', 'convocations-assemblees-generales']) {
          try {
            annonces.addAll(await api.fetchAnnonces(t));
          } catch (e) {
            errors.add('Annonces : $e');
          }
        }
      }
      if (cfg.videos) {
        final chans = await YoutubeFeeds.loadFollowed();
        final (v, e) = await YoutubeFeeds.fetchAll(chans);
        videos = v;
        videosChecked = chans.length;
        errors.addAll(e);
      }
      if (!dryRun) await p.setInt('alert_docs_ts', DateTime.now().millisecondsSinceEpoch);
    }

    final all = evaluate(
      cfg: cfg,
      market: market,
      priceAlerts: priceAlerts,
      wishlist: wish,
      followed: followed,
      upcoming: upcoming,
      avis: avis,
      annonces: annonces,
      videos: videos,
      positionsValue: {
        for (final e in positions.entries)
          if (market?.quotes.any((q) => q.symbol == e.key) ?? false)
            e.key: e.value.qty * market!.quotes.firstWhere((q) => q.symbol == e.key).close,
      },
    );

    // --- déduplication : documents & vidéos déjà vus = référence, pas d'alerte
    final sent = (jsonDecode(p.getString('alert_sent') ?? '{}') as Map).cast<String, dynamic>();
    final ytSeen = (p.getStringList('yt_seen') ?? []).toSet();
    final docsSeeded = p.getBool('alert_docs_seeded') ?? false;
    final fresh = <AlertEvent>[];
    for (final e in all) {
      if (sent.containsKey(e.key)) continue;
      if (e.kind == AlertKind.video && ytSeen.contains(e.key.substring(3))) continue;
      // première vérification : on mémorise les avis existants sans alerter
      if (!docsSeeded && (e.kind == AlertKind.operation || e.kind == AlertKind.company)) {
        sent[e.key] = DateTime.now().toIso8601String();
        continue;
      }
      fresh.add(e);
    }
    // Une OPV est reprise par 5-6 journaux : un seul message qui les regroupe.
    final press = fresh.where((e) => e.kind == AlertKind.operation && e.title.contains('Presse')).toList();
    if (press.length > 1) {
      fresh.removeWhere(press.contains);
      fresh.insert(
        0,
        AlertEvent(
          'pressgrp:${press.map((e) => e.key).join().hashCode}',
          AlertKind.operation,
          '📢 OPV & opérations : ${press.length} article${press.length > 1 ? 's' : ''} dans la presse',
          press.take(6).map((e) => '• ${e.body}').join('\n'),
          alsoKeys: press.map((e) => e.key).toList(),
        ),
      );
    }
    if (dryRun) return CheckResult(fresh, errors, videosChecked);
    if (docsDue) await p.setBool('alert_docs_seeded', true);

    // --- envoi (max 8 par vérification pour ne pas inonder)
    final hist = list('alert_history', (e) => SentRecord.fromJson(e));
    var id = p.getInt('alert_notif_id') ?? 1000;
    final batch = fresh.take(8).toList();
    final localOk = cfg.local && batch.isNotEmpty && await Channels.localAllowed();
    if (cfg.local && batch.isNotEmpty && !localOk) errors.add('Notifications bloquées dans les réglages Android');
    for (final e in batch) {
      final via = <String>[];
      if (localOk) {
        try {
          final ch = switch (e.kind) {
            AlertKind.price || AlertKind.wish || AlertKind.move => 'alertes',
            AlertKind.video => 'videos',
            AlertKind.summary => 'resume',
            _ => 'marche',
          };
          await Channels.local(id++, e.title, e.body, channel: ch);
          via.add('notif');
        } catch (x) {
          errors.add('Notification : $x');
        }
      }
      if (cfg.telegram && cfg.tgToken.isNotEmpty && cfg.tgChat.isNotEmpty) {
        try {
          await Channels.telegram(cfg.tgToken, cfg.tgChat, e.text);
          via.add('Telegram');
        } catch (x) {
          errors.add('$x');
        }
      }
      if (cfg.whatsapp && cfg.waPhone.isNotEmpty && cfg.waKey.isNotEmpty) {
        try {
          await Channels.whatsapp(cfg.waPhone, cfg.waKey, e.text);
          via.add('WhatsApp');
        } catch (x) {
          errors.add('$x');
        }
      }
      if (cfg.sms && cfg.smsTo.isNotEmpty && (!cfg.smsImportantOnly || e.important)) {
        try {
          await Channels.sms(cfg.smsTo, '${e.title}\n${e.body}');
          via.add('SMS');
        } catch (x) {
          errors.add('$x');
        }
      }
      sent[e.key] = DateTime.now().toIso8601String();
      for (final k in e.alsoKeys) {
        sent[k] = sent[e.key];
      }
      if (e.kind == AlertKind.video) ytSeen.add(e.key.substring(3));
      hist.insert(0, SentRecord(DateTime.now(), e.title, e.body, via.join(', ')));
    }
    // les vidéos au-delà du lot sont marquées vues (pas de rafale au prochain passage)
    for (final e in fresh.skip(8)) {
      sent[e.key] = DateTime.now().toIso8601String();
      for (final k in e.alsoKeys) {
        sent[k] = sent[e.key];
      }
    }

    // purge > 45 jours
    final limit = DateTime.now().subtract(const Duration(days: 45));
    sent.removeWhere((k, v) => (DateTime.tryParse('$v') ?? DateTime(1900)).isBefore(limit));
    await p.setString('alert_sent', jsonEncode(sent));
    await p.setStringList('yt_seen', ytSeen.toList().reversed.take(800).toList());
    await p.setString('alert_history', jsonEncode(hist.take(150).map((h) => h.toJson()).toList()));
    await p.setInt('alert_notif_id', id > 1000000 ? 1000 : id);
    await p.setString('alert_last_run', DateTime.now().toIso8601String());
    await p.setString('alert_last_errors', jsonEncode(errors.take(10).toList()));
    return CheckResult(batch, errors, videosChecked);
  }
}
