import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart' show ImageProvider, MemoryImage, PaintingBinding;
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import 'app_state.dart';
import 'engine.dart';
import 'media.dart';
import 'project.dart';
import 'speed.dart';
import 'subtitles.dart';

/// Connects one open project: engine state, native preview and playhead.
class EditorController extends ChangeNotifier {
  EditorController(this.app, this.draftId, TickerProvider vsync) {
    engine.open(app.draftPath(draftId));
    _read();
    playhead.value = project.playheadUs;
    if (project.clips.isNotEmpty) _findPoster();
    _ticker = vsync.createTicker(_onTick);
    _events = _playerEvents.receiveBroadcastStream().listen(_onPlayer, onError: (_) {});
  }

  static const _player = MethodChannel('cutvex/player');
  static const _playerEvents = EventChannel('cutvex/player/events');

  final AppState app;
  final String draftId;
  final engine = CutvexEngine();
  late Project project;
  String _text = ''; // the same project as the engine wrote it

  /// Timeline position in microseconds. Separate so playback never rebuilds the whole screen.
  final playhead = ValueNotifier<int>(0);
  int? textureId;
  String? selectedId;
  bool canUndo = false, canRedo = false;
  bool playing = false, importing = false;
  String? playerError;

  /// The phone needs all its strength for the video now: moving previews in the panels go slower.
  bool get heavy => weak || _heavy;
  bool _heavy = false;

  /// How much of the light copies for the preview is ready, in percent. Null when nothing is being prepared.
  final preparing = ValueNotifier<int?>(null);

  /// An old or small phone: calmer panels all the time.
  bool weak = false;

  /// Light mode for phones with about 3 GB of memory: fewer pictures are kept and the timeline moves 30 times a second.
  bool lean = false;

  /// Effects this phone cannot draw. The video is shown without them.
  List<String> missing = const [];

  late final Ticker _ticker;
  late final StreamSubscription<dynamic> _events;
  // The clock of the timeline while it plays: the time it shows, and how far the sound card is ahead of it.
  double _at = 0, _off = 0;
  int? _before;
  final _heard = Stopwatch();
  bool _closed = false;

  ({int start, int end})? _loop;

  Clip? clip(String? id) {
    for (final c in project.all) {
      if (c.id == id) return c;
    }
    return null;
  }

  Clip? get selected => clip(selectedId);

  // ------------------------------------------------- copies

  /// While several clips are being picked: their ids. Null otherwise.
  Set<String>? chosen;

  /// What was just copied: the timeline lets it glow for a moment.
  Set<String> fresh = const {};
  Timer? _faded;
  void _glow(Iterable<String> ids) {
    fresh = ids.toSet();
    _faded?.cancel();
    _faded = Timer(const Duration(milliseconds: 1700), () {
      fresh = const {};
      if (!_closed) notifyListeners();
    });
  }

  void startChoosing() {
    chosen = {if (selectedId != null) selectedId!};
    selectedId = null;
    notifyListeners();
  }

  void choose(String id) {
    final all = {...?chosen};
    if (!all.remove(id)) all.add(id);
    chosen = all;
    notifyListeners();
  }

  void stopChoosing() {
    chosen = null;
    notifyListeners();
  }

  List<Clip> get _picked => chosen == null ? [if (target != null) target!] : [for (final c in project.all) if (chosen!.contains(c.id)) c];

  /// A clip's copy goes right after it; several keep their spacing.
  String? copy() {
    final all = _picked;
    if (all.isEmpty) return 'Nothing to copy';
    if (all.length > 1) return edit('copyClips', {'clipIds': [for (final c in all) c.id]}) ?? _placed();
    final error = edit('duplicateClip', {'clipId': all.single.id});
    if (error == null) {
      final id = result['clipId'] as String;
      chosen = null;
      _glow([id]);
      select(id);
      seek(selected!.startUs);
    }
    return error;
  }

  String? _placed() {
    final ids = (result['clipIds'] as List).cast<String>();
    chosen = ids.length > 1 ? ids.toSet() : null;
    selectedId = ids.length > 1 ? null : ids.single;
    _glow(ids);
    seek(result['startUs'] as int);
    notifyListeners();
    return null;
  }

  /// True when something lasts longer than the video, which leaves the end black.
  bool get overhangs => project.clips.isNotEmpty && project.durationUs > project.clips.last.endUs + frameUs;

  /// What a tool acts on: the selected clip, or else the main clip under the playhead.
  Clip? get target => selected ?? mainHere;

