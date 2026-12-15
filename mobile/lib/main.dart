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
      title: 'CutVex Editor',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark().copyWith(
        scaffoldBackgroundColor: const Color(0xFF0B0B0F),
        colorScheme: const ColorScheme.dark(
          primary: Color(0xFF00E5FF),
          secondary: Color(0xFF7C4DFF),
        ),
      ),
      home: const CutVexStudioScreen(),
    );
  }
}

class EditorClip {
  String id;
  String title;
  String sourcePath; // Local file path OR remote AI URL
  bool isLocal;
  double duration;
  double speed;
  String filter;
  String transition;

  EditorClip({
    required this.id,
    required this.title,
    required this.sourcePath,
    required this.isLocal,
    this.duration = 5.0,
    this.speed = 1.0,
    this.filter = 'Normal',
    this.transition = 'none',
  });

  Map<String, dynamic> toBackendJson(double start) => {
        'id': id,
        'type': 'ai_video',
        'prompt': title,
        'asset_url': sourcePath,
        'start': start,
        'duration': duration,
        'transition_out': {'type': transition, 'duration': 0.3},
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
  int _selectedClipIndex = 0;

  String _aspectRatio = '9:16';
  String _overlayText = '';
  String _voiceoverText = '';
  String _voiceoverUrl = '';
  bool _isBusy = false;
  String _activeToolTab = 'Edit'; // Edit | Text | Filter | Speed

  // Color matrix presets for CapCut-style live filters
  ColorFilter _getColorFilter(String filterName) {
    switch (filterName) {
      case 'B&W':
        return const ColorFilter.matrix([
          0.33, 0.33, 0.33, 0, 0,
          0.33, 0.33, 0.33, 0, 0,
          0.33, 0.33, 0.33, 0, 0,
          0, 0, 0, 1, 0,
        ]);
      case 'Warm':
        return const ColorFilter.matrix([
          1.15, 0, 0, 0, 10,
          0, 1.05, 0, 0, 5,
          0, 0, 0.85, 0, 0,
          0, 0, 0, 1, 0,
        ]);
      case 'Cinematic':
        return const ColorFilter.matrix([
          0.95, 0.05, 0.05, 0, -5,
          0, 1.05, 0.05, 0, 0,
          0.05, 0.1, 1.15, 0, 10,
          0, 0, 0, 1, 0,
        ]);
      default:
        return const ColorFilter.mode(Colors.transparent, BlendMode.dst);
    }
  }

  // 1. Manual Import from Phone Gallery (Works 100% Offline like CapCut)
  Future<void> _importVideoFromPhone() async {
    final XFile? picked = await _picker.pickVideo(source: ImageSource.gallery);
    if (picked == null) return;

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

  // 2. CapCut Manual Editing Actions
  void _splitSelectedClip() {
    if (_clips.isEmpty) return;
    final current = _clips[_selectedClipIndex];
    if (current.duration < 2.0) return;

    final half = double.parse((current.duration / 2).toStringAsFixed(1));
    setState(() {
      current.duration = half;
      _clips.insert(
        _selectedClipIndex + 1,
        EditorClip(
          id: '${current.id}_part2',
          title: '${current.title} (2)',
          sourcePath: current.sourcePath,
          isLocal: current.isLocal,
          duration: half,
          speed: current.speed,
          filter: current.filter,
        ),
      );
    });
  }

  void _deleteSelectedClip() {
    if (_clips.isEmpty) return;
    setState(() {
      _clips.removeAt(_selectedClipIndex);
      if (_clips.isEmpty) {
        _videoController?.dispose();
        _videoController = null;
        _selectedClipIndex = 0;
      } else {
        _selectedClipIndex = (_selectedClipIndex - 1).clamp(0, _clips.length - 1);
      }
    });
    if (_clips.isNotEmpty) _loadClipPreview(_selectedClipIndex);
  }

  // 3. Optional AI Co-Pilot Drawer (Generates clips or edits on command)
  void _openAiCopilotSheet() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF16161E),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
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
            const SizedBox(height: 8),
            const Text(
              'Ask AI to generate a full video project, add AI B-roll scenes, or write a voiceover.',
              style: TextStyle(color: Colors.white60, fontSize: 13),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _aiPromptController,
              autofocus: true,
              decoration: InputDecoration(
                hintText: 'e.g. Generate a 15s sneakers promo with hype voiceover...',
                filled: true,
                fillColor: const Color(0xFF22222E),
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
            transition: c['transition_out']?['type'] ?? 'crossfade',
          );
        }).toList();

