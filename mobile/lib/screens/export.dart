import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:gal/gal.dart';

import '../core/editor_controller.dart';
import '../core/look.dart';
import '../core/media.dart';
import '../core/project.dart' as p;
import 'cover_sheet.dart';

enum _Stage { choose, working, saved, failed }

class ExportScreen extends StatefulWidget {
  final EditorController controller;
  const ExportScreen({super.key, required this.controller});
  @override
  State<ExportScreen> createState() => _ExportScreenState();
}

class _ExportScreenState extends State<ExportScreen> {
  static const _channel = MethodChannel('cutvex/export');
  static const _events = EventChannel('cutvex/export/events');

  late final StreamSubscription<dynamic> _sub;
  late String _resolution = _supported('1080p') ? '1080p' : '720p';
  int _fps = 30;
  String _format = 'mp4'; // mp4 | mp3 | gif
  bool _hevc = false;
  double _quality = 1;    // factor on the recommended bitrate
  String? _published, _mime;
  _Stage _stage = _Stage.choose;
  double _progress = 0;
  String _detail = '';

  EditorController get _c => widget.controller;
  bool _supported(String r) => (switch (r) { '2K' => 1440, '4K' => 2160, _ => int.parse(r.replaceAll('p', '')) }) <= _c.app.maxShortSide;

  @override
  void initState() {
    super.initState();
    final want = _c.exportChoice;
    if (_supported(want['resolution']! as String)) _resolution = want['resolution']! as String;
    _fps = want['fps']! as int;
    _hevc = want['codec'] == 'hevc' && _c.app.hevc;
    _format = want['format']! as String;
    unawaited(_first());
    _sub = _events.receiveBroadcastStream().listen(_onEvent, onError: (_) {});
  }

  bool _endWithPictures = false;

  /// Where the last picture ends. Music or a voice may be longer.
  int get _picturesUs => _c.project.layers.where((l) => l.kind != 'audio').expand((l) => l.clips).fold(0, (a, k) => math.max(a, k.endUs));
  bool get _longerSound => _picturesUs > 0 && _c.project.durationUs - _picturesUs > 300000;

  /// How much of the project the file holds. A GIF is silent, so only the pictures count, up to 30 seconds.
  int get _lastUs => switch (_format) {
        'gif' => math.min(30000000, _picturesUs > 0 ? _picturesUs : _c.project.durationUs),
        'mp4' when _endWithPictures && _longerSound => _picturesUs,
        _ => _c.project.durationUs,
      };

  Uint8List? _frame;

  /// The start of the finished video with everything on it. Until it is drawn, the live picture of the editor is shown.
  Future<void> _first() async {
    if (_c.project.clips.isEmpty) return;
    final a = _c.project.aspect, f = File('${_c.app.cache.path}/export_first.jpg');
    try {
      await Media.still(jsonEncode(_c.project.json), math.min(400000, _c.project.durationUs ~/ 4), a >= 1 ? (480 * a).round() : 480, a >= 1 ? 480 : (480 / a).round(), f.path);
      if (mounted && f.existsSync()) setState(() => _frame = f.readAsBytesSync());
    } on PlatformException catch (_) {
      // The live picture stays.
    }
  }

  @override
  void dispose() {
    if (_stage == _Stage.working) unawaited(_channel.invokeMethod('cancel'));
    unawaited(_sub.cancel());
    super.dispose();
  }

  Map<String, dynamic> _planFor(double? kbps) => _c.engine.run('getExportPlan', {
        'resolution': _resolution, 'fps': _fps, 'codec': _hevc ? 'hevc' : 'h264',
        if (kbps != null) 'videoKbps': kbps.clamp(100, 400000),
      });

  Map<String, dynamic> get _plan => _planFor((_planFor(null)['videoKbps'] as num) * _quality);

  /// GIFs are small and short, or they become huge.
  ({int w, int h}) get _gifSize {
    final a = _c.project.aspect;
    final w = a >= 1 ? 480 : (480 * a).round(), h = a >= 1 ? (480 / a).round() : 480;
    return (w: w ~/ 2 * 2, h: h ~/ 2 * 2);
  }

