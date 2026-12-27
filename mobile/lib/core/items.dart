import 'dart:math' as math;

import 'editor_controller.dart';
import 'project.dart';

/// What kinds of things there are on the timeline, removing all of one kind, and the volume line.
enum Kind {
  clip('clip', 'clips'),
  overlay('overlay', 'overlays'),
  caption('caption', 'captions'),
  text('text', 'texts'),
  sticker('sticker', 'stickers and drawings'),
  effect('effect', 'effects'),
  adjust('adjustment', 'adjustments'),
  voice('voice over', 'voice overs'),
  extracted('extracted audio', 'extracted audio'),
  sfx('sound effect', 'sound effects'),
  music('music', 'music');

  final String one, many;
  const Kind(this.one, this.many);
}

Kind kindOf(Clip c) {
  if (c.onMain) return Kind.clip;
  if (c.isText) return c.style['caption'] == true ? Kind.caption : Kind.text;
  if (c.isSticker) return Kind.sticker;
  if (c.isAdjust) return (c.look['effect'] as Map?) != null ? Kind.effect : Kind.adjust;
  if (c.isAudio) {
    final name = Uri.decodeFull(c.source).split('/').last;
    if (name.startsWith('voice_') || name.startsWith('speech') || name.startsWith('spoken')) return Kind.voice;
    if (name.startsWith('sfx_')) return Kind.sfx;
    // The sound of a video keeps the address of that video.
    if (c.style['from'] == 'video' || RegExp(r'\.(mp4|mov|mkv|webm|3gp)$', caseSensitive: false).hasMatch(name) || c.source.contains('/video/')) return Kind.extracted;
    return Kind.music;
  }
  return Kind.overlay;
}

extension Items on EditorController {
  List<Clip> alike(Clip c) => [for (final x in project.all) if (kindOf(x) == kindOf(c)) x];

  /// Removes everything of the kind of [c]. One step back brings it all back.
  String? deleteAll(Clip c) {
    final all = alike(c);
    return all.isEmpty
        ? 'Nothing to delete'
        : edit('batch', {
            'commands': [
              for (final x in all) {'command': 'deleteClip', 'params': {'clipId': x.id}}
            ]
          });
  }

  /// A block of its own with an effect, at the playhead, over everything below it.
  String? addEffect(String id, double seconds, Object join) {
    // At the end of the video it begins earlier, so that it always has its whole length.
    final total = project.durationUs, length = math.max(300000, math.min((seconds * 1e6).round(), total));
    final from = math.max(0, math.min(playhead.value, total - length)) ~/ frameUs * frameUs;
    // Effects get rows of their own, so that they can be stacked and never push a picture away.
    final row = project.layers.skip(1).where((l) => l.clips.isNotEmpty && l.clips.every((c) => c.isAdjust) && l.free(from - frameUs, from + length + frameUs)).firstOrNull;
    final error = edit('batch', {
      'commands': [
        {
          'command': 'addClip',
          'params': {'type': 'adjust', 'startSec': from / 1e6, 'durationSec': length / 1e6, 'trackIndex': row?.index ?? project.layers.length}
        },
        {'command': 'setLook', 'params': {'clipId': r'$0.clipId', 'look': {'effect': {'id': id, 'mix': 1.0}}}},
      ]
    }, join);
    if (error == null) select(((result['results'] as List).first as Map)['clipId'] as String);
    return error;
  }

  /// Lets an effect last the whole video, or three seconds again.
  String? stretchEffect(Clip c, {required bool whole, required Object join}) {
    final total = project.durationUs, from = whole ? 0 : math.max(0, math.min(playhead.value, total - 3000000)), to = whole ? total : math.min(total, from + 3000000);
    final free = project.layers[c.trackIndex].free(from, to, except: c.id);
    return edit('batch', {
      'commands': [
        if (!free) {'command': 'moveClip', 'params': {'clipId': c.id, 'trackIndex': project.layers.length, 'startSec': c.startUs / 1e6}},
        {'command': 'trimClip', 'params': {'clipId': c.id, 'sourceInSec': 0, 'sourceOutSec': math.min(.3, (to - from) / 1e6)}},
        {'command': 'moveClip', 'params': {'clipId': c.id, 'startSec': from / 1e6}},
        {'command': 'trimClip', 'params': {'clipId': c.id, 'sourceInSec': 0, 'sourceOutSec': (to - from) / 1e6}},
      ]
    }, join);
  }

