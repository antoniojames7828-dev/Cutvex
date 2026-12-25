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

  /// [talk] holds role (user or assistant) and text, oldest first.
  Future<({List<Map<String, dynamic>> commands, String message})> agent(
      List<Map<String, String>> talk, Map<String, dynamic> project, List<dynamic> tools, String model) async {
    final r = await _send('POST', 'agent', json: {'messages': talk, 'project': project, 'tools': tools, 'model': model});
    return (commands: (r['commands'] as List).cast<Map<String, dynamic>>(), message: r['message'] as String);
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

/// One AI model the server can use. Free ones have a free allowance at their company; see backend/models.py.
class AiModel {
  final String id, kind, name, company, unit, note;
  final bool free, still, character, ready;
  final double usd;
  final List<String> missing;
  const AiModel(this.id, this.kind, this.free, this.name, this.company, this.unit, this.usd, this.note,
      {this.still = false, this.character = false, this.ready = false, this.missing = const []});

  AiModel.fromJson(Map<String, dynamic> m)
      : id = m['id'] as String,
        kind = m['kind'] as String,
        free = m['tier'] == 'free',
        name = m['name'] as String,
        company = m['company'] as String,
        unit = m['unit'] as String,
        usd = (m['usd'] as num).toDouble(),
        note = m['note'] as String,
        still = m['still'] == true,
        character = m['character'] == true,
        ready = m['ready'] == true,
        missing = (m['missing'] as List).cast<String>();

  String get price => free ? 'Free' : unit == 'request' ? 'about 1 cent a request' : '\$${usd < .01 ? usd : usd.toStringAsFixed(2)} a $unit';
}

/// What can be chosen, shown before a server is connected. The server's own list takes its place.
const kModels = [
  AiModel('gemini-free', 'text', true, 'Gemini 3.8 Flash', 'Google', 'request', 0,
      'Free up to a daily limit set by Google. For your own use: Google asks for its paid tier once you give the app to other people in Europe.'),
  AiModel('openai', 'text', false, 'GPT-6 Luna', 'OpenAI', 'request', .01, 'Less than 1 cent for most requests.'),
  AiModel('cloudflare-free', 'image', true, 'FLUX.1 schnell', 'Cloudflare', 'picture', 0, 'Free for about 170 pictures a day. The pictures are square.'),
  AiModel('fal-flux', 'image', false, 'FLUX.1 schnell', 'fal', 'picture', .003, 'Pictures in the shape of your video.'),
  AiModel('moving-pictures', 'video', true, 'Moving pictures', 'Cloudflare + your phone', 'picture', 0,
      'AI pictures with a moving camera, not real video. No video company we checked has a free allowance for apps.', still: true),
  AiModel('fal-h3-turbo', 'video', false, 'MiniMax H3 Max Turbo', 'fal', 'second', .04,
      'Real video with sound, 768p. The character is only described in words and can look a little different in each clip.'),
  AiModel('fal-h3-character', 'video', false, 'MiniMax H3 Max Turbo, same character', 'fal', 'second', .08,
      'First makes one picture of the character and shows it to the model for every clip.', character: true),
  AiModel('fal-h3-animate', 'animate', false, 'MiniMax H3 Max Turbo', 'fal', 'second', .04, 'Brings a photo to life.'),
];
