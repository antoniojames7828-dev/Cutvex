import 'dart:convert';
import 'dart:ui' show Rect;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'project.dart' as p;

class MediaInfo {
  final String uri, type, name;
  final int durationUs, width, height;
  final bool hasAudio;
  MediaInfo(this.uri, Map<dynamic, dynamic> m)
      : type = m['type'] as String,
        name = m['name'] as String,
        durationUs = m['durationUs'] as int,
        width = m['width'] as int,
        height = m['height'] as int,
        hasAudio = m['hasAudio'] as bool;
}

class GalleryItem {
  final String uri, name;
  final int durationMs;
  final bool video;
  const GalleryItem(this.uri, this.name, this.durationMs, this.video);
}

/// The language a text is written in, as far as short, frequent words tell. The user can choose another one.
String guessLanguage(String text) {
  for (final (code, letters) in const [('ja', r'[\u3040-\u30ff]'), ('ko', r'[\uac00-\ud7af]'), ('zh', r'[\u4e00-\u9fff]'), ('ru', r'[\u0400-\u04ff]'), ('ar', r'[\u0600-\u06ff]'), ('hi', r'[\u0900-\u097f]')]) {
    if (RegExp(letters).hasMatch(text)) return code;
  }
  final said = text.toLowerCase().split(RegExp(r"[^\p{L}]+", unicode: true));
  var best = 'en', most = 0;
  for (final MapEntry(:key, :value) in const {
    'en': 'the and of to is in you your it that for with this are on have be my we',
    'it': 'il lo la gli di che è e per un una non con sono del della ti più tuo tua',
    'de': 'der die das und ist nicht ein eine zu den mit für auf ich du wir dein sie im',
    'es': 'el los las y que es en un una por con para no del tu más su está como',
    'fr': 'le les et est un une des pour dans que vous pas avec sur ce votre du je au',
    'pt': 'o os e que um uma não com para do da em você seu mais é ao no na',
    'nl': 'de het een en van is niet je dat op met voor zijn ik ook maar te aan',
    'pl': 'i w nie na się jest to że z do jak ale co po dla twój',
    'tr': 've bir bu için ile çok da de ne gibi daha en senin var',
  }.entries) {
    final words = value.split(' ').toSet(), n = said.where(words.contains).length;
    if (n > most) (best, most) = (key, n);
  }
  return best;
}

/// Android gallery picker, media information and thumbnails.
/// The words of [text] with their time, from what the voice of the phone reports: from letter, to letter, time.
/// Some voices report nothing, or places outside the text; then the words are spread evenly over [longUs].
List<({String text, int startUs, int endUs})> spokenWords(String text, List<int> marks, int longUs) {
  final good = [
    for (var k = 0; k + 2 < marks.length; k += 3)
      if (marks[k] >= 0 && marks[k] < marks[k + 1] && marks[k + 1] <= text.length && marks[k + 2] >= 0 && marks[k + 2] < longUs)
        (text: text.substring(marks[k], marks[k + 1]), startUs: marks[k + 2])
  ];
  if (good.length * 3 == marks.length && good.isNotEmpty) {
    return [
      for (final (i, w) in good.indexed) (text: w.text, startUs: w.startUs, endUs: i + 1 < good.length ? good[i + 1].startUs : (w.startUs + 450000).clamp(w.startUs, longUs))
    ];
  }
  final parts = text.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  if (parts.isEmpty || longUs <= 0) return const [];
  final each = (longUs ~/ parts.length).clamp(1, 450000);
  return [for (final (i, w) in parts.indexed) (text: w, startUs: i * each, endUs: (i + 1) * each)];
}

class Media {
  static const _channel = MethodChannel('cutvex/media');

  /// Opens the phone's gallery. Empty when nothing was chosen.
  static Future<List<String>> pick() async =>
      (await _channel.invokeListMethod<String>('pick')) ?? const [];

  /// "full", "partial" (only files the user ticked) or "none". With [ask] Android shows its question.
  static Future<String> galleryAccess({bool ask = false}) async =>
      (await _channel.invokeMethod<String>('galleryAccess', {'ask': ask})) ?? 'none';

  /// Opens a page in the phone's browser.
  static Future<void> openLink(String url) => _channel.invokeMethod('openLink', {'url': url});

  /// The size of a file and a name made from its content.
  static Future<({int bytes, String name})> describe(String uri) async {
    final m = (await _channel.invokeMapMethod<String, dynamic>('describe', {'uri': uri}))!;
    return (bytes: m['bytes'] as int, name: m['name'] as String);
  }

  static Future<Uint8List> readPart(String uri, int at, int length) async => (await _channel.invokeMethod<Uint8List>('readPart', {'uri': uri, 'at': at, 'length': length}))!;

