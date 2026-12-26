import 'dart:math' as math;

import 'package:flutter/services.dart';

import 'editor_controller.dart';
import 'media.dart';
import 'project.dart';

/// Ready styles for texts the AI Agent adds.
const kTextLooks = <String, Map<String, Object?>>{
  'clean': {'bold': true, 'shadow': .12, 'in': 'fade', 'out': 'fade'},
  'headline': {'font': 'asset:Anton', 'bold': false, 'stroke': .06, 'strokeColor': '#000000', 'in': 'pop'},
  'box': {'box': '#E6101418', 'radius': .3, 'in': 'slideUp', 'out': 'fade'},
  'elegant': {'font': 'asset:AbrilFatface', 'bold': false, 'shadow': .15, 'in': 'fade', 'out': 'fade', 'animSec': .9},
  'hand': {'font': 'asset:CaveatBrush', 'bold': false, 'shadow': .12, 'in': 'pop'},
  'neon': {'font': 'asset:Righteous', 'bold': false, 'color': '#7DF9FF', 'shadow': .35, 'shadowColor': '#00A2FF', 'loop': 'flash'},
  'typed': {'font': 'asset:SpecialElite', 'bold': false, 'in': 'type', 'animSec': 1.4},
};

/// A photo or video that fills a template.
class Footage {
  final String type, source;
  final int width, height;
  /// Length of the file, and the part of it that may be used.
  final double seconds, from, to;
  final bool hasAudio, muted;
  const Footage(this.type, this.source, this.width, this.height, {this.seconds = 0, this.from = 0, double to = 0, this.hasAudio = false, this.muted = false}) : to = to == 0 ? seconds : to;
  bool get video => type == 'video';
}

class _Scene {
  final double length;
  final int command;   // the number of its addClip
  String? transition;
  double overlap = 0, strength = 1;
  _Scene(this.length, this.command);
}

class _Item {
  final int z, scene;
  final double from;
  final double? seconds;
  final int? until;    // the last scene it stays for
  final String kind;
  final Map<String, Object?> clip, props;
  final Map<String, Object?> look;
  const _Item(this.z, this.scene, this.from, this.seconds, this.until, this.kind, this.clip, this.props, this.look);
}

/// Puts a template together: scenes follow each other on the main track, everything else lies above them.
/// Places and sizes are fractions of the canvas, with 0, 0 in the middle.
class TemplateKit {
  TemplateKit(this.ratio, this.media, this.words);
  final String ratio;
  final List<Footage> media;
  final List<String> words;
  final _commands = <Map<String, Object?>>[];
  final _scenes = <_Scene>[];
  final _items = <_Item>[];
  final _used = <String, double>{};

  double get canvas => ratioOf(ratio);
  String word(int i) => i < words.length ? words[i] : '';

  /// How many scenes to make: every file is seen, and the template is never too short.
  int count(int least) => math.max(least, media.length);
  int get last => _scenes.length - 1;

  int _add(String command, Map<String, Object?> params) {
    _commands.add({'command': command, 'params': params});
    return _commands.length - 1;
  }

  /// [pattern] is a shape drawn on it, behind the pictures.
  void background(Map<String, Object?> b, {String pattern = '', Map<String, Object?> style = const {}}) =>
      _add('setCanvas', {'ratio': ratio, 'background': {...b, if (pattern.isNotEmpty) 'pattern': {'name': pattern, ...style}}});

  /// Crop and size that fill a box of [w] x [h] with the picture.
  (List<double>?, double) _fit(Footage f, double w, double h) {
    final want = w * canvas / h, a = f.width / f.height;
    List<double>? crop;
    if (a > want * 1.005) {
      final cut = (1 - want / a) / 2;
      crop = [cut, 0, cut, 0];
    } else if (a < want * .995) {
      final cut = 1 - a / want;
      crop = [0, cut * .38, 0, cut * .62];   // heads are in the upper half
    }
    return (crop, w / (want >= canvas ? 1 : want / canvas));
  }

