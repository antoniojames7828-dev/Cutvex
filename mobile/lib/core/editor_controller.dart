import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import 'app_state.dart';
import 'engine.dart';
import 'media.dart';
import 'project.dart';
import 'subtitles.dart';

/// Connects one open project: engine state, native preview and playhead.
class EditorController extends ChangeNotifier {
  EditorController(this.app, this.draftId, TickerProvider vsync) {
    engine.open(app.draftPath(draftId));
    _read();
    playhead.value = project.playheadUs;
    _ticker = vsync.createTicker(_onTick);
    _events = _playerEvents.receiveBroadcastStream().listen(_onPlayer, onError: (_) {});
  }

  static const _player = MethodChannel('cutvex/player');
  static const _playerEvents = EventChannel('cutvex/player/events');

  final AppState app;
  final String draftId;
  final engine = CutvexEngine();
  late Project project;

  /// Timeline position in microseconds. Separate so playback never rebuilds the whole screen.
  final playhead = ValueNotifier<int>(0);
  int? textureId;
  String? selectedId;
  bool canUndo = false, canRedo = false;
  bool playing = false, importing = false;
  String? playerError;

  /// Effects this phone cannot draw. The video is shown without them.
  List<String> missing = const [];

  late final Ticker _ticker;
  late final StreamSubscription<dynamic> _events;
  int _basePos = 0;
  final _sinceBase = Stopwatch();
  bool _closed = false;
  ({int start, int end})? _loop;

  Clip? clip(String? id) {
    for (final c in project.all) {
      if (c.id == id) return c;
    }
    return null;
  }

  Clip? get selected => clip(selectedId);

  /// What a tool acts on: the selected clip, or else the main clip under the playhead.
  Clip? get target => selected ?? mainHere;

  /// The main clip under the playhead.
  Clip? get mainHere => project.clips.isEmpty ? null : project.clips[project.indexAt(playhead.value)];

  int get frameUs => (1000000 / project.fps).round();

  /// The start of the frame at this moment. The engine rounds to whole frames; rounding down here first
  /// keeps a new layer from ending after the video.
  int _wholeFrame(int us) => ((us * project.fps + 500) ~/ 1000000 * 1000000 / project.fps).round();

  void _read() {
    project = Project.fromJson(engine.run('getProject'));
    if (selected == null) selectedId = null;
  }

  Future<void> start() async {
    textureId = await _player.invokeMethod<int>('create');
    if (_closed) return;
    await _show();
    notifyListeners();
  }

  // ---------------------------------------------------------------- edits

  /// Result of the last successful [edit].
  Map<String, dynamic> result = const {};

  /// Runs a command and refreshes the screen. Returns an error message, or null.
  String? edit(String command, [Map<String, Object?> params = const {}]) {
    try {
      result = engine.run(command, params);
    } on EngineException catch (e) {
      return e.message;
    }
    canUndo = true;
    canRedo = false;
    _changed();
    return null;
  }

  void undo() => _history('undo');
  void redo() => _history('redo');
  void _history(String which) {
    try {
      final r = engine.run(which);
      canUndo = r['canUndo'] as bool;
      canRedo = r['canRedo'] as bool;
      _changed();
    } on EngineException {
      return;
    }
  }

  void _changed() {
    _read();
    _loop = null;
    _stopClock();
    playhead.value = math.min(playhead.value, project.durationUs);
    unawaited(_show());
    notifyListeners();
  }

  Future<(List<Map<String, Object?>>, List<String>)> _probe(List<String> uris) async {
    importing = true;
    notifyListeners();
    final good = <Map<String, Object?>>[], failed = <String>[];
    for (final uri in uris) {
      try {
        final m = await Media.probe(uri);
        good.add({
          'type': m.type, 'source': uri, 'width': m.width, 'height': m.height,
          if (m.type == 'video') 'sourceDurationSec': m.durationUs / 1e6,
          if (m.type == 'video') 'hasAudio': m.hasAudio,
        });
      } on PlatformException catch (e) {
        failed.add(e.message ?? 'unknown file');
      }
    }
    importing = false;
    if (!_closed) notifyListeners();
    return (good, failed);
  }

