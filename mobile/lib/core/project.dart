/// Read-only views of the engine's project JSON.
class Clip {
  final Map<String, dynamic> json;
  final int trackIndex;
  final String id, type, source, text;
  final int startUs, durationUs, inUs, outUs, sourceDurationUs, width, height;
  final double speed;
  final bool hasAudio, muted, reversed, frozen;
  final String? transition;
  final int transitionUs;
  final double transitionPower;

  Clip.fromJson(this.json, this.trackIndex)
      : id = json['id'] as String,
        type = json['type'] as String,
        source = json['source'] as String,
        text = json['text'] as String,
        startUs = json['startUs'] as int,
        durationUs = json['durationUs'] as int,
        inUs = json['sourceInUs'] as int,
        outUs = json['sourceOutUs'] as int,
        sourceDurationUs = json['sourceDurationUs'] as int,
        width = json['width'] as int,
        height = json['height'] as int,
        speed = (json['speed'] as num).toDouble(),
        hasAudio = json['hasAudio'] as bool,
        muted = json['muted'] as bool,
        reversed = json['reversed'] as bool,
        frozen = (json['freezeAtUs'] as int) >= 0,
        transition = (json['transition'] as Map?)?['type'] as String?,
        transitionUs = (json['transition'] as Map?)?['durationUs'] as int? ?? 0,
        transitionPower = ((json['transition'] as Map?)?['strength'] as num?)?.toDouble() ?? 1;

  Map<String, dynamic> get style => json['style'] as Map<String, dynamic>;
  Map<String, dynamic> get sound => json['sound'] as Map<String, dynamic>? ?? const {};
  List<int> get markers => ((json['markers'] as List?) ?? const []).cast<int>();
  List<dynamic> keyframes(String prop) => (json['keyframes'] as Map)[prop] as List? ?? const [];
  bool get isText => type == 'text';
  bool get isSticker => type == 'sticker';
  bool get isAudio => type == 'audio';
  bool get isDoodle => source.startsWith('doodle:');

  Map<String, dynamic> get look => json['look'] as Map<String, dynamic>? ?? const {};
  bool get isAdjust => type == 'adjust';
  /// Source time passed after [us] on the timeline, following the speed curve like the engine.
  double _along(int us) {
    final pts = [for (final q in json['curve'] as List) ((q as List)[0] as num, 1 / (q[1] as num))];
    double slow(double s) {
      if (s <= pts.first.$1) return pts.first.$2;
      for (var i = 0; i + 1 < pts.length; i++) {
        if (s < pts[i + 1].$1) return pts[i].$2 + (pts[i + 1].$2 - pts[i].$2) * (s - pts[i].$1) / (pts[i + 1].$1 - pts[i].$1);
      }
      return pts.last.$2;
    }

    final len = (outUs - inUs).toDouble(), step = len / 200;
    var time = 0.0, at = 0.0;
    while (at < len) {
      final t = step * slow(reversed ? outUs - at - step / 2 : inUs + at + step / 2);
      if (time + t >= us) return at + step * (us - time) / t;
      time += t;
      at += step;
    }
    return len;
  }

  bool get curved => (json['curve'] as List?)?.isNotEmpty ?? false;
  bool get animated => const ['x', 'y', 'scale', 'rotation', 'opacity'].any((k) => keyframes(k).isNotEmpty);

  /// Every moment with a keyframe of position, size, rotation or opacity.
  List<int> get keyframeTimes => {
        for (final n in const ['x', 'y', 'scale', 'rotation', 'opacity'])
          for (final f in keyframes(n)) (f as Map)['tUs'] as int
      }.toList()
        ..sort();

  /// Where a moment of the source appears, counted from the clip's start.
  int localUs(int sourceUs) {
    var lo = 0, hi = durationUs;
    while (hi - lo > 500) {
      final m = (lo + hi) ~/ 2;
      final before = sourceSecond(m) * 1e6 < sourceUs;
      if (before != reversed) lo = m; else hi = m;
    }
    return (lo + hi) ~/ 2;
  }

  /// Shape after cropping and turning.
  double get shownAspect {
    var a = aspect;
    final q = (look['crop'] as List?)?.map((v) => (v as num).toDouble()).toList();
    if (q != null) a *= (1 - q[0] - q[2]) / (1 - q[1] - q[3]);
    return ((look['turn'] as int? ?? 0) % 2) == 1 ? 1 / a : a;
  }

