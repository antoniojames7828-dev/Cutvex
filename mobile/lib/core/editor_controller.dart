import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import 'app_state.dart';
import 'engine.dart';
import 'media.dart';
import 'project.dart';
import 'thumbs.dart';

/// Connects one open project: engine state, preview player and playhead.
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

  /// Quarter turns needed to show the current video upright.
  int quarterTurns = 0;

  late final Ticker _ticker;
  late final StreamSubscription<dynamic> _events;
  int _basePos = 0;
  final _sinceBase = Stopwatch();
  bool _closed = false;

  /// Photos are used through an upright copy of at most 1920 px height: camera originals
  /// can be too large for the phone's graphics memory.
  File photo(String source) => File('${app.draftPath(draftId)}.${ThumbCache.hash(source)}.jpg');

  Future<void> _preparePhoto(String source) async {
    final f = photo(source);
    if (!f.existsSync()) await Media.thumbnails(source, [0], [f.path], 1920);
  }

  List<Map<String, Object?>> playerClips() => [
        for (final c in project.clips)
          c.toPlayer(uri: c.isImage ? Uri.file(photo(c.source).path).toString() : null)
      ];

  Clip? get selected {
    for (final c in project.clips) {
      if (c.id == selectedId) return c;
    }
    return null;
  }

  int get _frameUs => (1000000 / project.fps).round();

  void _read() {
    project = Project.fromJson(engine.run('getProject'));
    if (selected == null) selectedId = null;
  }

  Future<void> start() async {
    textureId = await _player.invokeMethod<int>('create');
    if (_closed) return;
    await _loadPlayer();
    notifyListeners();
  }

  // ---------------------------------------------------------------- edits

  /// Runs a command and refreshes the screen. Returns an error message, or null.
  String? edit(String command, [Map<String, Object?> params = const {}]) {
    try {
      engine.run(command, params);
    } on EngineException catch (e) {
      return e.message;
    }
    if (command == 'undo') {
      canRedo = true;
    } else if (command != 'redo') {
      canUndo = true;
      canRedo = false;
    }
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
    _stopClock();
    playhead.value = math.min(playhead.value, project.durationUs);
    unawaited(_loadPlayer());
    notifyListeners();
  }

  /// Reads the chosen files and appends them after the last clip.
  /// Returns the names of files that could not be used.
  Future<List<String>> addMedia(List<String> uris) async {
    importing = true;
    notifyListeners();
    final failed = <String>[];
    final commands = <Map<String, Object?>>[];
    if (project.clips.isEmpty) commands.add({'command': 'setCanvas', 'params': <String, Object?>{}});
    for (final uri in uris) {
      try {
        final m = await Media.probe(uri);
        if (m.type == 'image') await _preparePhoto(uri);
        if (commands.isNotEmpty && commands.first['command'] == 'setCanvas') {
          (commands.first['params'] as Map<String, Object?>)
              .putIfAbsent('ratio', () => closestRatio(m.width, m.height));
        }
        commands.add({
          'command': 'addClip',
          'params': {
            'type': m.type, 'source': uri, 'width': m.width, 'height': m.height,
            if (m.type == 'video') 'sourceDurationSec': m.durationUs / 1e6,
            if (m.type == 'video') 'hasAudio': m.hasAudio,
          },
        });
      } on PlatformException catch (e) {
        failed.add(e.message ?? 'unknown file');
      }
    }
    importing = false;
    if (_closed) return failed;
    if (commands.any((c) => c['command'] == 'addClip')) {
      final error = edit('batch', {'commands': commands});
      if (error != null) failed.add(error);
      _writeCover();
    }
    notifyListeners();
    return failed;
  }

  String? split() => edit('splitClip', {'timeSec': playhead.value / 1e6});

  /// Moves one edge of a clip by whole frames.
  String? trim(Clip c, {required bool left, required int deltaUs}) {
    final snapped = (deltaUs / 1e6 * project.fps).round() * 1000000 ~/ project.fps;
    if (snapped == 0) return null;
    int keep = playhead.value;
    // Trimming the start moves the rest forward; keep the same picture under the playhead.
    if (left && keep > c.startUs) keep = math.max(c.startUs, keep - snapped);
    final error = edit('trimClip', {
      'clipId': c.id,
      if (left) 'sourceInSec': math.max(0, c.inUs + snapped) / 1e6,
      if (!left)
        'sourceOutSec':
            (c.sourceDurationUs > 0 ? math.min(c.sourceDurationUs, c.outUs + snapped) : c.outUs + snapped) / 1e6,
    });
    if (error == null) seek(keep);
    return error;
  }

  void select(String? id) {
    selectedId = id;
    notifyListeners();
  }

  // ------------------------------------------------------------- playback

  ({int index, int posUs}) _locate(int us) {
    if (project.clips.isEmpty) return (index: 0, posUs: 0);
    final i = project.indexAt(us);
    final c = project.clips[i];
    // One frame before the end, so the end of the timeline shows a picture.
    return (index: i, posUs: (us - c.startUs).clamp(0, math.max(0, c.durationUs - _frameUs)).toInt());
  }

  bool _loading = false, _loadAgain = false;
  Future<void> _loadPlayer() async {
    if (textureId == null) return;
    if (_loading) {
      _loadAgain = true;
      return;
    }
    _loading = true;
    playerError = null;
    do {
      _loadAgain = false;
      final at = _locate(playhead.value);
      await _player.invokeMethod('setClips',
          {'clips': playerClips(), 'index': at.index, 'posUs': at.posUs});
    } while (_loadAgain && !_closed);
    _loading = false;
  }

  /// Moves the playhead. While a finger drags, only the newest position is sent.
  void seek(int us) {
    playhead.value = us.clamp(0, project.durationUs).toInt();
    _stopClock();
    if (playing) unawaited(_player.invokeMethod('pause'));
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
      final at = _locate(playhead.value);
      await _player.invokeMethod('seek', {'index': at.index, 'posUs': at.posUs});
      await Future<void>.delayed(const Duration(milliseconds: 40));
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
      unawaited(_player.invokeMethod('pause'));
      return;
    }
    if (playhead.value >= project.durationUs - _frameUs) playhead.value = 0;
    final at = _locate(playhead.value);
    unawaited(_player.invokeMethod('seek', {'index': at.index, 'posUs': at.posUs}));
    unawaited(_player.invokeMethod('play'));
  }

  void _onPlayer(dynamic raw) {
    if (_closed) return;
    final e = raw as Map<dynamic, dynamic>;
    final wasPlaying = playing;
    playing = e['playing'] as bool;
    if (e['error'] != null) playerError = 'This clip cannot be played (${e['error']})';
    final turns = (e['rotation'] as int? ?? 0) ~/ 90;
    final turned = turns != quarterTurns;
    quarterTurns = turns;
    final index = e['index'] as int;
    if (playing && index < project.clips.length) {
      final c = project.clips[index];
      _basePos = math.min<int>(c.startUs + (e['posUs'] as int), c.endUs);
      _sinceBase
        ..reset()
        ..start();
      if (!_ticker.isActive) unawaited(_ticker.start());
    } else {
      _stopClock();
      if (e['ended'] == true && wasPlaying) playhead.value = project.durationUs;
      if (wasPlaying) savePlayhead();
    }
    if (wasPlaying != playing || turned || e['error'] != null) notifyListeners();
  }

  void _onTick(Duration _) {
    // Between player reports the clock runs on, so the timeline scrolls smoothly.
    final t = _basePos + math.min<int>(_sinceBase.elapsedMicroseconds, 200000);
    playhead.value = math.min<int>(t, project.durationUs);
  }

  void _stopClock() {
    if (_ticker.isActive) _ticker.stop();
    _sinceBase.stop();
  }

  // ------------------------------------------------------------- closing

  String? _coverKey;
  void _writeCover() {
    if (project.clips.isEmpty) return;
    final c = project.clips.first;
    final key = '${c.source}@${c.inUs}';
    if (key == _coverKey && File(app.coverPath(draftId)).existsSync()) return;
    _coverKey = key;
    unawaited(Media.thumbnails(c.source, [c.inUs], [app.coverPath(draftId)], 480)
        .then((_) => app.reload(), onError: (_) {}));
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