  /// The next part of a file, so that a video used twice shows two different moments.
  Map<String, Object?> _part(Footage f, double seconds, void Function(double) got) {
    final base = {'type': f.type, 'source': f.source, 'width': f.width, 'height': f.height};
    if (!f.video) {
      got(seconds);
      return {...base, 'durationSec': seconds};
    }
    final left = f.to - f.from;
    var at = _used[f.source] ?? 0;
    if (left - at < math.min(seconds, left) - .01) at = 0;
    final length = math.min(seconds, left - at);
    _used[f.source] = at + length;
    got(length);
    return {...base, 'sourceDurationSec': f.seconds, 'hasAudio': f.hasAudio, 'durationSec': length, '_in': f.from + at};
  }

  Footage pick(int i) => media[i % media.length];

  /// One picture or video on the main track.
  void scene(int file, double seconds,
      {double x = 0, double y = 0, double w = 1, double h = 1, double turn = 0, Map<String, Object?>? frame, String filter = '', double much = 1,
      String? effect, double mix = 1, double zoom = 0, double slide = 0, Map<String, Object?>? mask, Map<String, Object?> style = const {}, bool mute = false}) {
    final f = pick(file);
    var length = seconds;
    final clip = _part(f, seconds, (v) => length = v), start = clip.remove('_in') as double?;
    if (style.isNotEmpty) clip['style'] = style;
    // Added in full first and then trimmed, because a clip is added from the start of its file.
    final n = _add('addClip', {...clip, 'index': _scenes.length, if (start != null) 'durationSec': math.min(f.seconds, start + length)});
    if (start != null && start > 0) _add('trimClip', {'clipId': '\$$n.clipId', 'sourceInSec': start});
    final (crop, size) = _fit(f, w, h);
    _add('setClipProperties', {
      'clipId': '\$$n.clipId', 'x': x, 'y': y, 'scale': size, 'rotation': turn,
      if (filter.isNotEmpty) ...{'filter': filter, 'filterIntensity': much}, if (mute || f.muted) 'muted': true,
    });
    _look(n, crop, frame, effect, mix, mask);
    if (zoom != 0 || slide != 0) {
      for (final (t, k) in [(0.0, 0.0), (length, 1.0)]) {
        _add('setKeyframe', {
          'clipId': '\$$n.clipId', 'property': 'scale', 'clipTimeSec': t,
          'value': size * (zoom >= 0 ? 1 + zoom * k : 1 - zoom * (1 - k)) * (slide == 0 ? 1 : 1 + slide.abs() * 2),
        });
        if (slide != 0) _add('setKeyframe', {'clipId': '\$$n.clipId', 'property': 'x', 'clipTimeSec': t, 'value': x + slide * (k - .5) * 1.6});
      }
    }
    _scenes.add(_Scene(length, n));
  }

  void _look(int n, List<double>? crop, Map<String, Object?>? frame, String? effect, double mix, Map<String, Object?>? mask) {
    if (crop == null && frame == null && effect == null && mask == null) return;
    _add('setLook', {
      'clipId': '\$$n.clipId',
      'look': {if (crop != null) 'crop': crop, if (frame != null) 'frame': frame, if (effect != null) 'effect': {'id': effect, 'mix': mix}, if (mask != null) 'mask': mask},
    });
  }

  /// The way from the last scene to the next one.
  void cut(String transition, [double seconds = .5, double strength = 1]) => _scenes.last
    ..transition = transition
    ..overlap = seconds
    ..strength = strength;

  /// A text during a scene. Without [seconds] it stays until the scene [until] (or this one) ends.
  void text(int scene, String words, Map<String, Object?> style,
          {double at = 0, double? seconds, int? until, double x = 0, double y = 0, double turn = 0, double opacity = 1, int z = 5}) {
    if (words.isEmpty) return;
    _items.add(_Item(z, scene, at, seconds, until, 'text', {'type': 'text', 'text': words, 'style': style},
        {'x': x, 'y': y, if (turn != 0) 'rotation': turn, if (opacity != 1) 'opacity': opacity}, const {}));
  }

