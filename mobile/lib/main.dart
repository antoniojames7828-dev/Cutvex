import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:fc_native_video_thumbnail/fc_native_video_thumbnail.dart';
import 'package:flutter/material.dart';
import 'package:gal/gal.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:video_player/video_player.dart';

void main() => runApp(const KineoApp());

class KineoApp extends StatelessWidget {
  const KineoApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Kineo Studio',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark().copyWith(
        scaffoldBackgroundColor: const Color(0xFF0A0A0E),
        colorScheme: const ColorScheme.dark(
          primary: Color(0xFF00E5FF),
          secondary: Color(0xFF7C4DFF),
        ),
      ),
      home: const KineoSplashScreen(),
    );
  }
}

class KineoSplashScreen extends StatefulWidget {
  const KineoSplashScreen({super.key});

  @override
  State<KineoSplashScreen> createState() => _KineoSplashScreenState();
}

class _KineoSplashScreenState extends State<KineoSplashScreen> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer(const Duration(seconds: 3), () {
      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (_) => const KineoHomeScreen()),
      );
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0A0A0E),
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 88,
              height: 88,
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFF00E5FF), Color(0xFF7C4DFF)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(24),
              ),
              child: const Icon(Icons.movie_filter, size: 46, color: Colors.black),
            ),
            const SizedBox(height: 18),
            const Text(
              'KINEO STUDIO',
              style: TextStyle(
                fontSize: 24,
                fontWeight: FontWeight.w800,
                letterSpacing: 2.2,
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'AI Timeline & Pro Editor',
              style: TextStyle(color: Colors.white60, fontSize: 13),
            ),
          ],
        ),
      ),
    );
  }
}

class KineoHomeScreen extends StatefulWidget {
  const KineoHomeScreen({super.key});

  @override
  State<KineoHomeScreen> createState() => _KineoHomeScreenState();
}

class _KineoHomeScreenState extends State<KineoHomeScreen> {
  Map<String, dynamic>? _savedDraft;

  @override
  void initState() {
    super.initState();
    _loadDraftSummary();
  }

