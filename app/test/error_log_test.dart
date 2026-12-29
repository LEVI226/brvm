import 'package:brvm_decision/core/error_log.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('Journal : aucun contenu privé dans le texte ni sur disque', () async {
    SharedPreferences.setMockInitialValues({});
    final log = ErrorLog.instance;
    await log.record(const FormatException('SECRET_TEST'), StackTrace.fromString('SECRET_TEST'), context: 'SECRET_TEST');
    final p = await SharedPreferences.getInstance();
    expect(log.asText(), contains('FormatException'));
    expect(log.asText(), isNot(contains('SECRET_TEST')));
    expect(p.getString('error_log_v2'), contains('FormatException'));
    expect(p.getString('error_log_v2'), isNot(contains('SECRET_TEST')));
  });
}