  /// Appends files after the last clip. Returns the problems of files that could not be used.
  Future<List<String>> addMedia(List<String> uris) async {
    final (good, failed) = await _probe(uris);
    if (_closed || good.isEmpty) return failed;
    final error = edit('batch', {
      'commands': [
        if (project.clips.isEmpty)
          {
            'command': 'setCanvas',
            'params': {'ratio': closestRatio(good.first['width'] as int, good.first['height'] as int)}
          },
        for (final p in good) {'command': 'addClip', 'params': p},
      ]
    });
    if (error != null) failed.add(error);
    _writeCover();
    return failed;
  }

  /// Puts files on a layer above the video at the playhead, in their own shape.
  Future<List<String>> addOverlay(List<String> uris) async {
    final (good, failed) = await _probe(uris);
    if (_closed) return failed;
    for (final p in good) {
      final total = project.durationUs;
      var length = p['type'] == 'video' ? ((p['sourceDurationSec'] as double) * 1e6).round() : 3000000;
      final from = _wholeFrame(math.max<int>(0, math.min<int>(playhead.value, total - math.min<int>(length, 1000000))));
      length = math.min<int>(length, math.max<int>(500000, total - from));
      final error = edit('batch', {
        'commands': [
          {
            'command': 'addClip',
            'params': {
              ...p,
              'durationSec': length / 1e6,
              'startSec': from / 1e6,
              // A frame of room, because start times snap to whole frames.
              'trackIndex': project.layerWithRoom('overlay', from - frameUs, from + length + frameUs),
            }
          },
          {
            'command': 'setClipProperties',
            'params': {'clipId': r'$0.clipId', 'scale': .5}
          },
        ]
      });
      if (error != null) {
        failed.add(error);
      } else {
        select(((result['results'] as List).first as Map)['clipId'] as String);
        // Start times snap to whole frames, which can be just past the playhead.
        if (selected != null && playhead.value < selected!.startUs) seek(selected!.startUs);
      }
    }
    return failed;
  }

  /// Adds something that floats above the video at the playhead and selects it.
  String? _float(Map<String, Object?> clip, String kind, {Map<String, Object?> props = const {}, double seconds = 3}) {
    final total = project.durationUs;
    final from = _wholeFrame(math.max<int>(0, math.min<int>(playhead.value, total - 1000000)));
    // Never longer than the video, which would add black at the end.
    final length = math.min<int>((seconds * 1e6).round(), math.max<int>(500000, total - from));
    final error = edit('batch', {
      'commands': [
        {
          'command': 'addClip',
          'params': {
            ...clip,
            'startSec': from / 1e6,
            'durationSec': length / 1e6,
            'trackIndex': project.layerWithRoom(kind, from - frameUs, from + length + frameUs),
          }
        },
        if (props.isNotEmpty)
          {
            'command': 'setClipProperties',
            'params': {'clipId': r'$0.clipId', ...props}
          },
      ]
    });
    if (error == null) {
      select(((result['results'] as List).first as Map)['clipId'] as String);
      // Past the entry animation, so the new item can be seen.
      final c = selected!;
      seek(c.startUs + math.min<int>(700000, c.durationUs ~/ 2));
    }
    return error;
  }

  String? addText(String text, Map<String, Object?> style, {Map<String, Object?> props = const {}}) =>
      _float({'type': 'text', 'text': text, 'style': style}, 'text', props: props);

  String? addAdjustment() => _float({'type': 'adjust'}, 'overlay', seconds: 86400);

  /// Places a clip. A clip with keyframes gets a new one at the playhead instead of losing them.
  String? pose(Clip c, Map<String, double> values, {String ease = 'easeInOut'}) {
    if (!c.animated) return edit('setClipProperties', {'clipId': c.id, ...values});
    return addKeyframe(c, values: values, ease: ease);
  }

  String? addKeyframe(Clip c, {Map<String, double> values = const {}, String ease = 'easeInOut'}) {
    final at = keyframeHere(c) ?? (playhead.value - c.startUs).clamp(0, c.durationUs).toInt();
    return edit('batch', {
      'commands': [
        for (final name in const ['x', 'y', 'scale', 'rotation', 'opacity'])
          {
            'command': 'setKeyframe',
            'params': {
              'clipId': c.id, 'property': name, 'value': values[name] ?? c.valueAt(name, at),
              'clipTimeSec': at / 1e6, 'ease': ease,
            }
          }
      ]
    });
  }

