import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:fc_native_video_thumbnail/fc_native_video_thumbnail.dart';
import 'package:ffmpeg_kit_flutter_new_min_gpl/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new_min_gpl/return_code.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:path_provider/path_provider.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:video_player/video_player.dart';
import 'native_render_engine.dart';
import 'timeline.dart';
import 'layers.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const CutVexApp());
}

class CutVexApp extends StatelessWidget {
  const CutVexApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'CutVex Pro',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark().copyWith(
        scaffoldBackgroundColor: const Color(0xFF0B0B0E),
        primaryColor: const Color(0xFF00E5FF),
        colorScheme: const ColorScheme.dark(
          primary: Color(0xFF00E5FF),
          secondary: Color(0xFF00E5FF),
          surface: Color(0xFF141419),
        ),
      ),
      home: const CutVexHomeScreen(),
    );
  }
}

class EditorClip {
  String id;
  String sourcePath;
  String title;
  double trimStartSec;
  double duration;
  double sourceDuration;
  double speed;
  double volume;
  String filter;
  double brightness;
  double contrast;
  String maskShape;
  bool bgRemoved;
  String transitionToHere;
  List<Uint8List?> thumbnails;

  EditorClip({
    required this.id,
    required this.sourcePath,
    required this.title,
    this.trimStartSec = 0.0,
    required this.duration,
    double? sourceDuration,
    this.speed = 1.0,
    this.volume = 1.0,
    this.filter = 'Normal',
    this.brightness = 0.0,
    this.contrast = 1.0,
    this.maskShape = 'None',
    this.bgRemoved = false,
    this.transitionToHere = 'None',
    this.thumbnails = const [],
  }) : sourceDuration = sourceDuration ?? duration;

  double get effectiveDuration => duration / speed;

  EditorClip clone() => EditorClip(
        id: '${DateTime.now().microsecondsSinceEpoch}_${math.Random().nextInt(999)}',
        sourcePath: sourcePath,
        title: title,
        trimStartSec: trimStartSec,
        duration: duration,
        sourceDuration: sourceDuration,
        speed: speed,
        volume: volume,
        filter: filter,
        brightness: brightness,
        contrast: contrast,
        maskShape: maskShape,
        bgRemoved: bgRemoved,
        transitionToHere: transitionToHere,
        thumbnails: List<Uint8List?>.from(thumbnails),
      );
}

/// Everything that undo/redo needs to restore.
class _Snapshot {
  final List<EditorClip> clips;
  final List<OverlayLayer> overlays;
  final List<TextLayer> texts;
  final List<AudioLayer> audios;
  _Snapshot(this.clips, this.overlays, this.texts, this.audios);
}

class CutVexHomeScreen extends StatefulWidget {
  const CutVexHomeScreen({super.key});

  @override
  State<CutVexHomeScreen> createState() => _CutVexHomeScreenState();
}

