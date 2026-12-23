import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:gal/gal.dart';

import '../core/editor_controller.dart';
import '../core/look.dart';
import '../core/project.dart' as p;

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
  _Stage _stage = _Stage.choose;
  double _progress = 0;
  String _detail = '';

  EditorController get _c => widget.controller;
  bool _supported(String r) => int.parse(r.replaceAll('p', '')) <= _c.app.maxShortSide;

  @override
  void initState() {
    super.initState();
    _sub = _events.receiveBroadcastStream().listen(_onEvent, onError: (_) {});
  }

  @override
  void dispose() {
    if (_stage == _Stage.working) unawaited(_channel.invokeMethod('cancel'));
    unawaited(_sub.cancel());
    super.dispose();
  }

  Map<String, dynamic> get _plan =>
      _c.engine.run('getExportPlan', {'resolution': _resolution, 'fps': _fps});

  Future<void> _start() async {
    final plan = _plan;
    setState(() {
      _stage = _Stage.working;
      _progress = 0;
    });
    try {
      // Written to a temporary file first; only a finished video reaches the gallery.
      await _channel.invokeMethod('start', {
        'json': jsonEncode(_c.project.json), 'codec': 'h264',
        'width': plan['width'], 'height': plan['height'], 'fps': _fps,
        'bitrate': ((plan['videoKbps'] as num) * 1000).round(),
        'path': '${_c.app.cache.path}/export/Cutvex_${DateTime.now().millisecondsSinceEpoch}.mp4',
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
          if (!await Gal.hasAccess(toAlbum: true)) await Gal.requestAccess(toAlbum: true);
          await Gal.putVideo(file.path, album: 'Cutvex');
        } on GalException catch (x) {
          _fail('the gallery did not accept the video (${x.type.message})');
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
          _detail = '$w × $h, ${p.fileSize(e['bytes'] as int)}';
        });
    }
  }

  Future<void> _cancel() async {
    setState(() => _stage = _Stage.choose);
    await _channel.invokeMethod('cancel');
  }

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: _stage != _Stage.working,
        onPopInvokedWithResult: (popped, _) {
          if (!popped) toast(context, 'Tap Cancel export to stop first.');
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
              Expanded(child: Padding(padding: const EdgeInsets.all(28), child: Center(child: _box()))),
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
                Image.file(File(_c.app.coverPath(_c.draftId)),
                    fit: BoxFit.contain, errorBuilder: (_, __, ___) => const SizedBox.shrink()),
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
          const Text('Saved to your gallery', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          Text(_detail, style: TextStyle(color: Look.black.dim)),
          const SizedBox(height: 14),
          _main('Back to editor', () => Navigator.of(context).pop()),
        ]);
      case _Stage.failed:
        return Column(children: [
          Text('The export did not finish: $_detail', textAlign: TextAlign.center),
          const SizedBox(height: 14),
          _main('Change settings', () => setState(() => _stage = _Stage.choose)),
        ]);
      case _Stage.choose:
        final plan = _plan;
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _label('Resolution'),
          Row(children: [
            for (final r in const ['720p', '750p', '1080p'])
              _choice(r, _resolution == r, _supported(r) ? () => setState(() => _resolution = r) : null),
            _choice('2K', false, () => notYet(context, '2K export', 6), 6),
            _choice('4K', false, () => notYet(context, '4K export', 6), 6),
          ]),
          const SizedBox(height: 14),
          _label('Frame rate'),
          Row(children: [
            for (final f in const [24, 30, 60])
              _choice('$f fps', _fps == f, () => setState(() => _fps = f)),
          ]),
          const SizedBox(height: 8),
          Text('A higher frame rate does not add new frames to slower videos.',
              style: TextStyle(fontSize: 12, color: Look.black.dim)),
          const SizedBox(height: 16),
          _main('Export  ·  about ${p.fileSize(plan['estimatedBytes'] as int)}', _start),
        ]);
    }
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

  Widget _choice(String t, bool on, VoidCallback? onTap, [int phase = 0]) => Expanded(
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
                                : phase > 0 || onTap == null
                                    ? Look.black.dim
                                    : Colors.white)),
                    if (phase > 0) PhaseTag(phase, color: Look.black.dim),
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