  /// Time of the keyframe under the playhead, counted from the clip's start, or null.
  int? keyframeHere(Clip c) {
    final at = playhead.value - c.startUs;
    for (final t in c.keyframeTimes) {
      if ((t - at).abs() <= frameUs ~/ 2) return t;
    }
    return null;
  }

  /// The keyframe button: adds one at the playhead, or removes the one that is there.
  String? toggleKeyframe(Clip c) {
    final here = keyframeHere(c);
    return here == null ? addKeyframe(c) : edit('removeKeyframe', {'clipId': c.id, 'clipTimeSec': here / 1e6});
  }

  /// Cuts edges off a clip while the rest of its picture stays where it is on the canvas.
  /// [dx] and [dy] move the middle; [grow] is the new size divided by the old one.
  String? crop(Clip c, List<double> edges, double dx, double dy, double grow) {
    final at = (playhead.value - c.startUs).clamp(0, c.durationUs).toInt();
    return edit('batch', {
      'commands': [
        {
          'command': 'setLook',
          'params': {'clipId': c.id, 'look': {'crop': edges.every((v) => v < .002) ? null : edges}}
        },
        for (final (name, by) in [('x', dx), ('y', dy), ('scale', grow)])
          if (c.keyframes(name).isEmpty)
            {
              'command': 'setClipProperties',
              'params': {'clipId': c.id, name: name == 'scale' ? c.valueAt(name, at) * by : c.valueAt(name, at) + by}
            }
          else
            for (final k in c.keyframes(name).cast<Map<dynamic, dynamic>>())
              {
                'command': 'setKeyframe',
                'params': {
                  'clipId': c.id, 'property': name, 'clipTimeSec': (k['tUs'] as int) / 1e6, 'ease': k['ease'],
                  'value': name == 'scale' ? (k['v'] as num) * by : (k['v'] as num) + by,
                }
              },
      ]
    });
  }

  String? toggleMute(Clip c) {
    if (!c.hasAudio) return 'This clip has no sound';
    return edit('setClipProperties', {'clipId': c.id, 'muted': !c.muted});
  }

  String? clearAnimation(Clip c) {
    final at = (playhead.value - c.startUs).clamp(0, c.durationUs).toInt();
    return edit('setClipProperties', {
      'clipId': c.id,
      for (final name in const ['x', 'y', 'scale', 'rotation', 'opacity']) name: c.valueAt(name, at),
    });
  }

  /// Turns strokes drawn on the canvas into a mask that sticks to the clip.
  String? paintMask(Clip c, List<Map<String, Object?>> strokes) {
    final at = (playhead.value - c.startUs).clamp(0, c.durationUs).toInt();
    final canvas = project.aspect, a = c.shownAspect, k = c.valueAt('scale', at);
    final w = (a >= canvas ? 1.0 : a / canvas) * k * canvas, h = (a >= canvas ? canvas / a : 1.0) * k;
    final turn = -c.valueAt('rotation', at) * math.pi / 180;
    final old = (c.look['mask'] as Map?)?['type'] == 'paint' ? ((c.look['mask'] as Map)['strokes'] as List? ?? const []) : const <dynamic>[];
    return edit('setLook', {
      'clipId': c.id,
      'look': {
        'mask': {
          'type': 'paint',
          'strokes': [
            ...old,
            for (final s in strokes)
              {
                ...s,
                'width': (s['width']! as double) * math.min(canvas, 1) / math.min(w, h),
                'points': [
                  for (final (i, _) in (s['points']! as List<double>).indexed)
                    if (i.isEven) ...() {
                      final q = s['points']! as List<double>;
                      final x = (q[i] - .5 - c.valueAt('x', at)) * canvas, y = q[i + 1] - .5 - c.valueAt('y', at);
                      return [
                        (x * math.cos(turn) - y * math.sin(turn)) / w + .5,
                        (x * math.sin(turn) + y * math.cos(turn)) / h + .5,
                      ];
                    }()
                ],
              }
          ],
        }
      }
    });
  }

