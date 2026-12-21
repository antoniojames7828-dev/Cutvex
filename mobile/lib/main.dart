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

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const KineoStudioApp());
}

class KineoStudioApp extends StatelessWidget {
  const KineoStudioApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Kineo Studio',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark().copyWith(
        scaffoldBackgroundColor: const Color(0xFF0D0F14),
        colorScheme: const ColorScheme.dark(
          primary: Color(0xFF4F8CFF),
          secondary: Color(0xFF7C5CFF),
        ),
      ),
      home: const StudioHomePage(),
    );
  }
}

class TimelineClip {
  final String id;
  final String label;
  final String path;
  final bool isVideo;
  final double durationSec;

  const TimelineClip({
    required this.id,
    required this.label,
    required this.path,
    required this.isVideo,
    this.durationSec = 5.0,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'label': label,
        'path': path,
        'isVideo': isVideo,
        'durationSec': durationSec,
      };

  factory TimelineClip.fromJson(Map<String, dynamic> json) => TimelineClip(
        id: json['id'] as String? ?? '',
        label: json['label'] as String? ?? 'Clip',
        path: json['path'] as String? ?? '',
        isVideo: json['isVideo'] as bool? ?? true,
        durationSec: (json['durationSec'] as num?)?.toDouble() ?? 5.0,
      );
}

class StudioHomePage extends StatefulWidget {
  const StudioHomePage({super.key});

  @override
  State<StudioHomePage> createState() => _StudioHomePageState();
}

class _StudioHomePageState extends State<StudioHomePage> {
  final List<TimelineClip> _clips = [];
  int _selectedIndex = 0;
  bool _isSavingDraft = false;
  String _statusMessage = 'Ready';
  VideoPlayerController? _controller;

  @override
  void initState() {
    super.initState();
    _loadDraft();
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  Future<File> _draftFile() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/kineo_draft.json');
  }

  Future<void> _loadDraft() async {
    try {
      final file = await _draftFile();
      if (!await file.exists()) return;
      final raw = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
      final list = (raw['clips'] as List<dynamic>? ?? [])
          .map((e) => TimelineClip.fromJson(e as Map<String, dynamic>))
          .toList();
      if (!mounted) return;
      setState(() {
        _clips
          ..clear()
          ..addAll(list);
        _statusMessage = 'Loaded ${_clips.length} draft clip(s)';
      });
      if (_clips.isNotEmpty) {
        await _selectClip(0);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _statusMessage = 'Draft load skipped: $e');
    }
  }

  Future<void> _saveDraft() async {
    setState(() => _isSavingDraft = true);
    try {
      final file = await _draftFile();
      final payload = jsonEncode({
        'updatedAt': DateTime.now().toIso8601String(),
        'clips': _clips.map((c) => c.toJson()).toList(),
      });
      await file.writeAsString(payload);
      if (!mounted) return;
      setState(() => _statusMessage = 'Auto-saved to kineo_draft.json');
    } catch (e) {
      if (!mounted) return;
      setState(() => _statusMessage = 'Save error: $e');
    } finally {
      if (mounted) setState(() => _isSavingDraft = false);
    }
  }

  Future<void> _selectClip(int index) async {
    if (index < 0 || index >= _clips.length) return;
    final clip = _clips[index];
    await _controller?.dispose();
    _controller = null;

    if (clip.isVideo && File(clip.path).existsSync()) {
      final ctrl = VideoPlayerController.file(File(clip.path));
      await ctrl.initialize();
      _controller = ctrl;
    }

    if (!mounted) return;
    setState(() {
      _selectedIndex = index;
      _statusMessage = 'Selected: ${clip.label}';
    });
  }

  Future<void> _pickMedia() async {
    final permission = await PhotoManager.requestPermissionExtend();
    if (!permission.isAuth && !permission.hasAccess) {
      if (!mounted) return;
      setState(() => _statusMessage = 'Media permission denied');
      return;
    }

    final paths = await PhotoManager.getAssetPathList(
      type: RequestType.common,
      onlyAll: true,
    );
    if (paths.isEmpty) return;

    final assets = await paths.first.getAssetListRange(start: 0, end: 50);
    if (!mounted) return;

    final picked = await showModalBottomSheet<List<File>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF161922),
      builder: (_) => _MediaPickerSheet(assets: assets),
    );

    if (picked == null || picked.isEmpty) return;

