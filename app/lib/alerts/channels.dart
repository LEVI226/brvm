// Canaux d'envoi des alertes : notification du téléphone, Telegram,
// WhatsApp (CallMeBot) et SMS natif. Tout est optionnel et testable.
import 'dart:convert';

import 'dart:ui' show Color;

import 'package:brvm_sms/brvm_sms.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

/// Réglages des alertes (secrets dans le stockage chiffré, le reste en préférences).
class AlertConfig {
  // canaux
  bool local = true;
  bool telegram = false;
  String tgToken = '', tgChat = '';
  bool whatsapp = false;
  String waPhone = '', waKey = '';
  bool sms = false;
  String smsTo = '';
  // déclencheurs
  bool priceAlerts = true; // alertes de prix + cibles de la wishlist
  bool bigMoves = true; // forte variation d'un titre suivi / détenu
  double moveThreshold = 5; // %
  bool detachments = true;
  int detachDays = 7;
  bool operations = true; // OPV, introductions, emprunts (avis BRVM)
  bool companyNews = true; // communiqués / AG des sociétés suivies
  bool videos = true; // nouvelles vidéos des chaînes suivies
  bool dailySummary = false; // résumé de clôture
  /// SMS : seulement les alertes importantes (prix, cibles, OPV) pour limiter le coût.
  bool smsImportantOnly = true;
  int backgroundMinutes = 60; // 0 = pas de vérification en arrière-plan

  static const _secure = FlutterSecureStorage();

  static Future<AlertConfig> load() async {
    final p = await SharedPreferences.getInstance();
    final j = jsonDecode(p.getString('alert_cfg') ?? '{}') as Map<String, dynamic>;
    final c = AlertConfig()
      ..local = j['local'] ?? true
      ..telegram = j['telegram'] ?? false
      ..tgChat = j['tgChat'] ?? ''
      ..whatsapp = j['whatsapp'] ?? false
      ..waPhone = j['waPhone'] ?? ''
      ..sms = j['sms'] ?? false
      ..smsTo = j['smsTo'] ?? ''
      ..priceAlerts = j['priceAlerts'] ?? true
      ..bigMoves = j['bigMoves'] ?? true
      ..moveThreshold = (j['moveThreshold'] ?? 5).toDouble()
      ..detachments = j['detachments'] ?? true
      ..detachDays = j['detachDays'] ?? 7
      ..operations = j['operations'] ?? true
      ..companyNews = j['companyNews'] ?? true
      ..videos = j['videos'] ?? true
      ..dailySummary = j['dailySummary'] ?? false
      ..smsImportantOnly = j['smsImportantOnly'] ?? true
      ..backgroundMinutes = j['backgroundMinutes'] ?? 60;
    try {
      c.tgToken = await _secure.read(key: 'tg_token') ?? '';
      c.waKey = await _secure.read(key: 'wa_key') ?? '';
    } catch (_) {}
    return c;
  }

  Future<void> save() async {
    final p = await SharedPreferences.getInstance();
    await p.setString(
        'alert_cfg',
        jsonEncode({
          'local': local,
          'telegram': telegram,
          'tgChat': tgChat,
          'whatsapp': whatsapp,
          'waPhone': waPhone,
          'sms': sms,
          'smsTo': smsTo,
          'priceAlerts': priceAlerts,
          'bigMoves': bigMoves,
          'moveThreshold': moveThreshold,
          'detachments': detachments,
          'detachDays': detachDays,
          'operations': operations,
          'companyNews': companyNews,
          'videos': videos,
          'dailySummary': dailySummary,
          'smsImportantOnly': smsImportantOnly,
          'backgroundMinutes': backgroundMinutes,
        }));
    await _secure.write(key: 'tg_token', value: tgToken.trim());
    await _secure.write(key: 'wa_key', value: waKey.trim());
  }

  bool get anyExternal => telegram || whatsapp || sms;
}

class Channels {
  static final _notif = FlutterLocalNotificationsPlugin();
  static bool _ready = false;

  static Future<void> initLocal() async {
    if (_ready) return;
    await _notif.initialize(
        settings: const InitializationSettings(android: AndroidInitializationSettings('ic_stat_brvm')));
    _ready = true;
  }

