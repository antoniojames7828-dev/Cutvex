import 'dart:math' as math;
import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'layers.dart';
/// One block on the upper tracks (overlay, text or audio).
class TimelineLayer {
  final String id;
  final TrackKind kind;
  final String label;
  final double start;
  final double duration;
  final Color fill;
  final Color border;
  final IconData icon;
  final bool waveform;

  const TimelineLayer({
    required this.id,
    required this.kind,
    required this.label,
    required this.start,
    required this.duration,
    required this.fill,
    required this.border,
    required this.icon,
    this.waveform = false,
    });

  Duration get effectiveDuration =>
      Duration(milliseconds: (duration * 1000).round());
  bool get transitionToHere => false;
  double get speed => 1.0;
  List<dynamic> get thumbnails => const [];
}

class _Span {
  double start;
  double dur;
  _Span(this.start, this.dur);
}

class _Lane {
  final TrackKind kind;
  final List<TimelineLayer> items = [];
  _Lane(this.kind);
}

/// Multi-track timeline with a fixed centre playhead.
///
///  * Any number of overlay / text / audio layers; overlapping layers are
///    stacked into extra lanes automatically.
///  * The playhead is a [ValueNotifier], so scrubbing and playback never
///    rebuild the parent screen.
///  * Track content is cached in a [RepaintBoundary] and only translated while
///    the playhead moves.
///  * Scrubbing starts the moment the finger moves (no dead zone) and ends
///    with a friction fling.
class CutVexTimeline extends StatefulWidget {
 final List<TimelineLayer> clips;
  final int selectedIndex;
  final List<TimelineLayer> layers;
  final String? selectedLayerId;
  final ValueNotifier<double> playhead;
  final double totalSeconds;

  final ValueChanged<double> onSeek;
  final VoidCallback onScrubStart;
  final ValueChanged<int> onClipTap;
  final ValueChanged<String?> onLayerSelect;
  final ValueChanged<String> onLayerTap;
  final void Function(String id, double start, double duration)
      onLayerChanged;
  final VoidCallback onAddAudio;
  final VoidCallback onTrimBegin;
  final void Function(int index, bool leftEdge, double dxSec) onTrimClip;
  final ValueChanged<int> onTransitionTap;
  final VoidCallback onAddClip;

  const CutVexTimeline({
    super.key,
    required this.clips,
    required this.selectedIndex,
    required this.layers,
    required this.selectedLayerId,
    required this.playhead,
    required this.totalSeconds,
    required this.onSeek,
    required this.onScrubStart,
    required this.onClipTap,
    required this.onLayerSelect,
    required this.onLayerTap,
    required this.onLayerChanged,
    required this.onAddAudio,
    required this.onTrimBegin,
    required this.onTrimClip,
    required this.onTransitionTap,
    required this.onAddClip,
  });

  @override
  State<CutVexTimeline> createState() => _CutVexTimelineState();
}

