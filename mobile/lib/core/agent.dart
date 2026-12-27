import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import 'editor_controller.dart';
import 'engine.dart';
import 'items.dart';
import 'project.dart';
import 'styles.g.dart';
import 'server.dart';
import 'smart.dart';
import 'template_kit.dart';
import 'templates.dart';

/// One step of a plan: the name of a command and its settings.
typedef Step = Map<String, dynamic>;

const kSongs = {
  'sunny_walk': 'Sunny walk', 'big_energy': 'Big energy', 'lofi_desk': 'Lofi desk', 'night_drive': 'Night drive',
  'soft_morning': 'Soft morning', 'tension': 'Tension',
};
const kSoundEffects = ['applause', 'boom', 'click', 'ding', 'glitch', 'pop', 'riser', 'shutter', 'typing', 'whoosh'];
final _filters = ['none', for (final f in kFilters) f.id];
final _effects = ['none', for (final e in kEffects) e.id];

Map<String, Object?> _tool(String name, String about, Map<String, Object?> props, [List<String> required = const []]) => {
      'name': name, 'description': about,
      'input_schema': {'type': 'object', 'properties': props, 'required': required, 'additionalProperties': false},
    };
Map<String, Object?> _s(String about, [List<String>? options]) => {'type': 'string', 'description': about, if (options != null) 'enum': options};
Map<String, Object?> _n(String about, num min, num max) => {'type': 'number', 'description': about, 'minimum': min, 'maximum': max};
const _bool = {'type': 'boolean'};

/// Things that need real files or the phone's own recognition. Each ends in commands of the engine.
List<Map<String, Object?>> appTools() => [
      _tool('appAddMusic', 'Put a song under the whole video. It gets quieter while somebody speaks.',
          {'song': _s('Which song', kSongs.keys.toList()), 'volume': _n('1 is full', 0, 2)}, ['song']),
      _tool('appAddSoundEffect', 'Play a short sound at a moment.', {'sound': _s('Which sound', kSoundEffects), 'atSec': _n('Timeline seconds', 0, 86400)}, ['sound', 'atSec']),
      _tool('appVoiceOver', "Speak a text with the phone's own voice at a moment.", {
        'text': _s('What is said'), 'language': _s('Two-letter code of its language'), 'atSec': _n('Timeline seconds', 0, 86400),
        'speed': _n('1 is normal', .5, 2), 'captions': _bool,
      }, ['text', 'language', 'atSec']),
      _tool('appMakeCaptions', 'Write down what is said in the videos and show it as captions with the spoken word lit up.',
          {'language': _s('Two-letter code, or auto')}),
      _tool('appAddText', 'Put a text over the video.', {
        'text': _s('The words'), 'atSec': _n('Timeline seconds', 0, 86400), 'seconds': _n('How long', .3, 600),
        'look': _s('Its style', kTextLooks.keys.toList()), 'y': _n('-0.45 is the top, 0 the middle, 0.45 the bottom', -.5, .5),
        'size': _n('Height of the letters, 0.09 is usual', .02, .4), 'color': _s('Like #FFD60A'),
      }, ['text', 'atSec', 'seconds']),
      _tool('appAddSticker', 'Put an emoji over the video.', {
        'emoji': _s('One emoji'), 'atSec': _n('Timeline seconds', 0, 86400), 'seconds': _n('How long', .3, 600),
        'x': _n('-0.5 is left, 0.5 right', -.5, .5), 'y': _n('-0.5 is the top, 0.5 the bottom', -.5, .5), 'size': _n('0.35 is usual', .05, 2),
      }, ['emoji', 'atSec', 'seconds']),
      _tool('appSetFilter', 'Set the colour filter of one clip, or of every picture when clipId is left out.',
          {'filter': _s('Which one', _filters), 'clipId': _s('Id of a clip'), 'strength': _n('0 to 1', 0, 1)}, ['filter']),
      _tool('appSetEffect', 'Set the video effect of one clip, or of every picture when clipId is left out.',
          {'effect': _s('Which one', _effects), 'clipId': _s('Id of a clip'), 'strength': _n('0 to 1', 0, 1)}, ['effect']),
      _tool('appAddEffect', 'Put an effect on the timeline as a block of its own, over everything at that time. Use it when the user wants effects at certain moments or on the timeline.',
          {'effect': _s('Which one', _effects.skip(1).toList()), 'atSec': _n('Timeline seconds', 0, 86400), 'seconds': _n('How long', .3, 600), 'strength': _n('0 to 1', 0, 1)}, ['effect', 'atSec', 'seconds']),
      _tool('appCutSilence', 'Cut the quiet pauses out of one main clip, or of all of them.', {'clipId': _s('Id of a clip')}),
      _tool('appMatchColours', 'Bring light and colours of all main clips close to the first one.', const {}),
      _tool('appChooseTransitions', 'Put a fitting transition on every seam that has none.', const {}),
      _tool('appRemoveBackground', 'Cut out the people of a clip, or bring its background back.', {'clipId': _s('Id of a clip'), 'remove': _bool}, ['clipId', 'remove']),
      _tool('appZoom', 'Let a clip slowly zoom in or out.', {'clipId': _s('Id of a clip'), 'direction': _s('Which way', ['in', 'out'])}, ['clipId', 'direction']),
      _tool('appUseTemplate', 'Rebuild the video with a template and the clips it has now. Texts, music and effects that are there now are replaced.', {
        'template': _s('Which one: ${[for (final t in kTemplates) '${t.id} (${t.about})'].join(', ')}', [for (final t in kTemplates) t.id]),
        'texts': {'type': 'array', 'items': {'type': 'string'}, 'description': 'The texts to fill in, in the order they appear'},
      }, ['template']),
      _tool('appSetExport', 'Choose how the video will be exported. The user starts the export.', {
        'resolution': _s('Short side', ['720p', '750p', '1080p', '2K', '4K']), 'fps': {'type': 'integer', 'enum': [24, 30, 60]},
        'codec': _s('Video format', ['h264', 'hevc']), 'format': _s('Kind of file', ['mp4', 'gif', 'mp3']),
      }),
    ];