  static Future<String> fingerprint(String text) async => (await _channel.invokeMethod<String>('fingerprint', {'text': text}))!;

  /// The link with which the browser came back to the app, once.
  static Future<String?> takeLink() => _channel.invokeMethod<String>('takeLink');

  static Future<void> appSettings() => _channel.invokeMethod('appSettings');

  /// Newest first. Kind is video or image.
  static Future<List<GalleryItem>> gallery(String kind, int offset, int limit) async => [
        for (final m in (await _channel.invokeListMethod<Map<dynamic, dynamic>>(
                'gallery', {'kind': kind, 'offset': offset, 'limit': limit})) ??
            const <Map<dynamic, dynamic>>[])
          GalleryItem(m['uri'] as String, m['name'] as String, m['durationMs'] as int, kind == 'video')
      ];

  static Future<Uint8List?> galleryThumb(String uri, int side) =>
      _channel.invokeMethod<Uint8List>('galleryThumb', {'uri': uri, 'side': side});

  /// Draws every style between two pictures: [frames] steps side by side in one file each.
  static Future<void> transitionPreviews(List<String> types, String a, String b, List<String> paths, int frames, int side) =>
      _channel.invokeMethod('transitionPreviews', {'types': types, 'a': a, 'b': b, 'paths': paths, 'frames': frames, 'side': side});

  /// The same for filters or effects (kind is filter or effect) on one picture.
  static Future<void> lookPreviews(String kind, List<String> ids, String picture, List<String> paths, int frames, int side) => _channel
      .invokeMethod('lookPreviews', {'kind': kind, 'ids': ids, 'picture': picture, 'paths': paths, 'frames': frames, 'side': side});

  /// Speech in a project becomes words with times, on the phone itself. Null when it was stopped.
  static Future<String?> captions(Map<String, String> choices, String language, ValueChanged<double> onProgress) {
    _channel.setMethodCallHandler((c) async {
      if (c.method == 'captionProgress') onProgress(c.arguments as double);
    });
    return _channel.invokeMethod<String>('captions', {'choices': [for (final e in choices.entries) {'name': e.key, 'json': e.value}], 'language': language});
  }

  /// Draws moving previews of caption styles with the code that draws the video.
  static Future<void> captionPreviews(List<Map<String, Object?>> styles, String says, List<String> paths, int frames, int width, int height) => _channel.invokeMethod(
      'captionPreviews', {'styles': [for (final s in styles) jsonEncode(s)], 'says': says, 'paths': paths, 'frames': frames, 'width': width, 'height': height});

  /// Where the letters of a text really are: left, top, right, bottom in parts of the shorter side of the video, from its own point.
  /// A long caption is seen in groups: one for each, with the moment it begins.
  static Future<List<(int, Rect)>?> textBox(String text, String style, double aspect) async {
    final r = await _channel.invokeMethod<dynamic>('textBox', {'text': text, 'style': style, 'aspect': aspect});
    if (r is! List || r.isEmpty || r.length % 5 != 0) return null;
    final n = [for (final v in r) (v as num).toDouble()];
    return [for (var i = 0; i < n.length; i += 5) (n[i].round(), Rect.fromLTRB(n[i + 1], n[i + 2], n[i + 3], n[i + 4]))];
  }

  static Future<void> stopCaptions() => _channel.invokeMethod('stopCaptions');

  static Future<MediaInfo> probe(String uri) async =>
      MediaInfo(uri, (await _channel.invokeMapMethod<dynamic, dynamic>('probe', {'uri': uri}))!);

  static Future<void> thumbnails(String uri, List<int> timesUs, List<String> paths, int height) =>
      _channel.invokeMethod('thumbnails',
          {'uri': uri, 'timesUs': timesUs, 'paths': paths, 'height': height});

  /// Loudness from 0 to 255, [perSecond] values for every second of the file.
  static Future<Uint8List> peaks(String uri, int perSecond) async =>
      (await _channel.invokeMethod<Uint8List>('peaks', {'uri': uri, 'perSecond': perSecond})) ?? Uint8List(0);

  static Future<List<dynamic>> faces(p.Clip c) async => jsonDecode((await _channel.invokeMethod<String>(
      'faces', {'uri': c.source, 'image': c.isImage, 'fromUs': c.inUs, 'toUs': c.outUs}))!) as List<dynamic>;

  /// Where one standing person is, for the shape sliders.
  static Future<List<dynamic>> body(p.Clip c) async => jsonDecode((await _channel.invokeMethod<String>(
      'body', {'uri': c.source, 'image': c.isImage, 'fromUs': c.inUs, 'toUs': c.outUs}))!) as List<dynamic>;