  /// A property at a moment of the clip, following its keyframes like the engine does.
  double valueAt(String name, int localUs) {
    final k = keyframes(name);
    if (k.isEmpty) return prop(name);
    double v(dynamic f) => ((f as Map)['v'] as num).toDouble();
    int t(dynamic f) => (f as Map)['tUs'] as int;
    if (localUs <= t(k.first)) return v(k.first);
    if (localUs >= t(k.last)) return v(k.last);
    final i = k.lastIndexWhere((f) => t(f) <= localUs);
    final x = (localUs - t(k[i])) / (t(k[i + 1]) - t(k[i]));
    return v(k[i]) + (v(k[i + 1]) - v(k[i])) * easeAt((k[i] as Map)['ease'] as String, x);
  }

  /// Beat markers as timeline positions.
  Iterable<int> get beats sync* {
    for (final m in markers) {
      if (m < inUs || m > outUs || frozen) continue;
      yield startUs + ((reversed ? outUs - m : m - inUs) / speed).round();
    }
  }

  bool get isImage => type == 'image';
  bool get isVideo => type == 'video';
  bool get onMain => trackIndex == 0;
  int get endUs => startUs + durationUs;
  double get aspect => height == 0 ? 1 : width / height;

  /// The seam to the next clip sits in the middle of the transition.
  int get seamUs => endUs - transitionUs ~/ 2;

  double prop(String name) =>
      ((json['props'] as Map)[name] as num?)?.toDouble() ??
      (name == 'scale' || name == 'maskSize' || name == 'opacity' || name == 'volume' ? 1 : 0);

  /// Second of the source file shown at [us] from the clip's start.
  double sourceSecond(int us) {
    if (frozen) return (json['freezeAtUs'] as int) / 1e6;
    if (!isVideo) return 0;
    final d = curved ? _along(us) : us * speed;
    return ((reversed ? outUs - d : inUs + d).clamp(inUs, outUs)) / 1e6;
  }
}

/// The same curves as in engine/src/model.cpp.
double easeAt(String e, double p) {
  double cube(double x) => x * x * x;
  switch (e) {
    case 'hold':
      return 0;
    case 'easeIn':
      return cube(p);
    case 'easeOut':
      return 1 - cube(1 - p);
    case 'easeInOut':
      return p < .5 ? 4 * cube(p) : 1 - cube(-2 * p + 2) / 2;
    case 'bounce':
      const n = 7.5625, d = 2.75;
      if (p < 1 / d) return n * p * p;
      if (p < 2 / d) return n * (p - 1.5 / d) * (p - 1.5 / d) + .75;
      if (p < 2.5 / d) return n * (p - 2.25 / d) * (p - 2.25 / d) + .9375;
      return n * (p - 2.625 / d) * (p - 2.625 / d) + .984375;
  }
  return p;
}

class Layer {
  final int index;
  final String kind;
  final List<Clip> clips;
  const Layer(this.index, this.kind, this.clips);

  bool free(int from, int to, {String? except}) =>
      !clips.any((c) => c.id != except && from < c.endUs && c.startUs < to);
}

class Project {
  final Map<String, dynamic> json;
  final String name, ratio;
  final int fps, durationUs, playheadUs;
  final List<Layer> layers;

  Project.fromJson(this.json)
      : name = json['name'] as String,
        ratio = json['ratio'] as String,
        fps = json['fps'] as int,
        durationUs = json['durationUs'] as int,
        playheadUs = json['playheadUs'] as int,
        layers = [
          for (final (i, t) in (json['tracks'] as List).indexed)
            Layer(i, (t as Map)['kind'] as String, [
              for (final c in t['clips'] as List) Clip.fromJson(c as Map<String, dynamic>, i)
            ])
        ];

  /// The main track.
  List<Clip> get clips => layers.first.clips;
  Iterable<Clip> get all => layers.expand((l) => l.clips);

  double get aspect => ratioOf(ratio);

  int indexAt(int us) {
    for (var i = clips.length - 1; i > 0; i--) {
      if (us >= clips[i].startUs) return i;
    }
    return 0;
  }

  /// The first layer of this kind with room, or a new one on top.
  int layerWithRoom(String kind, int from, int to, {String? except, int prefer = 0}) {
    if (prefer > 0 && layers[prefer].free(from, to, except: except)) return prefer;
    for (final l in layers.skip(1)) {
      if (l.kind == kind && l.free(from, to, except: except)) return l.index;
    }
    return layers.length;
  }
}

double ratioOf(String ratio) {
  final p = ratio.split(':');
  return double.parse(p[0]) / double.parse(p[1]);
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