class _CutVexTimelineState extends State<CutVexTimeline>
    with SingleTickerProviderStateMixin {
  static const double _minPps = 6.0;
  static const double _maxPps = 400.0;
  static const double _mainH = 56.0;
  static const double _layerH = 28.0;
  static const double _gap = 5.0;
  static const double _handleW = 14.0;
  static const double _snapPx = 7.0;
  static const double _minLayerSec = 0.3;

  double _pps = 52.0;
  double _scaleStartPps = 52.0;
  double _scaleBase = 1.0;
  int _lastPointers = 0;
  double _rawPos = 0.0;
  double? _lastSnap;

  late final AnimationController _inertia;

  final Map<String, _Span> _live = {};
  double _dragAccum = 0.0;
  double _dragStart0 = 0.0;
  double _dragDur0 = 0.0;

  @override
  void initState() {
    super.initState();
    _inertia = AnimationController.unbounded(vsync: this);
    _inertia.addListener(() {
      if (!_inertia.isAnimating) return;
      final t = _inertia.value;
      final total = widget.totalSeconds;
      if (t <= 0 || t >= total) {
        _inertia.stop();
        widget.onSeek(t.clamp(0.0, total));
        return;
      }
      widget.onSeek(t);
    });
  }

  @override
  void dispose() {
    _inertia.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------------- lanes

  List<_Lane> _computeLanes() {
    final lanes = <_Lane>[];
    for (final kind in TrackKind.values) {
      final items = widget.layers.where((l) => l.kind == kind).toList()
        ..sort((a, b) => a.start != b.start
            ? a.start.compareTo(b.start)
            : a.id.compareTo(b.id));
      final kindLanes = <_Lane>[];
      final ends = <double>[];
      for (final it in items) {
        int li = ends.indexWhere((e) => e <= it.start + 0.0001);
        if (li < 0) {
          ends.add(0.0);
          kindLanes.add(_Lane(kind));
          li = ends.length - 1;
        }
        ends[li] = it.start + it.duration;
        kindLanes[li].items.add(it);
      }
      // Empty audio lane keeps the "Add audio" pill visible.
      if (kind == TrackKind.audio && kindLanes.isEmpty) {
        kindLanes.add(_Lane(kind));
      }
      lanes.addAll(kindLanes);
    }
    return lanes;
  }

  // ---------------------------------------------------------------- snapping

  List<double> _snapPoints({String? exclude, bool playhead = false}) {
    final pts = <double>[0.0, widget.totalSeconds];
    if (playhead) pts.add(widget.playhead.value);
    double acc = 0.0;
    for (final c in widget.clips) {
      acc += c.effectiveDuration;
      pts.add(acc);
    }
    for (final l in widget.layers) {
      if (l.id == exclude) continue;
      pts
        ..add(l.start)
        ..add(l.start + l.duration);
    }
    return pts;
  }

  double _snapEdge(double t, {String? exclude, bool playhead = false}) {
    for (final p in _snapPoints(exclude: exclude, playhead: playhead)) {
      if ((p - t).abs() * _pps < _snapPx) {
        if (_lastSnap != p) {
          HapticFeedback.selectionClick();
          _lastSnap = p;
        }
        return p;
      }
    }
    _lastSnap = null;
    return t;
  }

  // ------------------------------------------------------ scrub / pinch zoom

  void _onDragStart(DragStartDetails d) {
    _inertia.stop();
    _rawPos = widget.playhead.value;
    widget.onScrubStart();
  }

  void _onDragUpdate(DragUpdateDetails d) {
    _rawPos -= d.delta.dx / _pps;
    _rawPos = _rawPos.clamp(0.0, widget.totalSeconds);
    widget.onSeek(_snapEdge(_rawPos));
  }

  void _onDragEnd(DragEndDetails d) {
    final v = -d.velocity.pixelsPerSecond.dx / _pps;
    if (v.abs() < 0.6 || widget.totalSeconds <= 0) return;
    _inertia.animateWith(
      FrictionSimulation(0.09, widget.playhead.value, v),
    );
  }

  void _onScaleStart(ScaleStartDetails d) {
    _lastPointers = d.pointerCount;
    if (d.pointerCount >= 2) {
      _inertia.stop();
      widget.onScrubStart();
    }
    _scaleStartPps = _pps;
    _scaleBase = 1.0;
  }

  void _onScaleUpdate(ScaleUpdateDetails d) {
    if (d.pointerCount < 2) {
      _lastPointers = d.pointerCount;
      return;
    }
    if (_lastPointers < 2) {
      _scaleStartPps = _pps;
      _scaleBase = d.scale == 0 ? 1.0 : d.scale;
    }
    _lastPointers = d.pointerCount;
    final np =
        (_scaleStartPps * (d.scale / _scaleBase)).clamp(_minPps, _maxPps);
    if (np != _pps) setState(() => _pps = np);
  }

  // ------------------------------------------------------------ layer drags

  void _beginLayerDrag(TimelineLayer l) {
    _dragAccum = 0.0;
    _dragStart0 = l.start;
    _dragDur0 = l.duration;
    setState(() => _live[l.id] = _Span(l.start, l.duration));
  }

  /// mode: 0 = move, 1 = trim left edge, 2 = trim right edge
  void _updateLayerDrag(TimelineLayer l, double dxPx, int mode) {
    _dragAccum += dxPx / _pps;
    final total = widget.totalSeconds;
    double s = _dragStart0;
    double d = _dragDur0;

    if (mode == 0) {
      s = math.max(0.0, _dragStart0 + _dragAccum);
      if (total > 0) s = math.min(s, math.max(0.0, total - d));
      final s1 = _snapEdge(s, exclude: l.id, playhead: true);
      if (s1 != s) {
        s = s1;
      } else {
        final e1 = _snapEdge(s + d, exclude: l.id, playhead: true);
        if (e1 != s + d) s = math.max(0.0, e1 - d);
      }
    } else if (mode == 1) {
      final end = _dragStart0 + _dragDur0;
      final maxS = math.max(0.0, end - _minLayerSec);
      s = (_dragStart0 + _dragAccum).clamp(0.0, maxS);
      s = _snapEdge(s, exclude: l.id, playhead: true).clamp(0.0, maxS);
      d = end - s;
    } else {
      double e = _dragStart0 + _dragDur0 + _dragAccum;
      e = _snapEdge(e, exclude: l.id, playhead: true);
      if (total > 0) e = math.min(e, total);
      e = math.max(e, s + _minLayerSec);
      d = e - s;
    }
    setState(() => _live[l.id] = _Span(s, d));
  }

  void _endLayerDrag(TimelineLayer l) {
    final span = _live[l.id];
    if (span != null) widget.onLayerChanged(l.id, span.start, span.dur);
    setState(() => _live.remove(l.id));
    _lastSnap = null;
  }

  // ------------------------------------------------------------------ build

  @override
  Widget build(BuildContext context) {
    final lanes = _computeLanes();
    return LayoutBuilder(builder: (context, box) {
      final w = box.maxWidth;
      final center = w / 2;
      final contentW = widget.totalSeconds * _pps + 90;
      final contentH = 6 + _mainH + lanes.length * (_gap + _layerH) + 12;

      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        dragStartBehavior: DragStartBehavior.down,
        onTap: () => widget.onLayerSelect(null),
        onHorizontalDragStart: _onDragStart,
        onHorizontalDragUpdate: _onDragUpdate,
        onHorizontalDragEnd: _onDragEnd,
        onScaleStart: _onScaleStart,
        onScaleUpdate: _onScaleUpdate,
        child: Container(
          color: const Color(0xFF111116),
          child: Column(
            children: [
              SizedBox(
                height: 24,
                width: double.infinity,
                child: CustomPaint(
                  painter: _RulerPainter(widget.playhead, _pps),
                ),
              ),
              Expanded(
                child: LayoutBuilder(builder: (context, vp) {
                  return Stack(
                    clipBehavior: Clip.hardEdge,
                    children: [
                      Positioned.fill(
                        child: SingleChildScrollView(
                          physics: const ClampingScrollPhysics(),
                          child: SizedBox(
                            width: w,
                            height: math.max(contentH, vp.maxHeight),
                            child: OverflowBox(
                              alignment: Alignment.topLeft,
                              minWidth: 0,
                              maxWidth: double.infinity,
                              minHeight: 0,
                              maxHeight: double.infinity,
                              child: ValueListenableBuilder<double>(
                                valueListenable: widget.playhead,
                                child: RepaintBoundary(
                                  child: _buildContent(contentW, lanes),
                                ),
                                builder: (_, t, child) => Transform.translate(
                                  offset: Offset(center - t * _pps, 0),
                                  child: child,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      // Fixed centre playhead
                      IgnorePointer(
                        child: Center(
                          child: Container(
                            width: 2,
                            height: double.infinity,
                            decoration: BoxDecoration(
                              color: Colors.white,
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withOpacity(0.6),
                                  blurRadius: 3,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      // Fit-to-screen zoom button
                      Positioned(
                        right: 8,
                        bottom: 8,
                        child: Material(
                          color: const Color(0xCC1A1A22),
                          shape: const CircleBorder(),
                          child: InkWell(
                            customBorder: const CircleBorder(),
                            onTap: () {
                              final total = math.max(widget.totalSeconds, 1.0);
                              setState(() => _pps =
                                  (w * 0.7 / total).clamp(_minPps, _maxPps));
                            },
                            child: const Padding(
                              padding: EdgeInsets.all(7),
                              child: Icon(Icons.zoom_out_map,
                                  size: 16, color: Colors.white70),
                            ),
                          ),
                        ),
                      ),
                    ],
                  );
                }),
              ),
            ],
          ),
        ),
      );
    });
  }

  Widget _buildContent(double contentW, List<_Lane> lanes) {
    return SizedBox(
      width: contentW,
      child: Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(height: _mainH, width: contentW, child: _mainTrack()),
            for (final lane in lanes) ...[
              const SizedBox(height: _gap),
              _laneRow(contentW, lane),
            ],
          ],
        ),
      ),
    );
  }

  // ------------------------------------------------------------- main track

  Widget _mainTrack() {
    final children = <Widget>[];
    final transitions = <Widget>[];
    double acc = 0.0;

    for (int i = 0; i < widget.clips.length; i++) {
      final c = widget.clips[i];
      final x = acc * _pps;
      final w = math.max(18.0, c.effectiveDuration * _pps);
      children.add(Positioned(
        left: x + 1,
        top: 0,
        width: w - 2,
        height: _mainH,
        child: _clipTile(i),
      ));
      if (i > 0) {
       final hasTr = c.transitionToHere;
        transitions.add(Positioned(
          left: x - 11,
          top: (_mainH - 22) / 2,
          child: GestureDetector(
            onTap: () => widget.onTransitionTap(i),
            child: Container(
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                color: hasTr ? const Color(0xFF00E5FF) : Colors.white,
                borderRadius: BorderRadius.circular(6),
                boxShadow: const [
                  BoxShadow(color: Colors.black54, blurRadius: 4),
                ],
              ),
              child: const Icon(Icons.compare_arrows,
                  size: 14, color: Colors.black),
            ),
          ),
        ));
      }
      acc += c.effectiveDuration;
    }

    children.addAll(transitions);
    children.add(Positioned(
      left: acc * _pps + 10,
      top: 0,
      width: 44,
      height: _mainH,
      child: GestureDetector(
        onTap: widget.onAddClip,
        child: Container(
          decoration: BoxDecoration(
            color: const Color(0xFF00E5FF),
            borderRadius: BorderRadius.circular(8),
          ),
          child: const Icon(Icons.add, color: Colors.black, size: 26),
        ),
      ),
    ));

    return Stack(clipBehavior: Clip.none, children: children);
  }

  Widget _clipTile(int i) {
    final clip = widget.clips[i];
    final sel = widget.selectedIndex == i && widget.selectedLayerId == null;
    final speedTxt =
        clip.speed == 1.0 ? '' : '  ${clip.speed.toStringAsFixed(1)}x';

    return GestureDetector(
      onTap: () => widget.onClipTap(i),
      child: Container(
        decoration: BoxDecoration(
          color: const Color(0xFF1F1F28),
          borderRadius: BorderRadius.circular(7),
          border: Border.all(
            color: sel ? Colors.white : Colors.white12,
            width: sel ? 2.2 : 1,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Row(
              children: clip.thumbnails
                  .map((bytes) => Expanded(
                        child: bytes != null
                            ? Image.memory(bytes,
                                height: _mainH,
                                fit: BoxFit.cover,
                                gaplessPlayback: true)
                            : Container(color: Colors.white10),
                      ))
                  .toList(),
            ),
            Positioned(
              left: 6,
              bottom: 4,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                decoration: BoxDecoration(
                  color: Colors.black54,
                  borderRadius: BorderRadius.circular(3),
                ),
                child: Text(
                  '${clip.effectiveDuration.toStringAsFixed(1)}s$speedTxt',
                  style: const TextStyle(fontSize: 9, color: Colors.white),
                ),
              ),
            ),
            if (sel) ...[
              _clipHandle(i, true),
              _clipHandle(i, false),
            ],
          ],
        ),
      ),
    );
  }

  Widget _clipHandle(int i, bool leftEdge) {
    return Positioned(
      left: leftEdge ? 0 : null,
      right: leftEdge ? null : 0,
      top: 0,
      bottom: 0,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        dragStartBehavior: DragStartBehavior.down,
        onHorizontalDragStart: (_) => widget.onTrimBegin(),
        onHorizontalDragUpdate: (d) =>
            widget.onTrimClip(i, leftEdge, d.delta.dx / _pps),
        child: Container(
          width: _handleW,
          color: Colors.white,
          alignment: Alignment.center,
          child: Container(width: 2, height: 18, color: Colors.black38),
        ),
      ),
    );
  }

  // ----------------------------------------------------------- layer lanes

  Widget _laneRow(double contentW, _Lane lane) {
    return SizedBox(
      height: _layerH,
      width: contentW,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          for (final l in lane.items) _layerBar(l),
          if (lane.items.isEmpty && lane.kind == TrackKind.audio)
            Positioned(
              left: 0,
              top: 0,
              bottom: 0,
              child: GestureDetector(
                onTap: widget.onAddAudio,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  decoration: BoxDecoration(
                    color: const Color(0xFF1A1A22),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: Colors.white12),
                  ),
                  alignment: Alignment.center,
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.music_note, size: 14, color: Color(0xFF00E5FF)),
                      SizedBox(width: 6),
                      Text('Add audio',
                          style: TextStyle(fontSize: 11, color: Colors.white70)),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _layerBar(TimelineLayer l) {
    final span = _live[l.id];
    final s = span?.start ?? l.start;
    final d = span?.dur ?? l.duration;
    final sel = widget.selectedLayerId == l.id;

    return Positioned(
      left: s * _pps,
      width: math.max(26.0, d * _pps),
      top: 0,
      bottom: 0,
      child: GestureDetector(
        dragStartBehavior: DragStartBehavior.down,
        onTap: () {
          if (sel) {
            widget.onLayerTap(l.id);
          } else {
            widget.onLayerSelect(l.id);
          }
        },
        // Body drag only when selected, so unselected bars still scrub.
        onHorizontalDragStart: sel ? (_) => _beginLayerDrag(l) : null,
        onHorizontalDragUpdate:
            sel ? (det) => _updateLayerDrag(l, det.delta.dx, 0) : null,
        onHorizontalDragEnd: sel ? (_) => _endLayerDrag(l) : null,
        onHorizontalDragCancel: sel ? () => _endLayerDrag(l) : null,
        child: Container(
          decoration: BoxDecoration(
            color: l.fill,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(
              color: sel ? Colors.white : l.border,
              width: sel ? 2 : 1,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (l.waveform)
                CustomPaint(
                  painter: _WavePainter(
                      l.border.withOpacity(0.55), l.label.hashCode % 97),
                ),
              Padding(
                padding: const EdgeInsets.only(left: 18, right: 18),
                child: Row(
                  children: [
                    Icon(l.icon, size: 12, color: Colors.white),
                    const SizedBox(width: 5),
                    Expanded(
                      child: Text(
                        l.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 11, color: Colors.white),
                      ),
                    ),
                  ],
                ),
              ),
              if (sel) ...[
                _layerHandle(l, true),
                _layerHandle(l, false),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _layerHandle(TimelineLayer l, bool leftEdge) {
    return Positioned(
      left: leftEdge ? 0 : null,
      right: leftEdge ? null : 0,
      top: 0,
      bottom: 0,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        dragStartBehavior: DragStartBehavior.down,
        onHorizontalDragStart: (_) => _beginLayerDrag(l),
        onHorizontalDragUpdate: (d) =>
            _updateLayerDrag(l, d.delta.dx, leftEdge ? 1 : 2),
        onHorizontalDragEnd: (_) => _endLayerDrag(l),
        onHorizontalDragCancel: () => _endLayerDrag(l),
        child: Container(
          width: 12,
          color: Colors.white,
          alignment: Alignment.center,
          child: Container(width: 2, height: 12, color: Colors.black38),
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------ painters

class _RulerPainter extends CustomPainter {
  _RulerPainter(this.playhead, this.pps) : super(repaint: playhead);

  final ValueListenable<double> playhead;
  final double pps;

  static const List<double> _steps = [
    0.1, 0.2, 0.5, 1.0, 2.0, 5.0, 10.0, 15.0, 30.0, 60.0, 120.0, 300.0,
  ];

  static String _label(double t, double step) {
    if (step < 1) return '${t.toStringAsFixed(1)}s';
    final ti = (t + 0.001).floor();
    final m = (ti ~/ 60).toString().padLeft(2, '0');
    final s = (ti % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.width / 2;
    final ph = playhead.value;

    double step = _steps.last;
    for (final s in _steps) {
      if (s * pps >= 64) {
        step = s;
        break;
      }
    }
    final minor = step / 5;
    final t0 = ph - center / pps;
    final t1 = ph + center / pps;
    final int k0 = math.max<int>(0, (t0 / minor).floor());
    final k1 = (t1 / minor).ceil();

    final minorPaint = Paint()
      ..color = Colors.white24
      ..strokeWidth = 1;
    final majorPaint = Paint()
      ..color = Colors.white54
      ..strokeWidth = 1;

    for (int k = k0; k <= k1; k++) {
      final t = k * minor;
      final x = center + (t - ph) * pps;
      final isMajor = k % 5 == 0;
      canvas.drawLine(
        Offset(x, size.height),
        Offset(x, size.height - (isMajor ? 9 : 4)),
        isMajor ? majorPaint : minorPaint,
      );
      if (isMajor) {
        final tp = TextPainter(
          text: TextSpan(
            text: _label(t, step),
            style: const TextStyle(color: Colors.white54, fontSize: 9),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, Offset(x + 3, 3));
      }
    }
  }

  @override
  bool shouldRepaint(covariant _RulerPainter old) => old.pps != pps;
}

class _WavePainter extends CustomPainter {
  _WavePainter(this.color, this.seed);

  final Color color;
  final int seed;

  @override
  void paint(Canvas canvas, Size size) {
    final n = math.min(3000, (size.width / 3).floor());
    if (n <= 0) return;
    final gap = size.width / n;
    final p = Paint()
      ..color = color
      ..strokeWidth = math.max(1.0, gap * 0.55)
      ..strokeCap = StrokeCap.round;
    for (int i = 0; i < n; i++) {
      final v = (math.sin(i * 0.37 + seed) * 0.5 +
              math.sin(i * 0.11 + seed * 0.3) * 0.5)
          .abs();
      final h = (0.2 + 0.8 * v) * size.height * 0.7;
      final x = gap * i + gap / 2;
      canvas.drawLine(
        Offset(x, (size.height - h) / 2),
        Offset(x, (size.height + h) / 2),
        p,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _WavePainter old) =>
      old.color != color || old.seed != seed;
}