class _CutVexHomeScreenState extends State<CutVexHomeScreen>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  final List<EditorClip> _clips = [];
  final List<_Snapshot> _undoStack = [];
  final List<_Snapshot> _redoStack = [];
  int _selectedClipIndex = -1;
  bool _isPlaying = false;
  bool _isBusy = false;
  final ValueNotifier<double> _playhead = ValueNotifier<double>(0.0);
  double get _playheadSec => _playhead.value;
  set _playheadSec(double v) => _playhead.value = v;
  final List<OverlayLayer> _overlays = [];
  final List<TextLayer> _texts = [];
  final List<AudioLayer> _audios = [];
  // One player per video overlay / audio layer, kept by layer id.
  final Map<String, VideoPlayerController> _layerCtrls = {};
  String? _selectedLayerId;
  double _gestureBase = 1.0;
  bool _scrubBusy = false;
  bool _scrubPending = false;
  int _lastVisSig = -1;

  String _aspectRatio = '9:16';
  String _exportResolution = '1080p';
  int _exportFps = 30;



  VideoPlayerController? _videoController;
  int _loadedClipIndex = -1;
  Ticker? _ticker;
  double _tickStartPlayhead = 0.0;
  int _lastDriftMs = 0;
  bool _starting = false;
  VideoPlayerController? _nextController;
  int _nextIndex = -1;
  bool _preloading = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed && _isPlaying) _stopPlayback();
  }

  double get _totalTimelineSeconds {
    if (_clips.isEmpty) return 0.0;
    return _clips.fold(0.0, (sum, c) => sum + c.effectiveDuration);
  }

  EditorClip? get _activeClip {
    if (_selectedClipIndex >= 0 && _selectedClipIndex < _clips.length) {
      return _clips[_selectedClipIndex];
    }
    if (_clips.isNotEmpty) return _clips[0];
    return null;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ticker?.dispose();
    _nextController?.dispose();
    _videoController?.dispose();
    for (final c in _layerCtrls.values) {
      c.dispose();
    }
    _playhead.dispose();
    super.dispose();
  }

  void _showSnack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg, style: const TextStyle(color: Colors.white)),
        backgroundColor: const Color(0xFF1E1E26),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 2),
      ),
    );
  }

  Future<Uint8List?> _extractThumb(String path, {int width = 140}) async {
    try {
      final dir = await getTemporaryDirectory();
      final out =
          '${dir.path}/th_${DateTime.now().microsecondsSinceEpoch}.jpg';
      final ok = await FcNativeVideoThumbnail().getVideoThumbnail(
        srcFile: path,
        destFile: out,
        width: width,
        height: width,
        format: 'jpeg',
        quality: 65,
      );
      if (ok && await File(out).exists()) {
        return await File(out).readAsBytes();
      }
    } catch (_) {}
    return null;
  }

  /// One FFmpeg call extracts evenly spaced, different frames for the clip.
  Future<void> _generateFilmstrip(EditorClip clip) async {
    final count = (clip.effectiveDuration / 1.2).round().clamp(4, 16);
    clip.thumbnails = List<Uint8List?>.filled(count, null);
    try {
      final dir = await getTemporaryDirectory();
      final span = math.max(0.5, clip.duration);
      final fpsVal = count / span;
      final pattern = '${dir.path}/fs_${clip.id}_%02d.jpg';
      final cmd = '-y -ss ${clip.trimStartSec.toStringAsFixed(3)} '
          '-t ${span.toStringAsFixed(3)} -i "${clip.sourcePath}" '
          '-vf "fps=${fpsVal.toStringAsFixed(5)},scale=-2:112" '
          '-frames:v $count -q:v 6 "$pattern"';
      final session = await FFmpegKit.execute(cmd);
      final rc = await session.getReturnCode();
      if (ReturnCode.isSuccess(rc)) {
        Uint8List? last;
        final frames = List<Uint8List?>.filled(count, null);
        for (int i = 0; i < count; i++) {
          final f = File('${dir.path}/fs_${clip.id}_${(i + 1).toString().padLeft(2, '0')}.jpg');
          if (await f.exists()) {
            frames[i] = await f.readAsBytes();
            await f.delete();
          }
          if (frames[i] != null) last = frames[i];
          frames[i] ??= last;
        }
        if (frames.any((e) => e != null) && mounted) {
          setState(() => clip.thumbnails = frames);
          return;
        }
      }
    } catch (_) {}
    // Fallback: single native thumbnail repeated.
    final bytes = await _extractThumb(clip.sourcePath);
    if (bytes != null && mounted) {
      setState(() => clip.thumbnails = List<Uint8List?>.filled(count, bytes));
    }
  }

  Future<void> _openMediaPicker({bool asPip = false}) async {
    final perm = await PhotoManager.requestPermissionExtend();
    if (!perm.isAuth && !perm.hasAccess) {
      _showSnack('Please allow Gallery access to import media.');
      return;
    }

    final albums = await PhotoManager.getAssetPathList(
      type: asPip ? RequestType.common : RequestType.video,
      hasAll: true,
    );
    if (albums.isEmpty) {
      _showSnack('No videos found on device.');
      return;
    }

    final assets = await albums.first.getAssetListPaged(page: 0, size: 60);
    if (!mounted) return;

    await showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF141419),
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SizedBox(
        height: MediaQuery.of(context).size.height * 0.72,
        child: Column(
          children: [
            const SizedBox(height: 12),
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.white24,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                asPip ? 'Select Overlay (PiP)' : 'Select Videos',
                style:
                    const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
              ),
            ),
            Expanded(
              child: GridView.builder(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 3,
                  crossAxisSpacing: 8,
                  mainAxisSpacing: 8,
                ),
                itemCount: assets.length,
                itemBuilder: (_, idx) {
                  final asset = assets[idx];
                  return FutureBuilder<Uint8List?>(
                    future: asset.thumbnailDataWithSize(
                      const ThumbnailSize(240, 240),
                    ),
                    builder: (_, snap) {
                      return GestureDetector(
                        onTap: () async {
                          Navigator.pop(ctx);
                          final file = await asset.file;
                          if (file == null) return;
                          if (asPip) {
                            await _addOverlay(
                              file.path,
                              asset.type == AssetType.video,
                            );
                          } else {
                            await _addVideoFile(
                              file.path,
                              asset.duration.toDouble().clamp(1.0, 600.0),
                            );
                          }
                        },
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(10),
                              child: snap.data != null
                                  ? Image.memory(snap.data!, fit: BoxFit.cover)
                                  : Container(color: Colors.white10),
                            ),
                            if (asset.type == AssetType.video)
                              Positioned(
                                right: 6,
                                bottom: 6,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: Colors.black87,
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  child: Text(
                                    _formatTime(asset.duration.toDouble()),
                                                                       style: const TextStyle(
                                        fontSize: 10, color: Colors.white),
                                  ),
                                ),
                              ),
                          ],

                        ),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _addVideoFile(String path, double durationSec) async {
    _pushUndo();
    final clip = EditorClip(
      id: '${DateTime.now().microsecondsSinceEpoch}',
      sourcePath: path,
      title: path.split('/').last,
      duration: durationSec,
    );
    setState(() {
      _clips.add(clip);
      _selectedClipIndex = _clips.length - 1;
    });
    _generateFilmstrip(clip);
    await _syncVideoToPlayhead(forceReload: true);
  }

  Future<VideoPlayerController?> _ensureCtrl(String id, String path,
      {required bool muted}) async {
    final existing = _layerCtrls[id];
    if (existing != null) return existing;
    try {
      final c = VideoPlayerController.file(File(path));
      await c.initialize();
      await c.setVolume(muted ? 0 : 1);
      _layerCtrls[id] = c;
      return c;
    } catch (_) {
      return null;
    }
  }

  Future<void> _addOverlay(String path, bool isVideo) async {
    final id = newLayerId();
    double ar = 1.0;
    double dur = 3.0;
    if (isVideo) {
      final c = await _ensureCtrl(id, path, muted: true);
      if (c == null) {
        _showSnack('Could not open that video.');
        return;
      }
      await c.setLooping(true);
      ar = c.value.aspectRatio;
      dur = math.max(0.5, c.value.duration.inMilliseconds / 1000.0);
    }
    _pushUndo();
    setState(() {
      _overlays.add(OverlayLayer(
        id: id,
        path: path,
        isVideo: isVideo,
        aspectRatio: ar,
        normY: 0.3 + 0.08 * (_overlays.length % 4),
        startSec: _playheadSec,
        durSec: _fitLayerDur(_playheadSec, dur),
      ));
      _selectedLayerId = id;
    });
  }

  Future<void> _pickAudioTrack() async {
    final result = await FilePicker.pickFiles(type: FileType.audio);
    if (result == null || result.isEmpty || result.single.path == null) return;
    final path = result.single.path!;
    final id = newLayerId();
    final c = await _ensureCtrl(id, path, muted: false);
    final dur = c == null
        ? math.max(1.0, _totalTimelineSeconds)
        : c.value.duration.inMilliseconds / 1000.0;
    _pushUndo();
    setState(() {
      _audios.add(AudioLayer(
        id: id,
        path: path,
        name: result.single.name,
        startSec: _playheadSec,
        durSec: _fitLayerDur(_playheadSec, dur),
      ));
      _selectedLayerId = id;
    });
    _showSnack('Added audio: ${result.single.name}');
  }

  int _clipIndexAtTime(double t) {
    double acc = 0.0;
    for (int i = 0; i < _clips.length; i++) {
      final d = _clips[i].effectiveDuration;
      if (t <= acc + d || i == _clips.length - 1) {
        return i;
      }
      acc += d;
    }
    return 0;
  }

  double _clipStartOffset(int index) {
    double acc = 0.0;
    for (int i = 0; i < index && i < _clips.length; i++) {
      acc += _clips[i].effectiveDuration;
    }
    return acc;
  }

  Future<void> _syncVideoToPlayhead({bool forceReload = false}) async {
    if (_clips.isEmpty) return;
    final idx = _clipIndexAtTime(_playheadSec);
    final clip = _clips[idx];
    final localTimelineSec = (_playheadSec - _clipStartOffset(idx)).clamp(
      0.0,
      clip.effectiveDuration,
    );
    final sourceSeekSec = clip.trimStartSec + (localTimelineSec * clip.speed);

    if (forceReload ||
        _loadedClipIndex != idx ||
        _videoController == null ||
        _videoController!.dataSource != 'file://${clip.sourcePath}') {
      final oldCtrl = _videoController;
      final newCtrl = VideoPlayerController.file(File(clip.sourcePath));
      await newCtrl.initialize();
      await newCtrl.setPlaybackSpeed(clip.speed);
      await newCtrl.setVolume(clip.volume.clamp(0.0, 1.0));
      await newCtrl.seekTo(
        Duration(milliseconds: (sourceSeekSec * 1000).round()),
      );
      if (_isPlaying) await newCtrl.play();

      if (mounted) {
        setState(() {
          _videoController = newCtrl;
          _loadedClipIndex = idx;
        });
      }
      oldCtrl?.dispose();
    } else if (!_isPlaying) {
      await _videoController!.seekTo(
        Duration(milliseconds: (sourceSeekSec * 1000).round()),
      );
    }
  }

  // ---------- Playback (ticker-driven, gapless clip changes) ----------
  void _togglePlayback() {
    if (_clips.isEmpty) return;
    if (_isPlaying) {
      _stopPlayback();
    } else {
      _startPlayback();
    }
  }

  Future<void> _startPlayback() async {
    if (_starting) return;
    _starting = true;
    try {
      if (_playheadSec >= _totalTimelineSeconds - 0.05) _playheadSec = 0.0;
      _discardPreload();
      await _syncVideoToPlayhead(); // paused: reloads or seeks to the playhead
      if (!mounted) return;
      setState(() => _isPlaying = true);
      await _videoController?.play();
      _layerGate();
      _tickStartPlayhead = _playheadSec;
      _lastDriftMs = 0;
      _ticker?.dispose();
      _ticker = createTicker(_onTick)..start();
    } finally {
      _starting = false;
    }
  }

  void _stopPlayback() {
    _ticker?.stop();
    _videoController?.pause();
    _pauseLayerPlayers();
    _discardPreload();
    if (mounted) setState(() => _isPlaying = false);
  }

  void _onTick(Duration elapsed) {
    if (!mounted || !_isPlaying) {
      _ticker?.stop();
      return;
    }
    final total = _totalTimelineSeconds;
    final t = _tickStartPlayhead + elapsed.inMicroseconds / 1000000.0;
    if (t >= total) {
      _ticker?.stop();
      _videoController?.pause();
      _pauseLayerPlayers();
      _discardPreload();
      _playheadSec = total;
      setState(() => _isPlaying = false);
      return;
    }
    final prevIdx = _clipIndexAtTime(_playheadSec);
    final newIdx = _clipIndexAtTime(t);
    _playheadSec = t;
    _afterPlayheadChange();

    if (newIdx != prevIdx) {
      _advanceToClip(newIdx);
    } else {
      _driftCorrect(elapsed);
      if (!_preloading && newIdx + 1 < _clips.length && _nextIndex != newIdx + 1) {
        final remaining =
            _clipStartOffset(newIdx) + _clips[newIdx].effectiveDuration - t;
        if (remaining < 2.0) _preloadClip(newIdx + 1);
      }
    }
  }

  /// Swap to the already-prepared next player so there is no black flash.
  Future<void> _advanceToClip(int idx) async {
    final next = _nextController;
    if (next != null && _nextIndex == idx) {
      final old = _videoController;
      _nextController = null;
      _nextIndex = -1;
      await next.play();
      if (!mounted) {
        next.dispose();
        return;
      }
      setState(() {
        _videoController = next;
        _loadedClipIndex = idx;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) => old?.dispose());
    } else {
      await _syncVideoToPlayhead(forceReload: true);
    }
  }

  Future<void> _preloadClip(int idx) async {
    _preloading = true;
    _nextIndex = idx;
    try {
      final clip = _clips[idx];
      final c = VideoPlayerController.file(File(clip.sourcePath));
      await c.initialize();
      await c.setPlaybackSpeed(clip.speed);
      await c.setVolume(clip.volume.clamp(0.0, 1.0));
      await c.seekTo(Duration(milliseconds: (clip.trimStartSec * 1000).round()));
      if (!mounted || _nextIndex != idx || !_isPlaying) {
        await c.dispose();
      } else {
        _nextController = c;
      }
    } catch (_) {
      _nextIndex = -1;
    } finally {
      _preloading = false;
    }
  }

  void _discardPreload() {
    _nextController?.dispose();
    _nextController = null;
    _nextIndex = -1;
  }

  /// The ticker is the master clock; nudge the video only if it strays a lot.
  void _driftCorrect(Duration elapsed) {
    final ms = elapsed.inMilliseconds;
    if (ms - _lastDriftMs < 1500) return;
    _lastDriftMs = ms;
    final c = _videoController;
    if (c == null || !c.value.isInitialized || !c.value.isPlaying) return;
    final idx = _clipIndexAtTime(_playheadSec);
    final clip = _clips[idx];
    final local = _playheadSec - _clipStartOffset(idx);
    if (local < 0.8) return;
    final expected = clip.trimStartSec + local * clip.speed;
    final actual = c.value.position.inMilliseconds / 1000.0;
    if ((actual - expected).abs() > 0.5) {
      c.seekTo(Duration(milliseconds: (expected * 1000).round()));
    }
  }

  Duration _loopPos(VideoPlayerController c, double sec) {
    final d = c.value.duration.inMilliseconds / 1000.0;
    final s = math.max(0.0, sec);
    final wrapped = d > 0 ? s % d : s;
    return Duration(milliseconds: (wrapped * 1000).round());
  }

  /// Starts and stops overlay videos and audio layers as the playhead enters
  /// and leaves their time ranges (this is what makes audio play live).
  void _layerGate() {
    final t = _playheadSec;
    for (final o in _overlays) {
      if (!o.isVideo) continue;
      final c = _layerCtrls[o.id];
      if (c == null || !c.value.isInitialized) continue;
      final active = _isPlaying && _inRange(t, o.startSec, o.durSec);
      if (active && !c.value.isPlaying) {
        c.seekTo(_loopPos(c, o.inSec + (t - o.startSec))).then((_) {
          if (_isPlaying && _inRange(_playheadSec, o.startSec, o.durSec)) {
            c.play();
          }
        });
      } else if (!active && c.value.isPlaying) {
        c.pause();
      }
    }
    for (final a in _audios) {
      final c = _layerCtrls[a.id];
      if (c == null || !c.value.isInitialized) continue;
      final active = _isPlaying && _inRange(t, a.startSec, a.durSec);
      if (active && !c.value.isPlaying) {
        final src = a.inSec + (t - a.startSec);
        if (src * 1000 >= c.value.duration.inMilliseconds) continue;
        c.setVolume(a.volume.clamp(0.0, 1.0));
        c.seekTo(Duration(milliseconds: (src * 1000).round())).then((_) {
          if (_isPlaying && _inRange(_playheadSec, a.startSec, a.durSec)) {
            c.play();
          }
        });
      } else if (!active && c.value.isPlaying) {
        c.pause();
      }
    }
  }

  /// While paused, keep overlay videos on the frame under the playhead.
  Future<void> _layerSeek() async {
    if (_isPlaying) return;
    final t = _playheadSec;
    for (final o in _overlays) {
      if (!o.isVideo || !_inRange(t, o.startSec, o.durSec)) continue;
      final c = _layerCtrls[o.id];
      if (c == null || !c.value.isInitialized) continue;
      await c.seekTo(_loopPos(c, o.inSec + (t - o.startSec)));
    }
  }

  void _pauseLayerPlayers() {
    for (final c in _layerCtrls.values) {
      if (c.value.isInitialized && c.value.isPlaying) c.pause();
    }
  }

  void _splitSelectedClip() {
    if (_clips.isEmpty) return;
    final idx = _clipIndexAtTime(_playheadSec);
    final clip = _clips[idx];
    final startOff = _clipStartOffset(idx);
    final localEffective = _playheadSec - startOff;

    if (localEffective < 0.4 ||
        (clip.effectiveDuration - localEffective) < 0.4) {
      _showSnack('Move playhead inside the clip to split.');
      return;
    }

    _pushUndo();
    final splitSourceDelta = localEffective * clip.speed;
    final firstHalf = clip.clone()..duration = splitSourceDelta;
    final secondHalf = clip.clone()
      ..trimStartSec = clip.trimStartSec + splitSourceDelta
      ..duration = clip.duration - splitSourceDelta
      ..transitionToHere = 'None';

    setState(() {
      _clips.removeAt(idx);
      _clips.insert(idx, firstHalf);
      _clips.insert(idx + 1, secondHalf);
      _selectedClipIndex = idx + 1;
    });
    _generateFilmstrip(firstHalf);
    _generateFilmstrip(secondHalf);
    _syncVideoToPlayhead(forceReload: true);
    _showSnack('Clip split');
  }

  void _openTransitionSheet(int clipIndex) {
    final options = ['None', 'Fade', 'Dissolve', 'Wipe Left', 'Slide Up', 'Zoom'];
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF16161C),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Transition Effect',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            const SizedBox(height: 14),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: options.map((t) {
                final active = _clips[clipIndex].transitionToHere == t;
                return ChoiceChip(
                  label: Text(t),
                  selected: active,
                  selectedColor: const Color(0xFF00E5FF),
                  labelStyle: TextStyle(
                    color: active ? Colors.black : Colors.white,
                    fontWeight: FontWeight.w600,
                  ),
                  onSelected: (_) {
                    _pushUndo();
                    setState(() => _clips[clipIndex].transitionToHere = t);
                    Navigator.pop(context);
                  },
                );
              }).toList(),
            ),
          ],
        ),
      ),
    );
  }

  void _openTextEditor({TextLayer? existing}) {
    final ctrl = TextEditingController(text: existing?.text ?? '');
    Color color = existing?.color ?? Colors.white;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF16161C),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => Padding(
          padding: EdgeInsets.only(
            left: 20,
            right: 20,
            top: 20,
            bottom: MediaQuery.of(ctx).viewInsets.bottom + 20,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: ctrl,
                autofocus: true,
                style: const TextStyle(color: Colors.white, fontSize: 16),
                decoration: InputDecoration(
                  hintText: 'Enter caption or title...',
                  hintStyle: const TextStyle(color: Colors.white38),
                  filled: true,
                  fillColor: Colors.white10,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      Colors.white,
                      const Color(0xFF00E5FF),
                      Colors.yellowAccent,
                      Colors.pinkAccent,
                    ].map((c) {
                      final picked = c.value == color.value;
                      return GestureDetector(
                        onTap: () => setSheet(() => color = c),
                        child: Container(
                          width: 28,
                          height: 28,
                          margin: const EdgeInsets.only(right: 10),
                          decoration: BoxDecoration(
                            color: c,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: picked ? Colors.white : Colors.white24,
                              width: picked ? 3 : 1.5,
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                  ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF00E5FF),
                      foregroundColor: Colors.black,
                    ),
                    onPressed: () {
                      final txt = ctrl.text.trim();
                      Navigator.pop(ctx);
                      if (txt.isEmpty) return;
                      _pushUndo();
                      setState(() {
                        if (existing != null) {
                          existing.text = txt;
                          existing.color = color;
                        } else {
                          final l = TextLayer(
                            id: newLayerId(),
                            text: txt,
                            color: color,
                            normY: 0.78 - 0.08 * (_texts.length % 4),
                            startSec: _playheadSec,
                            durSec: _fitLayerDur(_playheadSec, 3.0),
                          );
                          _texts.add(l);
                          _selectedLayerId = l.id;
                        }
                      });
                    },
                    child: const Text('Done',
                        style: TextStyle(fontWeight: FontWeight.bold)),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _openSpeedSheet() {
    if (_activeClip == null) return;
    _pushUndo();
    final clip = _activeClip;
    if (clip == null) return;
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF16161C),
      builder: (_) => StatefulBuilder(
        builder: (ctx, setModalState) => Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Speed: ${clip.speed.toStringAsFixed(2)}x',
                  style: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.bold)),
              Slider(
                value: clip.speed,
                min: 0.25,
                max: 3.0,
                divisions: 11,
                activeColor: const Color(0xFF00E5FF),
                onChanged: (v) {
                  setModalState(() => clip.speed = v);
                  setState(() {});
                  _videoController?.setPlaybackSpeed(v);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _openFilterAndAdjustSheet() {
    if (_activeClip == null) return;
    _pushUndo();
    final clip = _activeClip;
    if (clip == null) return;
    final filters = ['Normal', 'Cinematic', 'Warm', 'Vivid', 'B&W'];
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF16161C),
      builder: (_) => StatefulBuilder(
        builder: (ctx, setModalState) => Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Filters & Color Adjust',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                children: filters.map((f) {
                  final sel = clip.filter == f;
                  return ChoiceChip(
                    label: Text(f),
                    selected: sel,
                    selectedColor: const Color(0xFF00E5FF),
                    labelStyle:
                        TextStyle(color: sel ? Colors.black : Colors.white),
                    onSelected: (_) {
                      setModalState(() => clip.filter = f);
                      setState(() {});
                    },
                  );
                }).toList(),
              ),
              const SizedBox(height: 12),
              Text('Brightness: ${(clip.brightness * 100).round()}%'),
              Slider(
                value: clip.brightness,
                min: -0.5,
                max: 0.5,
                activeColor: const Color(0xFF00E5FF),
                onChanged: (v) {
                  setModalState(() => clip.brightness = v);
                  setState(() {});
                },
              ),
              Text('Contrast: ${clip.contrast.toStringAsFixed(2)}'),
              Slider(
                value: clip.contrast,
                min: 0.5,
                max: 1.6,
                activeColor: const Color(0xFF00E5FF),
                onChanged: (v) {
                  setModalState(() => clip.contrast = v);
                  setState(() {});
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _openMaskSheet() {
    if (_activeClip == null) return;
    _pushUndo();
    final clip = _activeClip;
    if (clip == null) return;
    final masks = ['None', 'Circle', 'Rectangle', 'Split'];
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF16161C),
      builder: (_) => Padding(
        padding: const EdgeInsets.all(20),
        child: Wrap(
          spacing: 10,
          children: masks.map((m) {
            final sel = clip.maskShape == m;
            return ChoiceChip(
              label: Text(m),
              selected: sel,
              selectedColor: const Color(0xFF00E5FF),
              labelStyle: TextStyle(color: sel ? Colors.black : Colors.white),
              onSelected: (_) {
                setState(() => clip.maskShape = m);
                Navigator.pop(context);
              },
            );
          }).toList(),
        ),
      ),
    );
  }

  void _openRatioSheet() {
    final ratios = ['9:16', '16:9', '1:1', '4:5'];
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF16161C),
      builder: (_) => Padding(
        padding: const EdgeInsets.all(20),
        child: Wrap(
          spacing: 12,
          children: ratios.map((r) {
            final sel = _aspectRatio == r;
            return ChoiceChip(
              label: Text(r),
              selected: sel,
              selectedColor: const Color(0xFF00E5FF),
              labelStyle: TextStyle(color: sel ? Colors.black : Colors.white),
              onSelected: (_) {
                setState(() => _aspectRatio = r);
                Navigator.pop(context);
              },
            );
          }).toList(),
        ),
      ),
    );
  }

  ColorFilter _buildLiveColorFilter(EditorClip clip) {
    final b = clip.brightness * 120;
    final c = clip.contrast;
    List<double> m = [
      c, 0, 0, 0, b,
      0, c, 0, 0, b,
      0, 0, c, 0, b,
      0, 0, 0, 1, 0,
    ];
    if (clip.filter == 'B&W') {
      m = [
        0.33 * c, 0.59 * c, 0.11 * c, 0, b,
        0.33 * c, 0.59 * c, 0.11 * c, 0, b,
        0.33 * c, 0.59 * c, 0.11 * c, 0, b,
        0, 0, 0, 1, 0,
      ];
    } else if (clip.filter == 'Warm') {
      m[4] += 18;
      m[14] -= 18;
    } else if (clip.filter == 'Cinematic') {
      m[14] += 14;
    }
    return ColorFilter.matrix(m);
  }

  Future<void> _runExportPipeline() async {
    if (_isBusy || _clips.isEmpty) return;
    if (_isPlaying) _togglePlayback();
    setState(() => _isBusy = true);

    final progressNotifier = ValueNotifier<double>(0.05);
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => PopScope(
        canPop: false,
        child: Dialog(
          backgroundColor: const Color(0xFF16161B),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: ValueListenableBuilder<double>(
              valueListenable: progressNotifier,
              builder: (_, val, __) => Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircularProgressIndicator(
                    value: val,
                    color: const Color(0xFF00E5FF),
                    strokeWidth: 5,
                  ),
                  const SizedBox(height: 18),
                  Text(
                    'Exporting ${_exportResolution.toUpperCase()} • ${(val * 100).toInt()}%',
                    style: const TextStyle(
                        fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Rendering natively via C++ FFmpeg...',
                    style: TextStyle(color: Colors.white60, fontSize: 12),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    await NativeRenderEngine.renderTimeline(
      clips: _clips,
      resolution: _exportResolution,
      aspectRatio: _aspectRatio,
      fps: _exportFps,
      overlays: _overlays,
      texts: _texts,
      audios: _audios,
      totalDurationSec: _totalTimelineSeconds,
      onProgress: (pct) => progressNotifier.value = pct,
      onSuccess: (outPath) {
        if (mounted) Navigator.pop(context);
        _showSnack('Exported ${_exportResolution.toUpperCase()} to Gallery!');
        progressNotifier.dispose();
        if (mounted) setState(() => _isBusy = false);
      },
      onError: (err) {
        if (mounted) Navigator.pop(context);
        _showSnack('Export failed: $err');
        progressNotifier.dispose();
        if (mounted) setState(() => _isBusy = false);
      },
    );
  }

  String _formatTime(double sec) {
    final s = sec.clamp(0.0, 3599.0);
    final mins = (s ~/ 60).toString().padLeft(2, '0');
    final rem = (s % 60).toStringAsFixed(1).padLeft(4, '0');
    return '$mins:$rem';
  }

  double _canvasAspectValue() {
    switch (_aspectRatio) {
      case '16:9':
        return 16 / 9;
      case '1:1':
        return 1.0;
      case '4:5':
        return 4 / 5;
      case '9:16':
      default:
        return 9 / 16;
    }
  }

  @override
  Widget build(BuildContext context) {
    final activeClip = _activeClip;
    _lastVisSig = _visSig();
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            // 1. CapCut Top Header Bar
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Row(
                children: [
                  IconButton(
                    icon: const Icon(Icons.close, color: Colors.white70),
                    onPressed: _resetProject,
                  ),
                  IconButton(
                    icon: Icon(Icons.undo,
                        color: _undoStack.isEmpty
                            ? Colors.white24
                            : Colors.white70),
                    onPressed: _undoStack.isEmpty ? null : _undo,
                  ),
                  IconButton(
                    icon: Icon(Icons.redo,
                        color: _redoStack.isEmpty
                            ? Colors.white24
                            : Colors.white70),
                    onPressed: _redoStack.isEmpty ? null : _redo,
                  ),
                  const Spacer(),
                  GestureDetector(
                    onLongPress: () => setState(() => _exportFps =
                        _exportFps == 30 ? 60 : (_exportFps == 60 ? 24 : 30)),
                    onTap: () {
                      setState(() {
                        _exportResolution = _exportResolution == '1080p'
                            ? '4K'
                            : (_exportResolution == '4K' ? '720p' : '1080p');
                      });
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: const Color(0xFF1A1A22),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: Colors.white12),
                      ),
                      child: Row(
                        children: [
                          Text(
                            '${_exportResolution.toUpperCase()} • ${_exportFps}fps',
                            style: const TextStyle(
                                fontSize: 12, fontWeight: FontWeight.w600),
                          ),
                          const Icon(Icons.keyboard_arrow_down, size: 16),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF00E5FF),
                      foregroundColor: Colors.black,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 8),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                    onPressed: _clips.isEmpty ? null : _runExportPipeline,
                    child: const Text('Export',
                        style: TextStyle(fontWeight: FontWeight.bold)),
                  ),
                ],
              ),
            ),

            // 2. Interactive Video Preview Canvas
            Expanded(
              flex: 5,
              child: Center(
                child: AspectRatio(
                  aspectRatio: _canvasAspectValue(),
                  child: Container(
                    decoration: BoxDecoration(
                      color: Colors.black,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: Colors.white10),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: LayoutBuilder(
                      builder: (ctx, box) {
                        return Stack(
                          fit: StackFit.expand,
                          children: [
                            if (_videoController != null &&
                                _videoController!.value.isInitialized &&
                                activeClip != null)
                              ClipPath(
                                clipper:
                                    _CapCutMaskClipper(activeClip.maskShape),
                                child: ColorFiltered(
                                  colorFilter:
                                      _buildLiveColorFilter(activeClip),
                                  child: FittedBox(
                                    fit: BoxFit.cover,
                                    child: SizedBox(
                                      width:
                                          _videoController!.value.size.width,
                                      height:
                                          _videoController!.value.size.height,
                                      child: VideoPlayer(_videoController!),
                                    ),
                                  ),
                                ),
                              )
                            else if (_clips.isEmpty)
                              Center(
                                child: ElevatedButton.icon(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: const Color(0xFF00E5FF),
                                    foregroundColor: Colors.black,
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 20, vertical: 14),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(14),
                                    ),
                                  ),
                                  icon: const Icon(Icons.add_box_rounded),
                                  label: const Text(
                                    'New Project',
                                    style: TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.bold),
                                  ),
                                  onPressed: () => _openMediaPicker(),
                                ),
                              ),

                            // Overlays and text layers
                            ..._previewLayers(box),
                          ],
                        );
                      },
                    ),
                  ),
                ),
              ),
            ),

            // 3. Playback Transport Bar
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              child: Row(
                children: [
                  ValueListenableBuilder<double>(
                    valueListenable: _playhead,
                    builder: (_, t, __) => Text(
                      '${_formatTime(t)} / ${_formatTime(_totalTimelineSeconds)}',
                      style: const TextStyle(
                          fontSize: 12,
                          color: Colors.white70,
                          fontFeatures: [FontFeature.tabularFigures()]),
                    ),
                  ),
                  const Spacer(),
                  IconButton(
                    icon: Icon(
                      _isPlaying
                          ? Icons.pause_rounded
                          : Icons.play_arrow_rounded,
                      size: 32,
                      color: Colors.white,
                    ),
                    onPressed: _togglePlayback,
                  ),
                  const Spacer(),
                  IconButton(
                    icon: const Icon(Icons.add_circle_outline,
                        color: Color(0xFF00E5FF)),
                    tooltip: 'Add more clips',
                    onPressed: () => _openMediaPicker(),
                  ),
                ],
              ),
            ),

            // 4. Multi-track timeline (see timeline.dart)
            Expanded(
              flex: 4,
              child: CutVexTimeline(
                clips: _clips,
                selectedIndex: _selectedClipIndex,
                selectedLayerId: _selectedLayerId,
                playhead: _playhead,
                totalSeconds: _totalTimelineSeconds,
                layers: [
                  for (final o in _overlays)
                    TimelineLayer(
                      id: o.id,
                      kind: TrackKind.overlay,
                      label: o.isVideo ? 'Overlay video' : 'Overlay photo',
                      start: o.startSec,
                      duration: o.durSec,
                      fill: const Color(0xFF2B2250),
                      border: const Color(0xFF9B7BFF),
                      icon: Icons.layers,
                    ),
                  for (final t in _texts)
                    TimelineLayer(
                      id: t.id,
                      kind: TrackKind.text,
                      label: 'T  ${t.text}',
                      start: t.startSec,
                      duration: t.durSec,
                      fill: const Color(0xFF3A1E35),
                      border: Colors.pinkAccent,
                      icon: Icons.text_fields,
                    ),
                  for (final a in _audios)
                    TimelineLayer(
                      id: a.id,
                      kind: TrackKind.audio,
                      label: a.name,
                      start: a.startSec,
                      duration: a.durSec,
                      fill: const Color(0xFF0E3A42),
                      border: const Color(0xFF00E5FF),
                      icon: Icons.music_note,
                      waveform: true,
                    ),
                ],
                onSeek: _onTimelineSeek,
                onScrubStart: _onScrubStart,
                onClipTap: (i) => setState(() {
                  _selectedClipIndex = i;
                  _selectedLayerId = null;
                }),
                onLayerSelect: (id) => setState(() => _selectedLayerId = id),
                onLayerTap: _onLayerTap,
                onLayerChanged: _onLayerChanged,
                onAddAudio: _pickAudioTrack,
                onTrimBegin: _pushUndo,
                onTrimClip: _trimClip,
                onTransitionTap: _openTransitionSheet,
                onAddClip: () => _openMediaPicker(),
              ),
            ),

            // 5. CapCut Contextual Bottom Toolbar
            Container(
              height: 68,
              color: const Color(0xFF0B0B0E),
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                children: [
                  _toolBtn(Icons.content_cut, 'Split', _splitSelectedClip),
                  _toolBtn(Icons.speed, 'Speed', _openSpeedSheet),
                  _toolBtn(Icons.volume_up, 'Volume', _openVolumeSheet),
                  _toolBtn(Icons.music_note, 'Audio', _pickAudioTrack),
                  _toolBtn(Icons.text_fields, 'Text', _openTextEditor),
                  _toolBtn(Icons.layers, 'Overlay',
                      () => _openMediaPicker(asPip: true)),
                  _toolBtn(Icons.auto_awesome, 'Filters',
                      _openFilterAndAdjustSheet),
                  _toolBtn(Icons.vignette, 'Mask', _openMaskSheet),
                  _toolBtn(Icons.aspect_ratio, 'Ratio', _openRatioSheet),
                  _toolBtn(Icons.copy, 'Duplicate', _duplicateSelected),
                  _toolBtn(Icons.delete_outline, 'Delete', _deleteSelected),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ---------- Undo / Redo ----------
  _Snapshot _snapshot() => _Snapshot(
        _clips.map((c) => c.clone()).toList(),
        _overlays.map((o) => o.copy()).toList(),
        _texts.map((t) => t.copy()).toList(),
        _audios.map((a) => a.copy()).toList(),
      );

  void _pushUndo() {
    _undoStack.add(_snapshot());
    if (_undoStack.length > 40) _undoStack.removeAt(0);
    _redoStack.clear();
  }

  Future<void> _undo() async {
    if (_undoStack.isEmpty) return;
    if (_isPlaying) _stopPlayback();
    _redoStack.add(_snapshot());
    await _restore(_undoStack.removeLast());
  }

  Future<void> _redo() async {
    if (_redoStack.isEmpty) return;
    if (_isPlaying) _stopPlayback();
    _undoStack.add(_snapshot());
    await _restore(_redoStack.removeLast());
  }

  Future<void> _restore(_Snapshot snap) async {
    setState(() {
      _clips
        ..clear()
        ..addAll(snap.clips);
      _overlays
        ..clear()
        ..addAll(snap.overlays);
      _texts
        ..clear()
        ..addAll(snap.texts);
      _audios
        ..clear()
        ..addAll(snap.audios);
      _selectedClipIndex =
          _clips.isEmpty ? -1 : _selectedClipIndex.clamp(0, _clips.length - 1);
      _playheadSec = _playheadSec.clamp(0.0, _totalTimelineSeconds);
      if (_kindOf(_selectedLayerId) == null) _selectedLayerId = null;
    });
    for (final o in _overlays) {
      if (o.isVideo) await _ensureCtrl(o.id, o.path, muted: true);
    }
    for (final a in _audios) {
      await _ensureCtrl(a.id, a.path, muted: false);
    }
    if (_clips.isEmpty) {
      _videoController?.dispose();
      _videoController = null;
      _loadedClipIndex = -1;
      return;
    }
    await _syncVideoToPlayhead(forceReload: true);
  }

  void _resetProject() {
    if (_clips.isEmpty &&
        _overlays.isEmpty &&
        _texts.isEmpty &&
        _audios.isEmpty) {
      return;
    }
    if (_isPlaying) _stopPlayback();
    for (final c in _layerCtrls.values) {
      c.dispose();
    }
    _layerCtrls.clear();
    _videoController?.dispose();
    _videoController = null;
    _loadedClipIndex = -1;
    setState(() {
      _clips.clear();
      _overlays.clear();
      _texts.clear();
      _audios.clear();
      _undoStack.clear();
      _redoStack.clear();
      _selectedClipIndex = -1;
      _selectedLayerId = null;
      _playheadSec = 0.0;
    });
  }

  // ---------- Layer helpers ----------
  TrackKind? _kindOf(String? id) {
    if (id == null) return null;
    if (_overlays.any((l) => l.id == id)) return TrackKind.overlay;
    if (_texts.any((l) => l.id == id)) return TrackKind.text;
    if (_audios.any((l) => l.id == id)) return TrackKind.audio;
    return null;
  }

  AudioLayer? get _selectedAudio {
    final id = _selectedLayerId;
    if (id == null) return null;
    for (final a in _audios) {
      if (a.id == id) return a;
    }
    return null;
  }

  bool _inRange(double t, double start, double dur) =>
      t >= start - 0.001 && t <= start + dur;

  // ---------- Duplicate / Delete ----------
  void _duplicateSelected() {
    final layerId = _selectedLayerId;
    if (layerId != null) {
      _duplicateLayer(layerId);
      return;
    }
    final clip = _activeClip;
    if (clip == null) return;
    final idx = _selectedClipIndex < 0 ? 0 : _selectedClipIndex;
    _pushUndo();
    setState(() {
      _clips.insert(idx + 1, clip.clone());
      _selectedClipIndex = idx + 1;
    });
  }

  Future<void> _duplicateLayer(String id) async {
    final kind = _kindOf(id);
    if (kind == null) return;
    _pushUndo();
    final newId = newLayerId();
    switch (kind) {
      case TrackKind.overlay:
        final o = _overlays.firstWhere((e) => e.id == id);
        final n = o.copy(newId: newId)
          ..normX = (o.normX + 0.06).clamp(0.05, 0.95)
          ..normY = (o.normY + 0.06).clamp(0.05, 0.95);
        if (o.isVideo) {
          final c = await _ensureCtrl(newId, o.path, muted: true);
          await c?.setLooping(true);
        }
        setState(() => _overlays.add(n));
        break;
      case TrackKind.text:
        final t = _texts.firstWhere((e) => e.id == id);
        setState(() => _texts.add(t.copy(newId: newId)
          ..normY = (t.normY + 0.07).clamp(0.05, 0.95)));
        break;
      case TrackKind.audio:
        final a = _audios.firstWhere((e) => e.id == id);
        await _ensureCtrl(newId, a.path, muted: false);
        setState(() => _audios.add(a.copy(newId: newId)));
        break;
    }
    setState(() => _selectedLayerId = newId);
  }

  void _deleteSelected() {
    final layerId = _selectedLayerId;
    if (layerId != null) {
      _pushUndo();
      setState(() {
        _overlays.removeWhere((l) => l.id == layerId);
        _texts.removeWhere((l) => l.id == layerId);
        _audios.removeWhere((l) => l.id == layerId);
        _selectedLayerId = null;
      });
      _layerGate();
      return;
    }
    if (_clips.isEmpty || _selectedClipIndex < 0) {
      _showSnack('Tap a clip or layer first.');
      return;
    }
    _pushUndo();
    setState(() {
      _clips.removeAt(_selectedClipIndex);
      _selectedClipIndex = _clips.isEmpty ? -1 : 0;
      _playheadSec = 0.0;
    });
    if (_clips.isEmpty) {
      _videoController?.dispose();
      _videoController = null;
      _loadedClipIndex = -1;
    } else {
      _syncVideoToPlayhead(forceReload: true);
    }
  }

  // ---------- Volume ----------
  void _openVolumeSheet() {
    final audio = _selectedAudio;
    if (audio != null) {
      _pushUndo();
      _showVolumeSheet(audio.volume, (v) {
        audio.volume = v;
        _layerCtrls[audio.id]?.setVolume(v.clamp(0.0, 1.0));
      });
      return;
    }
    final clip = _activeClip;
    if (clip == null) return;
    _pushUndo();
    _showVolumeSheet(clip.volume, (v) {
      clip.volume = v;
      // Preview player caps at 100%; export can boost to 200%.
      _videoController?.setVolume(v.clamp(0.0, 1.0));
    });
  }

  void _showVolumeSheet(double initial, ValueChanged<double> onChanged) {
    double value = initial;
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF16161C),
      builder: (_) => StatefulBuilder(
        builder: (ctx, setSheet) => Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Volume: ${(value * 100).round()}%',
                  style: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.bold)),
              Slider(
                value: value,
                min: 0.0,
                max: 2.0,
                activeColor: const Color(0xFF00E5FF),
                onChanged: (v) {
                  setSheet(() => value = v);
                  onChanged(v);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ---------- Timeline glue ----------
  double _fitLayerDur(double start, double wanted) {
    final total = _totalTimelineSeconds;
    final room = total > 0 ? total - start : wanted;
    return math.max(0.5, math.min(wanted, room));
  }

  /// Changes when the visible set of layers or the current clip changes.
  int _visSig() {
    final t = _playheadSec;
    int h = _clipIndexAtTime(t);
    for (final l in _overlays) {
      if (_inRange(t, l.startSec, l.durSec)) h = Object.hash(h, l.id);
    }
    for (final l in _texts) {
      if (_inRange(t, l.startSec, l.durSec)) h = Object.hash(h, l.id);
    }
    for (final l in _audios) {
      if (_inRange(t, l.startSec, l.durSec)) h = Object.hash(h, l.id);
    }
    return h;
  }

  /// Rebuild the screen only when something visible actually changes.
  void _afterPlayheadChange() {
    final sig = _visSig();
    if (sig != _lastVisSig) {
      _lastVisSig = sig;
      _layerGate();
      if (mounted) setState(() {});
    }
  }

  /// Coalesce rapid seeks so the video player never gets flooded.
  Future<void> _scrubSync() async {
    if (_scrubBusy) {
      _scrubPending = true;
      return;
    }
    _scrubBusy = true;
    do {
      _scrubPending = false;
      await _syncVideoToPlayhead();
      await _layerSeek();
    } while (_scrubPending);
    _scrubBusy = false;
  }

  void _onTimelineSeek(double t) {
    _playheadSec = t;
    _afterPlayheadChange();
    _scrubSync();
  }

  void _onScrubStart() {
    if (_isPlaying) _togglePlayback();
  }

  void _onLayerTap(String id) {
    switch (_kindOf(id)) {
      case TrackKind.text:
        _openTextEditor(existing: _texts.firstWhere((t) => t.id == id));
        break;
      case TrackKind.audio:
        _openVolumeSheet();
        break;
      default:
        break;
    }
  }

  void _onLayerChanged(String id, double start, double dur) {
    _pushUndo();
    setState(() {
      for (final o in _overlays) {
        if (o.id == id) {
          _applyTrim(start, dur, o.startSec, o.durSec, (d) => o.inSec += d);
          o.startSec = start;
          o.durSec = dur;
        }
      }
      for (final t in _texts) {
        if (t.id == id) {
          t.startSec = start;
          t.durSec = dur;
        }
      }
      for (final a in _audios) {
        if (a.id == id) {
          _applyTrim(start, dur, a.startSec, a.durSec, (d) => a.inSec += d);
          a.startSec = start;
          a.durSec = dur;
        }
      }
    });
    _layerGate();
  }

  /// If the end stayed put but the start moved, the left edge was trimmed:
  /// move the in-point of the source by the same amount.
  void _applyTrim(double newStart, double newDur, double oldStart,
      double oldDur, void Function(double) addIn) {
    final endMoved = ((newStart + newDur) - (oldStart + oldDur)).abs();
    final startMoved = newStart - oldStart;
    if (endMoved < 0.001 && startMoved.abs() > 0.001) addIn(startMoved);
  }

  void _trimClip(int i, bool leftEdge, double dxSec) {
    if (i < 0 || i >= _clips.length) return;
    if (_isPlaying) _stopPlayback();
    final clip = _clips[i];
    final deltaSrc = dxSec * clip.speed;
    setState(() {
      if (leftEdge) {
        final d = deltaSrc.clamp(-clip.trimStartSec, clip.duration - 0.5);
        clip.trimStartSec += d;
        clip.duration -= d;
      } else {
        final maxLen = clip.sourceDuration - clip.trimStartSec;
        clip.duration = (clip.duration + deltaSrc).clamp(0.5, maxLen);
      }
      _playheadSec = _playheadSec.clamp(0.0, _totalTimelineSeconds);
    });
    _scrubSync();
  }

  // ---------- Preview layers (overlays + text) ----------
  List<Widget> _previewLayers(BoxConstraints box) {
    final t = _playheadSec;
    const cyan = Color(0xFF00E5FF);
    final out = <Widget>[];

    for (final o in _overlays) {
      if (!_inRange(t, o.startSec, o.durSec)) continue;
      final w = box.maxWidth * o.scale;
      final h = w / o.aspectRatio;
      final sel = _selectedLayerId == o.id;
      final ctrl = _layerCtrls[o.id];
      out.add(Positioned(
        left: o.normX * box.maxWidth - w / 2,
        top: o.normY * box.maxHeight - h / 2,
        child: GestureDetector(
          onTap: () => setState(() => _selectedLayerId = o.id),
          onScaleStart: (_) {
            _pushUndo();
            _gestureBase = o.scale;
            setState(() => _selectedLayerId = o.id);
          },
          onScaleUpdate: (d) => setState(() {
            o.scale = (_gestureBase * d.scale).clamp(0.1, 1.0);
            o.normX = (o.normX + d.focalPointDelta.dx / box.maxWidth)
                .clamp(0.05, 0.95);
            o.normY = (o.normY + d.focalPointDelta.dy / box.maxHeight)
                .clamp(0.05, 0.95);
          }),
          child: Container(
            width: w,
            height: h,
            decoration: BoxDecoration(
              border: Border.all(
                  color: sel ? cyan : Colors.white24, width: sel ? 2 : 1),
            ),
            child: !o.isVideo
                ? Image.file(File(o.path), fit: BoxFit.cover)
                : (ctrl != null && ctrl.value.isInitialized
                    ? VideoPlayer(ctrl)
                    : Container(color: Colors.black26)),
          ),
        ),
      ));
    }

    for (final tx in _texts) {
      if (!_inRange(t, tx.startSec, tx.durSec)) continue;
      final sel = _selectedLayerId == tx.id;
      out.add(Positioned(
        left: tx.normX * box.maxWidth,
        top: tx.normY * box.maxHeight,
        child: FractionalTranslation(
          translation: const Offset(-0.5, -0.5),
          child: GestureDetector(
            onTap: () {
              if (sel) {
                _openTextEditor(existing: tx);
              } else {
                setState(() => _selectedLayerId = tx.id);
              }
            },
            onScaleStart: (_) {
              _pushUndo();
              _gestureBase = tx.fontScale;
              setState(() => _selectedLayerId = tx.id);
            },
            onScaleUpdate: (d) => setState(() {
              tx.fontScale = (_gestureBase * d.scale).clamp(0.5, 4.0);
              tx.normX = (tx.normX + d.focalPointDelta.dx / box.maxWidth)
                  .clamp(0.05, 0.95);
              tx.normY = (tx.normY + d.focalPointDelta.dy / box.maxHeight)
                  .clamp(0.05, 0.95);
            }),
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: box.maxWidth * 0.9),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: Colors.black54,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: sel ? cyan : Colors.transparent),
                ),
                child: Text(
                  tx.text,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: tx.color,
                    fontSize: box.maxHeight * 0.036 * tx.fontScale,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ),
          ),
        ),
      ));
    }
    return out;
  }

  Widget _toolBtn(IconData icon, String label, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 22, color: Colors.white),
            const SizedBox(height: 4),
            Text(label,
                style: const TextStyle(fontSize: 11, color: Colors.white70)),
          ],
        ),
      ),
    );
  }
}

class _CapCutMaskClipper extends CustomClipper<Path> {
  final String shape;
  _CapCutMaskClipper(this.shape);

  @override
  Path getClip(Size size) {
    final path = Path();
    switch (shape) {
      case 'Circle':
        path.addOval(Rect.fromCircle(
          center: Offset(size.width / 2, size.height / 2),
          radius: math.min(size.width, size.height) * 0.42,
        ));
        return path;
      case 'Rectangle':
        path.addRRect(RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: Offset(size.width / 2, size.height / 2),
            width: size.width * 0.78,
            height: size.height * 0.55,
          ),
          const Radius.circular(18),
        ));
        return path;
      case 'Split':
        path.addRect(Rect.fromLTWH(0, 0, size.width, size.height * 0.5));
        return path;
      default:
        path.addRect(Rect.fromLTWH(0, 0, size.width, size.height));
        return path;
    }
  }

  @override
  bool shouldReclip(covariant _CapCutMaskClipper old) => old.shape != shape;
}
