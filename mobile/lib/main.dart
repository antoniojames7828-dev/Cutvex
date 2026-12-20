import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:gal/gal.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:video_player/video_player.dart';
import 'package:fc_native_video_thumbnail/fc_native_video_thumbnail.dart';
import 'native_render_engine.dart';
void main() => runApp(const CutVexApp());

class CutVexApp extends StatelessWidget {
  const CutVexApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'CutVex Pro Editor',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark().copyWith(
        scaffoldBackgroundColor: const Color(0xFF0A0A0E),
        colorScheme: const ColorScheme.dark(
          primary: Color(0xFF00E5FF),
          secondary: Color(0xFF7C4DFF),
        ),
      ),
      home: const CutVexStudioScreen(),
    );
  }
}

class KeyframePoint {
  double timeSec;
  double normX;
  double normY;
  double scale;
  double rotation;

  KeyframePoint({
    required this.timeSec,
    this.normX = 0.5,
    this.normY = 0.45,
    this.scale = 0.42,
    this.rotation = 0.0,
  });

  KeyframePoint clone() => KeyframePoint(
        timeSec: timeSec,
        normX: normX,
        normY: normY,
        scale: scale,
        rotation: rotation,
      );

  Map<String, dynamic> toJson() => {
        'time_sec': timeSec,
        'norm_x': normX,
        'norm_y': normY,
        'scale': scale,
        'rotation': rotation,
      };
}

class PipOverlayItem {
  String path;
  bool isVideo;
  double duration;
  double normX;
  double normY;
  double scale;
  double rotation;
  double aspectRatio;
  List<KeyframePoint> keyframes;
  List<Uint8List?> thumbnails;

  PipOverlayItem({
    required this.path,
    required this.isVideo,
    this.duration = 8.0,
    this.normX = 0.5,
    this.normY = 0.45,
    this.scale = 0.42,
    this.rotation = 0.0,
    this.aspectRatio = 9 / 16,
    List<KeyframePoint>? keyframes,
    List<Uint8List?>? thumbnails,
  })  : keyframes = keyframes ?? [],
        thumbnails = thumbnails ?? [];

  PipOverlayItem clone() => PipOverlayItem(
        path: path,
        isVideo: isVideo,
        duration: duration,
        normX: normX,
        normY: normY,
        scale: scale,
        rotation: rotation,
        aspectRatio: aspectRatio,
        keyframes: keyframes.map((k) => k.clone()).toList(),
        thumbnails: List<Uint8List?>.from(thumbnails),
      );
}

class EditorClip {
  String id;
  String title;
  String sourcePath;
  bool isLocal;
  double duration;
  double speed;
  String filter;
  String transitionOut;
  double transitionDuration;
  String maskShape;
  bool bgRemoved;
  double brightness;
  double contrast;
  List<KeyframePoint> keyframes;
  List<Uint8List?> thumbnails;

  EditorClip({
    required this.id,
    required this.title,
    required this.sourcePath,
    required this.isLocal,
    this.duration = 5.0,
    this.speed = 1.0,
    this.filter = 'None',
    this.transitionOut = 'none',
    this.transitionDuration = 0.5,
    this.maskShape = 'None',
    this.bgRemoved = false,
    this.brightness = 0.0,
    this.contrast = 1.0,
    List<KeyframePoint>? keyframes,
    List<Uint8List?>? thumbnails,
  })  : keyframes = keyframes ?? [],
        thumbnails = thumbnails ?? [];

  EditorClip clone() => EditorClip(
        id: id,
        title: title,
        sourcePath: sourcePath,
        isLocal: isLocal,
        duration: duration,
        speed: speed,
        filter: filter,
        transitionOut: transitionOut,
        transitionDuration: transitionDuration,
        maskShape: maskShape,
        bgRemoved: bgRemoved,
        brightness: brightness,
        contrast: contrast,
        keyframes: keyframes.map((k) => k.clone()).toList(),
        thumbnails: List<Uint8List?>.from(thumbnails),
      );

  Map<String, dynamic> toBackendJson(double start) => {
        'id': id,
        'type': 'ai_video',
        'prompt': title,
        'asset_url': sourcePath,
        'start': start,
        'duration': duration,
        'speed': speed,
        'filter': filter,
        'mask': maskShape,
        'remove_bg': bgRemoved,
        'brightness': brightness,
        'contrast': contrast,
        'keyframes': keyframes.map((k) => k.toJson()).toList(),
        'transition_out': {
          'type': transitionOut,
          'duration': transitionDuration,
        },
      };
}

class CutVexStudioScreen extends StatefulWidget {
  const CutVexStudioScreen({super.key});

  @override
  State<CutVexStudioScreen> createState() => _CutVexStudioScreenState();
}

class _CutVexStudioScreenState extends State<CutVexStudioScreen> {
  // Replace with your real deployed backend URL.
  final String apiBaseUrl = 'https://onrender.com';

  final TextEditingController _aiPromptController = TextEditingController();
  final TextEditingController _overlayTextController = TextEditingController();
  final ScrollController _timelineScrollController = ScrollController();
  final ValueNotifier<double> _playheadSec = ValueNotifier<double>(0.0);

  VideoPlayerController? _videoController;
  VideoPlayerController? _pipVideoController;

  final List<EditorClip> _clips = [];
  final List<List<EditorClip>> _undoStack = [];
  final List<List<EditorClip>> _redoStack = [];

  int _selectedClipIndex = 0;
  String _aspectRatio = '9:16';
  String _exportResolution = '1080p';
  int _exportFps = 30;

  String _overlayText = '';
  PipOverlayItem? _pipOverlay;
  double _basePipScale = 0.42;
  double _basePipRotation = 0.0;
  bool _pipSelected = true;

  bool _isBusy = false;
  bool _isUserScrollingTimeline = false;

  static const double _pxPerSec = 54.0;

  @override
  void dispose() {
    _videoController?.dispose();
    _pipVideoController?.dispose();
    _aiPromptController.dispose();
    _overlayTextController.dispose();
    _timelineScrollController.dispose();
    _playheadSec.dispose();
    super.dispose();
  }