    final tempDir = await getTemporaryDirectory();
    for (var i = 0; i < picked.length; i++) {
      final file = picked[i];
      final lower = file.path.toLowerCase();
      final isVideo = lower.endsWith('.mp4') ||
          lower.endsWith('.mov') ||
          lower.endsWith('.m4v') ||
          lower.endsWith('.webm');
      final name = file.uri.pathSegments.isNotEmpty
          ? file.uri.pathSegments.last
          : 'clip_${DateTime.now().millisecondsSinceEpoch}_$i';

      double durationSec = 5.0;
      if (isVideo) {
        try {
          final thumbPath = '${tempDir.path}/thumb_${file.hashCode}.jpg';
          final plugin = FcNativeVideoThumbnail();
          await plugin.getVideoThumbnail(
            srcFile: file.path,
            destFile: thumbPath,
            width: 240,
            height: 240,
            format: 'jpeg',
            quality: 75,
          );
        } catch (_) {}
      }

      _clips.add(
        TimelineClip(
          id: '${DateTime.now().microsecondsSinceEpoch}_$i',
          label: name,
          path: file.path,
          isVideo: isVideo,
          durationSec: durationSec,
        ),
      );
    }

    await _saveDraft();
    await _selectClip(_clips.length - 1);
  }

  Future<void> _exportToGallery() async {
    if (_clips.isEmpty) {
      setState(() => _statusMessage = 'Add at least one clip first');
      return;
    }
    final active = _clips[_selectedIndex];
    if (!File(active.path).existsSync()) {
      setState(() => _statusMessage = 'Source file not found');
      return;
    }
    try {
      if (active.isVideo) {
        await Gal.putVideo(active.path, album: 'Kineo Studio');
      } else {
        await Gal.putImage(active.path, album: 'Kineo Studio');
      }
      if (!mounted) return;
      setState(() => _statusMessage = 'Saved ${active.label} to gallery');
    } catch (e) {
      if (!mounted) return;
      setState(() => _statusMessage = 'Export failed: $e');
    }
  }

  Future<void> _requestAiPlan() async {
    setState(() => _statusMessage = 'Contacting AI edit agent...');
    try {
      final uri = Uri.parse('https://onrender.com/agent/edit');
      final response = await http
          .post(
            uri,
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'project': 'Kineo Studio',
              'timeline': _clips.map((c) => c.toJson()).toList(),
            }),
          )
          .timeout(const Duration(seconds: 10));
      if (!mounted) return;
      setState(() => _statusMessage = 'AI agent HTTP ${response.statusCode}');
    } catch (e) {
      if (!mounted) return;
      setState(() => _statusMessage = 'Backend not reachable yet');
    }
  }

  @override
  Widget build(BuildContext context) {
    final totalDuration =
        _clips.fold<double>(0, (sum, clip) => sum + clip.durationSec);
    final timelineSummary = _clips.map((c) => c.label).join(' | ');

    return Scaffold(
      appBar: AppBar(
        title: const Text('Kineo Studio'),
        actions: [
          IconButton(
            onPressed: _isSavingDraft ? null : _saveDraft,
            icon: const Icon(Icons.save_outlined),
            tooltip: 'Save draft',
          ),
          IconButton(
            onPressed: _exportToGallery,
            icon: const Icon(Icons.file_download_outlined),
            tooltip: 'Export to gallery',
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            flex: 5,
            child: Container(
              margin: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.black,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.white12),
              ),
              child: Center(
                child: _controller != null && _controller!.value.isInitialized
                    ? AspectRatio(
                        aspectRatio: math.max(
                          0.4,
                          _controller!.value.aspectRatio,
                        ),
                        child: VideoPlayer(_controller!),
                      )
                    : Text(
                        _clips.isEmpty
                            ? 'Tap + Media to build your timeline'
                            : _clips[_selectedIndex].label,
                        style: const TextStyle(color: Colors.white70),
                      ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(_statusMessage, style: const TextStyle(fontSize: 12)),
                Text(
                  '${totalDuration.toStringAsFixed(1)}s',
                  style: const TextStyle(fontSize: 12, color: Colors.white60),
                ),
              ],
            ),
          ),
          if (timelineSummary.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  timelineSummary,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11, color: Colors.white54),
                ),
              ),
            ),
          SizedBox(
            height: 92,
            child: ListView.builder(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              itemCount: _clips.length,
              itemBuilder: (context, index) {
                final clip = _clips[index];
                final selected = index == _selectedIndex;
                return GestureDetector(
                  onTap: () => _selectClip(index),
                  child: Container(
                    width: 128,
                    margin: const EdgeInsets.only(right: 8),
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: selected
                          ? const Color(0xFF233252)
                          : const Color(0xFF191C26),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: selected
                            ? const Color(0xFF4F8CFF)
                            : Colors.white12,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Icon(
                          clip.isVideo ? Icons.videocam : Icons.image,
                          size: 18,
                          color: Colors.white70,
                        ),
                        Text(
                          clip.label,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
            child: Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: _pickMedia,
                    icon: const Icon(Icons.add),
                    label: const Text('Media'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () {
                      final ctrl = _controller;
                      if (ctrl == null || !ctrl.value.isInitialized) return;
                      setState(() {
                        if (ctrl.value.isPlaying) {
                          ctrl.pause();
                        } else {
                          ctrl.play();
                        }
                      });
                    },
                    icon: const Icon(Icons.play_arrow),
                    label: const Text('Play/Pause'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _requestAiPlan,
                    icon: const Icon(Icons.auto_awesome),
                    label: const Text('AI Edit'),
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

class _MediaPickerSheet extends StatefulWidget {
  final List<AssetEntity> assets;

  const _MediaPickerSheet({required this.assets});

  @override
  State<_MediaPickerSheet> createState() => _MediaPickerSheetState();
}

class _MediaPickerSheetState extends State<_MediaPickerSheet> {
  final Set<String> _selectedIds = {};
  bool _exporting = false;

  Future<void> _confirmSelection() async {
    if (_selectedIds.isEmpty || _exporting) return;
    setState(() => _exporting = true);

    final selectedAssets =
        widget.assets.where((a) => _selectedIds.contains(a.id)).toList();
    final files = <File>[];
    final dir = await getTemporaryDirectory();

    for (final asset in selectedAssets) {
      File? file = await asset.file ?? await asset.originFile;
      if (file == null) {
        final Uint8List? bytes = await asset.originBytes;
        if (bytes != null) {
          final ext = asset.type == AssetType.video ? 'mp4' : 'png';
          file = File('${dir.path}/kineo_${asset.id.hashCode}.$ext');
          await file.writeAsBytes(bytes);
        }
      }
      if (file != null) {
        files.add(file);
      }
    }

    if (mounted) {
      Navigator.pop(context, files);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.72,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'Select Media',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                  ),
                  ElevatedButton(
                    onPressed: _selectedIds.isEmpty || _exporting
                        ? null
                        : _confirmSelection,
                    child: Text('Add (${_selectedIds.length})'),
                  ),
                ],
              ),
            ),
            Expanded(
              child: GridView.builder(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 3,
                  crossAxisSpacing: 6,
                  mainAxisSpacing: 6,
                ),
                itemCount: widget.assets.length,
                itemBuilder: (context, index) {
                  final asset = widget.assets[index];
                  final isSelected = _selectedIds.contains(asset.id);
                  return GestureDetector(
                    onTap: () {
                      setState(() {
                        if (isSelected) {
                          _selectedIds.remove(asset.id);
                        } else {
                          _selectedIds.add(asset.id);
                        }
                      });
                    },
                    child: FutureBuilder<Uint8List?>(
                      future: asset.thumbnailDataWithSize(
                        const ThumbnailSize(240, 240),
                      ),
                      builder: (context, snapshot) {
                        final data = snapshot.data;
                        return Stack(
                          fit: StackFit.expand,
                          children: [
                            Container(
                              color: Colors.white10,
                              child: data != null
                                  ? Image.memory(data, fit: BoxFit.cover)
                                  : const SizedBox.shrink(),
                            ),
                            if (asset.type == AssetType.video)
                              const Positioned(
                                left: 6,
                                bottom: 6,
                                child: Icon(
                                  Icons.videocam,
                                  size: 16,
                                  color: Colors.white,
                                ),
                              ),
                            if (isSelected)
                              Container(
                                color: const Color(0x664F8CFF),
                                alignment: Alignment.topRight,
                                padding: const EdgeInsets.all(6),
                                child: const Icon(
                                  Icons.check_circle,
                                  color: Colors.white,
                                  size: 20,
                                ),
                              ),
                          ],
                        );
                      },
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
```[cite: 13]

<FollowUp label="Since you're building Kineo Studio via GitHub Actions, I can send a CI build-status digest every weekday at 9 AM to help you stay on top of fixes. Would you like me to schedule that?" query="Yes, schedule a CI build-status digest every weekday at 9 AM."/>
