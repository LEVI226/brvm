import 'package:flutter/services.dart';

/// SMS natif Android (SmsManager). Fonctionne aussi depuis une tâche de fond.
class BrvmSms {
  static const _ch = MethodChannel('brvm_sms');

  /// true si le téléphone a une fonction téléphonie et la permission SEND_SMS.
  static Future<bool> canSend() async {
    try {
      return await _ch.invokeMethod<bool>('canSend') ?? false;
    } on MissingPluginException {
      return false;
    }
  }

  /// Envoie [text] à [to] ; renvoie le nombre de segments SMS utilisés.
  static Future<int> send(String to, String text) async =>
      await _ch.invokeMethod<int>('send', {'to': to, 'text': text}) ?? 0;
}