  /// Slow zoom or drift over the whole clip.
  String? drift(Clip c, {double fromScale = 1, double toScale = 1.2, double fromX = 0, double toX = 0}) {
    final base = c.valueAt('scale', 0);
    return edit('batch', {
      'commands': [
        for (final name in const ['x', 'y', 'scale', 'rotation'])
          {
            'command': 'clearKeyframes',
            'params': {'clipId': c.id, 'property': name}
          },
        for (final (t, k, x) in [(0.0, fromScale, fromX), (c.durationUs / 1e6, toScale, toX)]) ...[
          {
            'command': 'setKeyframe',
            'params': {'clipId': c.id, 'property': 'scale', 'value': base * k, 'clipTimeSec': t}
          },
          {
            'command': 'setKeyframe',
            'params': {'clipId': c.id, 'property': 'x', 'value': c.prop('x') + x, 'clipTimeSec': t}
          },
        ]
      ]
    });
  }

  String? addSticker(String emoji) => _float(
      {'type': 'sticker', 'source': 'emoji:$emoji', 'width': 512, 'height': 512, 'style': {'in': 'pop'}}, 'overlay',
      props: {'scale': .35});

  String? addDoodle(List<Map<String, Object?>> strokes, {required bool animate}) => _float({
        'type': 'sticker',
        'source': 'doodle:${DateTime.now().microsecondsSinceEpoch}',
        'width': (project.aspect * 1000).round(),
        'height': 1000,
        'style': {'strokes': strokes, if (animate) 'drawSec': 1.5},
      }, 'overlay');

  /// Adds a sound at the playhead, or from the start for music.
  Future<String?> addSound(String uri, {bool music = false, int? atUs}) async {
    final MediaInfo m;
    try {
      m = await Media.probe(uri);
    } on PlatformException catch (e) {
      return e.message;
    }
    if (_closed) return null;
    if (m.type != 'audio') return 'That file is not a sound';
    final from = atUs ?? (music ? 0 : math.min<int>(playhead.value, math.max<int>(0, project.durationUs - 100000)));
    var length = m.durationUs;
    // Music ends with the video instead of running on over black.
    if (music) length = math.min<int>(length, math.max<int>(500000, project.durationUs - from));
    final error = edit('batch', {
      'commands': [
        {
          'command': 'addClip',
          'params': {
            'type': 'audio', 'source': uri, 'sourceDurationSec': m.durationUs / 1e6, 'durationSec': length / 1e6,
            'startSec': from / 1e6,
            'trackIndex': project.layerWithRoom('audio', from - frameUs, from + length + frameUs),
          }
        },
        if (music)
          {
            'command': 'setClipProperties',
            'params': {'clipId': r'$0.clipId', 'fadeOutSec': math.min<double>(1, length / 2e6)}
          },
      ]
    });
    if (error == null) select(((result['results'] as List).first as Map)['clipId'] as String);
    return error;
  }

  Future<String?> findBeats(Clip c) async {
    final List<double> beats;
    try {
      beats = await Media.beats(c.source);
    } on PlatformException catch (e) {
      return e.message;
    }
    if (beats.length < 4) return 'No steady beat was found in this sound';
    return _closed ? null : edit('setMarkers', {'clipId': c.id, 'timesSec': beats});
  }

  String? importCues(List<Cue> cues, Map<String, Object?> style) {
    if (cues.isEmpty) return 'No subtitles were found in this file';
    final track = project.layers.length;
    return edit('batch', {
      'commands': [
        for (final (i, c) in cues.indexed) ...[
          {
            'command': 'addClip',
            'params': {
              'type': 'text', 'text': c.text, 'style': style, 'trackIndex': track,
              'startSec': (c.startUs / frameUs).ceil() * frameUs / 1e6,
              'durationSec': math.max<int>(frameUs, c.endUs - c.startUs - frameUs) / 1e6,
            }
          },
          {
            'command': 'setClipProperties',
            'params': {'clipId': '\$${i * 2}.clipId', 'y': .34}
          },
        ]
      ]
    });
  }

  List<Cue> get cues => [
        for (final l in project.layers)
          if (l.kind == 'text')
            for (final c in l.clips) Cue(c.startUs, c.endUs, c.text)
      ]..sort((a, b) => a.startUs.compareTo(b.startUs));