  /// A drawn shape in a box of [w] x [h]; see Drawn.shape for the names.
  void shape(int scene, String name, Map<String, Object?> style,
      {double at = 0, double? seconds, int? until, double x = 0, double y = 0, double w = 1, double h = 1, double turn = 0, double opacity = 1, String blend = 'normal', int z = 3}) {
    final width = (w * canvas * 1000).round(), height = (h * 1000).round();
    final a = width / height;
    _items.add(_Item(z, scene, at, seconds, until, 'overlay',
        {'type': 'sticker', 'source': 'shape:$name', 'width': math.max(1, width), 'height': math.max(1, height), 'style': style},
        {'x': x, 'y': y, 'scale': w / (a >= canvas ? 1 : a / canvas), if (turn != 0) 'rotation': turn, if (opacity != 1) 'opacity': opacity, if (blend != 'normal') 'blendMode': blend}, const {}));
  }

  void emoji(int scene, String e, {double at = 0, double? seconds, int? until, double x = 0, double y = 0, double size = .2, double turn = 0, Map<String, Object?> style = const {'in': 'pop'}, int z = 6}) =>
      _items.add(_Item(z, scene, at, seconds, until, 'overlay', {'type': 'sticker', 'source': 'emoji:$e', 'width': 512, 'height': 512, 'style': style},
          {'x': x, 'y': y, 'scale': size, if (turn != 0) 'rotation': turn}, const {}));

  /// A second picture above the scene.
  void over(int scene, int file, {double at = 0, double? seconds, int? until, double x = 0, double y = 0, double w = .5, double h = .5, double turn = 0,
      Map<String, Object?>? frame, String filter = '', double much = 1, Map<String, Object?>? mask, Map<String, Object?> style = const {}, int z = 2}) {
    final f = pick(file);
    final (crop, size) = _fit(f, w, h);
    _items.add(_Item(z, scene, at, seconds, until, 'overlay', {
      'type': f.type, 'source': f.source, 'width': f.width, 'height': f.height, if (f.video) ...{'sourceDurationSec': f.seconds, 'hasAudio': f.hasAudio}, if (style.isNotEmpty) 'style': style,
    }, {'x': x, 'y': y, 'scale': size, 'rotation': turn, if (f.video) 'muted': true, if (filter.isNotEmpty) ...{'filter': filter, 'filterIntensity': much}},
        {if (crop != null) 'crop': crop, if (frame != null) 'frame': frame, if (mask != null) 'mask': mask}));
  }

  /// A colour or effect over everything from one scene to another.
  void grade(int from, int until, {String filter = '', double much = 1, String? effect, double mix = 1, int z = 8}) =>
      _items.add(_Item(z, from, 0, null, until, 'overlay', const {'type': 'adjust'}, {if (filter.isNotEmpty) ...{'filter': filter, 'filterIntensity': much}},
          {if (effect != null) 'effect': {'id': effect, 'mix': mix}}));

  /// Every command, in order. New layers begin at [firstLayer].
  List<Map<String, Object?>> finish(int firstLayer) {
    final starts = <double>[];
    var now = 0.0;
    for (final (i, s) in _scenes.indexed) {
      starts.add(now);
      now += s.length;
      if (s.transition == null || i == last) continue;
      final room = math.min(s.length, _scenes[i + 1].length) / 2, t = math.min(s.overlap, room);
      if (t < .1) continue;
      _add('setTransition', {'clipId': '\$${s.command}.clipId', 'type': s.transition, 'durationSec': t, 'strength': s.strength});
      now -= t;
    }
    double end(int scene) => scene >= last ? now : starts[scene + 1] + (_scenes[scene].transition == null ? 0 : _scenes[scene].overlap / 2);
    final layers = <({String kind, int z, List<(double, double)> taken})>[];
    for (final it in [..._items]..sort((a, b) => a.z.compareTo(b.z))) {
      final from = math.min(starts[it.scene] + it.from, now - .3);
      var until = it.seconds == null ? end(it.until ?? it.scene) : from + it.seconds!;
      until = math.min(until, now) - .034;   // starts snap to whole frames
      if (until - from < .1) continue;
      final file = (it.clip['sourceDurationSec'] as double?) ?? 1e9, length = math.min(until - from, file);
      var n = layers.indexWhere((l) => l.kind == it.kind && l.z == it.z && !l.taken.any((t) => from < t.$2 + .07 && t.$1 < from + length + .07));
      if (n < 0) {
        layers.add((kind: it.kind, z: it.z, taken: []));
        n = layers.length - 1;
      }
      layers[n].taken.add((from, from + length));
      final c = _add('addClip', {...it.clip, 'startSec': from, 'durationSec': length, 'trackIndex': firstLayer + n});
      if (it.props.isNotEmpty) _add('setClipProperties', {'clipId': '\$$c.clipId', ...it.props});
      if (it.look.isNotEmpty) _add('setLook', {'clipId': '\$$c.clipId', 'look': it.look});
    }
    return _commands;
  }
}