        final audioList = data['audio_tracks'] as List;
        setState(() {
          _clips.addAll(aiClips);
          if (audioList.isNotEmpty) {
            _voiceoverText = audioList[0]['text'] ?? '';
            _voiceoverUrl = audioList[0]['asset_url'] ?? '';
          }
          _selectedClipIndex = 0;
        });
        await _loadClipPreview(0);
      } else {
        _showSnack('AI server error (${response.statusCode})');
      }
    } catch (e) {
      _showSnack('Waking up AI server... try again in 30 seconds.');
    } finally {
      setState(() => _isBusy = false);
    }
  }

  // 4. Export Video to Phone Gallery
  Future<void> _exportProject() async {
    if (_clips.isEmpty || _isBusy) return;

    // If all clips are local phone files, save directly to Gallery right away
    if (_clips.every((c) => c.isLocal)) {
      await Gal.putVideo(_clips.first.sourcePath);
      _showSnack('Saved to your Phone Gallery!');
      return;
    }

    setState(() => _isBusy = true);
    try {
      double cursor = 0.0;
      final videoJson = _clips.where((c) => !c.isLocal).map((c) {
        final j = c.toBackendJson(cursor);
        cursor += c.duration;        return j;
      }).toList();

      final payload = {
        'project_id': 'cvx_${DateTime.now().millisecondsSinceEpoch}',
        'version': 1,
        'title': 'CutVex Export',
        'aspect_ratio': _aspectRatio,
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
                {'word': _overlayText, 'start': 0.0, 'end': cursor, 'style': 'bold_pop'}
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
        final outPath = '${dir.path}/cutvex_${DateTime.now().millisecondsSinceEpoch}.mp4';
        await File(outPath).writeAsBytes(response.bodyBytes);
        await Gal.putVideo(outPath);
        _showSnack('Exported & saved to Phone Gallery!');
      } else {
        _showSnack('Cloud export error (${response.statusCode})');
      }
    } catch (e) {
      _showSnack('Export failed: $e');
    } finally {
      setState(() => _isBusy = false);
    }
  }

  void _showSnack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  void dispose() {
    _videoController?.dispose();
    _aiPromptController.dispose();
    _overlayTextController.dispose();
    super.dispose();
  }

  @override\
  Widget build(BuildContext context) {
    final currentClip = _clips.isNotEmpty ? _clips[_selectedClipIndex] : null;

    return Scaffold(
      appBar: AppBar(
        backgroundColor: const Color(0xFF13131A),
        title: const Text('CutVex', style: TextStyle(fontWeight: FontWeight.bold, letterSpacing: 0.5)),
        actions: [
          DropdownButton<String>(
            value: _aspectRatio,
            underline: const SizedBox(),
            dropdownColor: const Color(0xFF1E1E28),
            items: ['9:16', '16:9', '1:1']
                .map((r) => DropdownMenuItem(value: r, child: Text(r, style: const TextStyle(fontSize: 13))))
                .toList(),
            onChanged: (v) => setState(() => _aspectRatio = v ?? '9:16'),
          ),
          const SizedBox(width: 8),
          Padding(
            padding: const EdgeInsets.only(right: 10),
            child: ElevatedButton(
              onPressed: _clips.isEmpty || _isBusy ? null : _exportProject,
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF00E5FF),
                foregroundColor: Colors.black,
                padding: const EdgeInsets.symmetric(horizontal: 16),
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
              margin: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Colors.black,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: Colors.white12),
              ),
              child: _videoController != null && _videoController!.value.isInitialized
                  ? Stack(
                      alignment: Alignment.center,
                      children: [
                        ColorFiltered(
                          colorFilter: _getColorFilter(currentClip?.filter ?? 'Normal'),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(14),
                            child: AspectRatio(
                              aspectRatio: _videoController!.value.aspectRatio,
                              child: VideoPlayer(_videoController!),
                            ),
                          ),
                        ),
                        if (_overlayText.isNotEmpty)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                            decoration: BoxDecoration(
                              color: Colors.black54,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              _overlayText,
                              style: const TextStyle(
                                fontSize: 22,
                                fontWeight: FontWeight.bold,
                                color: Colors.yellowAccent,
                              ),
                            ),
                          ),
                        Positioned(
                          bottom: 10,
                          right: 10,
                          child: IconButton(
                            icon: Icon(
                              _videoController!.value.isPlaying ? Icons.pause_circle : Icons.play_circle,
                              size: 38,
                              color: Colors.white,
                            ),
                            onPressed: () {
                              setState(() {
                                _videoController!.value.isPlaying
                                    ? _videoController!.pause()
                                    : _videoController!.play();
                              });
                            },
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
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF232330),
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                          ),
                        ),
                        const SizedBox(height: 12),
                        OutlinedButton.icon(
                          onPressed: _openAiCopilotSheet,
                          icon: const Icon(Icons.auto_awesome, color: Color(0xFF00E5FF)),
                          label: const Text('Or Create with AI Co-Pilot', style: TextStyle(color: Color(0xFF00E5FF))),
                        ),
                      ],
                    ),
            ),
          ),
          Container(
            height: 150,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            color: const Color(0xFF13131A),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  height: 54,
                  child: Row(
                    children: [
                      Expanded(
                        child: _clips.isEmpty
                            ? const Center(child: Text('Tap + to add video clips', style: TextStyle(color: Colors.white30)))
                            : ListView.builder(
                                scrollDirection: Axis.horizontal,
                                itemCount: _clips.length,
                                itemBuilder: (context, idx) {
                                  final clip = _clips[idx];
                                  final selected = idx == _selectedClipIndex;
                                  return GestureDetector(
                                    onTap: () => _loadClipPreview(idx),
                                    child: Container(
                                      width: 120,
                                      margin: const EdgeInsets.only(right: 6),
                                      padding: const EdgeInsets.all(6),
                                      decoration: BoxDecoration(
                                        color: selected ? const Color(0xFF7C4DFF) : const Color(0xFF232330),
                                        borderRadius: BorderRadius.circular(8),
                                        border: Border.all(
                                          color: selected ? const Color(0xFF00E5FF) : Colors.transparent,
                                          width: 1.5,
                                        ),
                                      ),
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            '${clip.duration}s • ${clip.speed}x',
                                            style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold),
                                          ),
                                          Text(
                                            clip.title,
                                            maxLines: 1,                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(fontSize: 10, color: Colors.white70),
                                          ),
                                        ],
                                      ),
                                    ),
                                  );
                                },
                              ),
                      ),
                      const SizedBox(width: 8),
                      InkWell(
                        onTap: _importVideoFromPhone,
                        child: Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            color: const Color(0xFF00E5FF),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Icon(Icons.add, color: Colors.black),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 6),
                Container(
                  height: 28,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  decoration: BoxDecoration(color: const Color(0xFF2D2318), borderRadius: BorderRadius.circular(6)),
                  alignment: Alignment.centerLeft,
                  child: Text(
                    _overlayText.isNotEmpty ? 'T  Text: $_overlayText' : 'T  Tap "Text" below to add title overlay',
                    style: const TextStyle(fontSize: 11, color: Colors.amberAccent),
                  ),
                ),
                const SizedBox(height: 6),
                Container(
                  height: 28,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  decoration: BoxDecoration(color: const Color(0xFF182A36), borderRadius: BorderRadius.circular(6)),
                  alignment: Alignment.centerLeft,
                  child: Text(
                    _voiceoverText.isNotEmpty ? '🎵  Audio: $_voiceoverText' : '🎵  Audio / AI Voiceover Track',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 11, color: Color(0xFF00E5FF)),
                  ),
                ),
              ],
            ),
          ),
          if (currentClip != null)
            Container(
              height: 54,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              color: const Color(0xFF1A1A24),
              child: _buildActiveToolControls(currentClip),
            ),
          Container(
            padding: const EdgeInsets.symmetric(vertical: 8),
            color: const Color(0xFF0B0B0F),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                _toolButton(Icons.content_cut, 'Edit', () => setState(() => _activeToolTab = 'Edit')),
                _toolButton(Icons.speed, 'Speed', () => setState(() => _activeToolTab = 'Speed')),
                _toolButton(Icons.title, 'Text', () => setState(() => _activeToolTab = 'Text')),
                _toolButton(Icons.auto_fix_high, 'Filter', () => setState(() => _activeToolTab = 'Filter')),
                _toolButton(Icons.auto_awesome, 'AI Agent', _openAiCopilotSheet, highlight: true),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildActiveToolControls(EditorClip clip) {
    switch (_activeToolTab) {
      case 'Speed':
        return Row(
          children: [
            const Text('Speed:', style: TextStyle(fontSize: 12)),
            Expanded(
              child: Slider(
                value: clip.speed,
                min: 0.5,
                max: 2.0,
                divisions: 6,
                label: '${clip.speed}x',
                onChanged: (val) async {
                  setState(() => clip.speed = val);
                  await _videoController?.setPlaybackSpeed(val);
                },
              ),
            ),
            Text('${clip.speed}x', style: const TextStyle(fontSize: 12, color: Color(0xFF00E5FF))),
          ],
        );
      case 'Text':
        return Row(
          children: [
            Expanded(
              child: TextField(
                controller: _overlayTextController,
                style: const TextStyle(fontSize: 13),
                decoration: const InputDecoration(
                  hintText: 'Type text overlay...',
                  border: InputBorder.none,
                ),
                onChanged: (val) => setState(() => _overlayText = val),
              ),
            ),
            TextButton(
              onPressed: () {
                _overlayTextController.clear();
                setState(() => _overlayText = '');
              },
              child: const Text('Clear'),
            ),
          ],
        );
      case 'Filter':
        return ListView(
          scrollDirection: Axis.horizontal,
          children: ['Normal', 'Cinematic', 'Warm', 'B&W'].map((f) {
            final isSel = clip.filter == f;
            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
              child: ChoiceChip(
                label: Text(f, style: const TextStyle(fontSize: 12)),
                selected: isSel,
                onSelected: (_) => setState(() => clip.filter = f),
              ),
            );
          }).toList(),
        );
      default:
        return Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            TextButton.icon(
              onPressed: _splitSelectedClip,
              icon: const Icon(Icons.call_split, size: 18),
              label: const Text('Split'),
            ),
            TextButton.icon(
              onPressed: () => setState(() => clip.duration = (clip.duration + 1.0).clamp(1.0, 15.0)),
              icon: const Icon(Icons.timer, size: 18),
              label: Text('${clip.duration}s (+1s)'),
            ),
            TextButton.icon(
              onPressed: _deleteSelectedClip,
              icon: const Icon(Icons.delete_outline, color: Colors.redAccent, size: 18),
              label: const Text('Delete', style: TextStyle(color: Colors.redAccent)),
            ),
          ],
        );
    }
  }

  Widget _toolButton(IconData icon, String label, VoidCallback onTap, {bool highlight = false}) {
    final isSelected = _activeToolTab == label && !highlight;
    final color = highlight
        ? const Color(0xFF00E5FF)
        : (isSelected ? Colors.white : Colors.white60);
    return InkWell(
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: color, size: 22),
          const SizedBox(height: 3),
          Text(label, style: TextStyle(color: color, fontSize: 11, fontWeight: highlight ? FontWeight.bold : FontWeight.normal)),
        ],
      ),
    );
  }
}