/// Every tool the agent gets: the engine's own commands and those of the app.
List<dynamic> agentTools() => [
      for (final t in CutvexEngine.tools())
        if (!const {'batch', 'undo', 'redo', 'getProject', 'getFrame', 'getSeamPreview', 'getExportPlan', 'setPlayhead', 'pasteClips'}.contains((t as Map)['name'])) t,
      ...appTools(),
    ];

/// The project without long lists, which is all that the AI gets to see. Pictures and sounds stay on the phone.
Map<String, dynamic> summaryOf(EditorController c) => {
      'ratio': c.project.ratio, 'fps': c.project.fps, 'durationSec': c.project.durationUs / 1e6, 'playheadSec': c.playhead.value / 1e6,
      if (c.selectedId != null) 'selectedClipId': c.selectedId,
      'background': c.project.json['background'],
      'export': c.exportChoice,
      'tracks': [
        for (final l in c.project.layers)
          {
            'trackIndex': l.index, 'kind': l.kind,
            'clips': [
              for (final k in l.clips.take(120))
                {
                  'id': k.id, 'type': k.type, 'startSec': _r(k.startUs / 1e6), 'endSec': _r(k.endUs / 1e6),
                  if (k.isVideo || k.isAudio) ...{'sourceInSec': _r(k.inUs / 1e6), 'sourceOutSec': _r(k.outUs / 1e6), 'fileSec': _r(k.sourceDurationUs / 1e6)},
                  if (k.speed != 1) 'speed': k.speed, if (k.reversed) 'reversed': true, if (k.muted) 'muted': true,
                  if (k.isText) 'text': k.text, if (k.style['caption'] == true) 'caption': true, if (k.isSticker) 'sticker': k.isDoodle ? 'drawing' : k.source,
                  if (k.isAudio) 'sound': k.source.split('/').last,
                  if (k.transition != null) 'transitionAfter': k.transition,
                  if (k.json['filter'] != '') 'filter': k.json['filter'], if (k.look['effect'] != null) 'effect': (k.look['effect'] as Map)['id'],
                  if ((k.json['props'] as Map).isNotEmpty) 'props': k.json['props'],
                  if (k.animated) 'keyframesAtSec': [for (final t in k.keyframeTimes.take(12)) _r(t / 1e6)],
                }
            ],
          }
      ],
    };