  /// The main clip under the playhead.
  Clip? get mainHere => project.clips.isEmpty ? null : project.clips[project.indexAt(playhead.value)];

  int get frameUs => (1000000 / project.fps).round();

  /// The start of the frame at this moment. The engine rounds to whole frames; rounding down here first
  /// keeps a new layer from ending after the video.
  int _wholeFrame(int us) => ((us * project.fps + 500) ~/ 1000000 * 1000000 / project.fps).round();

  void _read() {
    _text = engine.projectText();
    project = Project.fromJson(jsonDecode(_text) as Map<String, dynamic>);
    if (selected == null) selectedId = null;
    chosen = chosen?.where((id) => clip(id) != null).toSet();
  }

  Future<void> start() async {
    textureId = await _player.invokeMethod<int>('create');
    weak = await _player.invokeMethod<bool>('weak').catchError((_) => false) ?? false;
    lean = await _player.invokeMethod<bool>('lean').catchError((_) => false) ?? false;
    if (lean) PaintingBinding.instance.imageCache.maximumSizeBytes = 30 << 20;
    if (_closed) return;
    await _show();
    notifyListeners();
  }

  // ---------------------------------------------------------------- edits

  /// Result of the last successful [edit].
  Map<String, dynamic> result = const {};

  /// Set while a finger holds a slider: everything it does becomes one step back.
  static Object? holding;
  Object? _joined;

  /// Runs a command and refreshes the screen. Returns an error message, or null.
  /// Edits that follow each other with the same [join] form a single undo step.
  String? edit(String command, [Map<String, Object?> params = const {}, Object? join]) => Speed.edit(command, () => _edit(command, params, join));

  String? _edit(String command, Map<String, Object?> params, Object? join) {
    // While a plan works, all of it is one step.
    final group = working ? holding ?? join : join ?? holding;
    try {
      result = engine.run(command, params);
      if (group != null && group == _joined) engine.run('joinEdits');
    } on EngineException catch (e) {
      return e.message;
    }
    _joined = group;
    canUndo = true;
    canRedo = false;
    _changed();
    return null;
  }

  /// How the export screen starts. The agent can change it; it is not part of undo.
  Map<String, Object?> exportChoice = {'resolution': '1080p', 'fps': 30, 'codec': 'h264', 'format': 'mp4'};

  /// True while a plan or a template is at work: the timeline must not be changed from elsewhere.
  bool working = false;

  /// Everything [work] does is one step back. When it returns an error, all of it is taken back.
  Future<String?> asOne(Future<String?> Function() work) async {
    if (working) return 'Something else is still at work';
    if (playing) pause();
    final group = Object(), before = _content(), place = playhead.value;
    working = true;
    holding = group;
    notifyListeners();
    String? error;
    try {
      error = await work();
    } on EngineException catch (e) {
      error = e.message;
    } on PlatformException catch (e) {
      error = e.message ?? 'this did not work on this phone';
    } catch (e, at) {
      debugPrint('$e\n$at');
      error = 'Something went wrong inside the app, so nothing was changed: $e';
    } finally {
      holding = null;
      working = false;
    }
    if (_closed) return error;
    _joined = null;
    if (error != null && _content() != before) undo();
    selectedId = null;
    chosen = null;
    seek(math.min(place, project.durationUs));
    notifyListeners();
    return error;
  }

  /// Tells whether anything was changed since.
  String get mark => _content();

  /// Everything but the place of the playhead, which is no edit.
  String _content() => ({...engine.run('getProject')}..remove('playheadUs')).toString();

  void undo() => _history('undo');
  void redo() => _history('redo');
  void _history(String which) {
    _joined = null;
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
    // Whoever made the change may still ask for a piece to be repeated. Both then reach the player as one step.
    if (!_queued) {
      _queued = true;
      scheduleMicrotask(_flush);
    }
    notifyListeners();
  }

