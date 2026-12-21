import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:fc_native_video_thumbnail/fc_native_video_thumbnail.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:video_player/video_player.dart';
import 'native_render_engine.dart';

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

class PipOverlayItem {
  String path;
  bool isVideo;
  double normX;
  double normY;
  double scale;
  double aspectRatio;

  PipOverlayItem({
    required this.path,
    required this.isVideo,
    this.normX = 0.5,
    this.normY = 0.35,
    this.scale = 0.38,
    this.aspectRatio = 1.0,
  });
}

class CutVexHomeScreen extends StatefulWidget {
  const CutVexHomeScreen({super.key});

  @override
  State<CutVexHomeScreen> createState() => _CutVexHomeScreenState();
}

class _CutVexHomeScreenState extends State<CutVexHomeScreen> {
  final List<EditorClip> _clips = [];
  final List<List<EditorClip>> _undoStack = [];
  final List<List<EditorClip>> _redoStack = [];
  int _selectedClipIndex = -1;
  bool _isPlaying = false;
  bool _isBusy = false;
  double _playheadSec = 0.0;

  String _aspectRatio = '9:16';
  String _exportResolution = '1080p';
  int _exportFps = 30;

  String _overlayText = '';
  Offset _textNormPos = const Offset(0.5, 0.78);
  Color _textColor = Colors.white;

  String? _customAudioPath;
  String? _customAudioName;

  PipOverlayItem? _pipOverlay;
  VideoPlayerController? _videoController;
  VideoPlayerController? _pipController;
  int _loadedClipIndex = -1;
  Timer? _playbackTimer;
  final ScrollController _timelineScroll = ScrollController();

  static const double _pxPerSec = 52.0;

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
    _playbackTimer?.cancel();
    _videoController?.dispose();
    _pipController?.dispose();
    _timelineScroll.dispose();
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

