import 'dart:math' as math;

import 'package:flutter/services.dart';

import 'editor_controller.dart';
import 'media.dart';
import 'project.dart';

/// Quiet stretches of a sound in seconds of the file. [peaks] holds 25 values a second.
List<({double start, double end})> findSilence(List<int> peaks, {double from = 0, double? to, double shortest = .45}) {
  final a = (from * 25).floor(), b = math.min(peaks.length, ((to ?? 1e9) * 25).ceil());
  if (b - a < 10) return const [];
  final sorted = peaks.sublist(a, b)..sort();
  // Between the room noise and normal speech, whatever the recording level is.
  final low = sorted[(sorted.length * .1).floor()], high = sorted[(sorted.length * .9).floor()];
  if (high < 8) return const [];
  final limit = math.min(low + (high - low) * .16 + 2, high * .35);
  final out = <({double start, double end})>[];
  var start = -1;
  for (var i = a; i <= b; i++) {
    final quiet = i < b && peaks[i] <= limit;
    if (quiet && start < 0) start = i;
    if (!quiet && start >= 0) {
      // Keeps a breath of air on both sides of the words.
      final s = start / 25 + (start == a ? 0 : .12), e = i / 25 - (i == b ? 0 : .1);
      if (e - s >= shortest - .22 && (i - start) / 25 >= shortest) out.add((start: s, end: e));
      start = -1;
    }
  }
  return out;
}

/// Adjustments that bring one picture closer to another. Both are [r, g, b, contrast, colour].
Map<String, double> matchColors(List<double> mine, List<double> goal) {
  double luma(List<double> c) => .2126 * c[0] + .7152 * c[1] + .0722 * c[2];
  double part(double v, double k) => (v * k).clamp(-.8, .8).toDouble();
  final light = math.log(math.max(.02, luma(goal)) / math.max(.02, luma(mine))) / math.ln2;
  double warmth(List<double> c) => (c[0] - c[2]) / math.max(.05, luma(c));
  return {
    'brightness': part(light, .7),
    'contrast': part(goal[3] / math.max(.03, mine[3]) - 1, .5),
    'temperature': part(warmth(goal) - warmth(mine), 1),
    'saturation': part(goal[4] / math.max(.03, mine[4]) - 1, .4),
  };
}

/// How much brighter each frame must be so that the light stays calm. [v] is a flat list of time and
/// brightness, and so is the answer. Cuts and real changes of light stay as they are.
List<double> calmLight(List<double> v) {
  final n = v.length ~/ 2;
  final logs = [for (var i = 0; i < n; i++) math.log(math.max(2, v[i * 2 + 1]))];
  final out = <double>[];
  for (var i = 0; i < n; i++) {
    var sum = 0.0, total = 0.0;
    // Outwards from this frame, and never past a lasting jump.
    for (final side in const [-1, 1]) {
      for (var k = side < 0 ? 1 : 0; k <= 15; k++) {
        final j = i + side * k;
        if (j < 0 || j >= n) break;
        if ((logs[j] - logs[i]).abs() > .45 && j + side >= 0 && j + side < n && (logs[j + side] - logs[i]).abs() > .45) break;
        if ((logs[j] - logs[i]).abs() > .45) continue;
        final w = math.exp(-k * k / 72);
        sum += logs[j] * w;
        total += w;
      }
    }
    out
      ..add(v[i * 2].roundToDouble())
      ..add(double.parse(math.exp(sum / total - logs[i]).clamp(.6, 1.6).toStringAsFixed(3)));
  }
  return out;
}

/// Words to caption lines, with the time of every word for the highlight.
List<({int startUs, int endUs, String text, List<int> wordsUs})> captionLines(
    List<({String text, double start, double end})> words, {int maxLetters = 24}) {
  final out = <({int startUs, int endUs, String text, List<int> wordsUs})>[];
  var line = <({String text, double start, double end})>[];
  void close() {
    if (line.isEmpty) return;
    final s = (line.first.start * 1e6).round();
    out.add((
      startUs: s,
      endUs: math.max(s + 200000, (line.last.end * 1e6).round()),
      text: line.map((w) => w.text).join(' '),
      wordsUs: [for (final w in line) (w.start * 1e6).round() - s]
    ));
    line = [];
  }

  for (final w in words) {
    if (w.text.isEmpty) continue;
    final letters = line.fold(0, (n, x) => n + x.text.length + 1) + w.text.length;
    if (line.isNotEmpty && (letters > maxLetters || w.start - line.last.end > .6 || RegExp(r'[.!?]$').hasMatch(line.last.text))) close();
    line.add(w);
  }
  close();
  return out;
}

