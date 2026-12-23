import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// Talks to the user's own Cutvex server (see backend/). Messages are safe to show.
class ServerException implements Exception {
  final String message;
  const ServerException(this.message);
  @override
  String toString() => message;
}

class StudioServer {
  final String address, password;
  const StudioServer(this.address, this.password);

  bool get isSet => address.isNotEmpty && password.isNotEmpty;

  Future<Map<String, dynamic>> _send(String method, String path, {Object? json, File? file, Map<String, String> form = const {}}) async {
    final uri = Uri.tryParse('$address/v1/$path');
    if (uri == null || !uri.hasScheme) throw const ServerException('The server address is not valid.');
    // Anything else would send the password readable over the internet.
    if (uri.scheme != 'https' && uri.host != 'localhost' && uri.host != '10.0.2.2' && uri.host != '127.0.0.1') {
      throw const ServerException('The server address must start with https://');
    }
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    try {
      final q = await client.openUrl(method, uri);
      q.headers.set('authorization', 'Bearer $password');
      if (file != null) {
        const line = 'cutvex-form-7d1f';
        q.headers.set('content-type', 'multipart/form-data; boundary=$line');
        for (final e in form.entries) {
          q.write('--$line\r\nContent-Disposition: form-data; name="${e.key}"\r\n\r\n${e.value}\r\n');
        }
        q.write('--$line\r\nContent-Disposition: form-data; name="file"; filename="sound.wav"\r\nContent-Type: audio/wav\r\n\r\n');
        await q.addStream(file.openRead());
        q.write('\r\n--$line--\r\n');
      } else if (json != null) {
        q.headers.contentType = ContentType.json;
        q.add(utf8.encode(jsonEncode(json)));
      }
      final r = await q.close().timeout(const Duration(minutes: 3));
      final text = await r.transform(utf8.decoder).join();
      Map<String, dynamic> body;
      try {
        body = jsonDecode(text) as Map<String, dynamic>;
      } catch (_) {
        throw ServerException('That address does not answer like a Cutvex server (${r.statusCode}).');
      }
      if (r.statusCode >= 400) {
        final d = body['detail'];
        throw ServerException(d is String ? d : 'The server refused the request (${r.statusCode}).');
      }
      return body;
    } on ServerException {
      rethrow;
    } on TimeoutException {
      throw const ServerException('The server took too long to answer.');
    } on IOException {
      throw const ServerException('The server cannot be reached. Check the address and your connection.');
    } finally {
      client.close(force: true);
    }
  }

  /// Tool name to the settings it still needs; empty when ready.
  Future<Map<String, List<String>>> status() async => {
        for (final e in (await _send('GET', 'status')).entries)
          e.key: ((e.value as Map)['missing'] as List).cast<String>()
      };

  Future<({List<Map<String, dynamic>> commands, String message})> agent(
      String wish, Map<String, dynamic> project, List<dynamic> tools) async {
    final r = await _send('POST', 'agent', json: {'instruction': wish, 'project': project, 'tools': tools});
    return (commands: (r['commands'] as List).cast<Map<String, dynamic>>(), message: r['message'] as String);
  }

  Future<String> script(String topic, int seconds) async =>
      (await _send('POST', 'script', json: {'topic': topic, 'seconds': seconds}))['text'] as String;

  Future<List<({String text, double start, double end})>> captions(File sound) async => [
        for (final w in (await _send('POST', 'captions', file: sound))['words'] as List)
          (text: ((w as Map)['text'] as String).trim(), start: (w['start'] as num).toDouble(), end: (w['end'] as num).toDouble())
      ];

  Future<String> image(String prompt, String ratio) async =>
      (await _send('POST', 'image', json: {'prompt': prompt, 'ratio': ratio}))['url'] as String;

  /// Waits for the finished video; this takes minutes.
  Future<String> video(String prompt, String ratio, {File? photo, bool Function()? stopped}) async {
    final id = (await _send('POST', 'video', json: {
      'prompt': prompt, 'ratio': ratio,
      if (photo != null) 'image': 'data:image/jpeg;base64,${base64Encode(await photo.readAsBytes())}',
    }))['id'] as String;
    for (var i = 0; i < 200; i++) {
      await Future<void>.delayed(const Duration(seconds: 5));
      if (stopped?.call() ?? false) throw const ServerException('Stopped.');
      final r = await _send('GET', 'video/$id');
      if (r['ready'] == true) return r['url'] as String;
    }
    throw const ServerException('The video took too long.');
  }

  static Future<void> download(String url, File to) async {
    final uri = Uri.parse(url);
    if (uri.scheme != 'https') throw const ServerException('The result has an unsafe address.');
    final client = HttpClient();
    try {
      final r = await (await client.getUrl(uri)).close();
      if (r.statusCode != 200) throw const ServerException('The result could not be downloaded.');
      await r.pipe(to.openWrite());
    } on IOException {
      throw const ServerException('The result could not be downloaded.');
    } finally {
      client.close();
    }
  }
}