/// A ready design that is filled with the user's own photos and videos. Afterwards everything in it is an ordinary clip.
class VideoTemplate {
  final String id, name, about, ratio, song;
  final bool premium;

  /// How many files look best.
  final int best;

  /// The texts in it, in the order they appear.
  final List<String> words;
  final void Function(TemplateKit k) build;
  const VideoTemplate(this.id, this.name, this.about, this.best, this.words, this.song, this.build, {this.ratio = '9:16', this.premium = false});

  /// The commands for these files. [layers] is the number of tracks there are now.
  List<Map<String, Object?>> commands(List<Footage> media, {List<String> texts = const [], int layers = 1}) {
    final kit = TemplateKit(ratio, media, [for (var i = 0; i < words.length; i++) i < texts.length && texts[i].trim().isNotEmpty ? texts[i].trim() : words[i]]);
    build(kit);
    return kit.finish(layers);
  }
}

extension Templates on EditorController {
  /// The photos and videos of the project, in their order, as they were trimmed.
  List<Footage> get footage => [
        for (final c in [...project.clips, for (final k in project.all) if (!k.onMain && (k.isVideo || k.isImage)) k])
          Footage(c.type, c.source, c.width, c.height, seconds: c.sourceDurationUs / 1e6, from: c.frozen ? 0 : c.inUs / 1e6, to: c.frozen ? 0 : c.outUs / 1e6, hasAudio: c.hasAudio, muted: c.muted)
      ];

  /// Reads new files for a template. Returns the problems of those that cannot be used.
  Future<(List<Footage>, List<String>)> readFootage(List<String> uris) async {
    final good = <Footage>[], failed = <String>[];
    for (final u in uris) {
      try {
        final m = await Media.probe(u);
        if (m.type == 'audio') continue;
        good.add(Footage(m.type, u, m.width, m.height, seconds: m.durationUs / 1e6, hasAudio: m.hasAudio));
      } on PlatformException catch (e) {
        failed.add(e.message ?? 'unknown file');
      }
    }
    return (good, failed);
  }

  /// Builds the video anew with a template. Voices you recorded stay; music, texts and layers are replaced.
  Future<String?> useTemplate(VideoTemplate t, {List<Footage>? media, List<String> texts = const []}) async {
    // The same file cut into pieces counts once.
    final seen = <String>{}, files = [for (final f in media ?? footage) if (seen.add('${f.source}@${f.from}')) f];
    if (files.isEmpty) return 'Add a photo or a video first';
    final old = [for (final c in project.all) if (!c.isAudio || c.source.contains('/sounds/')) c.id];
    final build = t.commands(files, texts: texts, layers: project.layers.length);
    // The new clips refer to each other by number, so the old ones go last. On the main track the new ones come first.
    final error = edit('batch', {
      'commands': [...build, for (final id in old) {'command': 'deleteClip', 'params': {'clipId': id}}]
    });
    if (error != null) return error;
    final name = edit('renameProject', {'name': t.name});
    if (name != null) return name;
    final sound = await addSound(await app.soundFile('music_${t.song}'), music: true, fit: true);
    if (sound == null) {
      final made = selectedId;
      edit('setSound', {'clipId': made, 'duck': true});
      edit('setClipProperties', {'clipId': made, 'volume': footage.any((f) => f.video && f.hasAudio && !f.muted) ? .6 : .9});
    }
    return null;
  }

  /// The texts of the video that can be filled in, without captions.
  List<Clip> get texts => [for (final c in project.all) if (c.isText && c.style['caption'] != true) c]..sort((a, b) => a.startUs.compareTo(b.startUs));
}