/// Tools that recognise something. Each returns an error message, or null.
extension SmartTools on EditorController {
  Future<String?> _guard(Future<String?> Function() work) async {
    try {
      return await work();
    } on PlatformException catch (e) {
      return e.message ?? 'This did not work on this phone';
    }
  }

  Future<String?> removeSilence(Clip c) => _guard(() async {
        if (!c.onMain || !c.hasAudio) return 'Choose a main clip with sound';
        final quiet = findSilence(await Media.peaks(c.source, 25), from: c.inUs / 1e6, to: c.outUs / 1e6);
        if (quiet.isEmpty) return 'No silence was found in this clip';
        return edit('cutRanges', {
          'clipId': c.id,
          'ranges': [for (final q in quiet) {'startSec': q.start, 'endSec': q.end}]
        });
      });

  /// Marks faces once; blur and retouch then follow them.
  Future<String?> withFaces(Clip c, Map<String, Object?> look) => _guard(() async {
        var faces = c.look['faces'] as List?;
        if (faces == null) {
          faces = await Media.faces(c);
          if (!faces.any((f) => ((f as Map)['b'] as List).isNotEmpty)) return 'No faces were found in this clip';
        }
        return edit('setLook', {'clipId': c.id, 'look': {'faces': faces, ...look}});
      });

  Future<String?> stabilise(Clip c) => _guard(() async {
        final path = await Media.steady(c);
        if (path.length < 9) return 'This clip is too short to steady';
        return edit('setLook', {
          'clipId': c.id,
          'look': {'steady': {'path': [for (final (i, v) in path.indexed) i % 3 == 0 ? v.round() : double.parse(v.toStringAsFixed(5))]}}
        });
      });

  Future<String?> removeFlicker(Clip c) => _guard(() async {
        final gain = calmLight(await Media.brightness(c));
        if (gain.length < 20) return 'This clip is too short';
        if ([for (var i = 1; i < gain.length; i += 2) (gain[i] - 1).abs()].every((x) => x < .012)) return 'No flicker was found in this clip';
        return edit('setLook', {'clipId': c.id, 'look': {'flicker': {'gain': [for (final (i, x) in gain.indexed) i.isEven ? x.round() : x]}}});
      });

  Future<String?> matchTo(Clip c, Clip goal) => _guard(() async {
        final change = matchColors(await Media.colors(c), await Media.colors(goal));
        return edit('batch', {
          'commands': [
            for (final e in change.entries)
              {
                'command': 'setAdjustment',
                'params': {
                  'clipId': c.id, 'name': e.key,
                  'value': (((goal.json['adjustments'] as Map)[e.key] as num? ?? 0) + e.value).clamp(-1, 1),
                }
              },
          ]
        });
      });

  /// Fills the canvas and pans so that the largest face stays in view.
  Future<String?> reframe(Clip c) => _guard(() async {
        final canvas = project.aspect, a = c.shownAspect;
        final fill = a >= canvas ? a / canvas : canvas / a;
        final faces = await Media.faces(c);
        final wide = a >= canvas;
        final room = (fill - 1) / 2;
        final points = <(int, double)>[];
        double? last;
        for (final f in faces) {
          final boxes = ((f as Map)['b'] as List).cast<List<dynamic>>();
          if (boxes.isEmpty) continue;
          final b = boxes.reduce((x, y) => (x[2] as num) * (x[3] as num) >= (y[2] as num) * (y[3] as num) ? x : y);
          final at = (b[wide ? 0 : 1] as num).toDouble();
          // Slow camera: small movements of the head are ignored.
          final goal = last == null ? at : last + (at - last) * .3;
          last = goal;
          final local = c.localUs((f['t'] as int));
          if (points.isEmpty || local - points.last.$1 >= 500000) points.add((local, ((.5 - goal) * fill).clamp(-room, room).toDouble()));
        }
        final axis = wide ? 'x' : 'y';
        final error = edit('batch', {
          'commands': [
            {'command': 'setClipProperties', 'params': {'clipId': c.id, 'x': 0, 'y': 0, 'rotation': 0, 'scale': fill}},
            for (final (t, v) in points)
              {'command': 'setKeyframe', 'params': {'clipId': c.id, 'property': axis, 'value': v, 'clipTimeSec': t.clamp(0, c.durationUs) / 1e6}},
          ]
        });
        return error ?? (points.isEmpty ? 'No face was found, so the middle of the picture is shown' : null);
      });

