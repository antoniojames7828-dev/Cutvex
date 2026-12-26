import 'dart:async';
import 'dart:convert';
import 'dart:io';

part 'models.g.dart';

/// Talks to the user's own Cutvex server (see backend/). Messages are safe to show.
class ServerException implements Exception {
  final String message;
  const ServerException(this.message);
  @override
  String toString() => message;
}

class StudioServer {
  final String address, password;

  /// A random name of this phone, so that the server can share the free allowance fairly.
  final String device;
  const StudioServer(this.address, this.password, [this.device = 'unknown']);

  bool get isSet => address.isNotEmpty && password.isNotEmpty;

  /// Stands in for the network in tests.
  static Future<Map<String, dynamic>> Function(String method, String path, Object? json)? stand;

  Future<Map<String, dynamic>> _send(String method, String path, {Object? json, File? file, Map<String, String> form = const {}}) async {
    if (stand != null) return stand!(method, path, json);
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
      q.headers.set('x-device', device);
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

  /// The models of the server, with what they cost and what is still missing.
  Future<List<AiModel>> status() async => [
        for (final m in (await _send('GET', 'status'))['models'] as List? ?? const [])
          AiModel.fromJson((m as Map).cast<String, dynamic>())
      ];

  /// Asks every model that has a key for one word.
  Future<List<ModelCheck>> test() async => [
        for (final m in (await _send('POST', 'test'))['results'] as List) ModelCheck.fromJson((m as Map).cast<String, dynamic>())
      ];

  /// Which model answered, and why it was not the first choice.
  static String _by(Map<String, dynamic> r) {
    final u = r['used'] as Map?;
    if (u == null) return '';
    final instead = u['instead'] as String?;
    return 'Answered by ${u['name']} (${u['company']})${instead == null ? '' : ', because $instead'}';
  }

  /// [talk] holds role (user or assistant) and text, oldest first.
  Future<({List<Map<String, dynamic>> commands, String message, String by})> agent(
      List<Map<String, String>> talk, Map<String, dynamic> project, List<dynamic> tools, String model) async {
    final r = await _send('POST', 'agent', json: {'messages': talk, 'project': project, 'tools': tools, 'model': model});
    return (commands: (r['commands'] as List).cast<Map<String, dynamic>>(), message: r['message'] as String, by: _by(r));
  }

  Future<String> script(String topic, int seconds, String model) async =>
      (await _send('POST', 'script', json: {'topic': topic, 'seconds': seconds, 'model': model}))['text'] as String;

  Future<Map<String, dynamic>> storyboard(String idea, int seconds, String ratio, String model) =>
      _send('POST', 'storyboard', json: {'idea': idea, 'seconds': seconds, 'ratio': ratio, 'model': model});

  /// An https address, or the picture itself as a data address.
  Future<String> image(String prompt, String ratio, String model) async =>
      (await _send('POST', 'image', json: {'prompt': prompt, 'ratio': ratio, 'model': model}))['url'] as String;

  /// Starts a video. It costs money from here on, so the number of the job must be kept.
  Future<String> startVideo(String prompt, String ratio, {int seconds = 5, String model = '', String? character, File? photo}) async =>
      (await _send('POST', 'video', json: {
        'prompt': prompt, 'ratio': ratio, 'seconds': seconds, 'model': model,
        if (character != null) 'character': character,
        if (photo != null) 'image': 'data:image/jpeg;base64,${base64Encode(await photo.readAsBytes())}',
      }))['id'] as String;

  /// Waits for a video that was started; this takes minutes.
  Future<String> finished(String job, {bool Function()? stopped}) async {
    var lost = 0;
    for (var i = 0; i < 240; i++) {
      await Future<void>.delayed(pause);
      if (stopped?.call() ?? false) throw const ServerException('Stopped.');
      try {
        final r = await _send('GET', 'video/$job');
        lost = 0;
        if (r['ready'] == true) return r['url'] as String;
      } on ServerException {
        // A tunnel or a lift: the video is being made all the same.
        if (++lost > 4) rethrow;
      }
    }
    throw const ServerException('The video took too long.');
  }

  static Duration pause = const Duration(seconds: 5);

  static Future<void> download(String url, File to) async {
    if (url.startsWith('data:image/')) {
      to.writeAsBytesSync(base64Decode(url.substring(url.indexOf(',') + 1)));
      return;
    }
    if (stand != null) {
      to.writeAsBytesSync(const [0]);
      return;
    }
    final uri = Uri.parse(url);
    if (uri.scheme != 'https' && uri.host != '10.0.2.2') throw const ServerException('The result has an unsafe address.');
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

/// What the connection test found out about one model.
class ModelCheck {
  final String name, company, problem;
  final bool works;
  final List<String> missing;
  final int ms;
  ModelCheck.fromJson(Map<String, dynamic> m)
      : name = m['name'] as String,
        company = m['company'] as String,
        problem = m['problem'] as String? ?? '',
        works = m['works'] == true,
        missing = (m['missing'] as List).cast<String>(),
        ms = m['ms'] as int? ?? 0;
}

/// One AI model the server can use. Free ones have a free allowance at their company; see backend/models.json.
class AiModel {
  final String id, kind, name, company, unit, note;
  final bool free, still, character, ready;

  /// Shown with a lock. The server refuses it as well.
  final bool locked;

  /// Why it takes a rest, for example because today's free limit is used up.
  final String? resting;

  /// Null when the price is not known yet.
  final double? usd;
  final List<String> missing;
  const AiModel(this.id, this.kind, this.free, this.name, this.company, this.unit, this.usd, this.note,
      {this.still = false, this.character = false, this.ready = false, this.locked = false, this.resting, this.missing = const []});

  AiModel.fromJson(Map<String, dynamic> m)
      : id = m['id'] as String,
        kind = m['kind'] as String,
        free = m['tier'] == 'free',
        name = m['name'] as String,
        company = m['company'] as String,
        unit = m['unit'] as String,
        usd = (m['usd'] as num?)?.toDouble(),
        note = m['note'] as String,
        still = m['still'] == true,
        character = m['character'] == true,
        ready = m['ready'] == true && m['locked'] != true,
        locked = m['locked'] == true,
        resting = (m['resting'] as Map?)?['why'] as String?,
        missing = (m['missing'] as List).cast<String>();

  String get price {
    final p = usd;
    if (free) return 'Free';
    if (p == null) return 'price follows';
    return 'about \$${p.toStringAsFixed((p * 100 - (p * 100).round()).abs() > .01 ? 3 : 2)} a $unit';
  }
}
