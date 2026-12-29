import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/services.dart';

import 'caption_styles.dart';
import 'editor_controller.dart';
import 'media.dart';
import 'project.dart';
import 'takes.dart';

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

/// A filter and its strength for a picture with these average colours, contrast and colourfulness.
(String, double) lookFor(double r, double g, double b, double contrast, double colour) {
  final light = .2126 * r + .7152 * g + .0722 * b, warm = (r - b) / math.max(.05, light);
  if (light < .22) return ('cinema', .45);     // dark: deeper, not brighter
  if (colour < .10) return ('film', .6);       // nearly grey
  if (contrast < .13) return ('vivid', .55);   // flat and misty
  if (warm > .35) return ('sunset', .4);
  if (warm < -.15) return ('cool', .4);
  if (g > r && g > b && colour > .16) return ('forest', .4);
  return ('warm', .35);
}

/// The transition that suits two pictures, judged by their light and colour. Lists are as from [Media.colors].
String transitionFor(List<double> a, List<double> b, int turn) {
  double light(List<double> c) => .2126 * c[0] + .7152 * c[1] + .0722 * c[2];
  final jump = light(b) - light(a);
  final far = [for (var i = 0; i < 3; i++) (a[i] - b[i]).abs()].reduce(math.max);
  if (jump < -.25) return 'fadeBlack';
  if (jump > .25) return 'lightLeak';
  if (far < .05 && (a[4] - b[4]).abs() < .05) return 'dissolve';   // the same place
  if (a[4] + b[4] > .5) return const ['whipPan', 'zoom', 'spin'][turn % 3];
  return const ['slide', 'blur', 'zoom', 'push'][turn % 4];
}

/// How new captions look.
/// Start times for the words of a line. They stay as they are when their number is the same.
List<int> retime(String text, List<int> old, int durationUs) {
  final words = text.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  if (words.length == old.length) return old;
  final total = words.fold(0, (n, w) => n + w.length + 1);
  var before = 0;
  return [
    for (final w in words)
      () {
        final at = durationUs * before ~/ math.max(1, total);
        before += w.length + 1;
        return at;
      }()
  ];
}