  Future<void> _generateFilmstrip(EditorClip clip) async {
    final count = clip.effectiveDuration.round().clamp(3, 10);
    clip.thumbnails = List<Uint8List?>.filled(count, null);
    for (int i = 0; i < count; i++) {
      final bytes = await _extractThumb(clip.sourcePath);
      if (bytes != null && mounted) {
        setState(() => clip.thumbnails[i] = bytes);
      }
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
                            await _attachPipFile(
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

  Future<void> _attachPipFile(String path, bool isVideo) async {
    _pipController?.dispose();
    _pipController = null;
    double ar = 1.0;

    if (isVideo) {
      final ctrl = VideoPlayerController.file(File(path));
      await ctrl.initialize();
      await ctrl.setLooping(true);
      await ctrl.setVolume(0);
      ar = ctrl.value.aspectRatio;
      _pipController = ctrl;
    }

    setState(() {
      _pipOverlay = PipOverlayItem(
        path: path,
        isVideo: isVideo,
        aspectRatio: ar,
      );
    });
  }

     Future<void> _pickAudioTrack() async {
    final result = await FilePicker.pickFiles(type: FileType.audio);
    if (result != null && result.isNotEmpty && result.single.path != null) {
      setState(() {
        _customAudioPath = result.single.path;
        _customAudioName = result.single.name;
      });
      _showSnack('Added audio: $_customAudioName');
    }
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

  void _togglePlayback() {
    if (_clips.isEmpty) return;
    if (_isPlaying) {
      _playbackTimer?.cancel();
      _videoController?.pause();
      _pipController?.pause();
      setState(() => _isPlaying = false);
    } else {
      if (_playheadSec >= _totalTimelineSeconds - 0.05) {
        _playheadSec = 0.0;
      }
      setState(() => _isPlaying = true);
      _syncVideoToPlayhead(forceReload: false);
      _videoController?.play();
      _pipController?.play();

      _playbackTimer?.cancel();
      _playbackTimer =
          Timer.periodic(const Duration(milliseconds: 40), (timer) async {
        if (!mounted || !_isPlaying) {
          timer.cancel();
          return;
        }
        final nextT = _playheadSec + 0.04;
        if (nextT >= _totalTimelineSeconds) {
          timer.cancel();
          _videoController?.pause();
          _pipController?.pause();
          setState(() {
            _isPlaying = false;
            _playheadSec = _totalTimelineSeconds;
          });
          return;
        }
        final prevIdx = _loadedClipIndex;
        final newIdx = _clipIndexAtTime(nextT);
        setState(() => _playheadSec = nextT);
        if (_timelineScroll.hasClients) {
          _timelineScroll.jumpTo(
            (_playheadSec * _pxPerSec)
                .clamp(0.0, _timelineScroll.position.maxScrollExtent),
          );
        }
        if (newIdx != prevIdx) {
          await _syncVideoToPlayhead(forceReload: true);
        }
      });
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

  void _openTextEditor() {
    final ctrl = TextEditingController(text: _overlayText);
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF16161C),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => Padding(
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
                    return GestureDetector(
                      onTap: () => setState(() => _textColor = c),
                      child: Container(
                        width: 28,
                        height: 28,
                        margin: const EdgeInsets.only(right: 10),
                        decoration: BoxDecoration(
                          color: c,
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white54, width: 1.5),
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
                    setState(() => _overlayText = ctrl.text.trim());
                    Navigator.pop(ctx);
                  },
                  child: const Text('Done',
                      style: TextStyle(fontWeight: FontWeight.bold)),
                ),
              ],
            ),
          ],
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
      overlayText: _overlayText,
      pipOverlay: _pipOverlay,
      customAudioPath: _customAudioPath,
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
                    onPressed: () {
                      if (_clips.isNotEmpty) {
                        setState(() {
                          _clips.clear();
                          _videoController?.dispose();
                          _videoController = null;
                          _pipOverlay = null;
                          _overlayText = '';
                          _customAudioPath = null;
                          _playheadSec = 0.0;
                        });
                      }
                    },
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

                            // Draggable PiP Overlay
                            if (_pipOverlay != null)
                              Positioned(
                                left: (_pipOverlay!.normX * box.maxWidth) -
                                    ((box.maxWidth * _pipOverlay!.scale) / 2),
                                top: (_pipOverlay!.normY * box.maxHeight) -
                                    ((box.maxWidth * _pipOverlay!.scale) / 2),
                                child: GestureDetector(
                                  onPanUpdate: (d) {
                                    setState(() {
                                      _pipOverlay!.normX =
                                          (_pipOverlay!.normX +
                                                  d.delta.dx / box.maxWidth)
                                              .clamp(0.1, 0.9);
                                      _pipOverlay!.normY =
                                          (_pipOverlay!.normY +
                                                  d.delta.dy / box.maxHeight)
                                              .clamp(0.1, 0.9);
                                    });
                                  },
                                  child: Container(
                                    width: box.maxWidth * _pipOverlay!.scale,
                                    height: (box.maxWidth * _pipOverlay!.scale) /
                                        _pipOverlay!.aspectRatio,
                                    decoration: BoxDecoration(
                                      border: Border.all(
                                          color: const Color(0xFF00E5FF),
                                          width: 1.5),
                                    ),
                                    child: _pipOverlay!.isVideo &&
                                            _pipController != null &&
                                            _pipController!.value.isInitialized
                                        ? VideoPlayer(_pipController!)
                                        : Image.file(File(_pipOverlay!.path),
                                            fit: BoxFit.cover),
                                  ),
                                ),
                              ),

                            // Draggable Text Overlay
                            if (_overlayText.isNotEmpty)
                              Positioned(
                                left: (_textNormPos.dx * box.maxWidth) - 90,
                                top: (_textNormPos.dy * box.maxHeight) - 20,
                                child: GestureDetector(
                                  onTap: _openTextEditor,
                                  onPanUpdate: (d) {
                                    setState(() {
                                      _textNormPos = Offset(
                                        (_textNormPos.dx +
                                                d.delta.dx / box.maxWidth)
                                            .clamp(0.1, 0.9),
                                        (_textNormPos.dy +
                                                d.delta.dy / box.maxHeight)
                                            .clamp(0.1, 0.9),
                                      );
                                    });
                                  },
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 12, vertical: 6),
                                    decoration: BoxDecoration(
                                      color: Colors.black54,
                                      borderRadius: BorderRadius.circular(6),
                                      border: Border.all(
                                          color: const Color(0xFF00E5FF)),
                                    ),
                                    child: Text(
                                      _overlayText,
                                      style: TextStyle(
                                        color: _textColor,
                                        fontSize: 16,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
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
                  Text(
                    '${_formatTime(_playheadSec)} / ${_formatTime(_totalTimelineSeconds)}',
                    style: const TextStyle(
                        fontSize: 12,
                        color: Colors.white70,
                        fontFeatures: [FontFeature.tabularFigures()]),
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

            // 4. Multi-Track CapCut Timeline
            Expanded(
              flex: 4,
              child: Container(
                color: const Color(0xFF111116),
                child: Stack(
                  children: [
                    NotificationListener<ScrollNotification>(
                      onNotification: (notif) {
                        if (!_isPlaying &&
                            notif is ScrollUpdateNotification &&
                            _clips.isNotEmpty) {
                          final t = (_timelineScroll.offset / _pxPerSec)
                              .clamp(0.0, _totalTimelineSeconds);
                          setState(() => _playheadSec = t);
                          _syncVideoToPlayhead();
                        }
                        return false;
                      },
                      child: SingleChildScrollView(
                        controller: _timelineScroll,
                        scrollDirection: Axis.horizontal,
                        padding: EdgeInsets.symmetric(
                          horizontal: MediaQuery.of(context).size.width * 0.5,
                          vertical: 12,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _buildRuler(),
                            const SizedBox(height: 6),
                            // Track 1: Video Strip + Transition Boxes
                            Row(
                              children: [
                                for (int i = 0; i < _clips.length; i++) ...[
                                  if (i > 0)
                                    GestureDetector(
                                      onTap: () => _openTransitionSheet(i),
                                      child: Container(
                                        width: 24,
                                        height: 24,
                                        margin: const EdgeInsets.symmetric(
                                            horizontal: 2),
                                        decoration: BoxDecoration(
                                          color: _clips[i].transitionToHere ==
                                                  'None'
                                              ? Colors.white
                                              : const Color(0xFF00E5FF),
                                          borderRadius:
                                              BorderRadius.circular(5),
                                        ),
                                        child: const Icon(Icons.compare_arrows,
                                            size: 15, color: Colors.black),
                                      ),
                                    ),
                                  _buildClipTile(i),
                                ],
                              ],
                            ),
                            const SizedBox(height: 8),

                            // Track 2: Dedicated Audio Waveform Track
                            GestureDetector(
                              onTap: _pickAudioTrack,
                              child: Container(
                                width: math.max(
                                    160.0, _totalTimelineSeconds * _pxPerSec),
                                height: 30,
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 10),
                                decoration: BoxDecoration(
                                  color: _customAudioPath != null
                                      ? const Color(0xFF0E3A42)
                                      : const Color(0xFF1A1A22),
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(
                                    color: _customAudioPath != null
                                        ? const Color(0xFF00E5FF)
                                        : Colors.white12,
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    const Icon(Icons.music_note,
                                        size: 15, color: Color(0xFF00E5FF)),
                                    const SizedBox(width: 6),
                                    Text(
                                      _customAudioName ?? '+ Add audio',
                                      style: const TextStyle(
                                          fontSize: 12, color: Colors.white),
                                    ),
                                  ],
                                ),
                              ),
                            ),

                            // Track 3: Text Track Bar
                            if (_overlayText.isNotEmpty) ...[
                              const SizedBox(height: 6),
                              GestureDetector(
                                onTap: _openTextEditor,
                                child: Container(
                                  width: math.max(
                                      140.0, _totalTimelineSeconds * _pxPerSec),
                                  height: 26,
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 10),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF3A1E35),
                                    borderRadius: BorderRadius.circular(6),
                                    border:
                                        Border.all(color: Colors.pinkAccent),
                                  ),
                                  alignment: Alignment.centerLeft,
                                  child: Text(
                                    'T  $_overlayText',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 11),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        
                        ),
                      ),
                    ),

                    // Center White Playhead Needle
                    IgnorePointer(
                      child: Center(
                        child: Container(
                          width: 2.5,
                          height: double.infinity,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ],
                ),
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
  List<EditorClip> _copyClips() => _clips.map((c) => c.clone()).toList();

  void _pushUndo() {
    _undoStack.add(_copyClips());
    if (_undoStack.length > 40) _undoStack.removeAt(0);
    _redoStack.clear();
  }

  Future<void> _undo() async {
    if (_undoStack.isEmpty) return;
    if (_isPlaying) _togglePlayback();
    _redoStack.add(_copyClips());
    await _restore(_undoStack.removeLast());
  }

  Future<void> _redo() async {
    if (_redoStack.isEmpty) return;
    if (_isPlaying) _togglePlayback();
    _undoStack.add(_copyClips());
    await _restore(_redoStack.removeLast());
  }

  Future<void> _restore(List<EditorClip> list) async {
    setState(() {
      _clips
        ..clear()
        ..addAll(list);
      _selectedClipIndex =
          _clips.isEmpty ? -1 : _selectedClipIndex.clamp(0, _clips.length - 1);
      _playheadSec = _playheadSec.clamp(0.0, _totalTimelineSeconds);
    });
    if (_clips.isEmpty) {
      _videoController?.dispose();
      _videoController = null;
      _loadedClipIndex = -1;
      return;
    }
    await _syncVideoToPlayhead(forceReload: true);
  }

  // ---------- Duplicate / Delete ----------
  void _duplicateSelected() {
    final clip = _activeClip;
    if (clip == null) return;
    final idx = _selectedClipIndex < 0 ? 0 : _selectedClipIndex;
    _pushUndo();
    setState(() {
      _clips.insert(idx + 1, clip.clone());
      _selectedClipIndex = idx + 1;
    });
  }

  void _deleteSelected() {
    if (_clips.isEmpty || _selectedClipIndex < 0) {
      _showSnack('Tap a clip first.');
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
    final clip = _activeClip;
    if (clip == null) return;
    _pushUndo();
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF16161C),
      builder: (_) => StatefulBuilder(
        builder: (ctx, setModalState) => Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Volume: ${(clip.volume * 100).round()}%',
                  style: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.bold)),
              Slider(
                value: clip.volume,
                min: 0.0,
                max: 2.0,
                activeColor: const Color(0xFF00E5FF),
                onChanged: (v) {
                  setModalState(() => clip.volume = v);
                  // Preview player caps at 100%; export can boost to 200%.
                  _videoController?.setVolume(v.clamp(0.0, 1.0));
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ---------- Timeline: trim handles + ruler ----------
  void _trimClip(EditorClip clip,
      {required bool leftEdge, required double dxPx}) {
    final deltaSrc = dxPx / _pxPerSec * clip.speed;
    setState(() {
      if (leftEdge) {
        final d = deltaSrc.clamp(-clip.trimStartSec, clip.duration - 0.5);
        clip.trimStartSec += d;
        clip.duration -= d;
      } else {
        final maxLen = clip.sourceDuration - clip.trimStartSec;
        clip.duration = (clip.duration + deltaSrc).clamp(0.5, maxLen);
      }
    });
    _syncVideoToPlayhead();
  }

  Widget _trimHandle(EditorClip clip, {required bool leftEdge}) {
    return Positioned(
      left: leftEdge ? 0 : null,
      right: leftEdge ? null : 0,
      top: 0,
      bottom: 0,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onHorizontalDragStart: (_) => _pushUndo(),
        onHorizontalDragUpdate: (d) =>
            _trimClip(clip, leftEdge: leftEdge, dxPx: d.delta.dx),
        child: Container(
          width: 14,
          color: Colors.white,
          alignment: Alignment.center,
          child: Container(width: 2, height: 18, color: Colors.black45),
        ),
      ),
    );
  }

  Widget _buildClipTile(int i) {
    final clip = _clips[i];
    final selected = _selectedClipIndex == i;
    return GestureDetector(
      onTap: () => setState(() => _selectedClipIndex = i),
      child: Container(
        width: (clip.effectiveDuration * _pxPerSec).clamp(48.0, 2000.0),
        height: 54,
        decoration: BoxDecoration(
          color: const Color(0xFF1F1F28),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: selected ? Colors.white : Colors.white12,
            width: selected ? 2.5 : 1,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Row(
              children: clip.thumbnails
                  .map((bytes) => Expanded(
                        child: bytes != null
                            ? Image.memory(bytes, height: 54, fit: BoxFit.cover)
                            : Container(color: Colors.white10),
                      ))
                  .toList(),
            ),
            if (selected) ...[
              _trimHandle(clip, leftEdge: true),
              _trimHandle(clip, leftEdge: false),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildRuler() {
    final secs = _totalTimelineSeconds.ceil().clamp(1, 600);
    return Row(
      children: List.generate(
        secs,
        (s) => SizedBox(
          width: _pxPerSec,
          child: Text('${s}s',
              style: const TextStyle(fontSize: 9, color: Colors.white38)),
        ),
      ),
    );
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