double _r(double v) => (v * 1000).round() / 1000;

/// Whole numbers written as 2.0, empty settings and the like, put right where the meaning is clear.
List<Step> tidy(List<Step> steps, List<dynamic> tools) {
  final byName = {for (final t in tools) (t as Map)['name'] as String: (t['input_schema'] as Map)['properties'] as Map};
  return [
    for (final s in steps)
      {
        'command': s['command'],
        'params': {
          for (final e in ((s['params'] as Map?) ?? const {}).entries)
            if (e.value != null)
              e.key as String: (byName[s['command']]?[e.key] as Map?)?['type'] == 'integer' && e.value is double && e.value == (e.value as double).roundToDouble()
                  ? (e.value as double).round()
                  : e.value
        }
      }
  ];
}

/// Tries the engine's part of a plan on a copy. Returns what is wrong with it, or null.
String? check(EditorController c, List<Step> steps) {
  final names = {for (final t in agentTools()) (t as Map)['name']};
  for (final (i, s) in steps.indexed) {
    if (!names.contains(s['command'])) return 'step ${i + 1}: there is no tool ${s['command']}';
  }
  final file = File('${c.app.cache.path}/plan_check.json')..writeAsStringSync(jsonEncode(c.project.json));
  for (final old in [File('${file.path}.bak')]) {
    if (old.existsSync()) old.deleteSync();
  }
  final copy = CutvexEngine();
  try {
    copy.open(file.path);
    final results = <Map<String, dynamic>>[];
    for (final (i, s) in steps.indexed) {
      final name = s['command'] as String;
      if (name.startsWith('app')) {
        final bad = _wrong(c, s, copy);
        if (bad != null) return 'step ${i + 1} ($name): $bad';
        // What comes after may use what this step makes, which only exists later.
        if (jsonEncode(steps.skip(i + 1).toList()).contains('\$$i.') || const {'appUseTemplate', 'appCutSilence', 'appMakeCaptions'}.contains(name)) return null;
        results.add(const {});
        continue;
      }
      try {
        results.add(copy.run(name, _filled(s['params'] as Map, results)));
      } on EngineException catch (e) {
        return 'step ${i + 1} ($name): ${e.message}';
      }
    }
    return null;
  } finally {
    copy.close();
  }
}

String? _wrong(EditorController c, Step s, CutvexEngine copy) {
  final p = s['params'] as Map, schema = appTools().firstWhere((t) => t['name'] == s['command'])['input_schema'] as Map, props = schema['properties'] as Map;
  for (final n in schema['required'] as List) {
    if (p[n] == null) return 'it needs $n';
  }
  for (final e in p.entries) {
    final want = props[e.key] as Map?;
    if (want == null) return 'it has no setting ${e.key}';
    final v = e.value, type = want['type'];
    if (type == 'string' && v is! String || type == 'number' && v is! num || type == 'integer' && v is! int || type == 'boolean' && v is! bool || type == 'array' && v is! List) {
      return '${e.key} is not a $type';
    }
    if (want['enum'] != null && !(want['enum'] as List).contains(v)) return '${e.key} cannot be $v';
    if (v is num && (v < (want['minimum'] as num? ?? -1e9) || v > (want['maximum'] as num? ?? 1e9))) return '${e.key} is out of range';
  }
  final id = p['clipId'];
  if (id is String && !id.startsWith(r'$') && !Project.fromJson(copy.run('getProject')).all.any((k) => k.id == id)) return 'there is no clip $id';
  if (c.project.clips.isEmpty) return 'there are no clips yet';
  return null;
}

Map<String, Object?> _filled(Map<dynamic, dynamic> params, List<Map<String, dynamic>> results) {
  Object? fill(Object? v) {
    if (v is Map) return {for (final e in v.entries) e.key as String: fill(e.value)};
    if (v is List) return [for (final x in v) fill(x)];
    final m = v is String ? RegExp(r'^\$(\d+)\.(\w+)$').firstMatch(v) : null;
    if (m == null) return v;
    final i = int.parse(m[1]!);
    if (i >= results.length || results[i][m[2]] == null) throw EngineException('BAD_PARAM', 'nothing to fill in for $v');
    return results[i][m[2]];
  }

  return (fill(params)! as Map).cast<String, Object?>();
}