  int get _bytes => switch (_format) {
        'mp3' => (_c.project.durationUs / 1e6 * 192000 / 8).round(),
        'gif' => (_lastUs / 1e6 * 10 * _gifSize.w * _gifSize.h * .45).round(),
        _ => ((_plan['estimatedBytes'] as int) * (_lastUs / math.max(1, _c.project.durationUs))).round(),
      };

  Future<void> _start() async {
    final plan = _plan;
    _c.exportChoice = {'resolution': _resolution, 'fps': _fps, 'codec': _hevc ? 'hevc' : 'h264', 'format': _format};
    setState(() {
      _stage = _Stage.working;
      _progress = 0;
      _published = null;
    });
    final gif = _format == 'gif';
    try {
      // Written to a temporary file first; only a finished file reaches the gallery.
      await _channel.invokeMethod('start', {
        'json': jsonEncode({..._c.project.json, 'durationUs': _lastUs}), 'format': _format, 'codec': _hevc ? 'hevc' : 'h264',
        'width': gif ? _gifSize.w : plan['width'], 'height': gif ? _gifSize.h : plan['height'], 'fps': gif ? 10 : _fps,
        'bitrate': _format == 'mp3' ? 192000 : ((plan['videoKbps'] as num) * 1000).round(),
        'path': '${_c.app.cache.path}/export/Cutvex_${DateTime.now().millisecondsSinceEpoch}.$_format',
      });
    } on PlatformException catch (e) {
      _fail(e.message);
    }
  }

  void _fail(String? why) {
    if (!mounted) return;
    setState(() {
      _stage = _Stage.failed;
      _detail = why ?? 'unknown problem';
    });
  }

  Future<void> _onEvent(dynamic raw) async {
    if (!mounted || _stage != _Stage.working) return;
    final e = raw as Map<dynamic, dynamic>;
    switch (e['state']) {
      case 'progress':
        setState(() => _progress = e['progress'] as double);
      case 'error':
        _fail(e['message'] as String?);
      case 'done':
        final file = File(e['path'] as String);
        try {
          // Only Android 9 and older ask for permission here.
          if (!await Gal.hasAccess(toAlbum: true)) await Gal.requestAccess(toAlbum: true);
          _mime = switch (_format) { 'mp3' => 'audio/mpeg', 'gif' => 'image/gif', _ => 'video/mp4' };
          _published = await Media.publish(file.path, _mime!);
        } on PlatformException catch (x) {
          _fail(x.message);
          return;
        } finally {
          if (file.existsSync()) file.deleteSync();
        }
        if (!mounted) return;
        // The size the encoder really produced, not the one that was asked for.
        final a = e['width'] as int, b = e['height'] as int;
        final tall = _c.project.aspect < 1;
        final w = tall ? math.min(a, b) : math.max(a, b), h = tall ? math.max(a, b) : math.min(a, b);
        setState(() {
          _stage = _Stage.saved;
          _progress = 1;
          _detail = '${_format == 'mp3' ? 'MP3' : '$w × $h'}, ${p.fileSize(e['bytes'] as int)}';
        });
    }
  }

  Object? get _coverTime {
    final f = File(_c.app.coverPath(_c.draftId));
    return f.existsSync() ? f.lastModifiedSync() : null;
  }