  /// Pins a layer to whatever lies under it, from the playhead on.
  Future<String?> follow(Clip item) => _guard(() async {
        final us = playhead.value;
        Clip? under;
        for (final m in project.clips) {
          if (us >= m.startUs && us < m.endUs && m.isVideo && !m.frozen) under = m;
        }
        if (under == null) return 'Move the playhead to a video clip first';
        final m = under;
        final canvas = project.aspect, a = m.shownAspect, local = us - m.startUs, k = m.valueAt('scale', local);
        final w = (a >= canvas ? 1.0 : a / canvas) * k, h = (a >= canvas ? canvas / a : 1.0) * k;
        final at = (us - item.startUs).clamp(0, item.durationUs).toInt();
        final x0 = item.valueAt('x', at), y0 = item.valueAt('y', at);
        final fx = (x0 - m.valueAt('x', local)) / w + .5, fy = (y0 - m.valueAt('y', local)) / h + .5;
        if (fx < 0 || fx > 1 || fy < 0 || fy > 1) return 'Place it on the thing it should follow';
        if (m.reversed) return 'Tracking works on clips that play forwards';
        final end = math.min(math.min(item.endUs, m.endUs), us + 15000000);
        final path = await Media.track(m, (m.sourceSecond(local) * 1e6).round(), (m.sourceSecond(end - m.startUs) * 1e6).round(), fx, fy, .16);
        if (path.length < 9) return 'There is nothing clear enough to follow here';
        return edit('batch', {
          'commands': [
            for (final n in const ['x', 'y']) {'command': 'clearKeyframes', 'params': {'clipId': item.id, 'property': n}},
            for (var i = 0; i + 2 < path.length; i += 3)
              for (final (n, v) in [('x', x0 + (path[i + 1] - path[1]) * w), ('y', y0 + (path[i + 2] - path[2]) * h)])
                {
                  'command': 'setKeyframe',
                  'params': {
                    'clipId': item.id, 'property': n, 'value': v,
                    'clipTimeSec': (m.startUs + m.localUs(path[i].round()) - item.startUs).clamp(0, item.durationUs) / 1e6,
                  }
                }
          ]
        });
      });

  Future<String?> cleanSound(Clip c, String mode) => _guard(() async {
        if (mode.isEmpty) return edit('setSound', {'clipId': c.id, 'file': ''});
        final path = app.projectFile(draftId, '$mode${DateTime.now().millisecondsSinceEpoch}.wav');
        await Media.clean(c.source, path, mode);
        return edit('setSound', {'clipId': c.id, 'file': Uri.file(path).toString()});
      });

  Future<String?> speak(String text, String language, double rate, double pitch, {required bool captions}) => _guard(() async {
        final path = app.projectFile(draftId, 'speech${DateTime.now().millisecondsSinceEpoch}.wav');
        final from = playhead.value >= project.durationUs - 200000 ? 0 : playhead.value;
        final marks = await Media.speak(text, path, language, rate, pitch);
        final error = await addSound(Uri.file(path).toString(), atUs: from);
        if (error != null || !captions || marks.length < 6) return error;
        final words = [
          for (var i = 0; i + 2 < marks.length; i += 3)
            (
              text: text.substring(marks[i], marks[i + 1]),
              start: marks[i + 2] / 1e6,
              end: (i + 5 < marks.length ? marks[i + 5] : marks[i + 2] + 400000) / 1e6
            )
        ];
        return addCaptions(words, atUs: from);
      });