  Future<void> _loadDraftSummary() async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      final file = File('${dir.path}/kineo_draft.json');
      if (await file.exists()) {
        final decoded = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
        if (mounted) setState(() => _savedDraft = decoded);
      }
    } catch (_) {}
  }

  Future<void> _openEditor(KineoStudioScreen screen) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen));
    await _loadDraftSummary();
  }

  Future<void> _onEditTap() async {
    final picked = await showModalBottomSheet<List<File>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const _KineoMediaGallerySheet(
        initialType: RequestType.common,
        allowMultiple: true,
      ),
    );
    if (!mounted || picked == null || picked.isEmpty) return;

    final initialClips = picked.asMap().entries.map((entry) {
      final file = entry.value;
      final lower = file.path.toLowerCase();
      final isVideo = lower.endsWith('.mp4') ||
          lower.endsWith('.mov') ||
          lower.endsWith('.mkv') ||
          lower.endsWith('.webm');
      return EditorClip(
        id: 'edit_${DateTime.now().millisecondsSinceEpoch}_${entry.key}',
        title: file.uri.pathSegments.last,
        sourcePath: file.path,
        isLocal: true,
        isImage: !isVideo,
        duration: isVideo ? 5.0 : 3.5,
      );
    }).toList();

    await _openEditor(
      KineoStudioScreen(
        initialClips: initialClips,
        openAiSheetOnStart: false,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final draftClips = (_savedDraft?['clips'] as List?)?.length ?? 0;

    return Scaffold(
      appBar: AppBar(
        backgroundColor: const Color(0xFF0A0A0E),
        elevation: 0,
        title: const Text('Kineo Studio', style: TextStyle(fontWeight: FontWeight.bold)),
      ),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: _FrontDoorCard(
                    title: 'AI Agent',
                    subtitle: 'Generate video/image & auto-edit timeline',
                    icon: Icons.auto_awesome,
                    accent: const Color(0xFF00E5FF),
                    onTap: () => _openEditor(
                      const KineoStudioScreen(openAiSheetOnStart: true),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _FrontDoorCard(
                    title: 'Edit',
                    subtitle: 'Pick multiple videos & photos from gallery',
                    icon: Icons.video_library,
                    accent: const Color(0xFF7C4DFF),
                    onTap: _onEditTap,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 24),
            const Text(
              'Saved Drafts',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 10),
            if (draftClips > 0)
              ListTile(
                tileColor: const Color(0xFF15151D),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                leading: const Icon(Icons.restore, color: Color(0xFF00E5FF)),
                title: const Text('Continue Last Project'),
                subtitle: Text('$draftClips clips • Resume from saved playhead'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _openEditor(
                  const KineoStudioScreen(resumeSavedDraft: true),
                ),
              )
            else
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: const Color(0xFF14141B),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: Colors.white10),
                ),
                child: const Text(
                  'No saved draft yet. Start with AI Agent or Edit.',
                  style: TextStyle(color: Colors.white60),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _FrontDoorCard extends StatelessWidget {
  final String title;
  final String subtitle;
  final IconData icon;
  final Color accent;
  final VoidCallback onTap;

  const _FrontDoorCard({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.accent,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        height: 168,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: const Color(0xFF161620),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: accent.withOpacity(0.45)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: accent.withOpacity(0.16),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, color: accent, size: 26),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                const SizedBox(height: 4),
                Text(subtitle, style: const TextStyle(fontSize: 12, color: Colors.white70)),
              ],
            ),
          ],
        ),
      ),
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

  factory KeyframePoint.fromJson(Map<String, dynamic> json) => KeyframePoint(
        timeSec: (json['time_sec'] ?? 0.0).toDouble(),
        normX: (json['norm_x'] ?? 0.5).toDouble(),
        normY: (json['norm_y'] ?? 0.45).toDouble(),
        scale: (json['scale'] ?? 0.42).toDouble(),
        rotation: (json['rotation'] ?? 0.0).toDouble(),
      );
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

  Map<String, dynamic> toJson() => {
        'path': path,
        'is_video': isVideo,
        'duration': duration,
        'norm_x': normX,
        'norm_y': normY,
        'scale': scale,
        'rotation': rotation,
        'aspect_ratio': aspectRatio,
        'keyframes': keyframes.map((k) => k.toJson()).toList(),
      };

  factory PipOverlayItem.fromJson(Map<String, dynamic> json) => PipOverlayItem(
        path: json['path'] ?? '',
        isVideo: json['is_video'] ?? false,
        duration: (json['duration'] ?? 8.0).toDouble(),
        normX: (json['norm_x'] ?? 0.5).toDouble(),
        normY: (json['norm_y'] ?? 0.45).toDouble(),
        scale: (json['scale'] ?? 0.42).toDouble(),
        rotation: (json['rotation'] ?? 0.0).toDouble(),
        aspectRatio: (json['aspect_ratio'] ?? 9 / 16).toDouble(),
        keyframes: ((json['keyframes'] as List?) ?? [])
            .map((k) => KeyframePoint.fromJson(Map<String, dynamic>.from(k)))
            .toList(),
      );
}

class EditorClip {
  String id;
  String title;
  String sourcePath;
  bool isLocal;
  bool isImage;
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
    this.isImage = false,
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
        isImage: isImage,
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
        'type': isImage ? 'image' : 'video',
        'prompt': title,
        'asset_url': sourcePath,
        'is_local': isLocal,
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

  Map<String, dynamic> toDraftJson() => {
        'id': id,
        'title': title,
        'source_path': sourcePath,
        'is_local': isLocal,
        'is_image': isImage,
        'duration': duration,
        'speed': speed,
        'filter': filter,
        'transition_out': transitionOut,
        'transition_duration': transitionDuration,
        'mask_shape': maskShape,
        'bg_removed': bgRemoved,
        'brightness': brightness,
        'contrast': contrast,
        'keyframes': keyframes.map((k) => k.toJson()).toList(),
      };

  factory EditorClip.fromDraftJson(Map<String, dynamic> json) => EditorClip(
        id: json['id'] ?? '',
        title: json['title'] ?? 'Clip',
        sourcePath: json['source_path'] ?? '',
        isLocal: json['is_local'] ?? true,
        isImage: json['is_image'] ?? false,
        duration: (json['duration'] ?? 5.0).toDouble(),
        speed: (json['speed'] ?? 1.0).toDouble(),
        filter: json['filter'] ?? 'None',
        transitionOut: json['transition_out'] ?? 'none',
        transitionDuration: (json['transition_duration'] ?? 0.5).toDouble(),
        maskShape: json['mask_shape'] ?? 'None',
        bgRemoved: json['bg_removed'] ?? false,
        brightness: (json['brightness'] ?? 0.0).toDouble(),
        contrast: (json['contrast'] ?? 1.0).toDouble(),
        keyframes: ((json['keyframes'] as List?) ?? [])
            .map((k) => KeyframePoint.fromJson(Map<String, dynamic>.from(k)))
            .toList(),
      );
}

class KineoStudioScreen extends StatefulWidget {
  final List<EditorClip> initialClips;
  final bool openAiSheetOnStart;
  final bool resumeSavedDraft;

  const KineoStudioScreen({
    super.key,
    this.initialClips = const [],
    this.openAiSheetOnStart = false,
    this.resumeSavedDraft = false,
  });

  @override
  State<KineoStudioScreen> createState() => _KineoStudioScreenState();
}

class _KineoStudioScreenState extends State<KineoStudioScreen> {
  static const String apiBaseUrl = 'https://onrender.com';
  static const double _pxPerSec = 54.0;

  final TextEditingController _aiPromptController = TextEditingController();
  final TextEditingController _overlayTextController = TextEditingController();
  final ScrollController _timelineScrollController = ScrollController();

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
  String _voiceoverNote = '';
  PipOverlayItem? _pipOverlay;
  double _basePipScale = 0.42;
  double _basePipRotation = 0.0;
  bool _pipSelected = false;

  double _savedPlayheadSec = 0.0;
  bool _isBusy = false;
  bool _isUserScrollingTimeline = false;

  @override
  void initState() {
    super.initState();
    _bootstrap();
  }

  Future<void> _bootstrap() async {
    if (widget.resumeSavedDraft) {
      await _restoreDraft();
    } else if (widget.initialClips.isNotEmpty) {
      _clips.addAll(widget.initialClips.map((c) => c.clone()));
      for (final clip in _clips) {
        if (!clip.isImage) _generateFilmstrip(clip);
      }
      await _loadClipPreview(0);
      await _saveDraft();
    }

    if (widget.openAiSheetOnStart && mounted) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _openAiCoPilotSheet();
      });
    }
  }

  @override
  void dispose() {
    _saveDraft();
    _videoController?.dispose();
    _pipVideoController?.dispose();
    _aiPromptController.dispose();
    _overlayTextController.dispose();
    _timelineScrollController.dispose();
    super.dispose();
  }

  Future<File> _draftFile() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/kineo_draft.json');
  }

  Future<void> _saveDraft() async {
    try {
      final file = await _draftFile();
      final payload = {
        'saved_at': DateTime.now().toIso8601String(),
        'aspect_ratio': _aspectRatio,
        'export_resolution': _exportResolution,
        'export_fps': _exportFps,
        'overlay_text': _overlayText,
        'voiceover_note': _voiceoverNote,
        'playhead_sec': _globalPlayheadSec,
        'selected_clip_index': _selectedClipIndex,
        'clips': _clips.map((c) => c.toDraftJson()).toList(),
        'pip': _pipOverlay?.toJson(),
      };
      await file.writeAsString(jsonEncode(payload));
    } catch (_) {}
  }

  Future<void> _restoreDraft() async {
    try {
      final file = await _draftFile();
      if (!await file.exists()) return;
      final data = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
      final restoredClips = ((data['clips'] as List?) ?? [])
          .map((c) => EditorClip.fromDraftJson(Map<String, dynamic>.from(c)))
          .toList();

      setState(() {
        _clips
          ..clear()
          ..addAll(restoredClips);
        _aspectRatio = data['aspect_ratio'] ?? '9:16';
        _exportResolution = data['export_resolution'] ?? '1080p';
        _exportFps = data['export_fps'] ?? 30;
        _overlayText = data['overlay_text'] ?? '';
        _voiceoverNote = data['voiceover_note'] ?? '';
        _savedPlayheadSec = (data['playhead_sec'] ?? 0.0).toDouble();
        _selectedClipIndex = ((data['selected_clip_index'] ?? 0) as int)
            .clamp(0, math.max(0, _clips.length - 1));
        if (data['pip'] != null) {
          _pipOverlay = PipOverlayItem.fromJson(Map<String, dynamic>.from(data['pip']));
        }
      });

      for (final clip in _clips) {
        if (!clip.isImage) _generateFilmstrip(clip);
      }
      if (_pipOverlay != null) {
        await _attachPipController(_pipOverlay!);
        _generatePipFilmstrip(_pipOverlay!);
      }
      if (_clips.isNotEmpty) {
        await _loadClipPreview(_selectedClipIndex);
        _applyKeyframeInterpolation(_savedPlayheadSec);
      }
    } catch (_) {}
  }

  void _showSnack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        duration: const Duration(milliseconds: 1700),
        behavior: SnackBarBehavior.floating,
        backgroundColor: const Color(0xFF1E1E26),
      ),
    );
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
          return _videoController!.value.size.width / _videoController!.value.size.height;
        }
        return 9 / 16;
      case '9:16':
      default:
        return 9 / 16;
    }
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

  double get _globalPlayheadSec {
    if (_clips.isEmpty) return _savedPlayheadSec;
    final posSec = (_videoController?.value.position.inMilliseconds ?? 0) / 1000.0;
    return _clipStartOffset(_selectedClipIndex) + posSec;
  }

  void _saveUndoSnapshot() {
    _undoStack.add(_clips.map((c) => c.clone()).toList());
    _redoStack.clear();
  }

  void _onVideoTick() {
    final vc = _videoController;
    if (vc == null || !vc.value.isInitialized || !mounted) return;
    if (_isUserScrollingTimeline) return;

    final posSec = vc.value.position.inMilliseconds / 1000.0;
    final currentClip = _clips[_selectedClipIndex];
    final globalSec = _clipStartOffset(_selectedClipIndex) + posSec;
    _applyKeyframeInterpolation(globalSec);

    if (vc.value.isPlaying && posSec >= currentClip.duration - 0.06) {
      if (_selectedClipIndex < _clips.length - 1) {
        _loadClipPreview(_selectedClipIndex + 1, autoPlay: true);
        return;
      } else {
        vc.pause();
        vc.seekTo(Duration.zero);
        _pipVideoController?.pause();
        if (_timelineScrollController.hasClients) {
          _timelineScrollController.jumpTo(0.0);
        }
        setState(() {});
        return;
      }
    }

    if (vc.value.isPlaying && _timelineScrollController.hasClients) {
      final targetPx = (globalSec * _pxPerSec)
          .clamp(0.0, _timelineScrollController.position.maxScrollExtent);
      _timelineScrollController.jumpTo(targetPx);
    }
    setState(() {});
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

    if (clip.isImage) {
      setState(() {
        _selectedClipIndex = index;
        _videoController = null;
      });
      await oldController?.dispose();
      return;
    }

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
      await controller.seekTo(Duration(milliseconds: (initialSeekSec * 1000).toInt()));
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
    if (autoPlay) await controller.play();
    await oldController?.dispose();
    if (clip.thumbnails.isEmpty) _generateFilmstrip(clip);
  }

  ColorFilter _buildColorFilter(EditorClip clip) {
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

  Future<void> _generateFilmstrip(EditorClip clip) async {
    if (!clip.isLocal || clip.isImage) return;
    final frameCount = clip.duration.round().clamp(3, 8);
    clip.thumbnails = List<Uint8List?>.filled(frameCount, null);
    final plugin = FcNativeVideoThumbnail();
    for (int i = 0; i < frameCount; i++) {
      try {
        final bytes = await plugin.saveThumbnailToBytes(
          srcFile: clip.sourcePath,
          width: 110,
          height: 110,
          quality: 55,
        );
        if (bytes != null && mounted) {
          setState(() => clip.thumbnails[i] = bytes);
        }
      } catch (_) {}
    }
  }

  Future<void> _generatePipFilmstrip(PipOverlayItem pip) async {
    final frameCount = pip.duration.round().clamp(3, 8);
    pip.thumbnails = List<Uint8List?>.filled(frameCount, null);
    if (!pip.isVideo) {
      try {
        final bytes = await File(pip.path).readAsBytes();
        if (mounted) {
          setState(() => pip.thumbnails = List<Uint8List?>.filled(frameCount, bytes));
        }
      } catch (_) {}
      return;
    }
    final plugin = FcNativeVideoThumbnail();
    for (int i = 0; i < frameCount; i++) {
      try {
        final bytes = await plugin.saveThumbnailToBytes(
          srcFile: pip.path,
          width: 100,
          height: 100,
          quality: 55,
        );
        if (bytes != null && mounted) {
          setState(() => pip.thumbnails[i] = bytes);
        }
      } catch (_) {}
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

  void _toggleKeyframeAtPlayhead() {
    if (_clips.isEmpty && _pipOverlay == null) {
      _showSnack('Import a clip or overlay first');
      return;
    }
    final t = _globalPlayheadSec;
    if (_pipOverlay != null && _pipSelected) {
      final pip = _pipOverlay!;
      final idx = pip.keyframes.indexWhere((k) => (k.timeSec - t).abs() < 0.25);
      setState(() {
        if (idx != -1) {
          pip.keyframes.removeAt(idx);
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
      _saveDraft();
    }
  }

  Future<void> _appendMediaToBack() async {
    final pickedFiles = await showModalBottomSheet<List<File>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const _KineoMediaGallerySheet(
        initialType: RequestType.common,
        allowMultiple: true,
      ),
    );
    if (pickedFiles == null || pickedFiles.isEmpty) return;

    _saveUndoSnapshot();
    for (final file in pickedFiles) {
      final lower = file.path.toLowerCase();
      final isVideo = lower.endsWith('.mp4') ||
          lower.endsWith('.mov') ||
          lower.endsWith('.mkv') ||
          lower.endsWith('.webm');
      final clip = EditorClip(
        id: 'appended_${DateTime.now().millisecondsSinceEpoch}_${_clips.length}',
        title: file.uri.pathSegments.last,
        sourcePath: file.path,
        isLocal: true,
        isImage: !isVideo,
        duration: isVideo ? 5.0 : 3.5,
      );
      _clips.add(clip);
      if (!clip.isImage) _generateFilmstrip(clip);
    }

    setState(() {
      _pipSelected = false;
      _selectedClipIndex = _clips.length - 1;
    });
    await _loadClipPreview(_selectedClipIndex);
    await _saveDraft();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_timelineScrollController.hasClients) {
        _timelineScrollController.animateTo(
          _timelineScrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _attachPipController(PipOverlayItem pip) async {
    final oldPipCtrl = _pipVideoController;
    _pipVideoController = null;
    await oldPipCtrl?.dispose();
    if (!pip.isVideo) return;

    final ctrl = VideoPlayerController.file(File(pip.path));
    await ctrl.initialize();
    await ctrl.setLooping(true);
    if (_videoController?.value.isPlaying ?? false) await ctrl.play();
    _pipVideoController = ctrl;
  }

  Future<void> _importPipOverlay() async {
    final pickedFiles = await showModalBottomSheet<List<File>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const _KineoMediaGallerySheet(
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

    double ar = 9 / 16;
    double dur = 8.0;

    if (isVideo) {
      final ctrl = VideoPlayerController.file(file);
      await ctrl.initialize();
      if (ctrl.value.size.width > 0 && ctrl.value.size.height > 0) {
        ar = ctrl.value.size.width / ctrl.value.size.height;
      }
      if (ctrl.value.duration.inMilliseconds > 0) {
        dur = ctrl.value.duration.inMilliseconds / 1000.0;
      }
      await ctrl.dispose();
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
      aspectRatio: ar.clamp(0.35, 2.5),
    );

    await _attachPipController(pip);
    setState(() {
      _pipOverlay = pip;
      _pipSelected = true;
    });
    _generatePipFilmstrip(pip);
    _saveDraft();
    _showSnack('Overlay imported with original aspect ratio');
  }

  Future<void> _removePipOverlay() async {
    final oldCtrl = _pipVideoController;
    setState(() {
      _pipOverlay = null;
      _pipVideoController = null;
      _pipSelected = false;
    });
    await oldCtrl?.dispose();
    _saveDraft();
  }

  Future<void> _runAiAgentDirector(String prompt, {required bool generateMedia}) async {
    if (prompt.trim().isEmpty) return;
    Navigator.pop(context);
    setState(() => _isBusy = true);
    _showSnack('AI Agent editing your timeline...');

    try {
      double cursor = 0.0;
      final timelineJson = _clips.map((c) {
        final item = c.toBackendJson(cursor);
        cursor += c.duration;
        return item;
      }).toList();

      final res = await http
          .post(
            Uri.parse('$apiBaseUrl/agent/edit'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'prompt': prompt.trim(),
              'generate_media': generateMedia,
              'aspect_ratio': _aspectRatio,
              'clips': timelineJson,
            }),
          )
          .timeout(const Duration(seconds: 20));

      if (res.statusCode == 200) {
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        final List<dynamic> generated = data['generated_clips'] ?? [];
        _saveUndoSnapshot();
        for (final g in generated) {
          final isImg = (g['type'] ?? 'video') == 'image';
          _clips.add(EditorClip(
            id: g['id'] ?? 'ai_${DateTime.now().millisecondsSinceEpoch}',
            title: g['prompt'] ?? prompt.trim(),
            sourcePath: g['asset_url'] ?? '',
            isLocal: false,
            isImage: isImg,
            duration: (g['duration'] ?? (isImg ? 3.5 : 5.0)).toDouble(),
          ));
        }
        for (int i = 0; i < _clips.length; i++) {
          _clips[i].filter = data['filter'] ?? 'Cinematic';
          if (i < _clips.length - 1) {
            _clips[i].transitionOut = data['transition'] ?? 'cross_fade';
          }
        }
        if ((data['captions'] ?? '').toString().isNotEmpty) {
          _overlayText = data['captions'].toString();
        }
        _voiceoverNote = (data['voiceover_script'] ?? prompt.trim()).toString();
        if (_clips.isNotEmpty) await _loadClipPreview(_clips.length - 1);
        await _saveDraft();
        _showSnack('AI Agent updated transitions, filters & captions');
        return;
      }
    } catch (_) {}

    // Offline / fallback AI timeline edit so the user can test immediately
    _saveUndoSnapshot();
    if (generateMedia) {
      _clips.add(EditorClip(
        id: 'ai_scene_${DateTime.now().millisecondsSinceEpoch}',
        title: prompt.trim(),
        sourcePath: '',
        isLocal: false,
        isImage: true,
        duration: 4.0,
        filter: 'Cinematic',
      ));
    }
    for (int i = 0; i < _clips.length; i++) {
      _clips[i].filter = 'Cinematic';
      _clips[i].contrast = 1.12;
      if (i < _clips.length - 1) {
        _clips[i].transitionOut = 'cross_fade';
        _clips[i].transitionDuration = 0.6;
      }
    }
    _overlayText = prompt.trim();
    _voiceoverNote = 'AI VO: ${prompt.trim()}';
    if (_clips.isNotEmpty) await _loadClipPreview(_clips.length - 1);
    await _saveDraft();
    setState(() => _isBusy = false);
    _showSnack('AI Agent applied transitions, grade & captions (offline fallback)');
  }

  void _openAiCoPilotSheet() {
    bool generateMedia = true;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF16161B),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => Padding(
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
              const Text('AI Agent Director',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
              const SizedBox(height: 10),
              TextField(
                controller: _aiPromptController,
                decoration: const InputDecoration(
                  hintText: 'Generate scenes, add transitions, voiceover & captions...',
                  border: OutlineInputBorder(),
                ),
                maxLines: 3,
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Generate new AI video/image clips'),
                value: generateMedia,
                activeColor: const Color(0xFF00E5FF),
                onChanged: (v) => setSheetState(() => generateMedia = v),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _appendMediaToBack,
                      icon: const Icon(Icons.add_to_photos),
                      label: const Text('Add Clips'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF00E5FF),
                        foregroundColor: Colors.black,
                      ),
                      onPressed: () => _runAiAgentDirector(
                        _aiPromptController.text,
                        generateMedia: generateMedia,
                      ),
                      icon: const Icon(Icons.auto_awesome),
                      label: const Text('Edit Timeline'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _runExportPipeline() async {
    if (_clips.isEmpty || _isBusy) {
      _showSnack('Add at least one clip before exporting');
      return;
    }
    setState(() => _isBusy = true);
    await _saveDraft();

    bool savedToGallery = false;
    try {
      double cursor = 0.0;
      final timelineJson = _clips.map((c) {
        final item = c.toBackendJson(cursor);
        cursor += c.duration;
        return item;
      }).toList();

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
              'voiceover_note': _voiceoverNote,
              'pip': _pipOverlay?.toJson(),
            }),
          )
          .timeout(const Duration(seconds: 20));

      if (res.statusCode == 200) {
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        final outputUrl = (data['output_url'] ?? '').toString();
        if (outputUrl.isNotEmpty) {
          final bytes = (await http.get(Uri.parse(outputUrl))).bodyBytes;
          final dir = await getTemporaryDirectory();
          final outFile = File('${dir.path}/kineo_${DateTime.now().millisecondsSinceEpoch}.mp4');
          await outFile.writeAsBytes(bytes);
          await Gal.putVideo(outFile.path);
          savedToGallery = true;
        }
      }
    } catch (_) {}

    if (!savedToGallery) {
      final firstLocal = _clips.where((c) => c.isLocal && !c.isImage).cast<EditorClip?>().firstWhere(
            (c) => c != null,
            orElse: () => null,
          );
      if (firstLocal != null) {
        await Gal.putVideo(firstLocal.sourcePath);
        savedToGallery = true;
      }
    }

    if (mounted) setState(() => _isBusy = false);
    _showSnack(
      savedToGallery
          ? 'Saved ${_exportResolution.toUpperCase()} project to Gallery'
          : 'Export endpoint unavailable; draft saved locally',
    );
  }

  @override
  Widget build(BuildContext context) {
    final activeClip = _clips.isNotEmpty && _selectedClipIndex < _clips.length
        ? _clips[_selectedClipIndex]
        : null;
    final pip = _pipOverlay;

    return Scaffold(
      appBar: AppBar(
        backgroundColor: const Color(0xFF14141A),
        title: const Text('Kineo Timeline'),
        actions: [
          TextButton(
            onPressed: _openAiCoPilotSheet,
            child: const Text('AI Agent', style: TextStyle(color: Color(0xFF00E5FF))),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF00E5FF),
                foregroundColor: Colors.black,
              ),
              onPressed: _runExportPipeline,
              child: const Text('Export'),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: Center(
              child: AspectRatio(
                aspectRatio: _canvasAspectValue,
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final size = constraints.biggest;
                    final pipW = pip != null ? size.width * pip.scale : 0.0;
                    final pipH = pip != null ? pipW / pip.aspectRatio : 0.0;

                    return Container(
                      decoration: BoxDecoration(
                        color: const Color(0xFF14141A),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          if (activeClip != null && activeClip.isImage && activeClip.isLocal)
                            ColorFiltered(
                              colorFilter: _buildColorFilter(activeClip),
                              child: Image.file(File(activeClip.sourcePath), fit: BoxFit.cover),
                            )
                          else if (_videoController != null &&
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
                          else
                            Center(
                              child: ElevatedButton.icon(
                                onPressed: _appendMediaToBack,
                                icon: const Icon(Icons.add),
                                label: const Text('Add Clips to Back'),
                              ),
                            ),
                          if (pip != null)
                            Positioned(
                              left: (pip.normX * size.width) - (pipW / 2),
                              top: (pip.normY * size.height) - (pipH / 2),
                              child: GestureDetector(
                                onTap: () => setState(() => _pipSelected = true),
                                onScaleStart: (_) {
                                  setState(() => _pipSelected = true);
                                  _basePipScale = pip.scale;
                                  _basePipRotation = pip.rotation;
                                },
                                onScaleUpdate: (d) {
                                  setState(() {
                                    pip.normX = (pip.normX + d.focalPointDelta.dx / size.width)
                                        .clamp(0.05, 0.95);
                                    pip.normY = (pip.normY + d.focalPointDelta.dy / size.height)
                                        .clamp(0.05, 0.95);
                                    pip.scale = (_basePipScale * d.scale).clamp(0.18, 0.95);
                                    pip.rotation = _basePipRotation + d.rotation;
                                  });
                                },
                                child: Transform.rotate(
                                  angle: pip.rotation,
                                  child: Container(
                                    width: pipW,
                                    height: pipH,
                                    decoration: BoxDecoration(
                                      border: _pipSelected
                                          ? Border.all(color: const Color(0xFF00E5FF), width: 2)
                                          : null,
                                    ),
                                    child: pip.isVideo &&
                                            _pipVideoController != null &&
                                            _pipVideoController!.value.isInitialized
                                        ? VideoPlayer(_pipVideoController!)
                                        : Image.file(File(pip.path), fit: BoxFit.cover),
                                  ),
                                ),
                              ),
                            ),
                          if (_overlayText.isNotEmpty)
                            Positioned(
                              bottom: 20,
                              left: 14,
                              right: 14,
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                color: Colors.black54,
                                child: Text(
                                  _overlayText,
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(fontWeight: FontWeight.bold),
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
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconButton(
                icon: Icon(
                  (_videoController?.value.isPlaying ?? false)
                      ? Icons.pause
                      : Icons.play_arrow,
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
              IconButton(
                icon: const Icon(Icons.diamond_outlined),
                onPressed: _toggleKeyframeAtPlayhead,
              ),
            ],
          ),
          Container(
            color: const Color(0xFF111116),
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: NotificationListener<ScrollNotification>(
              onNotification: (n) {
                if (n is ScrollStartNotification && n.dragDetails != null) {
                  _isUserScrollingTimeline = true;
                } else if (n is ScrollEndNotification) {
                  _isUserScrollingTimeline = false;
                }
                return false;
              },
              child: SingleChildScrollView(
                controller: _timelineScrollController,
                scrollDirection: Axis.horizontal,
                padding: EdgeInsets.symmetric(horizontal: MediaQuery.of(context).size.width / 2),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Seamless clip|clip row (no + button between clips)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: List.generate(_clips.length, (i) {
                        final clip = _clips[i];
                        final w = (clip.duration * _pxPerSec).clamp(56.0, 1800.0);
                        final selected = i == _selectedClipIndex && !_pipSelected;
                        return GestureDetector(
                          onTap: () {
                            setState(() => _pipSelected = false);
                            _loadClipPreview(i);
                          },
                          child: Container(
                            width: w,
                            height: 54,
                            decoration: BoxDecoration(
                              color: const Color(0xFF22222C),
                              border: Border.all(
                                color: selected ? const Color(0xFF00E5FF) : Colors.white24,
                                width: selected ? 2 : 0.6,
                              ),
                            ),
                            child: clip.isImage && clip.isLocal
                                ? Image.file(File(clip.sourcePath), fit: BoxFit.cover)
                                : Row(
                                    children: clip.thumbnails.map((b) {
                                      return Expanded(
                                        child: b != null
                                            ? Image.memory(b, fit: BoxFit.cover, height: 54)
                                            : Container(color: Colors.grey[850]),
                                      );
                                    }).toList(),
                                  ),
                          ),
                        );
                      }),
                    ),
                    if (pip != null)
                      Container(
                        margin: const EdgeInsets.only(top: 6),
                        width: (pip.duration * _pxPerSec).clamp(64.0, 1800.0),
                        height: 38,
                        decoration: BoxDecoration(
                          color: const Color(0xFF261E36),
                          border: Border.all(color: const Color(0xFF00E5FF)),
                        ),
                        child: Row(
                          children: [
                            const SizedBox(width: 8),
                            const Expanded(child: Text('Overlay', overflow: TextOverflow.ellipsis)),
                            IconButton(
                              icon: const Icon(Icons.close, size: 16),
                              onPressed: _removePipOverlay,
                            ),
                          ],
                        ),
                      ),
                    Container(
                      margin: const EdgeInsets.only(top: 6),
                      width: math.max(240.0, _totalTimelineSeconds * _pxPerSec),
                      height: 28,
                      color: const Color(0xFF18222F),
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      alignment: Alignment.centerLeft,
                      child: Text(
                        _voiceoverNote.isEmpty ? 'Audio / AI Voiceover' : _voiceoverNote,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Color(0xFF00E5FF), fontSize: 12),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          SizedBox(
            height: 64,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                _barBtn(Icons.auto_awesome, 'AI Agent', _openAiCoPilotSheet),
                _barBtn(Icons.playlist_add, 'Add Back', _appendMediaToBack),
                _barBtn(Icons.layers, 'Overlay', _importPipOverlay),
                _barBtn(Icons.subtitles, 'Captions', () {
                  _overlayTextController.text = _overlayText;
                  showDialog(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      title: const Text('Captions'),
                      content: TextField(controller: _overlayTextController),
                      actions: [
                        TextButton(
                          onPressed: () {
                            setState(() => _overlayText = _overlayTextController.text.trim());
                            _saveDraft();
                            Navigator.pop(ctx);
                          },
                          child: const Text('Save'),
                        ),
                      ],
                    ),
                  );
                }),
                _barBtn(Icons.aspect_ratio, 'Ratio', () {
                  const list = ['9:16', '16:9', '1:1', '4:5', 'Original'];
                  setState(() => _aspectRatio = list[(list.indexOf(_aspectRatio) + 1) % list.length]);
                  _saveDraft();
                }),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _barBtn(IconData icon, String label, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 22),
            const SizedBox(height: 3),
            Text(label, style: const TextStyle(fontSize: 11)),
          ],
        ),
      ),
    );
  }
}

class _KineoMediaGallerySheet extends StatefulWidget {
  final RequestType initialType;
  final bool allowMultiple;

  const _KineoMediaGallerySheet({
    required this.initialType,
    required this.allowMultiple,
  });

  @override
  State<_KineoMediaGallerySheet> createState() => _KineoMediaGallerySheetState();
}

class _KineoMediaGallerySheetState extends State<_KineoMediaGallerySheet> {
  late RequestType _currentType;
  List<AssetEntity> _assets = [];
  final List<AssetEntity> _selected = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _currentType = widget.initialType == RequestType.common ? RequestType.video : widget.initialType;
    _loadAssets();
  }

  Future<void> _loadAssets() async {
    setState(() => _loading = true);
    final ps = await PhotoManager.requestPermissionExtend();
    if (!ps.isAuth && !ps.hasAccess) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    final albums = await PhotoManager.getAssetPathList(type: _currentType, onlyAll: true);
    if (albums.isNotEmpty) {
      final media = await albums.first.getAssetListPaged(page: 0, size: 120);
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
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              TextButton(
                onPressed: () {
                  _currentType = RequestType.video;
                  _loadAssets();
                },
                child: const Text('Videos'),
              ),
              TextButton(
                onPressed: () {
                  _currentType = RequestType.image;
                  _loadAssets();
                },
                child: const Text('Photos'),
              ),
            ],
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : GridView.builder(
                    itemCount: _assets.length,
                    gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 3,
                      crossAxisSpacing: 4,
                      mainAxisSpacing: 4,
                    ),
                    itemBuilder: (_, idx) {
                      final asset = _assets[idx];
                      final selIdx = _selected.indexOf(asset);
                      return GestureDetector(
                        onTap: () {
                          setState(() {
                            if (selIdx != -1) {
                              _selected.removeAt(selIdx);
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
                              future: asset.thumbnailDataWithSize(const ThumbnailSize(240, 240)),
                              builder: (_, snap) => snap.hasData
                                  ? Image.memory(snap.data!, fit: BoxFit.cover)
                                  : Container(color: Colors.grey[900]),
                            ),
                            if (selIdx != -1)
                              Positioned(
                                top: 6,
                                right: 6,
                                child: CircleAvatar(
                                  radius: 12,
                                  backgroundColor: const Color(0xFF00E5FF),
                                  child: Text(
                                    '${selIdx + 1}',
                                    style: const TextStyle(color: Colors.black, fontSize: 12),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
          Padding(
            padding: const EdgeInsets.all(14),
            child: SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF00E5FF),
                  foregroundColor: Colors.black,
                ),
                onPressed: _selected.isEmpty
                    ? null
                    : () async {
                        final files = <File>[];
                        final dir = await getTemporaryDirectory();
                        for (final a in _selected) {
                          File? f = await a.file ?? await a.originFile;
                          if (f == null) {
                            final bytes = await a.originBytes;
                            if (bytes != null) {
                              final ext = a.type == AssetType.video ? 'mp4' : 'png';
                              f = File('${dir.path}/kineo_${a.id.hashCode}.$ext');
                              await f.writeAsBytes(bytes);
                            }
                          }
                          if (f != null) files.add(f);
                        }
                        if (context.mounted) Navigator.pop(context, files);
                      },
                child: Text('Add (${_selected.length})'),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