  Future<void> _cancel() async {
    setState(() => _stage = _Stage.choose);
    await _channel.invokeMethod('cancel');
  }

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: _stage != _Stage.working,
        onPopInvokedWithResult: (popped, _) {
          if (!popped) toast(context, 'Tap Cancel export to stop first.', above: 92);
        },
        child: Scaffold(
          backgroundColor: Colors.black,
          body: SafeArea(
            child: Column(children: [
              Row(children: [
                if (_stage != _Stage.working)
                  IconButton(
                      tooltip: 'Back to editor',
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.arrow_back_rounded, semanticLabel: 'Back to editor'))
                else
                  const SizedBox(width: 16, height: 48),
                const SizedBox(width: 4),
                const Text('Export', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
              ]),
              Expanded(child: Padding(padding: const EdgeInsets.fromLTRB(28, 14, 28, 22), child: Center(child: _box()))),
              Padding(padding: const EdgeInsets.fromLTRB(20, 0, 20, 20), child: _panel()),
            ]),
          ),
        ),
      );

  Widget _box() => AspectRatio(
        aspectRatio: _c.project.aspect,
        child: CustomPaint(
          foregroundPainter: _GlowRing(_stage == _Stage.choose || _stage == _Stage.failed ? 0 : _progress),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(24),
            child: ColoredBox(
              color: Look.black.card,
              child: Stack(fit: StackFit.expand, children: [
                if (_c.poster != null) Image(image: _c.poster!, fit: BoxFit.contain),
                if (_c.textureId != null) Texture(textureId: _c.textureId!),
                if (_frame != null) Image.memory(_frame!, fit: BoxFit.contain, gaplessPlayback: true),
                if (_c.app.ownCover(_c.draftId).existsSync())
                  Image.file(File(_c.app.coverPath(_c.draftId)),
                      key: ValueKey(_coverTime), fit: BoxFit.contain, errorBuilder: (_, __, ___) => const SizedBox.shrink()),
                if (_stage == _Stage.working || _stage == _Stage.saved)
                  ColoredBox(
                    color: Colors.black54,
                    child: Center(
                      child: _stage == _Stage.saved
                          ? const Icon(Icons.check_rounded, size: 64)
                          : Text('${(_progress * 100).round()}%',
                              style: const TextStyle(fontSize: 40, fontWeight: FontWeight.w800)),
                    ),
                  ),
              ]),
            ),
          ),
        ),
      );

  Widget _panel() {
    switch (_stage) {
      case _Stage.working:
        return Column(children: [
          const Text('Exporting. Keep Cutvex open.', textAlign: TextAlign.center),
          const SizedBox(height: 14),
          SizedBox(
              width: double.infinity,
              child: OutlinedButton(onPressed: _cancel, child: const Text('Cancel export'))),
        ]);
      case _Stage.saved:
        return Column(children: [
          Text(_format == 'mp3' ? 'Saved to Music' : 'Saved to your gallery', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          Text(_detail, style: TextStyle(color: Look.black.dim)),
          const SizedBox(height: 14),
          _main('Share', () => Media.share(_published!, _mime!)),
          const SizedBox(height: 8),
          SizedBox(
              width: double.infinity,
              height: 46,
              child: OutlinedButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Back to editor'))),
        ]);
      case _Stage.failed:
        return Column(children: [
          Text('The export did not finish: $_detail', textAlign: TextAlign.center),
          const SizedBox(height: 14),
          _main('Change settings', () => setState(() => _stage = _Stage.choose)),
        ]);
      case _Stage.choose:
        final plan = _format == 'mp4' ? _plan : null;
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            _choice('Video', _format == 'mp4', () => setState(() => _format = 'mp4')),
            _choice('GIF', _format == 'gif', () => setState(() => _format = 'gif')),
            _choice('MP3', _format == 'mp3', () => setState(() => _format = 'mp3')),
            _choice('Cover', false, _cover),
          ]),
          if (plan != null) ...[
            const SizedBox(height: 12),
            _label('Resolution'),
            Row(children: [
              for (final r in const ['720p', '750p', '1080p', '2K', '4K'])
                _choice(r, _resolution == r, _supported(r)
                    ? () => setState(() => _resolution = r)
                    : () => toast(context, 'This phone cannot make $r videos.', above: 92), !_supported(r)),
            ]),
            const SizedBox(height: 12),
            _label('Frame rate and format'),
            Row(children: [
              for (final f in const [24, 30, 60]) _choice('$f', _fps == f, () => setState(() => _fps = f)),
              const SizedBox(width: 10),
              _choice('H.264', !_hevc, () => setState(() => _hevc = false)),
              _choice('HEVC', _hevc, _c.app.hevc
                  ? () => setState(() => _hevc = true)
                  : () => toast(context, 'This phone cannot make HEVC videos.', above: 92), !_c.app.hevc),
            ]),
            Row(children: [
              const Text('Bitrate'),
              Expanded(
                  child: Slider(value: _quality, min: .3, max: 3, onChanged: (v) => setState(() => _quality = v))),
              Text('${((plan['videoKbps'] as num) / 1000).toStringAsFixed(1)} Mbit/s', style: const TextStyle(fontSize: 12.5)),
            ]),
            Text('A higher frame rate does not add new frames to slower videos.',
                style: TextStyle(fontSize: 12, color: Look.black.dim)),
          ] else
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: Text(
                  _format == 'gif'
                      ? 'A silent, repeating picture, ${_gifSize.w} × ${_gifSize.h}, the first ${(_lastUs / 1e6).toStringAsFixed(0)} seconds.'
                      : 'Only the sound, 192 kbit/s.',
                  style: TextStyle(color: Look.black.dim)),
            ),
          if (_format == 'mp4' && _longerSound)
            SwitchListTile(
              contentPadding: EdgeInsets.zero, dense: true, value: _endWithPictures, onChanged: (v) => setState(() => _endWithPictures = v),
              title: const Text('End with the last picture', style: TextStyle(fontSize: 14)),
              subtitle: Text('The sound is ${((_c.project.durationUs - _picturesUs) / 1e6).round()} s longer. When off, the screen stays black there.', style: TextStyle(fontSize: 12, color: Look.black.dim)),
            ),
          const SizedBox(height: 14),
          _main('Export  ·  about ${p.fileSize(_bytes)}', _start),
        ]);
    }
  }

  Future<void> _cover() async {
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => CoverScreen(controller: _c)));
    if (mounted) setState(() {});
  }

  Widget _label(String t) => Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(t, style: const TextStyle(fontWeight: FontWeight.w600)));

  Widget _main(String t, VoidCallback onTap) => SizedBox(
        width: double.infinity,
        height: 50,
        child: FilledButton(
          onPressed: onTap,
          style: FilledButton.styleFrom(backgroundColor: kBlue, foregroundColor: Colors.black),
          child: Text(t, style: const TextStyle(fontWeight: FontWeight.w700)),
        ),
      );

  Widget _choice(String t, bool on, VoidCallback? onTap, [bool off = false]) => Expanded(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 3),
          child: Semantics(
            button: true,
            selected: on,
            child: Material(
              color: on ? Colors.white : Look.black.card,
              borderRadius: BorderRadius.circular(12),
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: onTap,
                child: SizedBox(
                  height: 46,
                  child: FittedBox(fit: BoxFit.scaleDown, child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Text(t,
                        style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            color: on
                                ? Colors.black
                                : off || onTap == null
                                    ? Look.black.dim
                                    : Colors.white)),
                  ])),
                ),
              ),
            ),
          ),
        ),
      );
}