  /// Flat list of time, x, y, size and turn.
  static Future<List<double>> track(p.Clip c, int fromUs, int toUs, double x, double y, double size) async =>
      (await _channel.invokeListMethod<double>(
          'track', {'uri': c.source, 'fromUs': fromUs, 'toUs': toUs, 'x': x, 'y': y, 'size': size}))!;

  /// Flat list of time, x, y and tilt.
  static Future<List<double>> steady(p.Clip c) async =>
      (await _channel.invokeListMethod<double>('steady', {'uri': c.source, 'fromUs': c.inUs, 'toUs': c.outUs}))!;

  /// Time and brightness of every frame.
  static Future<List<double>> brightness(p.Clip c) async =>
      (await _channel.invokeListMethod<double>('brightness', {'uri': c.source, 'fromUs': c.inUs, 'toUs': c.outUs}))!;

  /// Average red, green, blue, contrast and colourfulness.
  static Future<List<double>> colors(p.Clip c) async => (await _channel.invokeListMethod<double>('colors', {
        'uri': c.source, 'image': c.isImage,
        'timesUs': c.isImage ? [0] : [for (var i = 1; i < 6; i++) c.inUs + (c.outUs - c.inUs) * i ~/ 6],
      }))!;

  /// Mode is noise, vocals, music or speech. Returns the new file.
  static Future<String> clean(String uri, String path, String mode) async =>
      (await _channel.invokeMethod<String>('clean', {'uri': uri, 'path': path, 'mode': mode}))!;

  /// The phone's own voice. Returns start letter, end letter and time of every word.
  static Future<List<int>> speak(String text, String path, String language, double rate, double pitch) async =>
      (await _channel.invokeListMethod<int>(
          'speak', {'text': text, 'path': path, 'language': language, 'rate': rate, 'pitch': pitch}))!;

  static Future<List<String>> translate(List<String> texts, String from, String to) async =>
      (await _channel.invokeListMethod<String>('translate', {'texts': texts, 'from': from, 'to': to}))!;

  /// How loud the part of a sound that a clip uses is, in decibels; -100 for silence.
  static Future<double> loudness(String uri, int fromUs, int toUs) async =>
      (await _channel.invokeMethod<double>('loudness', {'uri': uri, 'fromUs': fromUs, 'toUs': toUs})) ?? -100;

  static Future<List<double>> beats(String uri) async =>
      (await _channel.invokeListMethod<double>('beats', {'uri': uri})) ?? const [];

  /// Lets the user choose a file and returns a copy of it, or null.
  static Future<({String name, String path})?> openDocument(List<String> mimes) async {
    final m = await _channel.invokeMapMethod<String, String>('openDocument', {'mimes': mimes});
    return m == null ? null : (name: m['name']!, path: m['path']!);
  }

  static Future<bool> saveDocument(String name, String mime, String path) async =>
      (await _channel.invokeMethod<bool>('saveDocument', {'name': name, 'mime': mime, 'path': path})) ?? false;

  /// False when the microphone permission was refused.
  static Future<bool> record(String path, ValueChanged<double> onLevel) async {
    _channel.setMethodCallHandler((c) async {
      if (c.method == 'level') onLevel(c.arguments as double);
    });
    return (await _channel.invokeMethod<bool>('record', {'path': path})) ?? false;
  }

  static Future<String?> stopRecording() => _channel.invokeMethod<String>('stopRecording');

  /// Largest video this phone can encode (short side) and whether it can make HEVC.
  static Future<({int shortSide, bool hevc})> capabilities() async {
    final m = await _channel.invokeMapMethod<String, dynamic>('capabilities');
    return (shortSide: m?['maxShortSide'] as int? ?? 0, hevc: m?['hevc'] as bool? ?? false);
  }

  /// Moves a finished file into the gallery and returns its address there.
  static Future<String> publish(String path, String mime) async =>
      (await _channel.invokeMethod<String>('publish', {'path': path, 'mime': mime}))!;

  static Future<void> share(String uri, String mime) => _channel.invokeMethod('share', {'uri': uri, 'mime': mime});

  /// Several moments of a project side by side in one file.
  static Future<void> filmstrip(String json, List<int> timesUs, int width, int height, String path) =>
      _channel.invokeMethod('filmstrip', {'json': json, 'timesUs': timesUs, 'width': width, 'height': height, 'path': path});

  static Future<void> still(String json, int posUs, int width, int height, String path) =>
      _channel.invokeMethod('still', {'json': json, 'posUs': posUs, 'width': width, 'height': height, 'path': path});
}