extension Agent on EditorController {
  /// Runs a plan as one step back. If anything fails, everything is put back and the reason is returned.
  Future<String?> applyPlan(List<Step> steps, [void Function(int)? onStep]) => asOne(() async {
        final results = <Map<String, dynamic>>[];
        for (final (i, s) in steps.indexed) {
          onStep?.call(i);
          String? error;
          result = const {};
          try {
            final p = _filled(s['params'] as Map, results), name = s['command'] as String;
            error = name.startsWith('app') ? await _app(name, p) : edit(name, p);
          } on EngineException catch (e) {
            error = e.message;
          }
          if (error != null) return '${describe(this, s)}: $error';
          results.add({if (selectedId != null) 'clipId': selectedId, ...result});
        }
        return null;
      });

  Future<String?> _app(String name, Map<String, Object?> p) async {
    double n(String k, double rest) => (p[k] as num?)?.toDouble() ?? rest;
    int at(String k) => (n(k, 0) * 1e6).round().clamp(0, math.max(0, project.durationUs - 100000)).toInt();
    final id = p['clipId'] as String?, one = clip(id);
    if (id != null && one == null) return 'there is no such clip';
    switch (name) {
      case 'appAddMusic':
        final error = await addSound(await app.soundFile('music_${p['song']}'), music: true, fit: true);
        if (error != null) return error;
        final made = selectedId;
        return edit('setSound', {'clipId': made, 'duck': true}) ?? edit('setClipProperties', {'clipId': made, 'volume': n('volume', .5)});
      case 'appAddSoundEffect':
        return addSound(await app.soundFile('sfx_${p['sound']}'), atUs: at('atSec'));
      case 'appVoiceOver':
        playhead.value = at('atSec');
        return speak(p['text']! as String, p['language']! as String, n('speed', 1), 1, captions: p['captions'] != false);
      case 'appMakeCaptions':
        final r = await hear(p['language'] as String? ?? 'auto', (_) {});
        if (r.error != null) return r.error;
        return addCaptions(r.words ?? const [], replace: true);
      case 'appAddText':
        return addTextAt(p['text']! as String, at('atSec'), (n('seconds', 3) * 1e6).round(),
            {...kTextLooks[p['look'] ?? 'clean']!, 'size': n('size', .09), if (p['color'] != null) 'color': p['color']}, y: n('y', 0));
      case 'appAddSticker':
        final from = at('atSec');
        return floatAt({'type': 'sticker', 'source': 'emoji:${p['emoji']}', 'width': 512, 'height': 512, 'style': {'in': 'pop'}}, 'overlay', from,
            (n('seconds', 3) * 1e6).round(), {'x': n('x', 0), 'y': n('y', 0), 'scale': n('size', .35)});
      case 'appSetFilter':
        final f = p['filter'] == 'none' ? '' : p['filter'];
        List<Map<String, Object?>> set(Clip c) => [{'command': 'setClipProperties', 'params': {'clipId': c.id, 'filter': f, 'filterIntensity': n('strength', 1)}}];
        return one == null ? onEveryPicture(set) : edit('batch', {'commands': set(one)});
      case 'appSetEffect':
        final fx = p['effect'] == 'none' ? null : {'id': p['effect'], 'mix': n('strength', 1)};
        List<Map<String, Object?>> set(Clip c) => [{'command': 'setLook', 'params': {'clipId': c.id, 'look': {'effect': fx}}}];
        return one == null ? onEveryPicture(set) : edit('batch', {'commands': set(one)});
      case 'appAddEffect':
        playhead.value = at('atSec');
        final group = Object(), error = addEffect(p['effect']! as String, n('seconds', 3), group);
        final made = selectedId;
        return error ?? (p['strength'] == null ? null : edit('setLook', {'clipId': made, 'look': {'effect': {'mix': n('strength', 1)}}}, group));
      case 'appCutSilence':
        var cut = 0;
        for (final k in [for (final c in project.clips) if (c.isVideo && c.hasAudio && (one == null || c.id == id)) c.id]) {
          if (await removeSilence(clip(k)!) == null) cut++;
        }
        return cut == 0 ? 'no silence was found' : null;
      case 'appMatchColours':
        final first = project.clips.first;
        var done = 0;
        for (final k in [for (final c in project.clips.skip(1)) if (c.source != first.source) c.id]) {
          if (await matchTo(clip(k)!, first) == null) done++;
        }
        return done == 0 ? 'there is no second clip to match' : null;
      case 'appChooseTransitions':
        return placeTransitions();
      case 'appRemoveBackground':
        return edit('setLook', {'clipId': id, 'look': {'cutout': p['remove'] == true ? {'soft': .2} : null}});
      case 'appZoom':
        return p['direction'] == 'in' ? drift(one!) : drift(one!, fromScale: 1.2, toScale: 1);
      case 'appUseTemplate':
        return useTemplate(kTemplates.firstWhere((t) => t.id == p['template']), texts: ((p['texts'] as List?) ?? const []).cast<String>());
      case 'appSetExport':
        final r = p['resolution'] as String?;
        if (r != null && (switch (r) { '2K' => 1440, '4K' => 2160, _ => int.parse(r.replaceAll('p', '')) }) > app.maxShortSide) return 'this phone cannot make $r videos';
        if (p['codec'] == 'hevc' && !app.hevc) return 'this phone cannot make HEVC videos';
        exportChoice = {...exportChoice, ...p};
        return null;
    }
    return 'this tool does not exist';
  }
}

