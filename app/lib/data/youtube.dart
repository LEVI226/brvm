// Suivi de chaînes YouTube sur la bourse via les flux RSS publics
// (https://www.youtube.com/feeds/videos.xml?channel_id=UC…) : sans clé API,
// sans compte, utilisable en tâche de fond.
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:html_unescape/html_unescape.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

class YtChannel {
  final String id, title, note;
  const YtChannel(this.id, this.title, [this.note = '']);
  Map<String, dynamic> toJson() => {'id': id, 't': title, 'n': note};
  factory YtChannel.fromJson(Map<String, dynamic> j) => YtChannel(j['id'], j['t'] ?? j['id'], j['n'] ?? '');
  String get url => 'https://www.youtube.com/channel/$id';
}

class YtVideo {
  final String id, title, channelId, channelTitle;
  final DateTime? published;
  final int? views;
  YtVideo(this.id, this.title, this.channelId, this.channelTitle, this.published, {this.views});
  String get url => 'https://www.youtube.com/watch?v=$id';
  String get thumb => 'https://i.ytimg.com/vi/$id/mqdefault.jpg';
  Map<String, dynamic> toJson() => {
    'id': id,
    't': title,
    'c': channelId,
    'ct': channelTitle,
    'p': published?.toIso8601String(),
    'v': views,
  };
  factory YtVideo.fromJson(Map<String, dynamic> j) =>
      YtVideo(j['id'], j['t'], j['c'], j['ct'] ?? '', DateTime.tryParse(j['p'] ?? ''), views: j['v']);
}

class YoutubeFeeds {
  /// Chaînes vérifiées le 28/11/2026 (flux RSS actif, contenu BRVM / UEMOA).
  static const suggested = [
    YtChannel('UC6l4ZBi_sT_sS7dliZA9lyQ', 'Bourse Régionale UEMOA', 'Chaîne officielle de la BRVM'),
    YtChannel('UCaiyaVDfL2Csb0-10G4s4EQ', 'BRVM TV', 'Résumé de chaque séance'),
    YtChannel('UCiqy-M13SZnRQ9rWhKtwaLw', "L'École de la Bourse", 'Apprendre à investir à la BRVM · 45 k abonnés'),
    YtChannel('UCgHRGyoncaeWvxMzLH3ZNHw', 'Sikarium', 'Investir avec méthode · 26 k abonnés'),
    YtChannel('UCBSn3Y2QgILVuS84Iebv_lA', 'Mr Bourse', 'Formations gratuites pour débutants'),
    YtChannel('UCQdCHPxB1CFti0niqdK_5BQ', 'Richbourse', 'Analyse des sociétés cotées'),
    YtChannel('UCUapEJAc7t99yaOZOPXbLpg', 'Les Ateliers de la Bourse', 'Valorisation titre par titre'),
    YtChannel('UCIMmBa-7BLsDvyQQUEr4RTQ', 'LeyCom', 'Marchés financiers de l’UMOA'),
    YtChannel('UCx2UZMprlE03wNQOMpsaUNg', 'CFABourse', 'Stratégies et trading BRVM'),
    YtChannel('UC84fHj_xuLwE2QXaXHWiiig', 'AfroInvest', 'Investir à la BRVM'),
    YtChannel('UCwro0wdkgKtt0lao_XvMLTw', 'Famaya', 'Investir en autonomie'),
    YtChannel('UC0fIZFZ7l1jbQbvFs_s1apg', 'CGF Bourse', 'SGI agréée · webinaires'),
    YtChannel('UC3O421TBmtszMUNKhfTzsZA', 'Investir Au Pays', 'Investir en Afrique · 1,2 M abonnés'),
  ];

  static final _unesc = HtmlUnescape();
  static const _ua = {
    'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/130 Safari/537.36',
    'Accept-Language': 'fr-FR,fr;q=0.9',
    'Cookie': 'CONSENT=YES+1',
  };

  static Future<String> _get(String url) async {
    Object? last;
    for (var i = 0; i < 3; i++) {
      try {
        final r = await http.get(Uri.parse(url), headers: _ua).timeout(const Duration(seconds: 20));
        if (r.statusCode == 200) return utf8.decode(r.bodyBytes, allowMalformed: true);
        last = 'HTTP ${r.statusCode}';
        if (r.statusCode == 404) break;
      } catch (e) {
        last = e;
      }
      await Future.delayed(Duration(milliseconds: 600 * (i + 1)));
    }
    throw Exception('YouTube : $last');
  }

  /// Flux Atom d'une chaîne → vidéos (15 dernières).
  static List<YtVideo> parseFeed(String xml) {
    final chanTitle = _unesc.convert(RegExp(r'<author>\s*<name>([^<]*)</name>').firstMatch(xml)?.group(1) ?? '');
    final chanId = RegExp(r'<yt:channelId>([^<]+)</yt:channelId>').firstMatch(xml)?.group(1) ?? '';
    final out = <YtVideo>[];
    for (final m in RegExp(r'<entry>(.*?)</entry>', dotAll: true).allMatches(xml)) {
      final e = m.group(1)!;
      String? tag(String t) => RegExp('<$t[^>]*>([^<]*)</$t>').firstMatch(e)?.group(1);
      final id = tag('yt:videoId');
      if (id == null) continue;
      final views = RegExp(r'<media:statistics views="(\d+)"').firstMatch(e)?.group(1);
      out.add(
        YtVideo(
          id,
          _unesc.convert(tag('title') ?? ''),
          tag('yt:channelId') ?? chanId,
          chanTitle,
          DateTime.tryParse(tag('published') ?? ''),
          views: views == null ? null : int.parse(views),
        ),
      );
    }
    return out;
  }

