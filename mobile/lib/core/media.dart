import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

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

/// Android gallery picker, media information and thumbnails.
class Media {
  static const _channel = MethodChannel('cutvex/media');

  /// Opens the phone's gallery. Empty when nothing was chosen.
  static Future<List<String>> pick() async =>
      (await _channel.invokeListMethod<String>('pick')) ?? const [];

  static Future<MediaInfo> probe(String uri) async =>
      MediaInfo(uri, (await _channel.invokeMapMethod<dynamic, dynamic>('probe', {'uri': uri}))!);

  static Future<void> thumbnails(String uri, List<int> timesUs, List<String> paths, int height) =>
      _channel.invokeMethod('thumbnails',
          {'uri': uri, 'timesUs': timesUs, 'paths': paths, 'height': height});

  /// Loudness from 0 to 255, [perSecond] values for every second of the file.
  static Future<Uint8List> peaks(String uri, int perSecond) async =>
      (await _channel.invokeMethod<Uint8List>('peaks', {'uri': uri, 'perSecond': perSecond})) ?? Uint8List(0);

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

  /// Short side of the largest video this phone can encode (720, 750 or 1080).
  static Future<int> maxShortSide() async =>
      (await _channel.invokeMapMethod<String, dynamic>('capabilities'))?['maxShortSide'] as int? ?? 0;
}
