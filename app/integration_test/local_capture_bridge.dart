// Opt-in, emulator-local transport for genuine integration-test screenshots.
// Never imported by lib/main.dart; no user data or provider keys are sent.
import 'dart:convert';
import 'dart:io';

class LocalCaptureBridge {
  static const endpoint = String.fromEnvironment('CAPTURE_ENDPOINT');
  String? _run;
  bool get enabled => endpoint.isNotEmpty;

  Future<String> _request(String path, {List<int>? body, String type = 'application/json'}) async {
    final base = Uri.parse(endpoint);
    if (base.scheme != 'http' || base.host != '10.0.2.2' || base.path.isNotEmpty) {
      throw StateError('Capture endpoint must be the emulator-local host alias.');
    }
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    try {
      final request = body == null
          ? await client.getUrl(base.replace(path: path))
          : await client.postUrl(base.replace(path: path));
      if (_run != null) request.headers.set('X-Tour-Run', _run!);
      if (body != null) {
        request.headers.set(HttpHeaders.contentTypeHeader, type);
        request.contentLength = body.length;
        request.add(body);
      }
      final response = await request.close().timeout(const Duration(seconds: 30));
      final text = await utf8.decoder.bind(response).join();
      if (response.statusCode != HttpStatus.ok) {
        throw StateError('Local capture receiver rejected $path (${response.statusCode}).');
      }
      return text;
    } finally {
      client.close(force: true);
    }
  }

  Future<void> start() async {
    if (!enabled) return;
    final data = jsonDecode(await _request('/config')) as Map<String, dynamic>;
    _run = data['run'] as String;
  }

  Future<void> screenshot(String name, List<int> bytes) async {
    if (!enabled) return;
    await _request('/shot/$name', body: bytes, type: 'image/png');
  }

  Future<void> finish(Map<String, Object?> report) async {
    if (!enabled) return;
    await _request('/report', body: utf8.encode(jsonEncode(report)));
  }
}