  /// Page d'une chaîne (@pseudo) → identifiant UC… et nom.
  static (String?, String?) parseChannelPage(String html) {
    final id =
        RegExp(r'"externalId":"(UC[\w-]{22})"').firstMatch(html)?.group(1) ??
        RegExp(r'<link rel="canonical" href="https://www\.youtube\.com/channel/(UC[\w-]{22})"').firstMatch(html)?.group(1) ??
        RegExp(r'"channelId":"(UC[\w-]{22})"').firstMatch(html)?.group(1);
    final t = RegExp(r'<meta property="og:title" content="([^"]+)"').firstMatch(html)?.group(1);
    return (id, t == null ? null : _unesc.convert(t));
  }

  /// Accepte : UC…, lien /channel/UC…, @pseudo ou lien youtube.com/@pseudo.
  static String? directId(String input) => RegExp(r'(?:^|/channel/)(UC[\w-]{22})(?:$|[/?])').firstMatch(input.trim())?.group(1);

  static Future<YtChannel> resolve(String input) async {
    final s = input.trim();
    if (s.isEmpty) throw Exception('Saisis un @pseudo ou un lien de chaîne');
    var id = directId(s);
    String? title;
    if (id == null) {
      final handle = RegExp(r'@([\w.\-À-ÿ]+)').firstMatch(s)?.group(1) ?? (s.contains('/') ? null : s);
      if (handle == null) throw Exception('Lien non reconnu : utilise https://youtube.com/@pseudo');
      final (pid, pt) = parseChannelPage(await _get('https://www.youtube.com/@${Uri.encodeComponent(handle)}'));
      if (pid == null) throw Exception('Chaîne @$handle introuvable');
      id = pid;
      title = pt;
    }
    final vids = parseFeed(await _get('https://www.youtube.com/feeds/videos.xml?channel_id=$id'));
    title ??= vids.firstOrNull?.channelTitle;
    return YtChannel(id, title ?? id);
  }

  static Future<List<YtVideo>> fetch(String channelId) async =>
      parseFeed(await _get('https://www.youtube.com/feeds/videos.xml?channel_id=$channelId'));

  // ---------------------------------------------------------------- stockage
  static Future<List<YtChannel>> loadFollowed() async {
    final p = await SharedPreferences.getInstance();
    final raw = p.getString('yt_channels');
    if (raw == null) return [];
    return (jsonDecode(raw) as List).map((e) => YtChannel.fromJson(e)).toList();
  }

  static Future<void> saveFollowed(List<YtChannel> l) async {
    final p = await SharedPreferences.getInstance();
    await p.setString('yt_channels', jsonEncode(l.map((e) => e.toJson()).toList()));
  }

  /// Récupère toutes les chaînes suivies (6 en parallèle), trié du plus récent.
  static Future<(List<YtVideo>, List<String>)> fetchAll(List<YtChannel> chans) async {
    final out = <YtVideo>[];
    final errors = <String>[];
    for (var i = 0; i < chans.length; i += 6) {
      await Future.wait(
        chans.skip(i).take(6).map((c) async {
          try {
            out.addAll(
              (await fetch(c.id))
                  .map((v) => v.channelTitle.isEmpty ? YtVideo(v.id, v.title, v.channelId, c.title, v.published, views: v.views) : v),
            );
          } catch (e) {
            errors.add('${c.title} : $e');
          }
        }),
      );
    }
    out.sort((a, b) => (b.published ?? DateTime(1900)).compareTo(a.published ?? DateTime(1900)));
    return (out, errors);
  }
}

/// État de l'écran YouTube (premier plan).
class YoutubeStore extends ChangeNotifier {
  YoutubeStore._();
  static final instance = YoutubeStore._();

  List<YtChannel> followed = [];
  List<YtVideo> videos = [];
  List<String> errors = [];
  bool loading = false;
  bool loaded = false;

  Future<void> load() async {
    if (loaded) return;
    followed = await YoutubeFeeds.loadFollowed();
    final p = await SharedPreferences.getInstance();
    videos = ((jsonDecode(p.getString('yt_cache') ?? '[]')) as List).map((e) => YtVideo.fromJson(e)).toList();
    loaded = true;
    notifyListeners();
    refresh();
  }

  Future<void> refresh() async {
    if (loading) return;
    loading = true;
    notifyListeners();
    final (v, e) = await YoutubeFeeds.fetchAll(followed);
    videos = v;
    errors = e;
    loading = false;
    final p = await SharedPreferences.getInstance();
    await p.setString('yt_cache', jsonEncode(v.take(120).map((x) => x.toJson()).toList()));
    // les vidéos déjà affichées ne déclencheront pas d'alerte
    final seen = p.getStringList('yt_seen') ?? [];
    await p.setStringList('yt_seen', {...seen, ...v.map((x) => x.id)}.toList().reversed.take(800).toList());
    notifyListeners();
  }

  bool isFollowed(String id) => followed.any((c) => c.id == id);

  Future<void> follow(YtChannel c) async {
    if (isFollowed(c.id)) return;
    followed = [...followed, c];
    await YoutubeFeeds.saveFollowed(followed);
    notifyListeners();
    await refresh();
  }

  Future<void> unfollow(String id) async {
    followed = followed.where((c) => c.id != id).toList();
    videos = videos.where((v) => v.channelId != id).toList();
    await YoutubeFeeds.saveFollowed(followed);
    notifyListeners();
  }
}