  String? split() {
    final c = selected;
    final inside = c != null && playhead.value > c.startUs && playhead.value < c.endUs;
    return edit('splitClip', {'timeSec': playhead.value / 1e6, if (inside) 'clipId': c.id});
  }

  String? delete() {
    final c = target;
    return c == null ? 'Nothing to delete' : edit('deleteClip', {'clipId': c.id});
  }

  String? duplicate() {
    final c = target;
    if (c == null) return 'Nothing to copy';
    final error = edit('duplicateClip', {'clipId': c.id});
    if (error == null) select(result['clipId'] as String);
    return error;
  }

  String? freeze() => edit('freezeFrame', {'timeSec': playhead.value / 1e6, 'durationSec': 3});

  String? reverse() {
    final c = target;
    if (c == null || !c.isVideo || c.frozen) return 'Only videos can play backwards';
    return edit('setReversed', {'clipId': c.id, 'reversed': !c.reversed});
  }

  /// Drops a layer clip at a new time, on its own layer if there is room.
  String? moveTo(Clip c, int startUs) {
    final from = math.max(0, startUs);
    return edit('moveClip', {
      'clipId': c.id,
      'startSec': from / 1e6,
      'trackIndex': project.layerWithRoom(project.layers[c.trackIndex].kind, from - frameUs, from + c.durationUs + frameUs,
          except: c.id, prefer: c.trackIndex),
    });
  }

  /// Moves one edge of a clip by whole frames of the timeline.
  String? trim(Clip c, {required bool left, required int deltaUs}) {
    final snapped = (deltaUs / 1e6 * project.fps).round() * 1000000 ~/ project.fps;
    if (snapped == 0) return null;
    int keep = playhead.value;
    // Trimming the start moves the rest forward; keep the same picture under the playhead.
    if (left && c.onMain && keep > c.startUs) keep = math.max(c.startUs, keep - snapped);
    final source = (snapped * c.speed).round();
    // On a reversed clip the visible start is the end of the source.
    final moveIn = left != c.reversed;
    final limit = c.sourceDurationUs > 0 && !c.frozen ? c.sourceDurationUs : 1 << 40;
    final error = edit('trimClip', {
      'clipId': c.id,
      if (moveIn) 'sourceInSec': math.max(0, c.inUs + (left ? source : -source)) / 1e6,
      if (!moveIn) 'sourceOutSec': math.min(limit, c.outUs + (left ? -source : source)) / 1e6,
    });
    if (error == null) seek(keep);
    return error;
  }

  void select(String? id) {
    selectedId = id;
    notifyListeners();
  }

  /// Brings a clip into the preview before it is edited, unless it is there already.
  void bringIntoView(Clip c) {
    if (playhead.value >= c.startUs && playhead.value < c.endUs) return;
    seek(c.startUs + math.min<int>(700000, c.durationUs ~/ 2));
  }

  /// Shows a layer moving under the finger without creating undo steps.
  void nudge(Map<String, Object?>? change) =>
      unawaited(_player.invokeMethod('nudge', {'json': change == null ? null : jsonEncode(change)}));

  // ------------------------------------------------------------- playback

  bool _showing = false, _showAgain = false;
  Future<void> _show() async {
    if (textureId == null) return;
    if (_showing) {
      _showAgain = true;
      return;
    }
    _showing = true;
    playerError = null;
    do {
      _showAgain = false;
      await _player.invokeMethod('setProject', {'json': jsonEncode(project.json), 'posUs': playhead.value});
    } while (_showAgain && !_closed);
    _showing = false;
    final l = _loop;
    if (l != null && !_closed) await _player.invokeMethod('loop', {'startUs': l.start, 'endUs': l.end});
  }

  /// Moves the playhead. While a finger drags, only the newest position is drawn.
  void seek(int us) {
    playhead.value = us.clamp(0, project.durationUs).toInt();
    _loop = null;
    _stopClock();
    unawaited(_sendSeek());
  }

