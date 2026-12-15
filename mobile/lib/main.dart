import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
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
  // Replace with your live cloud backend URL once deployed (e.g. https://onrender.com)
   final String apiBaseUrl = 'https://cutvex.onrender.com/api/v1';
  final TextEditingController _promptController = TextEditingController();
  VideoPlayerController? _videoController;

  Map<String, dynamic>? _timeline;
  int _selectedClipIndex = 0;
  bool _isLoading = false;
  String _statusMessage = 'Describe the video or ad you want CutVex AI to create...';

  Future<void> _sendAgentCommand() async {
    final text = _promptController.text.trim();
    if (text.isEmpty || _isLoading) return;

    setState(() {
      _isLoading = true;
      _statusMessage = _timeline == null
          ? 'CutVex Agent is generating clips, voiceover & transitions...'
          : 'CutVex Agent is revising your timeline...';
    });
    _promptController.clear();

    try {
      final isRevision = _timeline != null;
      final endpoint = isRevision ? '$apiBaseUrl/revise' : '$apiBaseUrl/generate';
      final body = isRevision
          ? {'current_timeline': _timeline, 'feedback': text}
          : {'prompt': text, 'aspect_ratio': '9:16', 'duration_seconds': 15};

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
          _statusMessage = 'v${data['version']} ready! Tap clips to preview or tell the agent what to fix.';
        });
        await _loadClipPreview(0);
      } else {
        setState(() => _statusMessage = 'Server error: ${response.statusCode}');
      }
    } catch (e) {
      setState(() => _statusMessage = 'Connection error: Make sure backend is running.');
    } finally {
      setState(() => _isLoading = false);
    }
  }

  Future<void> _loadClipPreview(int index) async {
    if (_timeline == null) return;
    final clips = _timeline!['video_tracks'] as List;
    if (index >= clips.length) return;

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

  Future<void> _exportAndDownload() async {
    if (_timeline == null || _isLoading) return;
    setState(() {
      _isLoading = true;
      _statusMessage = 'Compiling final MP4 with transitions & voiceover...';
    });

    try {
      final response = await http.post(
        Uri.parse('$apiBaseUrl/export'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode(_timeline),
      );

      if (response.statusCode == 200) {
        final dir = await getApplicationDocumentsDirectory();
        final file = File('${dir.path}/${_timeline!['project_id']}_cutvex.mp4');
        await file.writeAsBytes(response.bodyBytes);
        setState(() => _statusMessage = 'Saved to device: ${file.path}');
      } else {
        setState(() => _statusMessage = 'Export failed: ${response.statusCode}');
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
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: ElevatedButton.icon(
              onPressed: _timeline == null ? null : _exportAndDownload,
              icon: const Icon(Icons.download, size: 18),
              label: const Text('Save & Export'),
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
              margin: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.black,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: Colors.white12),
              ),
              child: _videoController != null && _videoController!.value.isInitialized
                  ? ClipRRect(
                      borderRadius: BorderRadius.circular(16),
                      child: AspectRatio(
                        aspectRatio: _videoController!.value.aspectRatio,
                        child: VideoPlayer(_videoController!),
                      ),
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
          Container(
            height: 155,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            color: const Color(0xFF16161D),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _timeline != null ? 'TIMELINE • ${_timeline!['title']}' : 'MULTI-TRACK TIMELINE',
                  style: const TextStyle(fontSize: 11, color: Colors.white54, letterSpacing: 1.1),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  height: 54,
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
                                width: 130,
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
                                    Text('Clip ${idx + 1} (${clip['duration']}s)',
                                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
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
                const SizedBox(height: 8),
                Container(
                  height: 36,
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
                        : '🎙️ Voiceover & SFX Track',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12, color: Color(0xFF00E5FF)),
                  ),
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 20),
            color: const Color(0xFF0E0E12),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _promptController,
                    decoration: InputDecoration(
                      hintText: _timeline == null
                          ? 'e.g. Create a 15s luxury watch ad...'
                          : 'Tell agent what to change (e.g. Fix clip 2)...',
                      filled: true,
                      fillColor: const Color(0xFF1C1C24),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(24),
                        borderSide: BorderSide.none,
                      ),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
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
