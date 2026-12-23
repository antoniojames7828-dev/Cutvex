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

  /// Short side of the largest video this phone can encode (720, 750 or 1080).
  static Future<int> maxShortSide() async =>
      (await _channel.invokeMapMethod<String, dynamic>('capabilities'))?['maxShortSide'] as int? ?? 0;
}
