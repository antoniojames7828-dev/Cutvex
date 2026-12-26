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
            'params': {'clipId': c.id, 'property': 'volume', 'value': math.max(0, math.min(2, value)), 'clipTimeSec': toUs / 1e6}
          },
        ]
      });
}