/// A step in words a person understands.
String describe(EditorController c, Step s) {
  final p = s['params'] as Map;
  String which([Object? id]) {
    final k = c.clip((id ?? p['clipId']) as String?);
    if (k == null) return (id ?? p['clipId']) == null ? 'all clips' : 'the new clip';
    if (k.onMain) return 'clip ${c.project.clips.indexWhere((x) => x.id == k.id) + 1}';
    if (k.isText) return 'the text "${_short(k.text)}"';
    if (k.isAudio) return 'the sound "${k.source.split('/').last.split('.').first.replaceAll('_', ' ')}"';
    return k.isSticker ? 'the sticker' : 'the layer at ${clock(k.startUs)}';
  }

  String effect() => kEffects.where((e) => e.id == p['effect']).firstOrNull?.name ?? '${p['effect']}';
  String sec(String k) => '${_neat(p[k])} s';
  String at(String k) => clock((((p[k] as num?) ?? 0) * 1e6).round(), tenths: true);
  final parts = <String>[
    for (final (k, name) in const [
      ('x', 'move sideways'), ('y', 'move up or down'), ('scale', 'size'), ('rotation', 'turn'), ('opacity', 'opacity'), ('volume', 'volume'),
      ('text', 'text'), ('blendMode', 'blending'), ('fadeInSec', 'fade in'), ('fadeOutSec', 'fade out'), ('filter', 'filter'),
    ])
      if (p[k] != null) '$name ${k == 'text' ? '"${_short('${p[k]}')}"' : k == 'volume' || k == 'opacity' || k == 'scale' ? '${((p[k] as num) * 100).round()}%' : _neat(p[k])}',
    if (p['muted'] != null) p['muted'] == true ? 'mute' : 'sound on',
    if (p['style'] != null) 'style',
  ];
  return switch (s['command']) {
    'addClip' => p['type'] == 'text' ? 'Add the text "${_short('${p['text']}')}"' : 'Add a ${p['type']}',
    'deleteClip' => 'Delete ${which()}',
    'splitClip' => 'Split ${p['clipId'] == null ? 'the video' : which()} at ${at('timeSec')}',
    'trimClip' => 'Trim ${which()}${p['sourceInSec'] == null ? '' : ', from ${sec('sourceInSec')}'}${p['sourceOutSec'] == null ? '' : ', to ${sec('sourceOutSec')}'} of its file',
    'moveClip' => p['index'] != null ? 'Move ${which()} to place ${(p['index'] as num) + 1}' : 'Move ${which()} to ${at('startSec')}',
    'closeGaps' => 'Close the gaps on layer ${p['trackIndex']}',
    'duplicateClip' => 'Copy ${which()}',
    'copyClips' => 'Copy ${[for (final i in p['clipIds'] as List? ?? const []) which(i)].join(', ')}${p['timeSec'] == null ? '' : ' to ${at('timeSec')}'}',
    'cutRanges' => 'Cut ${(p['ranges'] as List? ?? const []).length} parts out of ${which()}',
    'freezeFrame' => 'Freeze the picture at ${at('timeSec')}',
    'setSpeed' => 'Speed of ${which()}: ${_neat(p['speed'])}x',
    'setSpeedCurve' => 'Changing speed for ${which()}',
    'setLook' => 'Change ${((p['look'] as Map?) ?? const {}).keys.join(', ')} of ${which()}',
    'setReversed' => p['reversed'] == true ? 'Play ${which()} backwards' : 'Play ${which()} forwards',
    'setClipProperties' => 'Change ${which()}: ${parts.join(', ')}',
    'setAdjustment' => '${_cap('${p['name']}')} of ${which()}: ${(((p['value'] as num?) ?? 0) * 100).round()}',
    'extractAudio' => 'Take the sound out of ${which()}',
    'setSound' => 'Change the sound of ${which()}',
    'setKeyframe' => 'Keyframe for ${which()}: ${p['property']} ${_neat(p['value'])}${p['clipTimeSec'] == null ? '' : ' after ${sec('clipTimeSec')}'}',
    'clearKeyframes' || 'removeKeyframe' => 'Remove keyframes of ${which()}',
    'setEase' => 'Change how ${which()} moves',
    'setTransition' => 'Transition "${_words('${p['type']}')}" after ${which()}',
    'removeTransition' => 'Remove the transition after ${which()}',
    'setTransitionAll' => 'Transition "${_words('${p['type']}')}" between all clips',
    'setCanvas' => [
        if (p['ratio'] != null) 'Aspect ratio ${p['ratio']}', if (p['fps'] != null) '${p['fps']} frames a second', if (p['background'] != null) 'New background',
      ].join(', '),
    'setTrack' => 'Change layer ${p['trackIndex']}${p['muted'] == null ? '' : p['muted'] == true ? ': mute' : ': sound on'}${p['hidden'] == null ? '' : p['hidden'] == true ? ': hide' : ': show'}',
    'renameProject' => 'Name the project "${p['name']}"',
    'appAddMusic' => 'Add the song "${kSongs[p['song']]}"',
    'appAddSoundEffect' => 'Add the sound "${p['sound']}" at ${at('atSec')}',
    'appVoiceOver' => 'Speak at ${at('atSec')}: "${_short('${p['text']}')}"',
    'appMakeCaptions' => 'Write captions for what is said',
    'appAddText' => 'Text at ${at('atSec')}: "${_short('${p['text']}')}"',
    'appAddSticker' => 'Sticker ${p['emoji']} at ${at('atSec')}',
    'appSetFilter' => p['filter'] == 'none' ? 'No filter for ${which()}' : 'Filter "${kFilters.where((f) => f.id == p['filter']).firstOrNull?.name ?? p['filter']}" on ${which()}',
    'appSetEffect' => p['effect'] == 'none' ? 'No effect for ${which()}' : 'Effect "${effect()}" on ${which()}',
    'appAddEffect' => 'Effect "${effect()}" from ${at('atSec')}, ${sec('seconds')}',
    'appCutSilence' => 'Cut the silence out of ${which()}',
    'appMatchColours' => 'Match the colours of all clips',
    'appChooseTransitions' => 'Choose transitions for all seams',
    'appRemoveBackground' => p['remove'] == true ? 'Remove the background of ${which()}' : 'Bring back the background of ${which()}',
    'appZoom' => 'Slow zoom ${p['direction']} on ${which()}',
    'appUseTemplate' => 'Use the template "${kTemplates.where((t) => t.id == p['template']).firstOrNull?.name ?? p['template']}"',
    'appSetExport' => 'Export as ${[for (final v in p.values) v == 24 || v == 30 || v == 60 ? '$v fps' : '$v'].join(', ')}',
    _ => _cap(_words('${s['command']}')),
  };
}

