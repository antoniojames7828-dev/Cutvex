import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:gal/gal.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:video_player/video_player.dart';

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
  KeyframePoint({required this.timeSec, this.scale = 1.0, this.offsetX = 0, this.offsetY = 0});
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
  String maskShape; // None | Circle | Rectangle | Split
  bool bgRemoved;
  double brightness;
  double contrast;
  List<KeyframePoint> keyframes;

  EditorClip({
    required this.id,
    required this.title,
    required this.sourcePath,
    required this.isLocal,
    this.duration = 5.0,
    this.speed = 1.0,
    this.filter = 'None',
    this.transitionOut = 'none',
    this.maskShape = 'None',
    this.bgRemoved = false,
    this.brightness = 0.0,
    this.contrast = 1.0,
    List<KeyframePoint>? keyframes,
  }) : keyframes = keyframes ?? [];

  Map<String, dynamic> toBackendJson(double start) => {
        'id': id,
        'type': 'ai_video',
        'prompt': title,
        'asset_url': sourcePath,
        'start': start,
        'duration': duration,
        'filter': filter,
        'remove_bg': bgRemoved,
        'transition_out': {'type': transitionOut, 'duration': 0.3},
      };
}

class CutVexStudioScreen extends StatefulWidget {
  const CutVexStudioScreen({super.key});

  @override
  State<CutVexStudioScreen> createState() => _CutVexStudioScreenState();
}

class _CutVexStudioScreenState extends State<CutVexStudioScreen> {
    final String apiBaseUrl = 'https://cutvex.onrender.com/api/v1';
  final ImagePicker _picker = ImagePicker();
  final TextEditingController _aiPromptController = TextEditingController();
  final TextEditingController _overlayTextController = TextEditingController();
  VideoPlayerController? _videoController;
  final List<EditorClip> _clips = [];
  final List<List<EditorClip>> _undoStack = [];
  final List<List<EditorClip>> _redoStack = [];

  int _selectedClipIndex = 0;
  String _aspectRatio = '9:16';
  String _exportResolution = '1080p';
  int _exportFps = 30;

  String _overlayText = '';
  String? _pipOverlayPath;
  String _voiceoverText = '';
  String _voiceoverUrl = '';
  bool _isBusy = false;

  void _saveUndoSnapshot() {
    _undoStack.add(_clips
        .map((c) => EditorClip(
              id: c.id,
              title: c.title,
              sourcePath: c.sourcePath,
              isLocal: c.isLocal,
              duration: c.duration,
              speed: c.speed,
              filter: c.filter,
              transitionOut: c.transitionOut,
              maskShape: c.maskShape,
              bgRemoved: c.bgRemoved,
              brightness: c.brightness,
              contrast: c.contrast,
            ))
        .toList());
    _redoStack.clear();
  }

  void _undo() {
    if (_undoStack.isEmpty) return;
    setState(() {
      _redoStack.add(List.from(_clips));
      _clips
        ..clear()
        ..addAll(_undoStack.removeLast());
      _selectedClipIndex = _clips.isEmpty ? 0 : _selectedClipIndex.clamp(0, _clips.length - 1);
    });
    if (_clips.isNotEmpty) _loadClipPreview(_selectedClipIndex);
  }

  void _redo() {
    if (_redoStack.isEmpty) return;
    setState(() {
      _undoStack.add(List.from(_clips));
      _clips
        ..clear()
        ..addAll(_redoStack.removeLast());
      _selectedClipIndex = _clips.isEmpty ? 0 : _selectedClipIndex.clamp(0, _clips.length - 1);
    });
    if (_clips.isNotEmpty) _loadClipPreview(_selectedClipIndex);
  }

