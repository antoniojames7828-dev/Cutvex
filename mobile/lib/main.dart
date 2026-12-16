import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:gal/gal.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:video_player/video_player.dart';
import 'package:fc_native_video_thumbnail/fc_native_video_thumbnail.dart';
import 'package:fc_native_video_thumbnail/fc_native_video_thumbnail.dart';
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
  double scale;
  double offsetX;
  double offsetY;
  KeyframePoint({
    required this.timeSec,
    this.scale = 1.0,
    this.offsetX = 0,
    this.offsetY = 0,
  });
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
        keyframes: List<KeyframePoint>.from(keyframes),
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
  final String apiBaseUrl = 'https://onrender.com';
  final TextEditingController _aiPromptController = TextEditingController();
  final TextEditingController _overlayTextController = TextEditingController();
  final ScrollController _timelineScrollController = ScrollController();

  VideoPlayerController? _videoController;
  final List<EditorClip> _clips = [];
  final List<List<EditorClip>> _undoStack = [];
  final List<List<EditorClip>> _redoStack = [];

  int _selectedClipIndex = 0;
  final String _aspectRatio = '9:16';
  String _exportResolution = '1080p';
  int _exportFps = 30;

  String _overlayText = '';
  String? _pipOverlayPath;
  double _pipNormX = 0.72;
  double _pipNormY = 0.22;
  double _pipScale = 0.34;
  double _pipRotation = 0.0;
  double _basePipScale = 0.34;
  double _basePipRotation = 0.0;
  bool _pipSelected = true;

  String _voiceoverUrl = '';
  bool _isBusy = false;

  @override
  void dispose() {
    _videoController?.dispose();
    _aiPromptController.dispose();
    _overlayTextController.dispose();
    _timelineScrollController.dispose();
    super.dispose();
  }

  void _showSnack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        behavior: SnackBarBehavior.floating,
        backgroundColor: const Color(0xFF1E1E26),
      ),
    );
  }

  void _saveUndoSnapshot() {
    _undoStack.add(_clips.map((c) => c.clone()).toList());
    _redoStack.clear();
  }

  void _undo() {
    if (_undoStack.isEmpty) return;
    setState(() {
      _redoStack.add(_clips.map((c) => c.clone()).toList());
      _clips
        ..clear()
        ..addAll(_undoStack.removeLast());
      _selectedClipIndex =
          _clips.isEmpty ? 0 : _selectedClipIndex.clamp(0, _clips.length - 1);
    });
    if (_clips.isNotEmpty) _loadClipPreview(_selectedClipIndex);
  }

  void _redo() {
    if (_redoStack.isEmpty) return;
    setState(() {
      _undoStack.add(_clips.map((c) => c.clone()).toList());
      _clips
        ..clear()
        ..addAll(_redoStack.removeLast());
      _selectedClipIndex =
          _clips.isEmpty ? 0 : _selectedClipIndex.clamp(0, _clips.length - 1);
    });
    if (_clips.isNotEmpty) _loadClipPreview(_selectedClipIndex);
  }

  ColorFilter _buildColorFilter(EditorClip? clip) {
    if (clip == null) {
      return const ColorFilter.mode(Colors.transparent, BlendMode.dst);
    }
    switch (clip.filter) {
      case 'B&W':
        return const ColorFilter.matrix([
          0.33, 0.33, 0.33, 0, 0,
          0.33, 0.33, 0.33, 0, 0,
          0.33, 0.33, 0.33, 0, 0,
          0, 0, 0, 1, 0,
        ]);
      case 'Warm':
        return const ColorFilter.matrix([
          1.18, 0, 0, 0, 12,
          0, 1.05, 0, 0, 5,
          0, 0, 0.85, 0, 0,
          0, 0, 0, 1, 0,
        ]);
      case 'Cinematic':
        return const ColorFilter.matrix([
          0.95, 0.05, 0.05, 0, -5,
          0, 1.05, 0.05, 0, 0,
          0.05, 0.1, 1.18, 0, 10,
          0, 0, 0, 1, 0,
        ]);
      case 'Vivid':
        return const ColorFilter.matrix([
          1.25, 0, 0, 0, 0,
          0, 1.25, 0, 0, 0,
          0, 0, 1.25, 0, 0,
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
    if (!clip.isLocal) return;
    final frameCount = clip.duration.round().clamp(3, 10);
    clip.thumbnails = List<Uint8List?>.filled(frameCount, null);
    final plugin = FcNativeVideoThumbnail();

    for (int i = 0; i < frameCount; i++) {
      final timeSec = ((clip.duration / frameCount) * i).round();
      try {
        final bytes = await plugin.saveThumbnailToBytes(
          srcFile: clip.sourcePath,
                   width: 120,
          height: 120,
          quality: 60,
        );
        if (bytes != null && mounted) {

          setState(() => clip.thumbnails[i] = bytes);
        }
      } catch (_) {}
    }
  }

   bool _isUserScrollingTimeline = false;

  void _onVideoTick() {
    final vc = _videoController;
    if (vc == null || !vc.value.isInitialized || !mounted) return;

    final posSec = vc.value.position.inMilliseconds / 1000.0;
    final currentClip = _clips[_selectedClipIndex];

    if (vc.value.isPlaying && posSec >= currentClip.duration - 0.08) {
      if (_selectedClipIndex < _clips.length - 1) {
        _loadClipPreview(_selectedClipIndex + 1, autoPlay: true);
        return;
      } else {
        vc.pause();
        vc.seekTo(Duration.zero);
      }
    }

    if (!_isUserScrollingTimeline && _timelineScrollController.hasClients) {
      double prevSec = 0.0;
      for (int i = 0; i < _selectedClipIndex; i++) {
        prevSec += _clips[i].duration;
      }
      final targetOffset = (prevSec + posSec) * 52.0;
      _timelineScrollController.jumpTo(
        targetOffset.clamp(
            0.0, _timelineScrollController.position.maxScrollExtent),
      );
    }
    setState(() {});
  }

  Future<void> _loadClipPreview(int index, {bool autoPlay = false}) async {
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
    if (clip.thumbnails.isEmpty) {
      _generateFilmstrip(clip);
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
        initialType: RequestType.image,
        allowMultiple: false,
      ),
    );

    if (pickedFiles == null || pickedFiles.isEmpty) return;
    setState(() {
      _pipOverlayPath = pickedFiles.first.path;
      _pipNormX = 0.5;
      _pipNormY = 0.35;
      _pipScale = 0.38;
      _pipRotation = 0.0;
      _pipSelected = true;
    });    _showSnack('Overlay added! Drag or pinch on video to adjust.');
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
    final List<Map<String, dynamic>> presets = [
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
                            child:
                                Icon(item['icon'] as IconData, color: Colors.white),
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
              const Text('Export Quality',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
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
                    'Rendering zero-gap timeline with FFmpeg...',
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

      progressNotifier.value = 0.45;
      final res = await http.post(
        Uri.parse('$apiBaseUrl/render'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'resolution': _exportResolution,
          'fps': _exportFps,
          'aspect_ratio': _aspectRatio,
          'clips': timelineJson,
          'overlay_text': _overlayText,
          'voiceover_url': _voiceoverUrl,
          'pip_overlay': _pipOverlayPath == null
              ? null
              : {
                  'norm_x': _pipNormX,
                  'norm_y': _pipNormY,
                  'scale': _pipScale,
                  'rotation': _pipRotation,
                },
        }),
      );

      progressNotifier.value = 0.85;
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        final outputUrl = data['output_url'];
        if (outputUrl != null && outputUrl.toString().isNotEmpty) {
          final videoBytes = (await http.get(Uri.parse(outputUrl))).bodyBytes;
          final dir = await getTemporaryDirectory();
          final outFile = File(
              '${dir.path}/cutvex_${DateTime.now().millisecondsSinceEpoch}.mp4');
          await outFile.writeAsBytes(videoBytes);
          await Gal.putVideo(outFile.path);
        }
      } else if (_clips.first.isLocal) {
        await Gal.putVideo(_clips.first.sourcePath);
      }

      progressNotifier.value = 1.0;
      if (mounted) Navigator.pop(context);
      _showSnack('Saved ${_exportResolution.toUpperCase()} video to Gallery!');
    } catch (e) {
      if (mounted) Navigator.pop(context);
      _showSnack('Export error: $e');
    } finally {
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
                          Text(f,
                              style: TextStyle(
                                  fontSize: 12,
                                  color: active
                                      ? const Color(0xFF00E5FF)
                                      : Colors.white70)),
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
                max: 1.8,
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

  void _openCaptionsSheet() {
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
            20, 20, 20, MediaQuery.of(ctx).viewInsets.bottom + 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Voice & Text Captions',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
            const SizedBox(height: 12),
            TextField(
              controller: _overlayTextController,
              decoration: InputDecoration(
                hintText: 'Type caption or voiceover script...',
                filled: true,
                fillColor: const Color(0xFF24242C),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF00E5FF),
                  foregroundColor: Colors.black,
                ),
                onPressed: () {
                  setState(() {
                    _overlayText = _overlayTextController.text.trim();
                  });
                  Navigator.pop(ctx);
                },
                child: const Text('Apply Caption',
                    style: TextStyle(fontWeight: FontWeight.bold)),
              ),
            ),
          ],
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
            20, 20, 20, MediaQuery.of(ctx).viewInsets.bottom + 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Create with AI Co-Pilot',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
            const SizedBox(height: 12),
            TextField(
              controller: _aiPromptController,
              maxLines: 3,
              decoration: InputDecoration(
                hintText: 'Describe your video scene or ad concept...',
                filled: true,
                fillColor: const Color(0xFF24242C),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              height: 46,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF00E5FF),
                  foregroundColor: Colors.black,
                ),
                onPressed: _generateWithAiCoPilot,
                child: const Text('Generate Scene',
                    style: TextStyle(fontWeight: FontWeight.bold)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _formatTimer(Duration d) {
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final activeClip =
        _clips.isNotEmpty ? _clips[_selectedClipIndex] : null;
    final totalSec = _clips.fold<double>(0.0, (sum, c) => sum + c.duration);
    final currentPos = _videoController?.value.position ?? Duration.zero;

    return Scaffold(
      appBar: AppBar(
        backgroundColor: const Color(0xFF0A0A0E),
        elevation: 0,
        title: const Text('CutVex',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 19)),
        actions: [
          GestureDetector(
            onTap: _openExportModal,
            child: Container(
              margin: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
              padding: const EdgeInsets.symmetric(horizontal: 10),
              decoration: BoxDecoration(
                color: const Color(0xFF1C1C24),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: Colors.white12),
              ),
              child: Row(
                children: [
                  Text(_exportResolution.toUpperCase(),
                      style: const TextStyle(
                          fontSize: 12, fontWeight: FontWeight.bold)),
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
                  aspectRatio: 9 / 16,
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final canvasSize = constraints.biggest;
                      return Container(
                        decoration: BoxDecoration(
                          color: const Color(0xFF14141A),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            if (_videoController != null &&
                                _videoController!.value.isInitialized)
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
                            if (_pipOverlayPath != null)
                              Positioned(
                                left: (_pipNormX * canvasSize.width) -
                                    ((canvasSize.width * _pipScale) / 2),
                                top: (_pipNormY * canvasSize.height) -
                                    ((canvasSize.width * _pipScale) / 2),
                                child: GestureDetector(
                                  onTap: () =>
                                      setState(() => _pipSelected = true),
                                  onScaleStart: (_) {
                                    setState(() => _pipSelected = true);
                                    _basePipScale = _pipScale;
                                    _basePipRotation = _pipRotation;
                                  },
                                  onScaleUpdate: (details) {
                                    setState(() {
                                      _pipNormX = (_pipNormX +
                                              details.focalPointDelta.dx /
                                                  canvasSize.width)
                                          .clamp(0.05, 0.95);
                                      _pipNormY = (_pipNormY +
                                              details.focalPointDelta.dy /
                                                  canvasSize.height)
                                          .clamp(0.05, 0.95);
                                      _pipScale =
                                          (_basePipScale * details.scale)
                                              .clamp(0.15, 0.95);
                                      _pipRotation =
                                          _basePipRotation + details.rotation;
                                    });
                                  },
                                  child: Transform.rotate(
                                    angle: _pipRotation,
                                    child: Stack(
                                      clipBehavior: Clip.none,
                                      children: [
                                        Container(
                                          width: canvasSize.width * _pipScale,
                                          decoration: BoxDecoration(
                                            borderRadius:
                                                BorderRadius.circular(8),
                                            border: _pipSelected
                                                ? Border.all(
                                                    color:
                                                        const Color(0xFF00E5FF),
                                                    width: 2)
                                                : null,
                                          ),
                                          clipBehavior: Clip.antiAlias,
                                          child: Image.file(
                                            File(_pipOverlayPath!),
                                            fit: BoxFit.contain,
                                          ),
                                        ),
                                        if (_pipSelected)
                                          Positioned(
                                            top: -10,
                                            left: -10,
                                            child: GestureDetector(
                                              onTap: () => setState(
                                                  () => _pipOverlayPath = null),
                                              child: Container(
                                                padding:
                                                    const EdgeInsets.all(4),
                                                decoration: const BoxDecoration(
                                                  color: Colors.redAccent,
                                                  shape: BoxShape.circle,
                                                ),
                                                child: const Icon(Icons.close,
                                                    size: 14,
                                                    color: Colors.white),
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                ),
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
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  '${_formatTimer(currentPos)} / ${_formatTimer(Duration(milliseconds: (totalSec * 1000).toInt()))}',
                  style: const TextStyle(color: Colors.white70, fontSize: 12),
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
                      _videoController!.value.isPlaying
                          ? _videoController!.pause()
                          : _videoController!.play();
                    });
                  },
                ),
                Row(
                  children: [
                    IconButton(
                      icon: Icon(Icons.undo,
                          color: _undoStack.isNotEmpty
                              ? Colors.white
                              : Colors.white24),
                      onPressed: _undo,
                    ),
                    IconButton(
                      icon: Icon(Icons.redo,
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
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Column(
              children: [
                SizedBox(
                  height: 68,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      ListView.builder(
                        controller: _timelineScrollController,
                        scrollDirection: Axis.horizontal,
                        padding: EdgeInsets.symmetric(
                            horizontal: MediaQuery.of(context).size.width / 2),
                        itemCount: _clips.length + 1,
                        itemBuilder: (context, index) {
                          if (index == _clips.length) {
                            return Padding(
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
                                  child: const Icon(Icons.add,
                                      color: Colors.white),
                                ),
                              ),
                            );
                          }

                          final clip = _clips[index];
                          final isSelected = index == _selectedClipIndex;
                          final clipWidth =
                              (clip.duration * 52.0).clamp(56.0, 1800.0);

                                                    return Stack(
                            clipBehavior: Clip.none,
                            alignment: Alignment.centerRight,
                            children: [
                              GestureDetector(
                                onTap: () => _loadClipPreview(index),
                                child: Container(
                                  width: clipWidth,
                                  height: 54,
                                  clipBehavior: Clip.antiAlias,
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF1F1F28),
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(
                                      color: isSelected
                                          ? const Color(0xFF00E5FF)
                                          : Colors.white24,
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
                                                  ? Image.memory(b,
                                                      fit: BoxFit.cover,
                                                      height: 54)
                                                  : Container(
                                                      color: Colors.grey[850]),
                                            );
                                          }).toList(),
                                        ),
                                      Positioned(
                                        top: 3,
                                        left: 5,
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 5, vertical: 1),
                                          decoration: BoxDecoration(
                                            color: Colors.black54,
                                            borderRadius:
                                                BorderRadius.circular(4),
                                          ),
                                          child: Text(
                                            '${clip.duration.toStringAsFixed(1)}s',
                                            style: const TextStyle(
                                                fontSize: 10,
                                                color: Colors.white),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              if (index < _clips.length - 1)
                                Positioned(
                                  right: -12,
                                  child: GestureDetector(
                                    onTap: () => _openTransitionSheet(index),
                                    child: Container(
                                      width: 24,
                                      height: 24,
                                      decoration: BoxDecoration(
                                        color: clip.transitionOut != 'none'
                                            ? const Color(0xFF00E5FF)
                                            : Colors.white,
                                        borderRadius: BorderRadius.circular(6),
                                        boxShadow: const [
                                          BoxShadow(
                                              color: Colors.black54,
                                              blurRadius: 4)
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
                             ],
                          );
                        },
                      ),
                      IgnorePointer(


                        child: Container(
                          width: 2.5,
                          height: 66,
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    children: [
                      Expanded(
                        child: GestureDetector(
                          onTap: _openCaptionsSheet,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 7),
                            decoration: BoxDecoration(
                              color: const Color(0xFF2B2214),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                  color: Colors.amber.withOpacity(0.4)),
                            ),
                            child: Text(
                              _overlayText.isEmpty
                                  ? 'CC Tap to style Voice Captions'
                                  : _overlayText,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  color: Colors.amber, fontSize: 11),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 7),
                          decoration: BoxDecoration(
                            color: const Color(0xFF132232),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                                color:
                                    const Color(0xFF00E5FF).withOpacity(0.35)),
                          ),
                          child: const Text(
                            '🎵 Audio Track',
                            maxLines: 1,
                            style: TextStyle(
                                color: Color(0xFF00E5FF), fontSize: 11),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Container(
            height: 68,
            color: const Color(0xFF0A0A0E),
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              children: [
                _toolButton(Icons.auto_awesome, 'AI Agent', _openAiCoPilotSheet,
                    highlight: true),
                _toolButton(Icons.content_cut, 'Split', _splitSelectedClip),
                _toolButton(Icons.layers, 'Overlay', _importPipOverlay),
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

  Widget _toolButton(IconData icon, String label, VoidCallback onTap,
      {bool highlight = false}) {
    return GestureDetector(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14),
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
}class _CapCutMediaGallerySheet extends StatefulWidget {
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
    _currentType = widget.initialType;
    _loadAssets();
  }

  Future<void> _loadAssets() async {
    setState(() => _loading = true);
    final ps = await PhotoManager.requestPermissionExtend();
    if (!ps.isAuth && !ps.hasAccess) {
      setState(() => _loading = false);
      return;
    }
    final albums = await PhotoManager.getAssetPathList(
      type: _currentType,
      onlyAll: true,
    );
    if (albums.isNotEmpty) {
      final media = await albums.first.getAssetListPaged(page: 0, size: 90);
      setState(() {
        _assets = media;
        _loading = false;
      });
    } else {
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
                                final ext = a.type == AssetType.video ? 'mp4' : 'png';
                                f = File('${dir.path}/media_${a.id.hashCode}.$ext');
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
          _currentType = type;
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

                                     