  void _showSnack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        duration: const Duration(milliseconds: 2200),
        behavior: SnackBarBehavior.floating,
        backgroundColor: const Color(0xFF1E1E26),
      ),
    );
  }

  String _formatTimer(Duration d) {
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  double get _canvasAspectValue {
    switch (_aspectRatio) {
      case '16:9':
        return 16 / 9;
      case '1:1':
        return 1.0;
      case '4:5':
        return 4 / 5;
      case 'Original':
        if (_videoController != null &&
            _videoController!.value.isInitialized &&
            _videoController!.value.size.height > 0) {
          return _videoController!.value.size.width /
              _videoController!.value.size.height;
        }
        return 9 / 16;
      case '9:16':
      default:
        return 9 / 16;
    }
  }

  double get _globalPlayheadSec {
    double prevSec = 0.0;
    for (int i = 0; i < _selectedClipIndex && i < _clips.length; i++) {
      prevSec += _clips[i].duration;
    }
    final posSec =
        (_videoController?.value.position.inMilliseconds ?? 0) / 1000.0;
    return prevSec + posSec;
  }

  void _saveUndoSnapshot() {
    _undoStack.add(_clips.map((c) => c.clone()).toList());
    _redoStack.clear();
  }

  double get _totalTimelineSeconds =>
      _clips.fold<double>(0.0, (sum, c) => sum + c.duration);

  double _clipStartOffset(int clipIndex) {
    double sum = 0.0;
    for (int i = 0; i < clipIndex && i < _clips.length; i++) {
      sum += _clips[i].duration;
    }
    return sum;
  }

  void _onVideoTick() {
    final vc = _videoController;
    if (vc == null || !vc.value.isInitialized || !mounted || _clips.isEmpty) {
      return;
    }

    final posSec = vc.value.position.inMilliseconds / 1000.0;
    final currentClip = _clips[_selectedClipIndex];
    final globalSec = _clipStartOffset(_selectedClipIndex) + posSec;

    _playheadSec.value = globalSec;
    _applyKeyframeInterpolation(globalSec);

    if (vc.value.isPlaying && posSec >= currentClip.duration - 0.06) {
      if (_selectedClipIndex < _clips.length - 1) {
        _loadClipPreview(_selectedClipIndex + 1, autoPlay: true);
        return;
      } else {
        vc.pause();
        vc.seekTo(Duration.zero);
        _pipVideoController?.pause();
        _pipVideoController?.seekTo(Duration.zero);
        _playheadSec.value = 0.0;
        if (_timelineScrollController.hasClients) {
          _timelineScrollController.jumpTo(0.0);
        }
        setState(() {});
        return;
      }
    }

    if (!_isUserScrollingTimeline &&
        vc.value.isPlaying &&
        _timelineScrollController.hasClients) {
      final targetPx = (globalSec * _pxPerSec)
          .clamp(0.0, _timelineScrollController.position.maxScrollExtent);
      _timelineScrollController.jumpTo(targetPx);
    }
  }

  Future<void> _onUserScrubTimeline(double scrollPx) async {
    if (_clips.isEmpty) return;
    final globalSec = (scrollPx / _pxPerSec).clamp(0.0, _totalTimelineSeconds);

    double cursor = 0.0;
    int targetIdx = 0;
    double localSec = 0.0;

    for (int i = 0; i < _clips.length; i++) {
      final end = cursor + _clips[i].duration;
      if (globalSec <= end || i == _clips.length - 1) {
        targetIdx = i;
        localSec = (globalSec - cursor).clamp(0.0, _clips[i].duration);
        break;
      }
      cursor = end;
    }

    _playheadSec.value = globalSec;
    _applyKeyframeInterpolation(globalSec);

    if (targetIdx != _selectedClipIndex) {
      await _loadClipPreview(targetIdx, autoPlay: false, initialSeekSec: localSec);
    } else if (_videoController != null && _videoController!.value.isInitialized) {
      await _videoController!
          .seekTo(Duration(milliseconds: (localSec * 1000).toInt()));
    }
  }

  Future<void> _loadClipPreview(
    int index, {
    bool autoPlay = false,
    double initialSeekSec = 0.0,
  }) async {
    if (index < 0 || index >= _clips.length) return;
    final clip = _clips[index];
    final oldController = _videoController;
    oldController?.removeListener(_onVideoTick);

    final controller = clip.isLocal
        ? VideoPlayerController.file(File(clip.sourcePath))
        : VideoPlayerController.networkUrl(Uri.parse(clip.sourcePath));

    await controller.initialize();
    await controller.setPlaybackSpeed(clip.speed);
    await controller.setLooping(false);

    if (clip.isLocal && controller.value.duration.inMilliseconds > 0) {
      clip.duration = controller.value.duration.inMilliseconds / 1000.0;
    }

    if (initialSeekSec > 0) {
      await controller
          .seekTo(Duration(milliseconds: (initialSeekSec * 1000).toInt()));
    }

    controller.addListener(_onVideoTick);

    if (!mounted) {
      controller.dispose();
      return;
    }

    setState(() {
      _selectedClipIndex = index;
      _videoController = controller;
    });
    _playheadSec.value = _clipStartOffset(index) + initialSeekSec;

    if (autoPlay) {
      await controller.play();
      await _pipVideoController?.play();
    }
    await oldController?.dispose();
    if (clip.thumbnails.isEmpty) {
      _generateFilmstrip(clip);
    }
  }

  ColorFilter _buildColorFilter(EditorClip? clip) {
    if (clip == null) {
      return const ColorFilter.mode(Colors.transparent, BlendMode.dst);
    }
    switch (clip.filter) {
      case 'Cinematic':
        return const ColorFilter.matrix([
          1.1, 0.0, 0.05, 0, -10,
          0.0, 1.05, 0.05, 0, -5,
          0.05, 0.1, 1.15, 0, 5,
          0, 0, 0, 1, 0,
        ]);
      case 'Warm':
        return const ColorFilter.matrix([
          1.15, 0, 0, 0, 12,
          0, 1.05, 0, 0, 5,
          0, 0, 0.9, 0, -10,
          0, 0, 0, 1, 0,
        ]);
      case 'Vivid':
        return const ColorFilter.matrix([
          1.25, -0.05, -0.05, 0, 0,
          -0.05, 1.25, -0.05, 0, 0,
          -0.05, -0.05, 1.25, 0, 0,
          0, 0, 0, 1, 0,
        ]);
      case 'B&W':
        return const ColorFilter.matrix([
          0.33, 0.59, 0.11, 0, 0,
          0.33, 0.59, 0.11, 0, 0,
          0.33, 0.59, 0.11, 0, 0,
          0, 0, 0, 1, 0,
        ]);
      default:
        final b = clip.brightness * 50;
        final c = clip.contrast;
        return ColorFilter.matrix([
          c, 0, 0, 0, b,
          0, c, 0, 0, b,
          0, 0, c, 0, b,
          0, 0, 0, 1, 0,
        ]);
    }
  }

   Future<Uint8List?> _extractVideoThumbBytes(
    String videoPath, {
    int width = 120,
    int height = 120,
    int quality = 60,
  }) async {
    try {
      final dir = await getTemporaryDirectory();
      final outPath =
          '${dir.path}/thumb_${DateTime.now().microsecondsSinceEpoch}.jpg';
      final plugin = FcNativeVideoThumbnail();
      final ok = await plugin.getVideoThumbnail(
        srcFile: videoPath,
        destFile: outPath,
        width: width,
        height: height,
        format: 'jpeg',
        quality: quality,
      );
      if (ok && await File(outPath).exists()) {
        return await File(outPath).readAsBytes();
      }
    } catch (_) {}
    return null;
  }

  Future<void> _generateFilmstrip(EditorClip clip) async {
    if (!clip.isLocal) return;
    final frameCount = clip.duration.round().clamp(3, 8);
    clip.thumbnails = List<Uint8List?>.filled(frameCount, null);
    for (int i = 0; i < frameCount; i++) {
      final bytes = await _extractVideoThumbBytes(
        clip.sourcePath,
        width: 120,
        height: 120,
        quality: 60,
      );
      if (bytes != null && mounted) {
        setState(() => clip.thumbnails[i] = bytes);
      }
    }
  }

  Future<void> _generatePipFilmstrip(PipOverlayItem pip) async {
    if (!pip.isVideo) return;
    const frameCount = 4;
    pip.thumbnails = List<Uint8List?>.filled(frameCount, null);
    for (int i = 0; i < frameCount; i++) {
      final bytes = await _extractVideoThumbBytes(
        pip.path,
        width: 100,
        height: 100,
        quality: 55,
      );
      if (bytes != null && mounted) {
        setState(() => pip.thumbnails[i] = bytes);
      }
    }
  }


  void _applyKeyframeInterpolation(double t) {
    final pip = _pipOverlay;
    if (pip == null || pip.keyframes.isEmpty) return;

    final sorted = List<KeyframePoint>.from(pip.keyframes)
      ..sort((a, b) => a.timeSec.compareTo(b.timeSec));

    if (t <= sorted.first.timeSec) {
      pip.normX = sorted.first.normX;
      pip.normY = sorted.first.normY;
      pip.scale = sorted.first.scale;
      pip.rotation = sorted.first.rotation;
      return;
    }
    if (t >= sorted.last.timeSec) {
      pip.normX = sorted.last.normX;
      pip.normY = sorted.last.normY;
      pip.scale = sorted.last.scale;
      pip.rotation = sorted.last.rotation;
      return;
    }

    for (int i = 0; i < sorted.length - 1; i++) {
      final a = sorted[i];
      final b = sorted[i + 1];
      if (t >= a.timeSec && t <= b.timeSec) {
        final span = (b.timeSec - a.timeSec).clamp(0.001, 9999.0);
        final alpha = ((t - a.timeSec) / span).clamp(0.0, 1.0);
        pip.normX = ui.lerpDouble(a.normX, b.normX, alpha)!;
        pip.normY = ui.lerpDouble(a.normY, b.normY, alpha)!;
        pip.scale = ui.lerpDouble(a.scale, b.scale, alpha)!;
        pip.rotation = ui.lerpDouble(a.rotation, b.rotation, alpha)!;
        break;
      }
    }
  }

  bool get _hasKeyframeNearPlayhead {
    final t = _globalPlayheadSec;
    if (_pipOverlay != null && _pipSelected) {
      return _pipOverlay!.keyframes.any((k) => (k.timeSec - t).abs() < 0.25);
    }
    if (_clips.isNotEmpty) {
      return _clips[_selectedClipIndex]
          .keyframes
          .any((k) => (k.timeSec - t).abs() < 0.25);
    }
    return false;
  }

  void _toggleKeyframeAtPlayhead() {
    if (_clips.isEmpty && _pipOverlay == null) {
      _showSnack('Import a clip or overlay first');
      return;
    }
    final t = _globalPlayheadSec;
    if (_pipOverlay != null && _pipSelected) {
      final pip = _pipOverlay!;
      final existingIdx =
          pip.keyframes.indexWhere((k) => (k.timeSec - t).abs() < 0.25);
      setState(() {
        if (existingIdx != -1) {
          pip.keyframes.removeAt(existingIdx);
          _showSnack('Keyframe removed at ${t.toStringAsFixed(1)}s');
        } else {
          pip.keyframes.add(KeyframePoint(
            timeSec: t,
            normX: pip.normX,
            normY: pip.normY,
            scale: pip.scale,
            rotation: pip.rotation,
          ));
          _showSnack('Keyframe added at ${t.toStringAsFixed(1)}s');
        }
      });
      return;
    }

    if (_clips.isNotEmpty) {
      final clip = _clips[_selectedClipIndex];
      final existingIdx =
          clip.keyframes.indexWhere((k) => (k.timeSec - t).abs() < 0.25);
      setState(() {
        if (existingIdx != -1) {
          clip.keyframes.removeAt(existingIdx);
          _showSnack('Clip keyframe removed');
        } else {
          clip.keyframes.add(KeyframePoint(timeSec: t));
          _showSnack('Clip keyframe added at ${t.toStringAsFixed(1)}s');
        }
      });
    }
  }

  Future<void> _importVideosFromGallery() async {
    final List<File>? pickedFiles = await showModalBottomSheet<List<File>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const _CapCutMediaGallerySheet(
        initialType: RequestType.video,
        allowMultiple: true,
      ),
    );
    if (pickedFiles == null || pickedFiles.isEmpty) return;

    _saveUndoSnapshot();

    for (final file in pickedFiles) {
      final newClip = EditorClip(
        id: 'local_${DateTime.now().millisecondsSinceEpoch}_${_clips.length}',
        title: file.uri.pathSegments.last,
        sourcePath: file.path,
        isLocal: true,
        duration: 5.0,
      );
      _clips.add(newClip);
      _generateFilmstrip(newClip);
    }

    setState(() => _selectedClipIndex = _clips.length - 1);
    await _loadClipPreview(_selectedClipIndex);
  }

  Future<void> _importPipOverlay() async {
    final List<File>? pickedFiles = await showModalBottomSheet<List<File>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const _CapCutMediaGallerySheet(
        initialType: RequestType.common,
        allowMultiple: false,
      ),
    );

    if (pickedFiles == null || pickedFiles.isEmpty) return;
    final file = pickedFiles.first;
    final lower = file.path.toLowerCase();
    final isVideo = lower.endsWith('.mp4') ||
        lower.endsWith('.mov') ||
        lower.endsWith('.mkv') ||
        lower.endsWith('.webm');

    final oldPipCtrl = _pipVideoController;
    _pipVideoController = null;
    await oldPipCtrl?.dispose();

    double ar = 9 / 16;
    double dur = 8.0;

    if (isVideo) {
      final ctrl = VideoPlayerController.file(file);
      await ctrl.initialize();
      await ctrl.setLooping(true);
      if (ctrl.value.size.width > 0 && ctrl.value.size.height > 0) {
        ar = ctrl.value.size.width / ctrl.value.size.height;
      }
      if (ctrl.value.duration.inMilliseconds > 0) {
        dur = ctrl.value.duration.inMilliseconds / 1000.0;
      }
      if (_videoController?.value.isPlaying ?? false) {
        await ctrl.play();
      }
      _pipVideoController = ctrl;
    } else {
      try {
        final bytes = await file.readAsBytes();
        final codec = await ui.instantiateImageCodec(bytes);
        final frame = await codec.getNextFrame();
        if (frame.image.height > 0) {
          ar = frame.image.width / frame.image.height;
        }
      } catch (_) {}
    }

    final pip = PipOverlayItem(
      path: file.path,
      isVideo: isVideo,
      duration: dur,
      normX: 0.5,
      normY: 0.45,
      scale: 0.45,
      rotation: 0.0,
      aspectRatio: ar.clamp(0.35, 2.5),
    );

    setState(() {
      _pipOverlay = pip;
      _pipSelected = true;
    });
    _generatePipFilmstrip(pip);
    _showSnack('Overlay added! Drag corners or pinch to adjust.');
  }

  Future<void> _duplicatePipOverlay() async {
    if (_pipOverlay == null) return;
    setState(() {
      _pipOverlay = _pipOverlay!.clone()
        ..normX = (_pipOverlay!.normX + 0.06).clamp(0.1, 0.9)
        ..normY = (_pipOverlay!.normY + 0.06).clamp(0.1, 0.9);
    });
    _showSnack('Overlay duplicated');
  }

  Future<void> _removePipOverlay() async {
    final oldCtrl = _pipVideoController;
    setState(() {
      _pipOverlay = null;
      _pipVideoController = null;
    });
    await oldCtrl?.dispose();
  }

  void _openAspectRatioSheet() {
    final options = [
      {'id': 'Original', 'label': 'Original', 'icon': Icons.crop_original},
      {'id': '9:16', 'label': '9:16', 'icon': Icons.stay_current_portrait},
      {'id': '16:9', 'label': '16:9', 'icon': Icons.stay_current_landscape},
      {'id': '1:1', 'label': '1:1', 'icon': Icons.crop_square},
      {'id': '4:5', 'label': '4:5', 'icon': Icons.crop_portrait},
    ];

    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF16161B),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text('Aspect Ratio',
                    style:
                        TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                IconButton(
                  icon: const Icon(Icons.check, color: Color(0xFF00E5FF)),
                  onPressed: () => Navigator.pop(ctx),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: options.map((opt) {
                final id = opt['id'] as String;
                final active = _aspectRatio == id;
                return GestureDetector(
                  onTap: () {
                    setState(() => _aspectRatio = id);
                    Navigator.pop(ctx);
                  },
                  child: Column(
                    children: [
                      Container(
                        width: 54,
                        height: 54,
                        decoration: BoxDecoration(
                          color: active
                              ? const Color(0xFF00E5FF).withOpacity(0.18)
                              : const Color(0xFF25252D),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: active
                                ? const Color(0xFF00E5FF)
                                : Colors.transparent,
                            width: 2,
                          ),
                        ),
                        child: Icon(
                          opt['icon'] as IconData,
                          color:
                              active ? const Color(0xFF00E5FF) : Colors.white,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        opt['label'] as String,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight:
                              active ? FontWeight.bold : FontWeight.normal,
                          color: active
                              ? const Color(0xFF00E5FF)
                              : Colors.white70,
                        ),
                      ),
                    ],
                  ),
                );
              }).toList(),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _generateWithAiCoPilot() async {
    final prompt = _aiPromptController.text.trim();
    if (prompt.isEmpty) return;
    Navigator.pop(context);
    setState(() => _isBusy = true);
    _showSnack('AI Co-Pilot generating scene...');

    try {
      final res = await http.post(
        Uri.parse('$apiBaseUrl/agent/plan'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'prompt': prompt, 'aspect_ratio': _aspectRatio}),
      );
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        final List<dynamic> items = data['clips'] ?? [];
        if (items.isNotEmpty) {
          _saveUndoSnapshot();
          for (final item in items) {
            _clips.add(EditorClip(
              id: item['id'] ?? 'ai_${DateTime.now().millisecondsSinceEpoch}',
              title: item['prompt'] ?? prompt,
              sourcePath: item['asset_url'] ?? '',
              isLocal: false,
              duration: (item['duration'] ?? 5.0).toDouble(),
            ));
          }
          setState(() => _selectedClipIndex = _clips.length - 1);
          await _loadClipPreview(_selectedClipIndex);
          _showSnack('AI scene added to timeline!');
        }
      } else {
        _showSnack('AI generation failed (${res.statusCode})');
      }
    } catch (e) {
      _showSnack('Connection error: $e');
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  void _splitSelectedClip() {
    if (_clips.isEmpty || _videoController == null) return;
    final clip = _clips[_selectedClipIndex];
    final posSec = _videoController!.value.position.inMilliseconds / 1000.0;
    if (posSec <= 0.3 || posSec >= clip.duration - 0.3) {
      _showSnack('Move playhead inside the clip to split');
      return;
    }

    _saveUndoSnapshot();
    final firstHalf = clip.clone()
      ..id = '${clip.id}_a'
      ..duration = posSec;
    final secondHalf = clip.clone()
      ..id = '${clip.id}_b'
      ..duration = clip.duration - posSec;

    setState(() {
      _clips.removeAt(_selectedClipIndex);
      _clips.insert(_selectedClipIndex, secondHalf);
      _clips.insert(_selectedClipIndex, firstHalf);
    });
    _showSnack('Split clip at ${posSec.toStringAsFixed(1)}s');
  }

  void _openTransitionSheet(int clipIndex) {
    final clip = _clips[clipIndex];
    final presets = [
      {'id': 'none', 'label': 'None', 'icon': Icons.block},
      {'id': 'mix', 'label': 'Mix', 'icon': Icons.blur_on},
      {'id': 'black_fade', 'label': 'Black Fade', 'icon': Icons.brightness_2},
      {'id': 'slow_fade', 'label': 'Slow Fade', 'icon': Icons.gradient},
      {'id': 'slide_zoom', 'label': 'Slide Zoom', 'icon': Icons.zoom_out_map},
      {'id': 'whip_pan', 'label': 'Whip Pan', 'icon': Icons.swipe},
      {'id': 'cross_fade', 'label': 'Cross Fade', 'icon': Icons.compare},
      {'id': 'glitch', 'label': 'Glitch', 'icon': Icons.flash_on},
    ];

    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF16161B),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'Transitions • Trending',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                  IconButton(
                    icon: const Icon(Icons.check, color: Color(0xFF00E5FF)),
                    onPressed: () {
                      setState(() {});
                      Navigator.pop(ctx);
                    },
                  ),
                ],
              ),
              const SizedBox(height: 12),
              SizedBox(
                height: 82,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: presets.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 12),
                  itemBuilder: (_, i) {
                    final item = presets[i];
                    final selected = clip.transitionOut == item['id'];
                    return GestureDetector(
                      onTap: () {
                        _saveUndoSnapshot();
                        setSheetState(
                            () => clip.transitionOut = item['id'] as String);
                        setState(() {});
                      },
                      child: Column(
                        children: [
                          Container(
                            width: 54,
                            height: 54,
                            decoration: BoxDecoration(
                              color: const Color(0xFF25252D),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: selected
                                    ? const Color(0xFF00E5FF)
                                    : Colors.transparent,
                                width: 2,
                              ),
                            ),
                            child: Icon(item['icon'] as IconData,
                                color: Colors.white),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            item['label'] as String,
                            style: TextStyle(
                              fontSize: 11,
                              color: selected
                                  ? const Color(0xFF00E5FF)
                                  : Colors.white70,
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
              if (clip.transitionOut != 'none') ...[
                const SizedBox(height: 16),
                Row(
                  children: [
                    const Text('0.1s',
                        style: TextStyle(color: Colors.white54, fontSize: 12)),
                    Expanded(
                      child: Slider(
                        value: clip.transitionDuration.clamp(0.1, 3.9),
                        min: 0.1,
                        max: 3.9,
                        activeColor: const Color(0xFF00E5FF),
                        inactiveColor: Colors.white24,
                        onChanged: (val) {
                          setSheetState(() => clip.transitionDuration = val);
                          setState(() {});
                        },
                      ),
                    ),
                    Text(
                      '${clip.transitionDuration.toStringAsFixed(1)}s',
                      style: const TextStyle(
                        color: Color(0xFF00E5FF),
                        fontWeight: FontWeight.bold,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  void _openExportModal() {
    if (_clips.isEmpty) {
      _showSnack('Add at least one clip before exporting');
      return;
    }

    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF16161B),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Export Quality • $_aspectRatio',
                  style: const TextStyle(
                      fontSize: 18, fontWeight: FontWeight.bold)),
              const SizedBox(height: 16),
              const Text('Resolution', style: TextStyle(color: Colors.white70)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 10,
                children: ['720p', '1080p', '2K', '4K'].map((res) {
                  final selected = _exportResolution == res;
                  return ChoiceChip(
                    label: Text(res.toUpperCase()),
                    selected: selected,
                    selectedColor: const Color(0xFF00E5FF),
                    labelStyle: TextStyle(
                      color: selected ? Colors.black : Colors.white,
                      fontWeight: FontWeight.bold,
                    ),
                    onSelected: (_) =>
                        setSheetState(() => _exportResolution = res),
                  );
                }).toList(),
              ),
              const SizedBox(height: 16),
              const Text('Frame Rate', style: TextStyle(color: Colors.white70)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 10,
                children: [30, 60].map((fps) {
                  final selected = _exportFps == fps;
                  return ChoiceChip(
                    label: Text('${fps}fps'),
                    selected: selected,
                    selectedColor: const Color(0xFF00E5FF),
                    labelStyle: TextStyle(
                      color: selected ? Colors.black : Colors.white,
                      fontWeight: FontWeight.bold,
                    ),
                    onSelected: (_) => setSheetState(() => _exportFps = fps),
                  );
                }).toList(),
              ),
              const SizedBox(height: 24),
              SizedBox(
                width: double.infinity,
                height: 50,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF00E5FF),
                    foregroundColor: Colors.black,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14)),
                  ),
                  onPressed: () {
                    Navigator.pop(ctx);
                    _runExportPipeline();
                  },
                  child: Text(
                    'Export ${_exportResolution.toUpperCase()} • ${_exportFps}fps',
                    style: const TextStyle(
                        fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _runExportPipeline() async {
    if (_isBusy) return;
    setState(() => _isBusy = true);

    final progressNotifier = ValueNotifier<double>(0.15);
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
                  const SizedBox(height: 20),
                  Text(
                    'Exporting ${_exportResolution.toUpperCase()} • ${(val * 100).toInt()}%',
                    style: const TextStyle(
                        fontSize: 17, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Sending timeline to /render backend...',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.white60, fontSize: 13),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    try {
      double cursor = 0.0;
      final timelineJson = _clips.map((c) {
        final item = c.toBackendJson(cursor);
        cursor += c.duration;
        return item;
      }).toList();

      progressNotifier.value = 0.4;
      final res = await http
          .post(
            Uri.parse('$apiBaseUrl/render'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'resolution': _exportResolution,
              'fps': _exportFps,
              'aspect_ratio': _aspectRatio,
              'clips': timelineJson,
              'overlay_text': _overlayText,
              'pip': _pipOverlay == null
                  ? null
                  : {
                      'path': _pipOverlay!.path,
                      'x': _pipOverlay!.normX,
                      'y': _pipOverlay!.normY,
                      'scale': _pipOverlay!.scale,
                      'rotation': _pipOverlay!.rotation,
                      'keyframes': _pipOverlay!.keyframes
                          .map((k) => k.toJson())
                          .toList(),
                    },
            }),
          )
          .timeout(const Duration(seconds: 60));

      progressNotifier.value = 0.8;
      if (res.statusCode != 200) {
        if (mounted) Navigator.pop(context);
        _showSnack('Render server returned HTTP ${res.statusCode}.');
        return;
      }

      final data = jsonDecode(res.body) as Map<String, dynamic>;
      final outputUrl = data['output_url']?.toString() ?? '';
      if (outputUrl.isEmpty) {
        if (mounted) Navigator.pop(context);
        _showSnack('Render server returned no output_url.');
        return;
      }

      final videoBytes = (await http.get(Uri.parse(outputUrl))).bodyBytes;
      final dir = await getTemporaryDirectory();
      final outFile = File(
        '${dir.path}/cutvex_${DateTime.now().millisecondsSinceEpoch}.mp4',
      );
      await outFile.writeAsBytes(videoBytes);
      await Gal.putVideo(outFile.path);

      progressNotifier.value = 1.0;
      if (mounted) Navigator.pop(context);
      _showSnack('Saved ${_exportResolution.toUpperCase()} edited video to Gallery!');
    } catch (e) {
      if (mounted) Navigator.pop(context);
      _showSnack('Export failed (no rendered file saved): $e');
    } finally {
      progressNotifier.dispose();
      if (mounted) setState(() => _isBusy = false);
    }
  }

  void _openFiltersSheet() {
    if (_clips.isEmpty) return;
    final clip = _clips[_selectedClipIndex];
    final filters = ['None', 'Cinematic', 'Warm', 'Vivid', 'B&W'];

    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF16161B),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Filters & Adjust',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
              const SizedBox(height: 14),
              SizedBox(
                height: 76,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: filters.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 12),
                  itemBuilder: (_, i) {
                    final f = filters[i];
                    final active = clip.filter == f;
                    return GestureDetector(
                      onTap: () {
                        _saveUndoSnapshot();
                        setSheetState(() => clip.filter = f);
                        setState(() {});
                      },
                      child: Column(
                        children: [
                          CircleAvatar(
                            radius: 24,
                            backgroundColor: active
                                ? const Color(0xFF00E5FF)
                                : const Color(0xFF262630),
                            child: Icon(Icons.auto_fix_high,
                                color: active ? Colors.black : Colors.white),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            f,
                            style: TextStyle(
                              fontSize: 12,
                              color: active
                                  ? const Color(0xFF00E5FF)
                                  : Colors.white70,
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 12),
              const Text('Brightness', style: TextStyle(color: Colors.white70)),
              Slider(
                value: clip.brightness,
                min: -1.0,
                max: 1.0,
                activeColor: const Color(0xFF00E5FF),
                onChanged: (v) {
                  setSheetState(() => clip.brightness = v);
                  setState(() {});
                },
              ),
              const Text('Contrast', style: TextStyle(color: Colors.white70)),
              Slider(
                value: clip.contrast,
                min: 0.5,
                max: 1.5,
                activeColor: const Color(0xFF00E5FF),
                onChanged: (v) {
                  setSheetState(() => clip.contrast = v);
                  setState(() {});
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _openAiCoPilotSheet() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF16161B),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(
          16,
          16,
          16,
          MediaQuery.of(ctx).viewInsets.bottom + 24,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'AI Co-Pilot',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _aiPromptController,
              decoration: const InputDecoration(
                hintText: 'Describe the edit or scene you want...',
                border: OutlineInputBorder(),
              ),
              maxLines: 3,
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF00E5FF),
                  foregroundColor: Colors.black,
                ),
                onPressed: _generateWithAiCoPilot,
                icon: const Icon(Icons.auto_awesome),
                label: const Text('Generate'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _undo() {
    if (_undoStack.isEmpty) return;
    _redoStack.add(_clips.map((c) => c.clone()).toList());
    setState(() {
      _clips
        ..clear()
        ..addAll(_undoStack.removeLast());
      if (_selectedClipIndex >= _clips.length) {
        _selectedClipIndex = _clips.isEmpty ? 0 : _clips.length - 1;
      }
    });
    if (_clips.isNotEmpty) _loadClipPreview(_selectedClipIndex);
  }

  void _redo() {
    if (_redoStack.isEmpty) return;
    _undoStack.add(_clips.map((c) => c.clone()).toList());
    setState(() {
      _clips
        ..clear()
        ..addAll(_redoStack.removeLast());
      if (_selectedClipIndex >= _clips.length) {
        _selectedClipIndex = _clips.isEmpty ? 0 : _clips.length - 1;
      }
    });
    if (_clips.isNotEmpty) _loadClipPreview(_selectedClipIndex);
  }

  void _openTextOverlaySheet() {
    _overlayTextController.text = _overlayText;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF16161B),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(
          16,
          16,
          16,
          MediaQuery.of(ctx).viewInsets.bottom + 24,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Text Overlay',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _overlayTextController,
              decoration: const InputDecoration(
                hintText: 'Enter text overlay...',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF00E5FF),
                  foregroundColor: Colors.black,
                ),
                onPressed: () {
                  setState(
                      () => _overlayText = _overlayTextController.text.trim());
                  Navigator.pop(ctx);
                },
                child: const Text('Apply Text'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _openCaptionsSheet() => _openTextOverlaySheet();

  @override
  Widget build(BuildContext context) {
    final activeClip =
        _clips.isNotEmpty && _selectedClipIndex < _clips.length
            ? _clips[_selectedClipIndex]
            : null;
    final totalSec = _totalTimelineSeconds;
    final hasKf = _hasKeyframeNearPlayhead;

    return Scaffold(
      backgroundColor: const Color(0xFF0E0E12),
      appBar: AppBar(
        backgroundColor: const Color(0xFF14141A),
        elevation: 0,
        title: const Text(
          'CutVex',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
        ),
        actions: [
          GestureDetector(
            onTap: _openExportModal,
            child: Container(
              margin: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
              padding: const EdgeInsets.symmetric(horizontal: 10),
              decoration: BoxDecoration(
                color: const Color(0xFF22222A),
                borderRadius: BorderRadius.circular(8),
              ),
              alignment: Alignment.center,
              child: Row(
                children: [
                  Text(
                    _exportResolution.toUpperCase(),
                    style: const TextStyle(
                        fontSize: 12, fontWeight: FontWeight.bold),
                  ),
                  const Icon(Icons.keyboard_arrow_down, size: 16),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 8, 12, 8),
            child: ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF00E5FF),
                foregroundColor: Colors.black,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10)),
              ),
              onPressed: _openExportModal,
              child: const Text('Export',
                  style: TextStyle(fontWeight: FontWeight.bold)),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: GestureDetector(
              onTap: () => setState(() => _pipSelected = false),
              child: Center(
                child: AspectRatio(
                  aspectRatio: _canvasAspectValue,
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final canvasSize = constraints.biggest;
                      final pip = _pipOverlay;

                      return Container(
                        decoration: BoxDecoration(
                          color: const Color(0xFF14141A),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: Colors.white10),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            if (_videoController != null &&
                                _videoController!.value.isInitialized &&
                                activeClip != null)
                              ColorFiltered(
                                colorFilter: _buildColorFilter(activeClip),
                                child: FittedBox(
                                  fit: BoxFit.cover,
                                  child: SizedBox(
                                    width: _videoController!.value.size.width,
                                    height: _videoController!.value.size.height,
                                    child: VideoPlayer(_videoController!),
                                  ),
                                ),
                              )
                                                 else if (_clips.isEmpty)
                              Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  ElevatedButton.icon(
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: const Color(0xFF1E1E26),
                                      foregroundColor: Colors.white,
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 20, vertical: 14),
                                      shape: RoundedRectangleBorder(
                                          borderRadius:
                                              BorderRadius.circular(14)),
                                    ),
                                    onPressed: _importVideosFromGallery,
                                    icon: const Icon(Icons.add_photo_alternate,
                                        color: Color(0xFF00E5FF)),
                                    label:
                                        const Text('New Project (Import Video)'),
                                  ),
                                  const SizedBox(height: 12),
                                  OutlinedButton.icon(
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: Colors.white,
                                      side: const BorderSide(
                                          color: Colors.white24),
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 20, vertical: 12),
                                      shape: RoundedRectangleBorder(
                                          borderRadius:
                                              BorderRadius.circular(14)),
                                    ),
                                    onPressed: _openAiCoPilotSheet,
                                    icon: const Icon(Icons.auto_awesome,
                                        color: Color(0xFF7C4DFF)),
                                    label:
                                        const Text('Create with AI Co-Pilot'),
                                  ),
                                ],
                              ),
                            if (pip != null)
                              ValueListenableBuilder<double>(
                                valueListenable: _playheadSec,
                                builder: (_, __, ___) {
                                  final pipW = canvasSize.width * pip.scale;
                                  final pipH = pipW / pip.aspectRatio;
                                  return Positioned(
                                    left: (pip.normX * canvasSize.width) -
                                        (pipW / 2),
                                    top: (pip.normY * canvasSize.height) -
                                        (pipH / 2),
                                    child: GestureDetector(
                                      onTap: () =>
                                          setState(() => _pipSelected = true),
                                      onScaleStart: (_) {
                                        setState(() => _pipSelected = true);
                                        _basePipScale = pip.scale;
                                        _basePipRotation = pip.rotation;
                                      },
                                      onScaleUpdate: (details) {
                                        setState(() {
                                          pip.normX = (pip.normX +
                                                  details.focalPointDelta.dx /
                                                      canvasSize.width)
                                              .clamp(0.05, 0.95);
                                          pip.normY = (pip.normY +
                                                  details.focalPointDelta.dy /
                                                      canvasSize.height)
                                              .clamp(0.05, 0.95);
                                          pip.scale =
                                              (_basePipScale * details.scale)
                                                  .clamp(0.18, 0.95);
                                          pip.rotation = _basePipRotation +
                                              details.rotation;
                                        });
                                      },
                                      child: Transform.rotate(
                                        angle: pip.rotation,
                                        child: Stack(
                                          clipBehavior: Clip.none,
                                          children: [
                                            Container(
                                              width: pipW,
                                              height: pipH,
                                              decoration: BoxDecoration(
                                                color: Colors.black,
                                                borderRadius:
                                                    BorderRadius.circular(4),
                                                border: _pipSelected
                                                    ? Border.all(
                                                        color: Colors.white,
                                                        width: 1.8)
                                                    : null,
                                              ),
                                              clipBehavior: Clip.antiAlias,
                                              child: pip.isVideo
                                                  ? (_pipVideoController !=
                                                              null &&
                                                          _pipVideoController!
                                                              .value
                                                              .isInitialized
                                                      ? FittedBox(
                                                          fit: BoxFit.cover,
                                                          child: SizedBox(
                                                            width:
                                                                _pipVideoController!
                                                                    .value
                                                                    .size
                                                                    .width,
                                                            height:
                                                                _pipVideoController!
                                                                    .value
                                                                    .size
                                                                    .height,
                                                            child: VideoPlayer(
                                                                _pipVideoController!),
                                                          ),
                                                        )
                                                      : const Center(
                                                          child:
                                                              CircularProgressIndicator(
                                                                  strokeWidth:
                                                                      2)))
                                                  : Image.file(
                                                      File(pip.path),
                                                      fit: BoxFit.cover,
                                                    ),
                                            ),
                                            if (_pipSelected) ...[
                                              Positioned(
                                                top: -11,
                                                left: -11,
                                                child: GestureDetector(
                                                  onTap: _removePipOverlay,
                                                  child: Container(
                                                    padding:
                                                        const EdgeInsets.all(4),
                                                    decoration: BoxDecoration(
                                                      color: const Color(
                                                          0xFF1A1A22),
                                                      shape: BoxShape.circle,
                                                      border: Border.all(
                                                          color: Colors.white54,
                                                          width: 1),
                                                    ),
                                                    child: const Icon(
                                                        Icons.close,
                                                        size: 13,
                                                        color: Colors.white),
                                                  ),
                                                ),
                                              ),
                                              Positioned(
                                                bottom: -11,
                                                left: -11,
                                                child: GestureDetector(
                                                  onTap: _duplicatePipOverlay,
                                                  child: Container(
                                                    padding:
                                                        const EdgeInsets.all(4),
                                                    decoration: BoxDecoration(
                                                      color: const Color(
                                                          0xFF1A1A22),
                                                      shape: BoxShape.circle,
                                                      border: Border.all(
                                                          color: Colors.white54,
                                                          width: 1),
                                                    ),
                                                    child: const Icon(
                                                        Icons.copy_rounded,
                                                        size: 13,
                                                        color: Colors.white),
                                                  ),
                                                ),
                                              ),
                                              Positioned(
                                                bottom: -11,
                                                right: -11,
                                                child: GestureDetector(
                                                  onPanUpdate: (d) {
                                                    setState(() {
                                                      pip.scale = (pip.scale +
                                                              (d.delta.dx /
                                                                  canvasSize
                                                                      .width))
                                                          .clamp(0.18, 0.95);
                                                    });
                                                  },
                                                  child: Container(
                                                    padding:
                                                        const EdgeInsets.all(4),
                                                    decoration: BoxDecoration(
                                                      color: const Color(
                                                          0xFF1A1A22),
                                                      shape: BoxShape.circle,
                                                      border: Border.all(
                                                          color: Colors.white54,
                                                          width: 1),
                                                    ),
                                                    child: const Icon(
                                                        Icons.open_in_full,
                                                        size: 13,
                                                        color: Colors.white),
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ],
                                        ),
                                      ),
                                    ),
                                  );
                                },
                              ),
                            if (_overlayText.isNotEmpty)
                              Positioned(
                                bottom: 24,
                                left: 16,
                                right: 16,
                                child: Center(
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 12, vertical: 6),
                                    decoration: BoxDecoration(
                                      color: Colors.black.withOpacity(0.7),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Text(
                                      _overlayText,
                                      textAlign: TextAlign.center,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 15,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                ValueListenableBuilder<double>(
                  valueListenable: _playheadSec,
                  builder: (_, sec, __) => Text(
                    '${_formatTimer(Duration(milliseconds: (sec * 1000).round()))} / ${_formatTimer(Duration(milliseconds: (totalSec * 1000).toInt()))}',
                    style: const TextStyle(color: Colors.white70, fontSize: 12),
                  ),
                ),
                IconButton(
                  icon: Icon(
                    (_videoController?.value.isPlaying ?? false)
                        ? Icons.pause
                        : Icons.play_arrow,
                    size: 28,
                    color: Colors.white,
                  ),
                  onPressed: () {
                    if (_videoController == null) return;
                    setState(() {
                      if (_videoController!.value.isPlaying) {
                        _videoController!.pause();
                        _pipVideoController?.pause();
                      } else {
                        _videoController!.play();
                        _pipVideoController?.play();
                      }
                    });
                  },
                ),
                Row(
                  children: [
                    GestureDetector(
                      onTap: _toggleKeyframeAtPlayhead,
                      child: Container(
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          color: hasKf
                              ? const Color(0xFF00E5FF).withOpacity(0.2)
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Stack(
                          clipBehavior: Clip.none,
                          children: [
                            Transform.rotate(
                              angle: math.pi / 4,
                              child: Icon(
                                hasKf
                                    ? Icons.crop_square
                                    : Icons.crop_square_outlined,
                                size: 19,
                                color: hasKf
                                    ? const Color(0xFF00E5FF)
                                    : Colors.white,
                              ),
                            ),
                            Positioned(
                              right: -4,
                              bottom: -4,
                              child: Icon(
                                hasKf ? Icons.remove : Icons.add,
                                size: 11,
                                color: const Color(0xFF00E5FF),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    IconButton(
                      icon: Icon(Icons.undo,
                          size: 21,
                          color: _undoStack.isNotEmpty
                              ? Colors.white
                              : Colors.white24),
                      onPressed: _undo,
                    ),
                    IconButton(
                      icon: Icon(Icons.redo,
                          size: 21,
                          color: _redoStack.isNotEmpty
                              ? Colors.white
                              : Colors.white24),
                      onPressed: _redo,
                    ),
                  ],
                ),
              ],
            ),
          ),
          Container(
            color: const Color(0xFF111116),
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Stack(
              alignment: Alignment.center,
              children: [
                NotificationListener<ScrollNotification>(
                  onNotification: (notification) {
                    if (notification is ScrollStartNotification &&
                        notification.dragDetails != null) {
                      _isUserScrollingTimeline = true;
                    } else if (notification is ScrollUpdateNotification &&
                        notification.dragDetails != null) {
                      _onUserScrubTimeline(notification.metrics.pixels);
                    } else if (notification is ScrollEndNotification) {
                      _isUserScrollingTimeline = false;
                    }
                    return false;
                  },
                  child: SingleChildScrollView(
                    controller: _timelineScrollController,
                    scrollDirection: Axis.horizontal,
                    padding: EdgeInsets.symmetric(
                      horizontal: MediaQuery.of(context).size.width / 2,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          height: 54,
                          child: _buildMainClipTrack(),
                        ),
                        if (_pipOverlay != null)
                          _buildPipOverlayTrack(_pipOverlay!),
                        GestureDetector(
                          onTap: () =>
                              _showSnack('Audio track synced with timeline'),
                          child: Container(
                            width: math.max(
                              240.0,
                              (_clips.isEmpty ? 5.0 : totalSec) * _pxPerSec,
                            ),
                            height: 28,
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            decoration: const BoxDecoration(
                              color: Color(0xFF16212E),
                              border: Border(
                                top: BorderSide(
                                  color: Color(0x3300E5FF),
                                  width: 0.5,
                                ),
                              ),
                            ),
                            child: const Row(
                              children: [
                                Icon(
                                  Icons.music_note,
                                  size: 14,
                                  color: Color(0xFF00E5FF),
                                ),
                                SizedBox(width: 6),
                                Text(
                                  '+ Add audio',
                                  style: TextStyle(
                                    color: Color(0xFF00E5FF),
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        GestureDetector(
                          onTap: _openTextOverlaySheet,
                          child: Container(
                            width: math.max(
                              240.0,
                              (_clips.isEmpty ? 5.0 : totalSec) * _pxPerSec,
                            ),
                            height: 28,
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            decoration: const BoxDecoration(
                              color: Color(0xFF282014),
                              border: Border(
                                top: BorderSide(
                                  color: Color(0x44FFC107),
                                  width: 0.5,
                                ),
                              ),
                            ),
                            child: Row(
                              children: [
                                const Text(
                                  'T',
                                  style: TextStyle(
                                    color: Colors.amber,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 13,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    _overlayText.isEmpty
                                        ? '+ Add text / Voice Captions'
                                        : _overlayText,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.amber,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                IgnorePointer(
                  child: Container(
                    width: 2.5,
                    height: _pipOverlay != null ? 148 : 114,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Container(
            height: 66,
            color: const Color(0xFF0A0A0E),
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              children: [
                _toolButton(Icons.auto_awesome, 'AI Agent', _openAiCoPilotSheet,
                    highlight: true),
                _toolButton(Icons.content_cut, 'Split', _splitSelectedClip),
                _toolButton(Icons.layers, 'Overlay', _importPipOverlay),
                _toolButton(Icons.aspect_ratio, 'Ratio', _openAspectRatioSheet),
                _toolButton(
                    Icons.closed_caption, 'Captions', _openCaptionsSheet),
                _toolButton(
                    Icons.auto_fix_high, 'Filters', _openFiltersSheet),
                _toolButton(Icons.crop_free, 'Mask', () {
                  if (activeClip == null) return;
                  const shapes = ['None', 'Circle', 'Rectangle', 'Split'];
                  final next = shapes[
                      (shapes.indexOf(activeClip.maskShape) + 1) %
                          shapes.length];
                  setState(() => activeClip.maskShape = next);
                  _showSnack('Mask: $next');
                }),
                _toolButton(Icons.person_remove, 'Remove BG', () {
                  if (activeClip == null) return;
                  setState(() => activeClip.bgRemoved = !activeClip.bgRemoved);
                  _showSnack(activeClip.bgRemoved
                      ? 'AI Background Removal enabled'
                      : 'AI Background Removal disabled');
                }),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMainClipTrack() {
    final List<Widget> clipBoxes = [];
    final List<Widget> transitionButtons = [];
    double cursorX = 0.0;

    for (int index = 0; index < _clips.length; index++) {
      final clip = _clips[index];
      final isSelected = index == _selectedClipIndex && !_pipSelected;
      final clipWidth = (clip.duration * _pxPerSec).clamp(56.0, 1800.0);

      clipBoxes.add(
        GestureDetector(
          onTap: () {
            setState(() => _pipSelected = false);
            _loadClipPreview(index);
          },
          child: Container(
            width: clipWidth,
            height: 54,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: const Color(0xFF1F1F28),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(
                color: isSelected ? const Color(0xFF00E5FF) : Colors.white24,
                width: isSelected ? 2 : 0.8,
              ),
            ),
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (clip.thumbnails.isNotEmpty)
                  Row(
                    children: clip.thumbnails.map((b) {
                      return Expanded(
                        child: b != null
                            ? Image.memory(b, fit: BoxFit.cover, height: 54)
                            : Container(color: Colors.grey[850]),
                      );
                    }).toList(),
                  ),
                Positioned(
                  top: 3,
                  left: 5,
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                    decoration: BoxDecoration(
                      color: Colors.black54,
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      '${clip.duration.toStringAsFixed(1)}s',
                      style: const TextStyle(fontSize: 10, color: Colors.white),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );

      cursorX += clipWidth;

      if (index < _clips.length - 1) {
        final seamLeft = cursorX - 13;
        transitionButtons.add(
          Positioned(
            left: seamLeft,
            top: 14,
            child: GestureDetector(
              onTap: () => _openTransitionSheet(index),
              child: Container(
                width: 26,
                height: 26,
                decoration: BoxDecoration(
                  color: clip.transitionOut != 'none'
                      ? const Color(0xFF00E5FF)
                      : Colors.white,
                  borderRadius: BorderRadius.circular(6),
                  boxShadow: const [
                    BoxShadow(color: Colors.black87, blurRadius: 4)
                  ],
                ),
                child: Icon(
                  clip.transitionOut != 'none'
                      ? Icons.auto_awesome
                      : Icons.compare_arrows,
                  size: 15,
                  color: Colors.black,
                ),
              ),
            ),
          ),
        );
      }
    }

    clipBoxes.add(
      Padding(
        padding: const EdgeInsets.only(left: 10),
        child: GestureDetector(
          onTap: _importVideosFromGallery,
          child: Container(
            width: 46,
            height: 54,
            decoration: BoxDecoration(
              color: const Color(0xFF22222A),
              borderRadius: BorderRadius.circular(8),
            ),
            child: const Icon(Icons.add, color: Colors.white),
          ),
        ),
      ),
    );

    return Stack(
      clipBehavior: Clip.none,
      children: [
        Row(mainAxisSize: MainAxisSize.min, children: clipBoxes),
        ...transitionButtons,
      ],
    );
  }

  Widget _buildPipOverlayTrack(PipOverlayItem pip) {
    final trackWidth = (pip.duration * _pxPerSec).clamp(64.0, 1800.0);
    return GestureDetector(
      onTap: () => setState(() => _pipSelected = true),
      child: Container(
        width: trackWidth,
        height: 40,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: const Color(0xFF231D30),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(
            color: _pipSelected ? Colors.white : Colors.white24,
            width: _pipSelected ? 1.8 : 0.8,
          ),
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (pip.thumbnails.isNotEmpty)
              Row(
                children: pip.thumbnails.map((b) {
                  return Expanded(
                    child: b != null
                        ? Image.memory(b, fit: BoxFit.cover, height: 40)
                        : Container(color: Colors.grey[850]),
                  );
                }).toList(),
              ),
            Positioned(
              top: 2,
              left: 5,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                decoration: BoxDecoration(
                  color: Colors.black54,
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  '${pip.duration.toStringAsFixed(1)}s',
                  style: const TextStyle(fontSize: 9, color: Colors.white),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _toolButton(IconData icon, String label, VoidCallback onTap,
      {bool highlight = false}) {
    return GestureDetector(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 13),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon,
                color: highlight ? const Color(0xFF00E5FF) : Colors.white,
                size: 22),
            const SizedBox(height: 4),
            Text(
              label,
              style: TextStyle(
                fontSize: 11,
                color: highlight ? const Color(0xFF00E5FF) : Colors.white70,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CapCutMediaGallerySheet extends StatefulWidget {
  final RequestType initialType;
  final bool allowMultiple;

  const _CapCutMediaGallerySheet({
    required this.initialType,
    required this.allowMultiple,
  });

  @override
  State<_CapCutMediaGallerySheet> createState() =>
      _CapCutMediaGallerySheetState();
}

class _CapCutMediaGallerySheetState extends State<_CapCutMediaGallerySheet> {
  late RequestType _currentType;
  List<AssetEntity> _assets = [];
  final List<AssetEntity> _selected = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _currentType = widget.initialType == RequestType.common
        ? RequestType.video
        : widget.initialType;
    _loadAssets();
  }

  Future<void> _loadAssets() async {
    setState(() => _loading = true);
    final ps = await PhotoManager.requestPermissionExtend();
    if (!ps.isAuth && !ps.hasAccess) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    final albums = await PhotoManager.getAssetPathList(
      type: _currentType,
      onlyAll: true,
    );
    if (albums.isNotEmpty) {
      final media = await albums.first.getAssetListPaged(page: 0, size: 90);
      if (mounted) {
        setState(() {
          _assets = media;
          _loading = false;
        });
      }
    } else if (mounted) {
      setState(() => _loading = false);
    }
  }

  String _fmt(int sec) {
    final m = (sec ~/ 60).toString().padLeft(2, '0');
    final s = (sec % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      height: MediaQuery.of(context).size.height * 0.85,
      decoration: const BoxDecoration(
        color: Color(0xFF121216),
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                IconButton(
                  icon: const Icon(Icons.close, color: Colors.white),
                  onPressed: () => Navigator.pop(context),
                ),
                Row(
                  children: [
                    _tab('Videos', RequestType.video),
                    const SizedBox(width: 24),
                    _tab('Photos', RequestType.image),
                  ],
                ),
                const SizedBox(width: 48),
              ],
            ),
          ),
          Expanded(
            child: _loading
                ? const Center(
                    child:
                        CircularProgressIndicator(color: Color(0xFF00E5FF)))
                : GridView.builder(
                    padding: const EdgeInsets.all(4),
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 3,
                      crossAxisSpacing: 4,
                      mainAxisSpacing: 4,
                    ),
                    itemCount: _assets.length,
                    itemBuilder: (_, idx) {
                      final asset = _assets[idx];
                      final selIndex = _selected.indexOf(asset);
                      final isSel = selIndex != -1;

                      return GestureDetector(
                        onTap: () {
                          setState(() {
                            if (isSel) {
                              _selected.remove(asset);
                            } else {
                              if (!widget.allowMultiple) _selected.clear();
                              _selected.add(asset);
                            }
                          });
                        },
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            FutureBuilder<Uint8List?>(
                              future: asset.thumbnailDataWithSize(
                                  const ThumbnailSize(240, 240)),
                              builder: (_, snap) {
                                if (!snap.hasData) {
                                  return Container(color: Colors.grey[900]);
                                }
                                return Image.memory(snap.data!,
                                    fit: BoxFit.cover);
                              },
                            ),
                            if (isSel)
                              Container(
                                decoration: BoxDecoration(
                                  border: Border.all(
                                      color: const Color(0xFF00E5FF),
                                      width: 2.5),
                                  color: Colors.black38,
                                ),
                              ),
                            Positioned(
                              top: 6,
                              right: 6,
                              child: Container(
                                width: 22,
                                height: 22,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: isSel
                                      ? const Color(0xFF00E5FF)
                                      : Colors.black54,
                                  border: Border.all(
                                      color: Colors.white, width: 1.5),
                                ),
                                child: isSel
                                    ? Center(
                                        child: Text(
                                          '${selIndex + 1}',
                                          style: const TextStyle(
                                            color: Colors.black,
                                            fontSize: 11,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                      )
                                    : null,
                              ),
                            ),
                            if (asset.type == AssetType.video)
                              Positioned(
                                bottom: 6,
                                right: 6,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 5, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: Colors.black87,
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  child: Text(
                                    _fmt(asset.duration),
                                    style: const TextStyle(
                                        fontSize: 10, color: Colors.white),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
          Container(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 24),
            color: const Color(0xFF1A1A20),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF00E5FF),
                    foregroundColor: Colors.black,
                    disabledBackgroundColor: Colors.grey[800],
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10)),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 24, vertical: 12),
                  ),
                  onPressed: _selected.isEmpty
                      ? null
                      : () async {
                          final List<File> files = [];
                          final dir = await getTemporaryDirectory();
                          for (final a in _selected) {
                            File? f = await a.file ?? await a.originFile;
                            if (f == null) {
                              final bytes = await a.originBytes;
                              if (bytes != null) {
                                final ext =
                                    a.type == AssetType.video ? 'mp4' : 'png';
                                f = File(
                                    '${dir.path}/media_${a.id.hashCode}.$ext');
                                await f.writeAsBytes(bytes);
                              }
                            }
                            if (f != null) files.add(f);
                          }
                          if (context.mounted) Navigator.pop(context, files);
                        },
                  child: Text(
                    _selected.isEmpty ? 'Add' : 'Add (${_selected.length})',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _tab(String title, RequestType type) {
    final active = _currentType == type;
    return GestureDetector(
      onTap: () {
        if (!active) {
          setState(() => _currentType = type);
          _loadAssets();
        }
      },
      child: Column(
        children: [
          Text(
            title,
            style: TextStyle(
              color: active ? Colors.white : Colors.grey,
              fontWeight: active ? FontWeight.bold : FontWeight.normal,
              fontSize: 16,
            ),
          ),
          const SizedBox(height: 4),
          Container(
            height: 2.5,
            width: 28,
            color: active ? const Color(0xFF00E5FF) : Colors.transparent,
          ),
        ],
      ),
    );
  }
}