  /// The volume point under the playhead, counted from the clip's start.
  int? volumeHere(Clip c) {
    final at = playhead.value - c.startUs;
    for (final k in c.keyframes('volume')) {
      if (((k as Map)['tUs'] as int) - at < frameUs && at - (k['tUs'] as int) < frameUs) return k['tUs'] as int;
    }
    return null;
  }

  /// The diamond on a sound: adds a volume point at the playhead or takes the one there away.
  String? toggleVolume(Clip c) {
    if (!c.hasAudio) return 'This clip has no sound';
    final here = volumeHere(c);
    if (here != null) return edit('removeKeyframe', {'clipId': c.id, 'clipTimeSec': here / 1e6, 'volume': true});
    final at = playhead.value - c.startUs;
    if (at < 0 || at > c.durationUs) return 'Move the timeline into this sound first';
    return edit('setKeyframe', {'clipId': c.id, 'property': 'volume', 'value': c.valueAt('volume', at), 'clipTimeSec': at / 1e6});
  }

  /// A point of the volume line was dragged: [fromUs] is where it was.
  String? moveVolume(Clip c, int fromUs, int toUs, double value) => edit('batch', {
        'commands': [
          if (fromUs != toUs) {'command': 'removeKeyframe', 'params': {'clipId': c.id, 'clipTimeSec': fromUs / 1e6, 'volume': true}},
          {
            'command': 'setKeyframe',
            'params': {'clipId': c.id, 'property': 'volume', 'value': math.max(0, math.min(10, value)), 'clipTimeSec': toUs / 1e6}
          },
        ]
      });
}

/// The place of a volume on its slider or line, 0 to 1. Up to 100% takes the lower half; from there to 1000% every step
/// sounds equally large.
double volumeToPlace(double v) => v <= 1 ? math.max(0, v) / 2 : math.min(1, .5 + math.log(v) / math.ln10 / 2);
double placeToVolume(double at) {
  final v = at <= .5 ? math.max<double>(0, at) * 2 : math.pow(10, (math.min(1, at) - .5) * 2).toDouble();
  return v <= 1 ? (v * 50).round() / 50 : v < 2 ? (v * 20).round() / 20 : (v * 10).round() / 10;
}

extension Loudness on EditorController {
  /// Brings all clips that speak or sound for themselves to the same loudness; music under them stays as it is.
  /// [measure] tells how loud a part of a file is, in decibels. Returns an error, or null ; [done] gets the number of clips that are equally loud and of those too quiet for it.
  Future<String?> balance(Future<double> Function(Clip) measure, {void Function(int equal, int tooQuiet)? done}) async {
    final all = [for (final c in project.all) if (c.hasAudio && !c.muted && const {Kind.clip, Kind.overlay, Kind.voice, Kind.extracted}.contains(kindOf(c))) c];
    if (all.isEmpty) return 'There is no clip with sound';
    final heard = <(Clip, double)>[];
    for (final c in all) {
      final loud = await measure(c);
      if (loud > -60 && clip(c.id) != null) heard.add((c, loud)); // silence stays silence
    }
    // As loud as most videos on social networks. When a quiet clip cannot get there with 1000%, the others come down to it a little.
    final goal = [-16.0, for (final (_, loud) in heard) loud + 20].reduce(math.min).clamp(-22.0, -16.0);
    final commands = <Map<String, Object?>>[];
    var changed = 0;
    for (final (c, loud) in heard) {
      final to = math.pow(10, (goal - loud) / 20).clamp(.1, 10.0).toDouble(), keys = c.keyframes('volume');
      if (loud + 20 >= goal - .1) changed++;
      if (keys.isEmpty) {
        commands.add({'command': 'setClipProperties', 'params': {'clipId': c.id, 'volume': (to * 100).round() / 100}});
      } else {
        // The line keeps its shape; its highest point gets the right loudness.
        final top = keys.map((k) => ((k as Map)['v'] as num).toDouble()).reduce(math.max);
        if (top < .01) continue;
        for (final k in keys.cast<Map<dynamic, dynamic>>()) {
          commands.add({
            'command': 'setKeyframe',
            'params': {'clipId': c.id, 'property': 'volume', 'value': ((k['v'] as num) * to / top).clamp(0, 10), 'clipTimeSec': (k['tUs'] as int) / 1e6}
          });
        }
      }
    }
    if (commands.isEmpty) return 'These clips are silent';
    final error = edit('batch', {'commands': commands});
    if (error == null) done?.call(changed, heard.length - changed);
    return error;
  }
}
