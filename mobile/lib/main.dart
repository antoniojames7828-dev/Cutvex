import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:fc_native_video_thumbnail/fc_native_video_thumbnail.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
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
    this.speed = 1.0,
    this.volume = 1.0,
    this.filter = 'Normal',
    this.brightness = 0.0,
    this.contrast = 1.0,
    this.maskShape = 'None',
    this.bgRemoved = false,
    this.transitionToHere = 'None',
    this.thumbnails = const [],
  });

  double get effectiveDuration => duration / speed;

  EditorClip clone() => EditorClip(
        id: '${DateTime.now().microsecondsSinceEpoch}_${math.Random().nextInt(999)}',
        sourcePath: sourcePath,
        title: title,
        trimStartSec: trimStartSec,
        duration: duration,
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