/// A glowing stroke that runs clockwise from the top centre around the rounded box.
class _GlowRing extends CustomPainter {
  final double progress;
  const _GlowRing(this.progress);

  @override
  void paint(Canvas canvas, Size size) {
    const r = Radius.circular(24);
    final box = Offset.zero & size;
    canvas.drawRRect(
        RRect.fromRectAndRadius(box, r),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = Colors.white24);
    if (progress <= 0) return;
    final path = Path()
      ..moveTo(size.width / 2, 0)
      ..lineTo(size.width - 24, 0)
      ..arcToPoint(Offset(size.width, 24), radius: r)
      ..lineTo(size.width, size.height - 24)
      ..arcToPoint(Offset(size.width - 24, size.height), radius: r)
      ..lineTo(24, size.height)
      ..arcToPoint(Offset(0, size.height - 24), radius: r)
      ..lineTo(0, 24)
      ..arcToPoint(const Offset(24, 0), radius: r)
      ..close();
    final metric = path.computeMetrics().first;
    final done = metric.extractPath(0, metric.length * progress.clamp(0, 1));
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..shader = const SweepGradient(
              colors: [kBlue, kViolet, kPink, kBlue], transform: GradientRotation(-math.pi / 2))
          .createShader(box);
    canvas.drawPath(
        done,
        paint
          ..strokeWidth = 14
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 12));
    canvas.drawPath(
        done,
        paint
          ..strokeWidth = 5
          ..maskFilter = null);
  }

  @override
  bool shouldRepaint(_GlowRing old) => old.progress != progress;
}