String _short(String t) => t.length > 34 ? '${t.substring(0, 32).trimRight()}...' : t.replaceAll('\n', ' ');
String _neat(Object? v) => v is num ? (v == v.roundToDouble() ? '${v.round()}' : v.toStringAsFixed(2).replaceFirst(RegExp(r'0$'), '')) : '$v';
String _words(String camel) => camel.replaceAllMapped(RegExp('[A-Z]'), (m) => ' ${m[0]!.toLowerCase()}');
String _cap(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

/// What an answer says in plain words, and the steps in it that a model wrote down as code instead of calling its tools.
/// Code is never shown.
({String text, List<Step> steps}) plainly(String said) {
  final steps = <Step>[];
  void take(Object? v) {
    if (v is List) {
      v.forEach(take);
    } else if (v is Map) {
      final name = v['command'] ?? v['name'] ?? v['tool'] ?? v['function'];
      var with_ = v['params'] ?? v['arguments'] ?? v['parameters'] ?? v['input'] ?? v['args'];
      if (name is Map) return take(name);
      if (with_ is String) {
        try {
          with_ = jsonDecode(with_);
        } catch (_) {
          with_ = null;
        }
      }
      if (name is String) {
        steps.add({'command': name.split('.').last, 'params': with_ is Map ? with_.cast<String, dynamic>() : <String, dynamic>{}});
      } else {
        v.values.where((x) => x is List || x is Map).forEach(take);
      }
    }
  }

  var text = said.replaceAll(RegExp(r'\[(Plan|Done|Undone)[:.][^\]]*\]'), '');
  final out = StringBuffer();
  for (var i = 0; i < text.length;) {
    final open = text[i];
    if (open != '[' && open != '{') {
      out.write(open);
      i++;
      continue;
    }
    // To the bracket that closes this one; what stands between quotes does not count.
    var depth = 0, end = -1, quoted = false;
    for (var k = i; k < text.length; k++) {
      final ch = text[k];
      if (quoted) {
        if (ch == r'\') {
          k++;
        } else if (ch == '"') {
          quoted = false;
        }
      } else if (ch == '"') {
        quoted = true;
      } else if (ch == '[' || ch == '{') {
        depth++;
      } else if ((ch == ']' || ch == '}') && --depth == 0) {
        end = k;
        break;
      }
    }
    // Code that was cut off in the middle goes as well.
    final piece = text.substring(i, end < 0 ? text.length : end + 1), code = piece.contains('"') && piece.contains(RegExp('[{:]'));
    if (code) {
      try {
        take(jsonDecode(piece));
      } catch (_) {
        // Not readable: only left out.
      }
    } else {
      out.write(piece);
    }
    i += piece.length;
  }
  // Names of tools and what is left of a code block mean nothing to a reader.
  text = out.toString().replaceAll(RegExp(r'```\w*'), '').replaceAll('`', '').replaceAll(RegExp(r'\*\*'), '')
      .replaceAll(RegExp(r'^\s*(json|commands?|tool_calls?|plan)\s*:?\s*$', multiLine: true, caseSensitive: false), '')
      .replaceAll(RegExp(r'\n{3,}'), '\n\n').trim();
  return (text: text, steps: steps);
}

/// One line of the conversation.
class ChatLine {
  final bool mine;
  final String text;

  /// What this answer changed, in words, and what became of it: done, undone or failed.
  final List<String> words;
  String state;
  ChatLine(this.mine, this.text, {this.words = const [], this.state = ''});

  /// How the AI hears about it later.
  Map<String, String> get turn => {
        'role': mine ? 'user' : 'assistant',
        'text': [
          if (text.isNotEmpty) text,
          if (words.isNotEmpty)
            switch (state) { 'undone' => 'The user took this back: ', 'failed' => 'This was tried and did not work, nothing was changed: ', _ => 'This was changed: ' } + words.join('; '),
        ].join('\n'),
      };
}

/// The conversation about one open project.
class AgentChat extends ChangeNotifier {
  AgentChat(this.c);
  final EditorController c;
  final lines = <ChatLine>[];
  String? busy;
  String _mark = '';

  /// The last change can be taken back as long as nothing else was changed after it.
  bool canUndo(ChatLine l) => l.state == 'done' && identical(l, lines.where((x) => x.state == 'done').lastOrNull) && c.canUndo && c.mark == _mark;

  void undo(ChatLine l) {
    if (busy != null || !canUndo(l)) return;
    c.undo();
    l.state = 'undone';
    notifyListeners();
  }

  Future<void> send(String wish) async {
    if (busy != null || wish.trim().isEmpty) return;
    lines.add(ChatLine(true, wish.trim()));
    busy = 'Thinking...';
    notifyListeners();
    try {
      lines.add(await _answer());
    } on ServerException catch (e) {
      lines.add(ChatLine(false, e.message));
    }
    busy = null;
    notifyListeners();
  }

  /// A crowded AI often answers a moment later, so it is asked once more without a word.
  Future<({List<Step> steps, String text})> _ask(List<Map<String, String>> talk, List<dynamic> tools) async {
    final model = c.app.model('text').id;
    late final ({List<Map<String, dynamic>> commands, String message, String by}) r;
    try {
      r = await c.app.studio.agent(talk, summaryOf(c), tools, model);
    } on ServerException catch (e) {
      if (!RegExp('No AI model answered|unreadable answer|tool that does not exist').hasMatch(e.message)) rethrow;
      await Future<void>.delayed(StudioServer.pause ~/ 2);
      try {
        r = await c.app.studio.agent(talk, summaryOf(c), tools, model);
      } on ServerException catch (e) {
        if (!e.message.contains('No AI model answered')) rethrow;
        throw const ServerException('The free AI models are too busy at the moment. Please try again in a minute. Nothing was changed.');
      }
    }
    final said = plainly(r.message);
    return (steps: tidy(r.commands.isEmpty ? said.steps : r.commands, tools), text: said.text);
  }

  Future<ChatLine> _answer() async {
    final tools = agentTools();
    final talk = [for (final l in lines.skip(math.max(0, lines.length - 14))) l.turn];
    while (talk.isNotEmpty && talk.first['role'] != 'user') {
      talk.removeAt(0);
    }
    var r = await _ask(talk, tools);
    var steps = r.steps;
    if (steps.isEmpty) return ChatLine(false, r.text.isEmpty ? 'I found nothing to change for that. Try it in other words.' : r.text);
    var wrong = check(c, steps);
    if (wrong != null) {
      // One more chance, with the reason. The plan is told in words: a model that sees code answers with code.
      r = await _ask([
        ...talk,
        {'role': 'assistant', 'text': '${r.text}\n${[for (final s in steps) describe(c, s)].join('; ')}'.trim()},
        {'role': 'user', 'text': 'Automatic check: this plan does not work, $wrong. Call the tools again for the whole corrected plan, or say that it cannot be done.'},
      ], tools);
      steps = r.steps;
      if (steps.isEmpty) return ChatLine(false, r.text.isEmpty ? 'That is not possible. Nothing was changed.' : r.text);
      wrong = check(c, steps);
      if (wrong != null) return ChatLine(false, 'I could not make that change, so nothing was changed.', state: 'failed');
    }
    return _apply(steps, r.text);
  }

  Future<ChatLine> _apply(List<Step> steps, String text) async {
    final words = [for (final s in steps) describe(c, s)], before = c.mark;
    final export = jsonEncode(c.exportChoice);
    final error = await c.applyPlan(steps, (i) {
      busy = words[i];
      notifyListeners();
    });
    if (error != null) return ChatLine(false, 'That did not work, so nothing was changed. $error', words: words, state: 'failed');
    if (c.mark == before) {
      return export == jsonEncode(c.exportChoice)
          ? ChatLine(false, 'Nothing changed: your video is already like that.')
          : ChatLine(false, text, words: words, state: 'set');
    }
    _mark = c.mark;
    // To a place where the change can be seen.
    final at = [for (final s in steps) c.clip((s['params'] as Map)['clipId'] as String?)].nonNulls.toList();
    if (at.isNotEmpty && !at.any((k) => c.playhead.value >= k.startUs && c.playhead.value < k.endUs)) c.seek(at.first.startUs + math.min(500000, at.first.durationUs ~/ 2));
    return ChatLine(false, text, words: words, state: 'done');
  }
}