  /// Android 13+ : demande l'autorisation d'afficher des notifications.
  static Future<bool> requestLocalPermission() async {
    await initLocal();
    final a = _notif.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    return await a?.requestNotificationsPermission() ?? true;
  }

  /// Notifications autorisées par l'utilisateur (Android 13+) ?
  static Future<bool> localAllowed() async {
    await initLocal();
    final a = _notif.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    return await a?.areNotificationsEnabled() ?? true;
  }

  static Future<void> local(int id, String title, String body, {String channel = 'alertes'}) async {
    await initLocal();
    final names = {
      'alertes': ('Alertes de cours', 'Prix cibles, fortes variations, wishlist'),
      'marche': ('Vie du marché', 'OPV, détachements, communiqués'),
      'videos': ('Vidéos', 'Nouvelles vidéos des chaînes suivies'),
      'resume': ('Résumé de séance', 'Résumé de clôture'),
    };
    final n = names[channel] ?? names['alertes']!;
    await _notif.show(
      id: id,
      title: title,
      body: body,
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(channel, n.$1,
            channelDescription: n.$2,
            importance: channel == 'alertes' ? Importance.high : Importance.defaultImportance,
            priority: channel == 'alertes' ? Priority.high : Priority.defaultPriority,
            icon: 'ic_stat_brvm',
            color: const Color(0xFF0B6E4F),
            styleInformation: BigTextStyleInformation(body)),
      ),
    );
  }

  // ----------------------------------------------------------------- Telegram
  static Future<void> telegram(String token, String chatId, String text) async {
    final r = await http
        .post(Uri.parse('https://api.telegram.org/bot${token.trim()}/sendMessage'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({'chat_id': chatId.trim(), 'text': text, 'disable_web_page_preview': true}))
        .timeout(const Duration(seconds: 20));
    final j = jsonDecode(r.body);
    if (j['ok'] != true) throw Exception('Telegram : ${j['description'] ?? 'HTTP ${r.statusCode}'}');
  }

  /// Après avoir écrit /start à son bot : retrouve l'identifiant de la conversation.
  static Future<(String, String)> telegramFindChat(String token) async {
    final r = await http
        .get(Uri.parse('https://api.telegram.org/bot${token.trim()}/getUpdates'))
        .timeout(const Duration(seconds: 20));
    final j = jsonDecode(r.body);
    if (j['ok'] != true) throw Exception('Telegram : ${j['description'] ?? 'jeton invalide'}');
    for (final u in (j['result'] as List).reversed) {
      final chat = (u['message'] ?? u['channel_post'] ?? u['my_chat_member'])?['chat'];
      if (chat != null) {
        final name = chat['title'] ?? [chat['first_name'], chat['last_name']].whereType<String>().join(' ');
        return ('${chat['id']}', '$name');
      }
    }
    throw Exception('Aucun message reçu : ouvre ton bot dans Telegram, envoie /start, puis réessaie.');
  }

  // ------------------------------------------------------- WhatsApp CallMeBot
  /// Service gratuit pour s'envoyer des messages à soi-même : on obtient une clé
  /// en envoyant « I allow callmebot to send me messages » au numéro CallMeBot.
  static Future<void> whatsapp(String phone, String apikey, String text) async {
    final ph = phone.replaceAll(RegExp(r'[^\d+]'), '');
    final u = Uri.https('api.callmebot.com', '/whatsapp.php', {'phone': ph, 'text': text, 'apikey': apikey.trim()});
    final r = await http.get(u).timeout(const Duration(seconds: 30));
    final b = r.body.toLowerCase();
    if (r.statusCode != 200 || b.contains('error') || b.contains('invalid') || b.contains('not authorized')) {
      final msg = r.body.replaceAll(RegExp(r'<[^>]+>'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
      throw Exception('WhatsApp : ${msg.isEmpty ? 'HTTP ${r.statusCode}' : msg.substring(0, msg.length.clamp(0, 160))}');
    }
  }

  // ---------------------------------------------------------------------- SMS
  static Future<void> sms(String to, String text) async {
    if (!await BrvmSms.canSend()) throw Exception('SMS : permission refusée ou téléphone sans carte SIM');
    // un SMS = 160 caractères : on coupe pour éviter 4-5 SMS facturés
    await BrvmSms.send(to.trim(), text.length > 300 ? '${text.substring(0, 297)}…' : text);
  }
}