  ColorFilter _buildColorFilter(EditorClip? clip) {
    if (clip == null) return const ColorFilter.mode(Colors.transparent, BlendMode.dst);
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

  Future<void> _importVideoFromPhone() async {
    final XFile? picked = await _picker.pickVideo(source: ImageSource.gallery);
    if (picked == null) return;
    _saveUndoSnapshot();

    final newClip = EditorClip(
      id: 'local_${DateTime.now().millisecondsSinceEpoch}',
      title: picked.name,
      sourcePath: picked.path,
      isLocal: true,
      duration: 5.0,
    );

    setState(() {
      _clips.add(newClip);
      _selectedClipIndex = _clips.length - 1;
    });
    await _loadClipPreview(_selectedClipIndex);
  }

  Future<void> _importPipOverlay() async {
    final XFile? picked = await _picker.pickImage(source: ImageSource.gallery);
    if (picked == null) return;
    setState(() => _pipOverlayPath = picked.path);
    _showSnack('Overlay layer added!');
  }

  Future<void> _loadClipPreview(int index) async {
    if (_clips.isEmpty || index >= _clips.length) return;
    final clip = _clips[index];

    await _videoController?.dispose();
    final controller = clip.isLocal
        ? VideoPlayerController.file(File(clip.sourcePath))
        : VideoPlayerController.networkUrl(Uri.parse(clip.sourcePath));

    await controller.initialize();
    await controller.setPlaybackSpeed(clip.speed);
    controller.setLooping(true);
    controller.play();

    setState(() {
      _selectedClipIndex = index;
      _videoController = controller;
    });
  }

  void _splitSelectedClip() {
    if (_clips.isEmpty) return;
    final current = _clips[_selectedClipIndex];
    if (current.duration < 2.0) return;
    _saveUndoSnapshot();

    final half = double.parse((current.duration / 2).toStringAsFixed(1));
    setState(() {
      current.duration = half;
      _clips.insert(
        _selectedClipIndex + 1,
        EditorClip(
          id: '${current.id}_2',
          title: '${current.title} (2)',
          sourcePath: current.sourcePath,
          isLocal: current.isLocal,
          duration: half,
          speed: current.speed,
          filter: current.filter,
          maskShape: current.maskShape,
        ),
      );
    });
  }

  void _addKeyframeAtCurrentTime() {
    if (_clips.isEmpty) return;
    final clip = _clips[_selectedClipIndex];
    final posSec = (_videoController?.value.position.inMilliseconds ?? 0) / 1000.0;
    setState(() {
      clip.keyframes.add(KeyframePoint(timeSec: posSec, scale: 1.15));
    });
    _showSnack('Keyframe ◆ added at ${posSec.toStringAsFixed(1)}s');
  }

  void _toggleBackgroundRemover() {
    if (_clips.isEmpty) return;
    _saveUndoSnapshot();
    setState(() {
      _clips[_selectedClipIndex].bgRemoved = !_clips[_selectedClipIndex].bgRemoved;
    });
    _showSnack(_clips[_selectedClipIndex].bgRemoved
        ? 'AI Background Cutout enabled for Clip ${_selectedClipIndex + 1}'
        : 'Background restored');
  }

  // Visual Transition Sheet matching CapCut Screenshot #2
  void _openTransitionSheet(int clipIndex) {
    final transitions = [
      {'id': 'none', 'name': 'None', 'icon': Icons.block},
      {'id': 'mix', 'name': 'Mix', 'icon': Icons.blur_on},
      {'id': 'black_fade', 'name': 'Black Fade', 'icon': Icons.brightness_2},
      {'id': 'slow_fade', 'name': 'Slow Fade', 'icon': Icons.gradient},
      {'id': 'slide_zoom', 'name': 'Slide Zoom', 'icon': Icons.zoom_in_map},
      {'id': 'whip_pan', 'name': 'Whip Pan', 'icon': Icons.swipe},
      {'id': 'crossfade', 'name': 'Cross Fade', 'icon': Icons.compare},
      {'id': 'glitch', 'name': 'Glitch', 'icon': Icons.flash_on},
    ];

    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF14141B),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text('Transitions • Trending', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
                IconButton(icon: const Icon(Icons.check, color: Color(0xFF00E5FF)), onPressed: () => Navigator.pop(ctx)),
              ],
            ),
            const SizedBox(height: 10),
            GridView.builder(
              shrinkWrap: true,
              itemCount: transitions.length,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 4,
                mainAxisSpacing: 10,
                crossAxisSpacing: 10,
                childAspectRatio: 0.85,
              ),
              itemBuilder: (_, i) {
                final item = transitions[i];
                final isSelected = _clips[clipIndex].transitionOut == item['id'];
                return GestureDetector(
                  onTap: () {
                    _saveUndoSnapshot();
                    setState(() => _clips[clipIndex].transitionOut = item['id'] as String);
                    Navigator.pop(ctx);
                  },
                  child: Column(
                    children: [
                      Expanded(
                        child: Container(
                          width: double.infinity,
                          decoration: BoxDecoration(
                            color: const Color(0xFF232330),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: isSelected ? const Color(0xFF00E5FF) : Colors.white12,
                              width: isSelected ? 2 : 1,
                            ),
                          ),
                          child: Icon(item['icon'] as IconData,
                              color: isSelected ? const Color(0xFF00E5FF) : Colors.white70),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(item['name'] as String,
                          style: const TextStyle(fontSize: 11), overflow: TextOverflow.ellipsis),
                    ],
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  // Visual Filters & Adjust Sheet
  void _openFiltersAndAdjustSheet() {
    if (_clips.isEmpty) return;
    final clip = _clips[_selectedClipIndex];
    final filters = [
      {'name': 'None', 'color': Colors.grey},
      {'name': 'Cinematic', 'color': Colors.tealAccent},
      {'name': 'Warm', 'color': Colors.orangeAccent},
      {'name': 'Vivid', 'color': Colors.pinkAccent},
      {'name': 'B&W', 'color': Colors.white54},
    ];

    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF14141B),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Filters', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
              const SizedBox(height: 10),
              SizedBox(
                height: 82,
                child: ListView.builder(
                  scrollDirection: Axis.horizontal,
                  itemCount: filters.length,
                  itemBuilder: (_, i) {
                    final f = filters[i];
                    final selected = clip.filter == f['name'];
                    return GestureDetector(
                      onTap: () {
                        setState(() => clip.filter = f['name'] as String);
                        setSheetState(() {});
                      },
                      child: Container(
                        width: 68,
                        margin: const EdgeInsets.only(right: 10),
                        decoration: BoxDecoration(
                          color: const Color(0xFF232330),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: selected ? const Color(0xFF00E5FF) : Colors.transparent, width: 2),
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            CircleAvatar(radius: 16, backgroundColor: f['color'] as Color),
                            const SizedBox(height: 6),
                            Text(f['name'] as String, style: const TextStyle(fontSize: 11)),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 14),
              const Text('Adjust', style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold)),
              Row(
                children: [
                  const SizedBox(width: 75, child: Text('Brightness', style: TextStyle(fontSize: 12))),
                  Expanded(
                    child: Slider(
                      value: clip.brightness,
                      min: -0.5,
                      max: 0.5,
                      onChanged: (v) {
                        setState(() => clip.brightness = v);
                        setSheetState(() {});
                      },
                    ),
                  ),
                ],
              ),
              Row(
                children: [
                  const SizedBox(width: 75, child: Text('Contrast', style: TextStyle(fontSize: 12))),
                  Expanded(
                    child: Slider(
                      value: clip.contrast,
                      min: 0.5,
                      max: 1.5,
                      onChanged: (v) {
                        setState(() => clip.contrast = v);
                        setSheetState(() {});
                      },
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

  // Mask Selector Sheet
  void _openMaskSheet() {
    if (_clips.isEmpty) return;
    final clip = _clips[_selectedClipIndex];
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF14141B),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceAround,
          children: ['None', 'Circle', 'Rectangle', 'Split'].map((shape) {
            final sel = clip.maskShape == shape;
            return ChoiceChip(
              label: Text(shape),
              selected: sel,
              onSelected: (_) {
                setState(() => clip.maskShape = shape);
                Navigator.pop(ctx);
              },
            );
          }).toList(),
        ),
      ),
    );
  }

  // NEW: Voice & Auto-Caption Style + Color Studio
  Color _captionColor = Colors.yellowAccent;
  String _captionStyle = 'bold_pop';
  double _captionFontSize = 22.0;

  void _openCaptionAndVoiceSheet() {
    final styles = [
      {'id': 'bold_pop', 'label': 'Bold Pop'},
      {'id': 'neon_highlight', 'label': 'Neon Glow'},
      {'id': 'clean_minimal', 'label': 'Clean Box'},
      {'id': 'karaoke_box', 'label': 'Karaoke'},
    ];
    final colors = [
      Colors.yellowAccent,
      Colors.white,
      const Color(0xFF00E5FF),
      Colors.greenAccent,
      Colors.pinkAccent,
      Colors.orangeAccent,
    ];

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF14141B),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => Padding(
          padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.of(ctx).viewInsets.bottom + 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Voice & Caption Studio', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
              const SizedBox(height: 10),
              TextField(
                controller: _overlayTextController,
                decoration: InputDecoration(
                  hintText: 'Edit voice caption text...',
                  filled: true,
                  fillColor: const Color(0xFF232330),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
                ),
                onChanged: (val) => setState(() => _overlayText = val),
              ),
              const SizedBox(height: 12),
              const Text('Caption Style', style: TextStyle(fontSize: 13, color: Colors.white70)),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                children: styles.map((s) {
                  final isSel = _captionStyle == s['id'];
                  return ChoiceChip(
                    label: Text(s['label']!),
                    selected: isSel,
                    selectedColor: const Color(0xFF00E5FF),
                    labelStyle: TextStyle(color: isSel ? Colors.black : Colors.white),
                    onSelected: (_) {
                      setState(() => _captionStyle = s['id']!);
                      setSheetState(() {});
                    },
                  );
                }).toList(),
              ),
              const SizedBox(height: 12),
              const Text('Caption Color', style: TextStyle(fontSize: 13, color: Colors.white70)),
              const SizedBox(height: 8),
              Row(
                children: colors.map((c) {
                  final isSel = _captionColor == c;
                  return GestureDetector(
                    onTap: () {
                      setState(() => _captionColor = c);
                      setSheetState(() {});
                    },
                    child: Container(
                      width: 32,
                      height: 32,
                      margin: const EdgeInsets.only(right: 10),
                      decoration: BoxDecoration(
                        color: c,
                        shape: BoxShape.circle,
                        border: Border.all(color: isSel ? Colors.white : Colors.transparent, width: 3),
                      ),
                    ),
                  );
                }).toList(),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  const Text('Size:', style: TextStyle(fontSize: 12)),
                  Expanded(
                    child: Slider(
                      value: _captionFontSize,
                      min: 14,
                      max: 36,
                      onChanged: (v) {
                        setState(() => _captionFontSize = v);
                        setSheetState(() {});
                      },
                    ),
                  ),
                  Text('${_captionFontSize.toInt()}px', style: const TextStyle(fontSize: 12)),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _openExportResolutionSheet() {
    if (_clips.isEmpty || _isBusy) return;
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF14141B),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Export Quality', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
              const SizedBox(height: 14),
              const Text('Resolution', style: TextStyle(fontSize: 13, color: Colors.white70)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 10,
                children: ['720p', '1080p', '2k', '4k'].map((res) {
                  return ChoiceChip(
                    label: Text(res.toUpperCase()),
                    selected: _exportResolution == res,
                    selectedColor: const Color(0xFF00E5FF),
                    labelStyle: TextStyle(
                      color: _exportResolution == res ? Colors.black : Colors.white,
                      fontWeight: FontWeight.bold,
                    ),
                    onSelected: (_) {
                      setState(() => _exportResolution = res);
                      setSheetState(() {});
                    },
                  );
                }).toList(),
              ),
              const SizedBox(height: 14),
              const Text('Frame Rate', style: TextStyle(fontSize: 13, color: Colors.white70)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 10,
                children: [30, 60].map((fps) {
                  return ChoiceChip(
                    label: Text('${fps}fps'),
                    selected: _exportFps == fps,
                    onSelected: (_) {
                      setState(() => _exportFps = fps);
                      setSheetState(() {});
                    },
                  );
                }).toList(),
              ),
              const SizedBox(height: 18),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: () {
                    Navigator.pop(ctx);
                    _runExport();
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF00E5FF),
                    foregroundColor: Colors.black,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                  child: Text(
                    'Export ${_exportResolution.toUpperCase()} • ${_exportFps}fps',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _runExport() async {
    if (_clips.every((c) => c.isLocal)) {
      await Gal.putVideo(_clips.first.sourcePath);
      _showSnack('Saved ${_exportResolution.toUpperCase()} video to Gallery!');
      return;
    }

    setState(() => _isBusy = true);
    try {
      double cursor = 0.0;
      final videoJson = _clips.where((c) => !c.isLocal).map((c) {
        final j = c.toBackendJson(cursor);
        cursor += c.duration;
        return j;
      }).toList();

      final payload = {
        'project_id': 'cvx_${DateTime.now().millisecondsSinceEpoch}',
        'version': 1,
        'title': 'CutVex Export',
        'aspect_ratio': _aspectRatio,
        'resolution': _exportResolution,
        'fps': _exportFps,
        'video_tracks': videoJson,
        'audio_tracks': _voiceoverUrl.isNotEmpty
            ? [
                {
                  'id': 'vo_1',
                  'type': 'voiceover',
                  'text': _voiceoverText,
                  'asset_url': _voiceoverUrl,
                  'start': 0.0,
                  'duration': cursor,
                  'volume': 1.0,
                }
              ]
            : [],
        'captions': _overlayText.isNotEmpty
            ? [
                {'word': _overlayText, 'start': 0.0, 'end': cursor, 'style': _captionStyle}
              ]
            : [],
      };

      final response = await http.post(
        Uri.parse('$apiBaseUrl/export'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode(payload),
      );

      if (response.statusCode == 200) {
        final dir = await getTemporaryDirectory();
        final outPath = '${dir.path}/cutvex_${_exportResolution}_${DateTime.now().millisecondsSinceEpoch}.mp4';
        await File(outPath).writeAsBytes(response.bodyBytes);
        await Gal.putVideo(outPath);
        _showSnack('Exported ${_exportResolution.toUpperCase()} & saved to Gallery!');
      } else {
        _showSnack('Export error (${response.statusCode})');
      }
    } catch (e) {
      _showSnack('Export failed: $e');
    } finally {
      setState(() => _isBusy = false);
    }
  }

  void _openAiCopilotSheet() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF14141B),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.of(ctx).viewInsets.bottom + 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Icon(Icons.auto_awesome, color: Color(0xFF00E5FF)),
                SizedBox(width: 8),
                Text('CutVex AI Co-Pilot', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
              ],
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _aiPromptController,
              autofocus: true,
              decoration: InputDecoration(
                hintText: 'Ask AI to generate scenes, B-roll, or ad voiceover...',
                filled: true,
                fillColor: const Color(0xFF232330),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: () {
                  Navigator.pop(ctx);
                  _runAiAssistant();
                },
                icon: const Icon(Icons.bolt),
                label: const Text('Generate & Add to Timeline'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF00E5FF),
                  foregroundColor: Colors.black,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _runAiAssistant() async {
    final prompt = _aiPromptController.text.trim();
    if (prompt.isEmpty) return;
    _aiPromptController.clear();
    _saveUndoSnapshot();

    setState(() => _isBusy = true);
    try {
      final response = await http.post(
        Uri.parse('$apiBaseUrl/generate'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'prompt': prompt, 'aspect_ratio': _aspectRatio, 'duration_seconds': 15}),
      );

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        final aiClips = (data['video_tracks'] as List).map((c) {
          return EditorClip(
            id: c['id'],
            title: c['prompt'],
            sourcePath: c['asset_url'],
            isLocal: false,
            duration: (c['duration'] as num).toDouble(),
            transitionOut: c['transition_out']?['type'] ?? 'crossfade',
          );
        }).toList();

        final audioList = data['audio_tracks'] as List;
        setState(() {
          _clips.addAll(aiClips);
          if (audioList.isNotEmpty) {
            _voiceoverText = audioList[0]['text'] ?? '';
            _voiceoverUrl = audioList[0]['asset_url'] ?? '';
            _overlayText = _voiceoverText;
            _overlayTextController.text = _voiceoverText;
          }
          _selectedClipIndex = 0;
        });
        await _loadClipPreview(0);
      } else {
        _showSnack('AI server error (${response.statusCode})');
      }
    } catch (e) {
      _showSnack('Waking up AI server... tap send again in 30s.');
    } finally {
      setState(() => _isBusy = false);    }
  }

  void _showSnack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Widget _applyMaskWidget(Widget child, String maskShape) {
    switch (maskShape) {
      case 'Circle':
        return ClipOval(child: child);
      case 'Rectangle':
        return ClipRRect(borderRadius: BorderRadius.circular(32), child: child);
      case 'Split':
        return ClipRect(child: Align(alignment: Alignment.center, heightFactor: 0.55, child: child));
      default:
        return child;
    }
  }

  @override
  void dispose() {
    _videoController?.dispose();
    _aiPromptController.dispose();
    _overlayTextController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final currentClip = _clips.isNotEmpty ? _clips[_selectedClipIndex] : null;
    final totalDuration = _clips.fold<double>(0.0, (sum, c) => sum + c.duration);

    return Scaffold(
      appBar: AppBar(
        backgroundColor: const Color(0xFF0A0A0E),
        title: const Text('CutVex', style: TextStyle(fontWeight: FontWeight.bold)),
        actions: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            margin: const EdgeInsets.symmetric(vertical: 10),
            decoration: BoxDecoration(color: const Color(0xFF1E1E28), borderRadius: BorderRadius.circular(8)),
            child: DropdownButton<String>(
              value: _exportResolution,
              isDense: true,
              underline: const SizedBox(),
              dropdownColor: const Color(0xFF1E1E28),
              items: ['720p', '1080p', '2k', '4k']
                  .map((r) => DropdownMenuItem(value: r, child: Text(r.toUpperCase(), style: const TextStyle(fontSize: 12))))
                  .toList(),
              onChanged: (v) => setState(() => _exportResolution = v ?? '1080p'),
            ),
          ),
          const SizedBox(width: 8),
          Padding(
            padding: const EdgeInsets.only(right: 10, top: 8, bottom: 8),
            child: ElevatedButton(
              onPressed: _clips.isEmpty || _isBusy ? null : _openExportResolutionSheet,
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF00E5FF),
                foregroundColor: Colors.black,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
              ),
              child: _isBusy
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Text('Export', style: TextStyle(fontWeight: FontWeight.bold)),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            flex: 5,
            child: Container(
              width: double.infinity,
              margin: const EdgeInsets.symmetric(horizontal: 12),
              decoration: BoxDecoration(color: Colors.black, borderRadius: BorderRadius.circular(12)),
              child: _videoController != null && _videoController!.value.isInitialized
                  ? Stack(
                      alignment: Alignment.center,
                      children: [
                        _applyMaskWidget(
                          ColorFiltered(
                            colorFilter: _buildColorFilter(currentClip),
                            child: AspectRatio(
                              aspectRatio: _videoController!.value.aspectRatio,
                              child: VideoPlayer(_videoController!),
                            ),
                          ),
                          currentClip?.maskShape ?? 'None',
                        ),
                        if (_pipOverlayPath != null)
                          Positioned(
                            top: 16,
                            right: 16,
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(8),
                              child: Image.file(File(_pipOverlayPath!), width: 85, height: 85, fit: BoxFit.cover),
                            ),
                          ),
                        if (_overlayText.isNotEmpty)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                            decoration: BoxDecoration(
                              color: _captionStyle == 'clean_minimal' ? Colors.black87 : Colors.black45,
                              borderRadius: BorderRadius.circular(8),
                              border: _captionStyle == 'neon_highlight'
                                  ? Border.all(color: _captionColor, width: 1.5)
                                  : null,
                            ),
                            child: Text(
                              _overlayText,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: _captionFontSize,
                                fontWeight: FontWeight.bold,
                                color: _captionColor,
                                shadows: _captionStyle == 'neon_highlight'
                                    ? [Shadow(color: _captionColor, blurRadius: 12)]
                                    : null,
                              ),
                            ),
                          ),
                      ],
                    )
                  : Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        ElevatedButton.icon(
                          onPressed: _importVideoFromPhone,
                          icon: const Icon(Icons.add_photo_alternate),
                          label: const Text('New Project (Import Video)'),
                          style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF232330), foregroundColor: Colors.white),
                        ),
                        const SizedBox(height: 10),
                        OutlinedButton.icon(
                          onPressed: _openAiCopilotSheet,
                          icon: const Icon(Icons.auto_awesome, color: Color(0xFF00E5FF)),
                          label: const Text('Create with AI Co-Pilot', style: TextStyle(color: Color(0xFF00E5FF))),
                        ),
                      ],
                    ),
            ),
          ),
          Container(
            height: 42,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('00:00 / 00:${totalDuration.toInt().toString().padLeft(2, '0')}',
                    style: const TextStyle(fontSize: 12, color: Colors.white70)),
                IconButton(
                  icon: Icon(_videoController?.value.isPlaying == true ? Icons.pause : Icons.play_arrow, size: 28),
                  onPressed: () {
                    if (_videoController == null) return;
                    setState(() {
                      _videoController!.value.isPlaying ? _videoController!.pause() : _videoController!.play();
                    });
                  },
                ),
                Row(
                  children: [
                    IconButton(
                      icon: const Icon(Icons.diamond_outlined, size: 20, color: Color(0xFF00E5FF)),
                      tooltip: 'Add Keyframe',
                      onPressed: _addKeyframeAtCurrentTime,
                    ),
                    IconButton(icon: const Icon(Icons.undo, size: 20), onPressed: _undoStack.isEmpty ? null : _undo),
                    IconButton(icon: const Icon(Icons.redo, size: 20), onPressed: _redoStack.isEmpty ? null : _redo),
                  ],
                ),
              ],
            ),
          ),
          Container(
            height: 135,
            color: const Color(0xFF121218),
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Stack(
              alignment: Alignment.center,
              children: [
                Column(
                  children: [
                    SizedBox(
                      height: 56,
                      child: ListView(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        children: [
                          for (int i = 0; i < _clips.length; i++) ...[
                            GestureDetector(
                              onTap: () => _loadClipPreview(i),
                              child: Container(
                                width: 110,
                                padding: const EdgeInsets.all(6),
                                decoration: BoxDecoration(
                                  color: i == _selectedClipIndex ? const Color(0xFF3A2E6E) : const Color(0xFF232330),
                                  border: Border.all(
                                    color: i == _selectedClipIndex ? Colors.white : Colors.white24,
                                    width: i == _selectedClipIndex ? 2 : 1,
                                  ),
                                  borderRadius: BorderRadius.horizontal(
                                    left: i == 0 ? const Radius.circular(8) : Radius.zero,
                                    right: i == _clips.length - 1 ? const Radius.circular(8) : Radius.zero,
                                  ),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [                                    Text('${_clips[i].duration}s • ${_clips[i].speed}x',
                                        style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold)),
                                    Text(_clips[i].title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(fontSize: 10, color: Colors.white70)),
                                  ],
                                ),
                              ),
                            ),
                            if (i < _clips.length - 1)
                              GestureDetector(
                                onTap: () => _openTransitionSheet(i),
                                child: Container(
                                  width: 24,
                                  height: 24,
                                  margin: const EdgeInsets.symmetric(horizontal: 2),
                                  decoration: BoxDecoration(
                                    color: _clips[i].transitionOut != 'none' ? const Color(0xFF00E5FF) : Colors.white,
                                    borderRadius: BorderRadius.circular(5),
                                  ),
                                  child: const Icon(Icons.vertical_align_center, size: 15, color: Colors.black),
                                ),
                              ),
                          ],
                          const SizedBox(width: 8),
                          GestureDetector(
                            onTap: _importVideoFromPhone,
                            child: Container(
                              width: 44,
                              height: 44,
                              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(8)),
                              child: const Icon(Icons.add, color: Colors.black),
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
                              onTap: _openCaptionAndVoiceSheet,
                              child: Container(
                                height: 26,
                                padding: const EdgeInsets.symmetric(horizontal: 8),
                                decoration: BoxDecoration(color: const Color(0xFF282018), borderRadius: BorderRadius.circular(6)),
                                alignment: Alignment.centerLeft,
                                child: Text(
                                  _overlayText.isNotEmpty ? 'CC $_overlayText' : 'CC Tap to style Voice Captions',
                                  style: TextStyle(fontSize: 10, color: _captionColor),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Container(
                              height: 26,
                              padding: const EdgeInsets.symmetric(horizontal: 8),
                              decoration: BoxDecoration(color: const Color(0xFF162834), borderRadius: BorderRadius.circular(6)),
                              alignment: Alignment.centerLeft,
                              child: Text(
                                _voiceoverText.isNotEmpty ? '🎵 $_voiceoverText' : '🎵 Audio Track',
                                style: const TextStyle(fontSize: 10, color: Color(0xFF00E5FF)),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                IgnorePointer(
                  child: Container(width: 2, height: 125, color: Colors.white),
                ),
              ],
            ),
          ),
          Container(
            height: 64,
            color: const Color(0xFF0A0A0E),
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              children: [
                _bottomTool(Icons.auto_awesome, 'AI Agent', _openAiCopilotSheet, accent: true),
                _bottomTool(Icons.call_split, 'Split', _splitSelectedClip),
                _bottomTool(Icons.layers, 'Overlay', _importPipOverlay),
                _bottomTool(Icons.closed_caption, 'Captions', _openCaptionAndVoiceSheet),
                _bottomTool(Icons.filter_vintage, 'Filters', _openFiltersAndAdjustSheet),
                _bottomTool(Icons.vignette, 'Mask', _openMaskSheet),
                _bottomTool(Icons.person_remove_alt_1, 'Remove BG', _toggleBackgroundRemover),
                _bottomTool(Icons.speed, 'Speed 1.5x', () async {
                  if (currentClip == null) return;
                  final nextSpeed = currentClip.speed == 1.0 ? 1.5 : (currentClip.speed == 1.5 ? 0.5 : 1.0);
                  setState(() => currentClip.speed = nextSpeed);
                  await _videoController?.setPlaybackSpeed(nextSpeed);
                  _showSnack('Speed set to ${nextSpeed}x');
                }),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _bottomTool(IconData icon, String label, VoidCallback onTap, {bool accent = false}) {
    final color = accent ? const Color(0xFF00E5FF) : Colors.white;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 72,
        margin: const EdgeInsets.symmetric(horizontal: 2, vertical: 6),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: color, size: 22),
            const SizedBox(height: 4),
            Text(label, style: TextStyle(fontSize: 10, color: color, fontWeight: accent ? FontWeight.bold : FontWeight.normal)),
          ],
        ),
      ),
    );
  }
}


