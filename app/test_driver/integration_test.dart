// Driver de flutter drive : enregistre les captures de la visite guidée.
import 'dart:convert';
import 'dart:io';

import 'package:integration_test/integration_test_driver_extended.dart';

Future<void> main() async {
  final dir = Directory(Platform.environment['TOUR_DIR'] ?? 'build/tour')..createSync(recursive: true);
  await integrationDriver(
    onScreenshot: (name, bytes, [args]) async {
      File('${dir.path}/$name.png').writeAsBytesSync(bytes);
      return true;
    },
    responseDataCallback: (data) async {
      File('${dir.path}/report.json').writeAsStringSync(const JsonEncoder.withIndent('  ').convert(data));
    },
  );
}