  /// Adds caption lines whose spoken word lights up.
  String? addCaptions(List<({String text, double start, double end})> words, {int atUs = 0}) {
    final lines = captionLines(words);
    if (lines.isEmpty) return 'No words were found';
    final track = project.layers.length;
    return edit('batch', {
      'commands': [
        for (final (i, l) in lines.indexed) ...[
          {
            'command': 'addClip',
            'params': {
              'type': 'text', 'text': l.text, 'trackIndex': track,
              'startSec': (atUs + l.startUs) / 1e6,
              'durationSec': math.max(frameUs, (i + 1 < lines.length ? math.min(l.endUs + 250000, lines[i + 1].startUs) : l.endUs + 250000) - l.startUs - frameUs) / 1e6,
              'style': {'size': .075, 'bold': true, 'font': 'sans-serif-black', 'stroke': .08, 'strokeColor': '#000000', 'wordsUs': l.wordsUs},
            }
          },
          {'command': 'setClipProperties', 'params': {'clipId': '\$${i * 2}.clipId', 'y': .3}},
        ]
      ]
    });
  }

  /// Translates every text, as a second line or in its place.
  Future<String?> translateTexts(String from, String to, {required bool both}) => _guard(() async {
        final texts = [for (final l in project.layers) if (l.kind == 'text') ...l.clips];
        if (texts.isEmpty) return 'There is no text to translate';
        final out = await Media.translate([for (final t in texts) t.text.split('\n').join(' ')], from, to);
        return edit('batch', {
          'commands': [
            for (final (i, t) in texts.indexed)
              {'command': 'setClipProperties', 'params': {'clipId': t.id, 'text': both ? '${t.text}\n${out[i]}' : out[i], 'style': {'wordsUs': both ? t.style['wordsUs'] : null}}}
          ]
        });
      });

  /// Different transitions for hard cuts, calm ones for short clips.
  String? placeTransitions() {
    final m = project.clips;
    if (m.length < 2) return 'Add at least two clips first';
    const lively = ['whipPan', 'zoom', 'dissolve', 'lightLeak', 'slide', 'blur', 'spin'];
    var n = 0;
    final commands = [
      for (var i = 0; i + 1 < m.length; i++)
        if (m[i].transition == null && math.min(m[i].durationUs, m[i + 1].durationUs) >= 700000 && m[i].source != m[i + 1].source)
          {
            'command': 'setTransition',
            'params': {
              'clipId': m[i].id,
              'type': math.min(m[i].durationUs, m[i + 1].durationUs) < 1500000 ? 'dissolve' : lively[n++ % lively.length],
              'durationSec': .5,
            }
          }
    ];
    return commands.isEmpty ? 'Every suitable seam already has a transition' : edit('batch', {'commands': commands});
  }

  /// Silence out, colours matched, transitions in, music under it. Returns what was done.
  Future<List<String>> polish() async {
    final done = <String>[];
    for (final id in [for (final c in project.clips) if (c.isVideo && c.hasAudio && !c.muted) c.id]) {
      final c = clip(id);
      final before = project.durationUs;
      if (c != null && await removeSilence(c) == null) done.add('Cut ${((before - project.durationUs) / 1e6).toStringAsFixed(1)} s of silence');
    }
    final seen = <String>{};
    final others = [for (final c in project.clips.skip(1)) if (c.source != project.clips.first.source && seen.add(c.source)) c.id];
    var matched = 0;
    for (final id in others) {
      final c = clip(id);
      if (c != null && await matchTo(c, project.clips.first) == null) matched++;
    }
    if (matched > 0) done.add('Matched the colours of $matched clip${matched == 1 ? '' : 's'}');
    if (placeTransitions() == null) done.add('Added transitions');
    if (!project.all.any((c) => c.isAudio)) {
      if (await addSound(await app.soundFile('music_sunny_walk'), music: true) == null) {
        edit('setSound', {'clipId': selectedId, 'duck': true});
        edit('setClipProperties', {'clipId': selectedId, 'volume': .5});
        done.add('Added music that steps back for speech');
      }
    }
    return done;
  }
}