/// Words to caption lines, with the time of every word for the highlight.
List<({int startUs, int endUs, String text, List<int> wordsUs})> captionLines(
    List<({String text, double start, double end})> words, {int maxLetters = 24, bool sentences = false}) {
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
    if (line.isNotEmpty && (w.start - line.last.end > (sentences ? 1.5 : .6) || RegExp(r'[.!?…]["”»)]?$').hasMatch(line.last.text))) {
      close();
    } else if (line.isNotEmpty && letters > maxLetters) {
      // A sentence that is too long is cut at a comma when there is one in its second half.
      final comma = sentences ? line.lastIndexWhere((x) => RegExp(r'[,;:]$').hasMatch(x.text)) + 1 : 0;
      if (comma * 2 >= line.length && comma < line.length) {
        final rest = line.sublist(comma);
        line = line.sublist(0, comma);
        close();
        line = rest;
      } else {
        close();
      }
    }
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

  /// Finds the person once; the sliders then bend the picture around the body.
  Future<String?> findBody(Clip c) => _guard(() async {
        final track = await Media.body(c);
        if (track.isEmpty) return 'No person was found. Shoulders and hips must be in the picture';
        return edit('setLook', {'clipId': c.id, 'look': {'body': {'track': track, 'waist': .4}}});
      });

  /// Listens to the video and finds sentences that were started again, and "um".
  Future<({List<BadTake> takes, String? error})> badTakes(void Function(double) onProgress) async {
    final r = await hear('auto', onProgress);
    if (r.error != null || r.words == null) return (takes: const <BadTake>[], error: r.error ?? 'Stopped');
    return (takes: findBadTakes(r.words!), error: null);
  }

  /// Takes stretches of the timeline out of the main clips, as one step.
  String? cutOut(List<BadTake> takes) {
    final commands = <Map<String, Object?>>[];
    for (final c in project.clips) {
      if (!c.isVideo || c.frozen) continue;
      final ranges = [
        for (final t in takes)
          if (t.start * 1e6 < c.endUs && t.end * 1e6 > c.startUs)
            () {
              final a = c.sourceSecond((t.start * 1e6 - c.startUs).clamp(0, c.durationUs).round());
              final b = c.sourceSecond((t.end * 1e6 - c.startUs).clamp(0, c.durationUs).round());
              return {'startSec': math.min(a, b), 'endSec': math.max(a, b)};
            }()
      ]..removeWhere((r) => r['endSec']! - r['startSec']! < .03);
      if (ranges.isNotEmpty) commands.add({'command': 'cutRanges', 'params': {'clipId': c.id, 'ranges': ranges}});
    }
    return commands.isEmpty ? 'There is nothing to cut' : edit('batch', {'commands': commands});
  }

  /// A gentle filter that suits the light and the colours of the first clips, the same for all of them.
  Future<String?> chooseLook() => _guard(() async {
        final some = [for (final c in project.clips) if (c.isVideo || c.isImage) c].take(3).toList();
        if (some.isEmpty) return 'Add a video first';
        final all = [for (final c in some) await Media.colors(c)];
        double mean(int i) => all.fold(0.0, (s, v) => s + v[i]) / all.length;
        final (id, much) = lookFor(mean(0), mean(1), mean(2), mean(3), mean(4));
        return onEveryPicture((c) => [
              {'command': 'setClipProperties', 'params': {'clipId': c.id, 'filter': id, 'filterIntensity': much}}
            ]);
      });

  Future<String?> stabilise(Clip c) => _guard(() async {
        final v = await Media.steady(c);
        if (v.length < 12) return 'This clip is too short to steady';
        double r(double x) => double.parse(x.toStringAsFixed(5));
        return edit('setLook', {
          'clipId': c.id,
          'look': {
            'steady': {
              'path': [for (var i = 0; i + 3 < v.length; i += 4) ...[v[i].round(), r(v[i + 1]), r(v[i + 2])]],
              // Read like the path: the tilt stands where x would be.
              'turn': [for (var i = 0; i + 3 < v.length; i += 4) ...[v[i].round(), r(v[i + 3]), 0]],
            }
          }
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
        final x0 = item.valueAt('x', at), y0 = item.valueAt('y', at), size0 = item.valueAt('scale', at), turn0 = item.valueAt('rotation', at);
        final fx = (x0 - m.valueAt('x', local)) / w + .5, fy = (y0 - m.valueAt('y', local)) / h + .5;
        if (fx < 0 || fx > 1 || fy < 0 || fy > 1) return 'Place it on the thing it should follow';
        if (m.reversed) return 'Tracking works on clips that play forwards';
        final end = math.min(math.min(item.endUs, m.endUs), us + 15000000);
        final path = await Media.track(m, (m.sourceSecond(local) * 1e6).round(), (m.sourceSecond(end - m.startUs) * 1e6).round(), fx, fy, .16);
        if (path.length < 15) return 'There is nothing clear enough to follow here';
        return edit('batch', {
          'commands': [
            for (final n in const ['x', 'y', 'scale', 'rotation']) {'command': 'clearKeyframes', 'params': {'clipId': item.id, 'property': n}},
            for (var i = 0; i + 4 < path.length; i += 5)
              for (final (n, v) in [
                ('x', x0 + (path[i + 1] - path[1]) * w), ('y', y0 + (path[i + 2] - path[2]) * h),
                ('scale', (size0 * path[i + 3]).clamp(.01, 100.0)), ('rotation', turn0 + path[i + 4]),
              ])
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
        if (error != null || !captions) return error;
        final long = selected?.durationUs ?? 0;
        final words = [for (final w in spokenWords(text, marks, long)) (text: w.text, start: w.startUs / 1e6, end: w.endUs / 1e6)];
        if (words.isEmpty) return null;
        return addCaptions(words, atUs: from);
      });

  /// Adds caption lines whose spoken word lights up. With [replace] they take the place of the captions there are.
  String? addCaptions(List<({String text, double start, double end})> words,
      {int atUs = 0, int? maxLetters, bool replace = false, Map<String, Object?>? style, double x = 0, double y = kStoryY, double scale = 1, double rotation = 0}) {
    // Words that build up need whole sentences.
    style ??= kCaptionStyle;
    final whole = style['wordMode'] == 'stack', after = whole ? 1200000 : 250000;
    final lines = captionLines(words, maxLetters: maxLetters ?? (whole ? kSentence : 24), sentences: whole);
    if (lines.isEmpty) return 'No words were found';
    final old = replace ? captions : const <Clip>[];
    // An emptied layer goes away only when the whole edit is done, so the new ones get a layer of their own.
    final track = project.layers.length, first = old.length;
    return edit('batch', {
      'commands': [
        for (final c in old) {'command': 'deleteClip', 'params': {'clipId': c.id}},
        for (final (i, l) in lines.indexed) ...[
          {
            'command': 'addClip',
            'params': {
              'type': 'text', 'text': l.text, 'trackIndex': track,
              'startSec': (atUs + l.startUs) / 1e6,
              // Without a hole until the next one, unless nobody speaks for a while. The engine closes the last bit.
              'durationSec': math.max(frameUs, (i + 1 < lines.length && lines[i + 1].startUs - l.endUs < 1500000 ? lines[i + 1].startUs : l.endUs + after) - l.startUs - frameUs) / 1e6,
              'style': {...style, 'caption': true, 'wordsUs': l.wordsUs},
            }
          },
          {'command': 'setClipProperties', 'params': {'clipId': '\$${first + i * 2}.clipId', 'x': x, 'y': y, 'scale': scale, 'rotation': rotation}},
        ]
      ]
    });
  }

  /// Moves, resizes or turns a caption, and with it all the others unless "Apply to all" is off.
  String? poseCaption(Clip c, Map<String, double> values, {Object? join}) =>
      captionsTogether ? styleCaptions(const {}, place: values, join: join) : edit('setClipProperties', {'clipId': c.id, ...values}, join);

  /// The caption at the playhead or, while captions are being styled, the nearest one.
  Clip? get captionSeen {
    final all = captions, us = playhead.value;
    int away(Clip k) => us < k.startUs ? k.startUs - us : us >= k.endUs ? us - k.endUs + 1 : 0;
    final k = all.isEmpty ? null : all.reduce((a, b) => away(b) < away(a) ? b : a);
    return k == null || away(k) == 0 || peeking ? k : null;
  }

  /// Every caption line, in order.
  List<Clip> get captions => [for (final c in project.all) if (c.isText && c.style['caption'] == true) c]..sort((a, b) => a.startUs.compareTo(b.startUs));

  /// Writes down the speech of the video on the phone itself. [from] is videos, voices or all.
  /// Returns the words found and the language, or an error message. Null words mean that it was stopped.
  /// Without a choice of clips by the user the phone finds out by itself where somebody speaks: in the videos, in added
  /// voices and sounds, or in both. Music and effects from Cutvex are never asked.
  Future<({List<({String text, double start, double end})>? words, String language, String? error})> hear(
      String language, void Function(double) onProgress) async {
    bool video(Clip c) => !c.isAudio && c.hasAudio && !c.frozen;
    bool added(Clip c) => c.isAudio && !c.source.contains(RegExp(r'/(music|sfx)_[a-z_]+\.m4a'));
    final all = project.all;
    final choices = <String, bool Function(Clip)>{
      if (all.any((c) => video(c) && !c.muted)) 'videos': (c) => video(c) && !c.muted,
      if (all.any((c) => added(c) && !c.muted)) 'voices': (c) => added(c) && !c.muted,
    };
    // Everything is silent: then the videos are listened to although they are muted.
    if (choices.isEmpty && all.any(video)) choices['videos'] = video;
    if (choices.isEmpty) return (words: null, language: '', error: 'There is no video or voice with sound in this project.');
    // Copies of the project with only these clips on, never the project itself.
    String only(bool Function(Clip) wanted) {
      final ids = {for (final c in all) if (wanted(c)) c.id};
      final copy = jsonDecode(jsonEncode(project.json)) as Map<String, dynamic>;
      for (final t in copy['tracks'] as List) {
        (t as Map)['muted'] = false;
        for (final c in t['clips'] as List) {
          (c as Map)['muted'] = !ids.contains(c['id']);
        }
      }
      return jsonEncode(copy);
    }

    try {
      final out = await Media.captions({for (final e in choices.entries) e.key: only(e.value)}, language, onProgress);
      if (out == null) return (words: null, language: '', error: null);
      final m = jsonDecode(out) as Map<String, dynamic>;
      final error = m['error'] as String? ?? '';
      return (
        words: [
          for (final w in m['words'] as List)
            (text: (w as List)[0] as String, start: (w[1] as num).toDouble(), end: (w[2] as num).toDouble())
        ],
        language: m['language'] as String? ?? '',
        error: error.isEmpty ? null : error
      );
    } on PlatformException catch (e) {
      return (words: null, language: '', error: e.message ?? 'The speech could not be read on this phone');
    }
  }

  /// Changes the look or place of every caption at once.
  String? styleCaptions(Map<String, Object?> style, {Map<String, double> place = const {}, Object? join}) {
    final all = captions;
    if (all.isEmpty) return null;
    return edit('batch', {
      'commands': [
        for (final c in all)
          {'command': 'setClipProperties', 'params': {'clipId': c.id, if (style.isNotEmpty) 'style': style, ...place}}
      ]
    }, join);
  }

  /// Puts the same words into shorter or longer captions. The looks and the place stay.
  String? regroupCaptions(int maxLetters, Map<String, Object?> style, {double? y}) {
    final old = captions;
    if (old.isEmpty) return null;
    final words = [
      for (final c in old)
        for (final (i, w) in c.text.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList().indexed)
          () {
            final t = ((c.style['wordsUs'] as List?) ?? const []).cast<int>();
            final from = i < t.length ? t[i] : c.durationUs * i ~/ (i + 1), to = i + 1 < t.length ? t[i + 1] : c.durationUs;
            return (text: w, start: (c.startUs + from) / 1e6, end: (c.startUs + math.max(from + 50000, math.min(to, from + 900000))) / 1e6);
          }()
    ];
    final first = old.first;
    return addCaptions(words, maxLetters: maxLetters, replace: true, style: {...first.style, ...style}..remove('wordsUs'),
        x: first.prop('x'), y: y ?? first.prop('y'), scale: first.prop('scale'), rotation: first.prop('rotation'));
  }

  /// New words for one line. Unchanged counts keep their times; otherwise they are shared out by length.
  String? rewriteCaption(Clip c, String text) {
    final clean = text.trim().replaceAll(RegExp(r'[ \t]+'), ' ');
    if (clean.isEmpty) return edit('deleteClip', {'clipId': c.id});
    return edit('setClipProperties', {
      'clipId': c.id,
      'text': clean,
      'style': {'wordsUs': retime(clean, (c.style['wordsUs'] as List?)?.cast<int>() ?? const [], c.durationUs)},
    });
  }

  /// Cuts a line in two before its word number [word].
  String? splitCaption(Clip c, int word) {
    final words = c.text.split(RegExp(r'\s+'));
    if (word < 1 || word >= words.length) return 'Put the cursor between two words first';
    final times = retime(words.join(' '), (c.style['wordsUs'] as List?)?.cast<int>() ?? const [], c.durationUs);
    final cut = (times[word] / frameUs).round() * frameUs;
    if (cut < 100000 || c.durationUs - cut < 100000) return 'This line is too short to split';
    return edit('batch', {
      'commands': [
        {'command': 'trimClip', 'params': {'clipId': c.id, 'sourceOutSec': (c.inUs + cut - frameUs) / 1e6}},
        {'command': 'setClipProperties', 'params': {'clipId': c.id, 'text': words.take(word).join(' '), 'style': {'wordsUs': times.take(word).toList()}}},
        {
          'command': 'addClip',
          'params': {
            'type': 'text', 'text': words.skip(word).join(' '), 'trackIndex': c.trackIndex,
            'startSec': (c.startUs + cut) / 1e6, 'durationSec': (c.durationUs - cut) / 1e6,
            'style': {...c.style, 'wordsUs': [for (final t in times.skip(word)) math.max(0, t - cut)]},
          }
        },
        {
          'command': 'setClipProperties',
          'params': {'clipId': r'$2.clipId', for (final n in const ['x', 'y', 'scale', 'rotation', 'opacity']) n: c.prop(n)}
        },
      ]
    });
  }

  /// Makes one line of a caption and the one after it.
  String? joinCaption(Clip c) {
    final all = captions, i = all.indexWhere((x) => x.id == c.id);
    if (i < 0 || i + 1 >= all.length) return 'This is the last line';
    final next = all[i + 1];
    if (next.trackIndex != c.trackIndex) return 'The next line is on another layer';
    final shift = next.startUs - c.startUs, text = '${c.text} ${next.text}';
    return edit('batch', {
      'commands': [
        {'command': 'deleteClip', 'params': {'clipId': next.id}},
        {'command': 'trimClip', 'params': {'clipId': c.id, 'sourceOutSec': (c.inUs + next.endUs - c.startUs) / 1e6}},
        {
          'command': 'setClipProperties',
          'params': {
            'clipId': c.id,
            'text': text,
            'style': {
              'wordsUs': [
                ...retime(c.text, (c.style['wordsUs'] as List?)?.cast<int>() ?? const [], c.durationUs),
                for (final t in retime(next.text, (next.style['wordsUs'] as List?)?.cast<int>() ?? const [], next.durationUs)) t + shift
              ]
            }
          }
        },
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

  /// A transition for every seam without one, chosen by what the two pictures look like.
  Future<String?> placeTransitions() => _guard(() async {
        final m = project.clips;
        if (m.length < 2) return 'Add at least two clips first';
        final seams = [
          for (var i = 0; i + 1 < m.length; i++)
            if (m[i].transition == null && math.min(m[i].durationUs, m[i + 1].durationUs) >= 700000 && m[i].source != m[i + 1].source) i
        ];
        if (seams.isEmpty) return 'Every suitable seam already has a transition';
        final looks = <String, List<double>>{};
        for (final i in {for (final s in seams) ...[s, s + 1]}) {
          looks[m[i].source] ??= await Media.colors(m[i]);
        }
        return edit('batch', {
          'commands': [
            for (final (n, i) in seams.indexed)
              {
                'command': 'setTransition',
                'params': {
                  'clipId': m[i].id,
                  'type': math.min(m[i].durationUs, m[i + 1].durationUs) < 1500000 ? 'dissolve' : transitionFor(looks[m[i].source]!, looks[m[i + 1].source]!, n),
                  'durationSec': .5,
                }
              }
          ]
        });
      });

  /// Silence out, colours matched, a gentle look, transitions, captions when somebody speaks, and music under it.
  /// Returns what was done. [onStep] hears what is being worked on.
  Future<List<String>> polish([void Function(String)? onStep]) async {
    final done = <String>[];
    onStep?.call('Cutting silence');
    for (final id in [for (final c in project.clips) if (c.isVideo && c.hasAudio && !c.muted) c.id]) {
      final c = clip(id);
      final before = project.durationUs;
      if (c != null && await removeSilence(c) == null) done.add('Cut ${((before - project.durationUs) / 1e6).toStringAsFixed(1)} s of silence');
    }
    onStep?.call('Matching colours');
    final seen = <String>{};
    final others = [for (final c in project.clips.skip(1)) if (c.source != project.clips.first.source && seen.add(c.source)) c.id];
    var matched = 0;
    for (final id in others) {
      final c = clip(id);
      if (c != null && await matchTo(c, project.clips.first) == null) matched++;
    }
    if (matched > 0) done.add('Matched the colours of $matched clip${matched == 1 ? '' : 's'}');
    if (project.clips.every((c) => c.json['filter'] == '') && await chooseLook() == null) done.add('Added a gentle filter');
    onStep?.call('Choosing transitions');
    if (await placeTransitions() == null) done.add('Added transitions');
    if (captions.isEmpty && project.all.any((c) => c.hasAudio && !c.muted)) {
      onStep?.call('Listening for speech');
      final r = await hear('auto', (v) => onStep?.call('Listening for speech, ${(v * 100).round()}%'));
      if (r.words != null && r.words!.length > 3 && addCaptions(r.words!) == null) done.add('Added captions');
    }
    if (!project.all.any((c) => c.isAudio)) {
      if (await addSound(await app.soundFile('music_sunny_walk'), music: true, fit: true) == null) {
        edit('setSound', {'clipId': selectedId, 'duck': true});
        edit('setClipProperties', {'clipId': selectedId, 'volume': .5});
        done.add('Added music that steps back for speech');
      }
    }
    return done;
  }
}