  bool _seeking = false, _seekAgain = false;
  Future<void> _sendSeek() async {
    if (textureId == null) return;
    if (_seeking) {
      _seekAgain = true;
      return;
    }
    _seeking = true;
    do {
      _seekAgain = false;
      await _player.invokeMethod('seek', {'posUs': playhead.value});
    } while (_seekAgain && !_closed);
    _seeking = false;
  }

  /// Remembers the position in the saved project.
  void savePlayhead() {
    if (_closed) return;
    try {
      engine.run('setPlayhead', {'timeSec': playhead.value / 1e6});
    } on EngineException {
      return;
    }
  }

  void togglePlay() {
    if (project.clips.isEmpty) return;
    if (playing) {
      pause();
      return;
    }
    if (playhead.value >= project.durationUs - frameUs) playhead.value = 0;
    _loop = null;
    unawaited(_player.invokeMethod('play', {'posUs': playhead.value}));
  }

  void pause() {
    _loop = null;
    unawaited(_player.invokeMethod('pause'));
  }

  /// Repeats the two seconds around a seam until something else happens.
  void loopSeam(Clip before) {
    try {
      final r = engine.run('getSeamPreview', {'clipId': before.id});
      _loop = (start: r['loopStartUs'] as int, end: r['loopEndUs'] as int);
      playhead.value = _loop!.start;
      if (!_showing) unawaited(_player.invokeMethod('loop', {'startUs': _loop!.start, 'endUs': _loop!.end}));
    } on EngineException {
      return;
    }
  }

  void _onPlayer(dynamic raw) {
    if (_closed) return;
    final e = raw as Map<dynamic, dynamic>;
    final wasPlaying = playing;
    final lost = ((e['missing'] as List?) ?? const []).cast<String>();
    final news = lost.length != missing.length;
    missing = lost;
    playing = e['playing'] as bool;
    if (e['error'] != null) playerError = 'A clip cannot be read: ${e['error']}';
    if (playing) {
      _basePos = e['posUs'] as int;
      _sinceBase
        ..reset()
        ..start();
      if (!_ticker.isActive) unawaited(_ticker.start());
    } else {
      _stopClock();
      if (e['ended'] == true) playhead.value = project.durationUs;
      if (wasPlaying) savePlayhead();
    }
    if (wasPlaying != playing || e['error'] != null || news) notifyListeners();
  }

  void _onTick(Duration _) {
    // Between reports the clock runs on, so the timeline scrolls smoothly.
    final t = _basePos + math.min<int>(_sinceBase.elapsedMicroseconds, 150000);
    playhead.value = math.min<int>(t, _loop?.end ?? project.durationUs);
  }

  void _stopClock() {
    if (_ticker.isActive) _ticker.stop();
    _sinceBase.stop();
  }

  // ------------------------------------------------------------- closing

  String? _coverKey;
  void _writeCover() {
    if (project.clips.isEmpty || app.ownCover(draftId).existsSync()) return;
    final c = project.clips.first;
    final at = (c.sourceSecond(0) * 1e6).round();
    final key = '${c.source}@$at';
    if (key == _coverKey && File(app.coverPath(draftId)).existsSync()) return;
    _coverKey = key;
    unawaited(Media.thumbnails(c.source, [at], [app.coverPath(draftId)], 480)
        .then((_) => app.coverChanged(), onError: (_) {}));
  }

  /// Called when Android sends the app to the background.
  void saveNow() {
    savePlayhead();
    engine.flush();
  }

  @override
  void dispose() {
    saveNow();
    _writeCover();
    _closed = true;
    _stopClock();
    _ticker.dispose();
    unawaited(_events.cancel());
    unawaited(_player.invokeMethod('dispose'));
    engine.close();
    playhead.dispose();
    super.dispose();
  }
}

/// Several choices made in one drawer that together form a single undo step.
class EditSession {
  EditSession(this.controller);
  final EditorController controller;
  final _values = <String, Object?>{};
  bool _open = false;

  /// Repeats the command with everything chosen so far.
  String? set(String command, Map<String, Object?> change) {
    for (final e in change.entries) {
      final old = _values[e.key];
      _values[e.key] = old is Map && e.value is Map ? {...old, ...e.value! as Map} : e.value;
    }
    if (_open) controller.undo();
    final error = controller.edit(command, _values);
    _open = error == null;
    return error;
  }
}