  /// Sends a change that waits for its piece to the player.
  void _flush() {
    if (!_queued) return;
    _queued = false;
    if (_closed) return;
    if (_loop == null) _says(false);
    unawaited(_show());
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
    if (project.clips.isEmpty && uris.isNotEmpty) unawaited(showFirst(uris.first));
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

  /// Puts something over the video at a time, on a layer with room, never longer than the video.
  String? floatAt(Map<String, Object?> what, String kind, int atUs, int lengthUs, Map<String, Object?> props) {
    final total = project.durationUs, from = _wholeFrame(math.max<int>(0, math.min<int>(atUs, total - 300000)));
    final length = math.max<int>(frameUs * 2, math.min<int>(lengthUs, total - from));
    final error = edit('batch', {
      'commands': [
        {
          'command': 'addClip',
          'params': {
            ...what, 'startSec': from / 1e6, 'durationSec': length / 1e6,
            'trackIndex': project.layerWithRoom(kind, from - frameUs, from + length + frameUs),
          }
        },
        if (props.isNotEmpty) {'command': 'setClipProperties', 'params': {'clipId': r'$0.clipId', ...props}},
      ]
    });
    if (error == null) selectedId = ((result['results'] as List).first as Map)['clipId'] as String;
    return error;
  }

  String? addTextAt(String text, int atUs, int lengthUs, Map<String, Object?> style, {double x = 0, double y = 0}) =>
      floatAt({'type': 'text', 'text': text, 'style': style}, 'text', atUs, lengthUs, {'x': x, 'y': y});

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

  /// The videos whose own sound the big mute button switches. Music and voices you added stay.
  Iterable<Clip> get _sounding => project.all.where((c) => c.isVideo && c.hasAudio);
  bool get canMuteAll => _sounding.isNotEmpty;
  bool get allMuted => canMuteAll && _sounding.every((c) => c.muted);

  String? toggleMuteAll() {
    if (!canMuteAll) return 'These clips have no sound';
    final mute = !allMuted;
    return edit('batch', {
      'commands': [
        for (final c in _sounding)
          if (c.muted != mute) {'command': 'setClipProperties', 'params': {'clipId': c.id, 'muted': mute}}
      ]
    });
  }

  /// Puts one look on every picture and video of the project.
  String? onEveryPicture(List<Map<String, Object?>> Function(Clip) commands, [Object? join]) => edit('batch', {
        'commands': [
          for (final c in project.all)
            if (c.isVideo || c.isImage) ...commands(c)
        ]
      }, join);

  /// Places the mask of a clip. Once it has keyframes, a new one is set at the playhead.
  String? poseMask(Clip c, Map<String, double> v, {bool point = false}) {
    if (c.keyframes('maskX').isEmpty && !point) return edit('setClipProperties', {'clipId': c.id, ...v});
    final at = (playhead.value - c.startUs).clamp(0, c.durationUs).toInt();
    return edit('batch', {
      'commands': [
        for (final n in const ['maskX', 'maskY', 'maskSize', 'maskRotation'])
          {
            'command': 'setKeyframe',
            'params': {'clipId': c.id, 'property': n, 'value': v[n] ?? c.valueAt(n, at), 'clipTimeSec': at / 1e6, 'ease': 'easeInOut'}
          }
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

  /// Adds a sound, or the sound of a video, at the playhead, or from the start for music.
  /// It keeps its whole length, also when the video is shorter: the timeline grows and the picture there is black.
  Future<String?> addSound(String uri, {bool music = false, bool fit = false, int? atUs}) async {
    final MediaInfo m;
    try {
      m = await Media.probe(uri);
    } on PlatformException catch (e) {
      return e.message;
    }
    if (_closed) return null;
    final film = m.type == 'video';
    if (film && !m.hasAudio) return 'This video has no sound';
    if (m.type != 'audio' && !film) return 'That file is not a sound';
    final from = atUs ?? (music ? 0 : math.min<int>(playhead.value, math.max<int>(0, project.durationUs - 100000)));
    // Only what the app makes by itself (templates, the agent) ends with the video.
    final length = fit ? math.min<int>(m.durationUs, math.max<int>(500000, project.durationUs - from)) : m.durationUs;
    final error = edit('batch', {
      'commands': [
        {
          'command': 'addClip',
          'params': {
            'type': 'audio', 'source': uri, 'sourceDurationSec': m.durationUs / 1e6, 'durationSec': length / 1e6,
            'startSec': from / 1e6, if (film) 'style': {'from': 'video'},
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

  /// What goes into a subtitle file: the captions, or every text when there are none.
  List<Cue> get cues {
    final texts = [for (final c in project.all) if (c.isText) c], captions = [for (final c in texts) if (c.style['caption'] == true) c];
    return [for (final c in captions.isEmpty ? texts : captions) Cue(c.startUs, c.endUs, c.text)]..sort((a, b) => a.startUs.compareTo(b.startUs));
  }

  String? split() {
    final c = selected;
    final inside = c != null && playhead.value > c.startUs && playhead.value < c.endUs;
    return edit('splitClip', {'timeSec': playhead.value / 1e6, if (inside) 'clipId': c.id});
  }

  String? delete() {
    if (chosen != null) {
      final all = _picked;
      if (all.isEmpty) return 'Nothing is chosen yet';
      final error = edit('batch', {'commands': [for (final c in all) {'command': 'deleteClip', 'params': {'clipId': c.id}}]});
      if (error == null) stopChoosing();
      return error;
    }
    final c = target;
    return c == null ? 'Nothing to delete' : edit('deleteClip', {'clipId': c.id});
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
    if (id != null) chosen = null;
    notifyListeners();
  }

  /// Brings a clip into the preview before it is edited, unless it is there already.
  void bringIntoView(Clip c) {
    if (playhead.value >= c.startUs && playhead.value < c.endUs) return;
    seek(c.startUs + math.min<int>(700000, c.durationUs ~/ 2));
  }

  /// A change of one caption is made to all of them.
  bool captionsTogether = true;

  /// While captions are being styled one is always seen on the video, wherever the playhead stands.
  bool peeking = false;
  String? _peeked;
  void peek(String? id) {
    if (id == _peeked) return;
    _peeked = id;
    unawaited(_player.invokeMethod('peek', {'id': id}));
  }

  /// Shows a layer moving under the finger without creating undo steps.
  void nudge(Map<String, Object?>? change) =>
      unawaited(_player.invokeMethod('nudge', {'json': change == null ? null : jsonEncode(change)}));

  // ------------------------------------------------------------- playback

  /// False until the player has drawn the first picture. The poster stands in its place until then.
  final drawn = ValueNotifier<bool>(false);

  /// A small picture of the project as it was left, or of its first file.
  ImageProvider? poster;

  void _findPoster() {
    for (final f in [File(app.projectFile(draftId, 'last.jpg')), File(app.coverPath(draftId))]) {
      if (f.existsSync() && f.lengthSync() > 0) {
        // Read here: the file may be replaced later under the same name.
        poster = MemoryImage(f.readAsBytesSync());
        return;
      }
    }
  }

  /// A new project shows its first file while the files are still being read.
  Future<void> showFirst(String uri) async {
    Uint8List? b;
    try {
      b = await Media.galleryThumb(uri, 512);
    } catch (_) {
      final f = File('${app.cache.path}/poster.jpg');
      try {
        await Media.thumbnails(uri, [0], [f.path], 480);
        if (f.existsSync()) b = f.readAsBytesSync();
      } catch (_) {}
    }
    if (_closed || b == null || b.isEmpty || drawn.value) return;
    poster = MemoryImage(b);
    notifyListeners();
  }

  /// Keeps the picture at the playhead for the next time the project is opened.
  void _keepPoster() {
    if (project.clips.isEmpty) return;
    final a = project.aspect, to = app.projectFile(draftId, 'last.jpg'), tmp = File('$to.part');
    final w = a >= 1 ? (360 * a).round() : 360, h = a >= 1 ? 360 : (360 / a).round();
    final json = _text, here = math.max(0, math.min(playhead.value, project.durationUs - frameUs)), start = math.min(700000, project.durationUs ~/ 3);
    final cover = app.coverPath(draftId), own = app.ownCover(draftId).existsSync();
    bool put(String name) {
      if (!tmp.existsSync() || !tmp.parent.existsSync()) return false; // the project was deleted meanwhile
      tmp.renameSync(name);
      return true;
    }

    unawaited(() async {
      try {
        await Media.still(json, here, w, h, tmp.path);
        put(to);
        if (own) return;
        // The home screen shows the finished design, not the bare first file.
        await Media.still(json, start, w, h, tmp.path);
        if (put(cover)) app.coverChanged();
      } on PlatformException catch (_) {
        // The old pictures stay.
      }
    }());
  }

  /// Waits until everything asked of the player so far has been drawn.
  Future<void> settled() async {
    while ((_showing || _seeking || _queued) && !_closed) {
      await Future<void>.delayed(const Duration(milliseconds: 30));
    }
  }

  Timer? _unveil;
  bool _showing = false, _showAgain = false, _queued = false;

  /// Counts what the buttons asked for. News from the player about something older does not change them.
  int _turn = 0;

  /// The button shows at once what was asked for, without waiting for the player.
  void _says(bool on) {
    _turn++;
    if (textureId == null || playing == on) return;
    playing = on;
    Speed.doing(on ? 'play' : 'still');
    if (!on) {
      _stopClock();
      savePlayhead();
    }
    notifyListeners();
  }
  Future<void> _show() async {
    if (textureId == null) return;
    if (_showing) {
      _showAgain = true;
      return;
    }
    _showing = true;
    playerError = null;
    ({int start, int end})? sent;
    try {
      do {
        _showAgain = false;
        sent = _loop;
        if (sent != null) _says(true);
        await _player.invokeMethod('setProject', {
          'json': _text, 'posUs': playhead.value, 'turn': _turn,
          if (sent != null) ...{'startUs': sent.start, 'endUs': sent.end},
        });
      } while (_showAgain && !_closed);
    } finally {
      _showing = false; // or no later change would ever be shown
    }
    // The player says when the first picture is there. This is only for one that never comes.
    if (!drawn.value && !_closed && project.clips.isNotEmpty && playerError == null) _unveil ??= Timer(const Duration(seconds: 5), () => drawn.value = true);
    if (_loop != null && _loop != sent && !_closed) _repeat();
  }

  /// Moves the playhead. While a finger drags, only the newest position is drawn.
  void seek(int us) {
    _settle?.cancel();
    _go(us, hurry: false);
  }

  Timer? _settle;

  /// Follows a finger: a near frame at once, and the exact one as soon as the finger rests.
  void scrub(int us) {
    _go(us, hurry: true);
    _settle?.cancel();
    _settle = Timer(const Duration(milliseconds: 110), () => _go(playhead.value, hurry: false));
  }

  bool _hurry = false;
  void _go(int us, {required bool hurry}) {
    if (_closed) return;
    playhead.value = us.clamp(0, project.durationUs).toInt();
    _loop = null;
    _hurry = hurry;
    _stopClock();
    _says(false);
    unawaited(_sendSeek());
  }

  int _side = 0;
  Timer? _sizing;

  /// Tells the renderer how many pixels the short side of the picture has on the screen, so that it is drawn sharp and no larger.
  void shownAt(double pixels) {
    final side = pixels.round();
    if (side == _side || side < 40) return;
    _side = side;
    _sizing?.cancel();
    _sizing = Timer(const Duration(milliseconds: 160), () {
      if (!_closed) unawaited(_player.invokeMethod('size', {'short': _side}));
    });
  }

  bool _seeking = false, _seekAgain = false;
  Future<void> _sendSeek() async {
    if (textureId == null) return;
    if (_seeking) {
      _seekAgain = true;
      return;
    }
    _seeking = true;
    try {
      do {
        _seekAgain = false;
        await _player.invokeMethod('seek', {'posUs': playhead.value, 'hurry': _hurry, 'turn': _turn});
      } while (_seekAgain && !_closed);
    } finally {
      _seeking = false;
    }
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
    final was = playing;
    _flush(); // the change first, then play
    if (was) {
      pause();
      return;
    }
    if (playhead.value >= project.durationUs - frameUs) playhead.value = 0;
    _loop = null;
    _says(true);
    unawaited(_player.invokeMethod('play', {'posUs': playhead.value, 'turn': _turn}));
  }

  void pause() {
    _loop = null;
    _says(false);
    unawaited(_player.invokeMethod('pause', {'turn': _turn}));
  }

  /// Where the piece that repeats begins, or null while none does.
  int? get repeatsFrom => _loop?.start;

  void _repeat() {
    // A change on its way to the player takes the piece with it.
    if (_showing || _queued) return;
    _says(true);
    unawaited(_player.invokeMethod('loop', {'startUs': _loop!.start, 'endUs': _loop!.end, 'turn': _turn}));
  }

  /// Repeats what is around a seam until something else happens: half a second before the cut to half a second after it, or all of a longer transition.
  void loopSeam(Clip before) {
    try {
      final r = engine.run('getSeamPreview', {'clipId': before.id});
      final piece = (start: r['loopStartUs'] as int, end: r['loopEndUs'] as int);
      if (_loop == piece && playing) return; // it runs already
      _loop = piece;
      playhead.value = piece.start;
      _repeat();
    } on EngineException {
      return;
    }
  }

  /// Repeats one clip, so that what is changed on it can be watched.
  void loopClip(Clip c) => loopPart(c.startUs, c.endUs);

  void loopPart(int from, int to) {
    _loop = (start: from, end: math.max(from + 400000, math.min(to, project.durationUs)));
    playhead.value = _loop!.start;
    _repeat();
  }

  /// While held, the video is shown without its filters and colours.
  void compare(bool on) {
    if (playing) pause();
    if (_showing) return;
    var text = _text;
    if (on) {
      final j = jsonDecode(_text) as Map<String, dynamic>;
      for (final t in j['tracks'] as List) {
        for (final c in ((t as Map)['clips'] as List).cast<Map<dynamic, dynamic>>()) {
          c['filter'] = '';
          c['adjustments'] = <String, dynamic>{};
          (c['look'] as Map?)?.removeWhere((k, _) => const {'hsl', 'curves', 'wheels', 'lut'}.contains(k));
        }
      }
      text = jsonEncode(j);
    }
    unawaited(_player.invokeMethod('setProject', {'json': text, 'posUs': playhead.value}));
  }

  void _onPlayer(dynamic raw) {
    if (_closed) return;
    final e = raw as Map<dynamic, dynamic>;
    if (e['preparing'] case final int p) {
      preparing.value = p < 0 ? null : p;
      return;
    }
    if (e['stall'] != null) {
      Speed.stall((e['stall'] as Map).cast<String, dynamic>());
      return;
    }
    if (e['played'] != null) {
      Speed.preview((e['played'] as Map).cast<String, dynamic>());
      return;
    }
    if (e['seen'] == true && !drawn.value && project.clips.isNotEmpty) {
      _unveil?.cancel();
      // The picture needs a moment from the player to the screen.
      _unveil = Timer(const Duration(milliseconds: 100), () => drawn.value = true);
    }
    if (((e['turn'] as int?) ?? _turn) < _turn && e['error'] == null) return; // from before the button was pressed
    final wasPlaying = playing;
    final lost = ((e['missing'] as List?) ?? const []).cast<String>();
    final news = lost.length != missing.length;
    missing = lost;
    playing = e['playing'] as bool;
    _heavy = e['heavy'] == true;
    if (playing != wasPlaying) Speed.doing(playing ? 'play' : 'still');
    if (e['error'] != null) playerError = 'A clip cannot be read: ${e['error']}';
    if (e['waiting'] == true) {
      _stopClock(); // the first picture is on its way
    } else if (playing) {
      // Reports arrive a little early or late. Small differences are taken in gently, so the timeline glides.
      final real = e['posUs'] as int;
      _heard
        ..reset()
        ..start();
      if (!_ticker.isActive || (real - _at).abs() > 250000) {
        _at = real.toDouble();
        _off = 0;
      } else {
        _off += ((real - _at) - _off) / 4;
      }
      if (!_ticker.isActive) {
        _before = null;
        unawaited(_ticker.start());
      }
    } else {
      _stopClock();
      if (e['ended'] == true) playhead.value = project.durationUs;
      if (wasPlaying) savePlayhead();
    }
    if (wasPlaying != playing || e['error'] != null || news) notifyListeners();
  }

  void _onTick(Duration now) {
    // The time comes from the refresh of the screen itself, so every step has the same length, however late this code runs.
    // The sound card only corrects the speed, by a few percent that nobody sees.
    final step = _before == null ? 0 : now.inMicroseconds - _before!;
    _before = now.inMicroseconds;
    if (_heard.elapsedMilliseconds > 700) return; // no word from the player: it is loading something
    final pull = (_off / 600000).clamp(-.06, .06) * step;
    _at += step + pull;
    _off -= pull;
    // On a small phone every second refresh of the screen belongs to the video.
    if (lean && (_even = !_even)) return;
    playhead.value = math.min<int>(_at.round(), _loop?.end ?? project.durationUs);
  }

  bool _even = false;

  void _stopClock() {
    if (_ticker.isActive) _ticker.stop();
    _heard.stop();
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
    _keepPoster();
    _closed = true;
    _settle?.cancel();
    _unveil?.cancel();
    _faded?.cancel();
    _sizing?.cancel();
    _stopClock();
    _ticker.dispose();
    unawaited(_events.cancel());
    unawaited(_player.invokeMethod('dispose'));
    engine.close();
    playhead.dispose();
    drawn.dispose();
    preparing.dispose();
    super.dispose();
  }
}

/// Several choices made in one drawer that together form a single undo step.
class EditSession {
  EditSession(this.controller);
  final EditorController controller;

  String? set(String command, Map<String, Object?> change) => controller.edit(command, change, this);
}
