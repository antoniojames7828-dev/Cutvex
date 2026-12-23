/// Read-only views of the engine's project JSON.
class Clip {
  final String id, type, source;
  final int startUs, durationUs, inUs, outUs, sourceDurationUs, width, height;
  final bool hasAudio;

  Clip.fromJson(Map<String, dynamic> j)
      : id = j['id'] as String,
        type = j['type'] as String,
        source = j['source'] as String,
        startUs = j['startUs'] as int,
        durationUs = j['durationUs'] as int,
        inUs = j['sourceInUs'] as int,
        outUs = j['sourceOutUs'] as int,
        sourceDurationUs = j['sourceDurationUs'] as int,
        width = j['width'] as int,
        height = j['height'] as int,
        hasAudio = j['hasAudio'] as bool && !(j['muted'] as bool);

  bool get isImage => type == 'image';
  int get endUs => startUs + durationUs;
  double get aspect => width / height;

  /// [uri] replaces the original file, used for the phone-sized copy of a photo.
  Map<String, Object?> toPlayer({String? uri}) => {
        'id': id, 'type': type, 'uri': uri ?? source, 'inUs': inUs, 'outUs': outUs,
        'durationUs': durationUs, 'audio': hasAudio,
        'mime': isImage ? 'image/jpeg' : null,
      };
}

class Project {
  final String name, ratio;
  final int fps, durationUs, playheadUs;
  final List<Clip> clips;

  Project.fromJson(Map<String, dynamic> j)
      : name = j['name'] as String,
        ratio = j['ratio'] as String,
        fps = j['fps'] as int,
        durationUs = j['durationUs'] as int,
        playheadUs = j['playheadUs'] as int,
        clips = [
          for (final c in (j['tracks'] as List).first['clips'] as List)
            Clip.fromJson(c as Map<String, dynamic>)
        ];

  double get aspect {
    final p = ratio.split(':');
    return double.parse(p[0]) / double.parse(p[1]);
  }

  int indexAt(int us) {
    for (var i = clips.length - 1; i > 0; i--) {
      if (us >= clips[i].startUs) return i;
    }
    return 0;
  }
}

/// The canvas preset closest to the shape of the first photo or video.
String closestRatio(int width, int height) {
  const presets = {'9:16': 9 / 16, '4:5': 0.8, '1:1': 1.0, '16:9': 16 / 9, '2.35:1': 2.35};
  final a = width / height;
  double off(double r) => a > r ? a / r : r / a;
  return presets.entries.reduce((x, y) => off(y.value) < off(x.value) ? y : x).key;
}

String clock(int us, {bool tenths = false}) {
  final s = us ~/ 1000000;
  final base = '${(s ~/ 60).toString().padLeft(2, '0')}:${(s % 60).toString().padLeft(2, '0')}';
  return tenths ? '$base.${us ~/ 100000 % 10}' : base;
}

String fileSize(int bytes) => bytes >= 1e9
    ? '${(bytes / 1e9).toStringAsFixed(1)} GB'
    : '${(bytes / 1e6).toStringAsFixed(bytes >= 1e7 ? 0 : 1)} MB';
