import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:gal/gal.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:video_player/video_player.dart';

void main() => runApp(const CutVexApp());

class CutVexApp extends StatelessWidget {
  const CutVexApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'CutVex AI Editor',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark().copyWith(
        scaffoldBackgroundColor: const Color(0xFF0E0E12),
        colorScheme: const ColorScheme.dark(
          primary: Color(0xFF00E5FF),
          secondary: Color(0xFF7C4DFF),
        ),
      ),
      home: const CutVexEditorScreen(),
    );
  }
}

class CutVexEditorScreen extends StatefulWidget {
  const CutVexEditorScreen({super.key});

  @override
  State<CutVexEditorScreen> createState() => _CutVexEditorScreenState();
}

class _CutVexEditorScreenState extends State<CutVexEditorScreen> {
   final String apiBaseUrl = 'https://cutvex.onrender.com/api/v1';

  final TextEditingController _promptController = TextEditingController();
  VideoPlayerController? _videoController;

  Map<String, dynamic>? _timeline;
  int _selectedClipIndex = 0;
  String _selectedAspectRatio = '9:16';
  bool _isLoading = false;
  String _statusMessage = 'Describe the video or ad you want CutVex AI to direct...';

  Future<void> _sendAgentCommand() async {
    final text = _promptController.text.trim();
    if (text.isEmpty || _isLoading) return;

    setState(() {
      _isLoading = true;
      _statusMessage = _timeline == null
          ? 'CutVex Agent is generating clips, voiceover & captions...'
          : 'CutVex Agent is revising your timeline...';
    });
    _promptController.clear();

    try {
      final isRevision = _timeline != null;
      final endpoint = isRevision ? '$apiBaseUrl/revise' : '$apiBaseUrl/generate';
      final body = isRevision
          ? {'current_timeline': _timeline, 'feedback': text}
          : {'prompt': text, 'aspect_ratio': _selectedAspectRatio, 'duration_seconds': 15};

      final response = await http.post(
        Uri.parse(endpoint),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode(body),
      );

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        setState(() {
          _timeline = data;
          _selectedClipIndex = 0;
          _statusMessage = 'v${data['version']} ready! Tap a clip to edit or ask the agent to revise.';
        });
        await _loadClipPreview(0);
      } else {
        setState(() => _statusMessage = 'Server error (${response.statusCode}). Try again.');
      }
    } catch (e) {
      setState(() => _statusMessage = 'Waking up CutVex cloud server... tap send again in a moment.');
    } finally {
      setState(() => _isLoading = false);
    }
  }

  Future<void> _loadClipPreview(int index) async {
    if (_timeline == null) return;
    final clips = _timeline!['video_tracks'] as List;
    if (clips.isEmpty || index >= clips.length) return;

    final url = clips[index]['asset_url'];
    await _videoController?.dispose();

    final controller = VideoPlayerController.networkUrl(Uri.parse(url));
    await controller.initialize();
    controller.setLooping(true);
    controller.play();

    setState(() {
      _selectedClipIndex = index;
      _videoController = controller;
    });
  }

  void _updateClipDuration(double newDuration) {
    if (_timeline == null) return;
    setState(() {
      final clips = _timeline!['video_tracks'] as List;
      clips[_selectedClipIndex]['duration'] = double.parse(newDuration.toStringAsFixed(1));
    });
  }

  void _updateClipTransition(String newTransition) {
    if (_timeline == null) return;
    setState(() {
      final clips = _timeline!['video_tracks'] as List;
      clips[_selectedClipIndex]['transition_out'] = {'type': newTransition, 'duration': 0.3};
    });
  }

  void _deleteSelectedClip() {
    if (_timeline == null) return;
    final clips = _timeline!['video_tracks'] as List;
    if (clips.length <= 1) return;

    setState(() {
      clips.removeAt(_selectedClipIndex);
      _selectedClipIndex = 0;
    });
    _loadClipPreview(0);
  }

  Future<void> _exportAndSaveToGallery() async {
    if (_timeline == null || _isLoading) return;
    setState(() {
      _isLoading = true;
      _statusMessage = 'Rendering MP4 with burned-in captions & voiceover...';
    });

    try {
      final response = await http.post(
        Uri.parse('$apiBaseUrl/export'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode(_timeline),
      );

      if (response.statusCode == 200) {
        final dir = await getTemporaryDirectory();
        final filePath = '${dir.path}/${_timeline!['project_id']}_cutvex.mp4';
        final file = File(filePath);
        await file.writeAsBytes(response.bodyBytes);

        await Gal.putVideo(filePath);
        setState(() => _statusMessage = 'Saved to your Phone Gallery!');
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Video exported & saved to Gallery!')),
          );
        }
      } else {
        setState(() => _statusMessage = 'Export failed (${response.statusCode}). Ensure Docker/FFmpeg is active.');
      }
    } catch (e) {
      setState(() => _statusMessage = 'Export error: $e');
    } finally {
      setState(() => _isLoading = false);
    }
  }

  @override
  void dispose() {
    _videoController?.dispose();
    _promptController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final clips = (_timeline?['video_tracks'] as List?) ?? [];
    final audioTracks = (_timeline?['audio_tracks'] as List?) ?? [];
    final selectedClip = clips.isNotEmpty ? clips[_selectedClipIndex] : null;

    return Scaffold(
      appBar: AppBar(
        backgroundColor: const Color(0xFF16161D),
        title: const Row(
          children: [
            Icon(Icons.auto_awesome, color: Color(0xFF00E5FF)),
            SizedBox(width: 8),
            Text('CutVex', style: TextStyle(fontWeight: FontWeight.bold)),
          ],
        ),
        actions: [
          DropdownButton<String>(
            value: _selectedAspectRatio,
            underline: const SizedBox(),
            dropdownColor: const Color(0xFF1C1C24),
            items: ['9:16', '16:9', '1:1']
                .map((r) => DropdownMenuItem(value: r, child: Text(r, style: const TextStyle(fontSize: 13))))
                .toList(),
            onChanged: (val) {
              if (val != null) {
                setState(() {
                  _selectedAspectRatio = val;
                  if (_timeline != null) _timeline!['aspect_ratio'] = val;
                });
              }
            },
          ),
          const SizedBox(width: 8),
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: ElevatedButton.icon(
              onPressed: _timeline == null ? null : _exportAndSaveToGallery,
              icon: const Icon(Icons.save_alt, size: 18),
              label: const Text('Export'),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF00E5FF),
                foregroundColor: Colors.black,
              ),
            ),
          )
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
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: Colors.white12),
              ),
              child: _videoController != null && _videoController!.value.isInitialized
                  ? Stack(
                      alignment: Alignment.center,
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(16),
                          child: AspectRatio(
                            aspectRatio: _videoController!.value.aspectRatio,
                            child: VideoPlayer(_videoController!),
                          ),
                        ),
                        Positioned(
                          bottom: 12,
                          right: 12,
                          child: IconButton(
                            icon: Icon(
                              _videoController!.value.isPlaying ? Icons.pause_circle : Icons.play_circle,
                              size: 36,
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
                  : Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          _statusMessage,
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: Colors.white70, fontSize: 15),
                        ),
                      ),
                    ),
            ),
          ),
          if (selectedClip != null)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              color: const Color(0xFF1C1C26),              child: Row(
                children: [
                  const Icon(Icons.content_cut, size: 16, color: Color(0xFF00E5FF)),
                  const SizedBox(width: 6),
                  Text('${selectedClip['duration']}s', style: const TextStyle(fontSize: 12)),
                  Expanded(
                    child: Slider(
                      value: (selectedClip['duration'] as num).toDouble().clamp(1.0, 10.0),
                      min: 1.0,
                      max: 10.0,
                      divisions: 18,
                      activeColor: const Color(0xFF00E5FF),
                      onChanged: _updateClipDuration,
                    ),
                  ),
                  DropdownButton<String>(
                    value: selectedClip['transition_out']?['type'] ?? 'crossfade',
                    underline: const SizedBox(),
                    dropdownColor: const Color(0xFF1C1C24),
                    style: const TextStyle(fontSize: 12, color: Colors.white),
                    items: ['none', 'crossfade', 'whip_pan', 'zoom_in', 'glitch']
                        .map((t) => DropdownMenuItem(value: t, child: Text(t)))
                        .toList(),
                    onChanged: (val) {
                      if (val != null) _updateClipTransition(val);
                    },
                  ),
                  IconButton(
                    icon: const Icon(Icons.delete_outline, color: Colors.redAccent, size: 20),
                    onPressed: clips.length > 1 ? _deleteSelectedClip : null,
                  ),
                ],
              ),
            ),
          Container(
            height: 145,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            color: const Color(0xFF16161D),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _timeline != null ? 'TIMELINE • ${_timeline!['title']}' : 'MULTI-TRACK TIMELINE',
                  style: const TextStyle(fontSize: 11, color: Colors.white54, letterSpacing: 1.1),
                ),
                const SizedBox(height: 6),
                SizedBox(
                  height: 52,
                  child: clips.isEmpty
                      ? const Center(child: Text('No clips yet', style: TextStyle(color: Colors.white24)))
                      : ListView.builder(
                          scrollDirection: Axis.horizontal,
                          itemCount: clips.length,
                          itemBuilder: (context, idx) {
                            final clip = clips[idx];
                            final isSelected = idx == _selectedClipIndex;
                            return GestureDetector(
                              onTap: () => _loadClipPreview(idx),
                              child: Container(
                                width: 135,
                                margin: const EdgeInsets.only(right: 8),
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                  color: isSelected ? const Color(0xFF7C4DFF) : const Color(0xFF252532),
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(
                                    color: isSelected ? const Color(0xFF00E5FF) : Colors.transparent,
                                  ),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text('Clip ${idx + 1} • ${clip['duration']}s',
                                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 11)),
                                    Text(
                                      clip['prompt'],
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(fontSize: 10, color: Colors.white70),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                ),
                const SizedBox(height: 6),
                Container(
                  height: 34,
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(
                    color: const Color(0xFF1E3A4C),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  alignment: Alignment.centerLeft,
                  child: Text(
                    audioTracks.isNotEmpty
                        ? '🎙️ AI Voiceover: "${audioTracks[0]['text']}"'
                        : '🎙️ Voiceover & Captions Track',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12, color: Color(0xFF00E5FF)),
                  ),
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 18),
            color: const Color(0xFF0E0E12),
            child: Row(
              children: [
                if (_timeline != null)
                  IconButton(
                    icon: const Icon(Icons.add_circle_outline, color: Color(0xFF00E5FF)),
                    tooltip: 'New Project',
                    onPressed: () {
                      setState(() {
                        _timeline = null;
                        _videoController?.dispose();
                        _videoController = null;
                        _statusMessage = 'Describe a new video or ad for CutVex AI...';
                      });
                    },
                  ),
                Expanded(
                  child: TextField(
                    controller: _promptController,
                    decoration: InputDecoration(
                      hintText: _timeline == null
                          ? 'Describe your video or ad...'
                          : 'Ask agent to revise (e.g. Change clip 2)...',
                      filled: true,
                      fillColor: const Color(0xFF1C1C24),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(24),
                        borderSide: BorderSide.none,
                      ),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                CircleAvatar(
                  backgroundColor: const Color(0xFF00E5FF),
                  child: _isLoading
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.black),
                        )
                      : IconButton(
                          icon: const Icon(Icons.send, color: Colors.black, size: 20),
                          onPressed: _sendAgentCommand,
                        ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

