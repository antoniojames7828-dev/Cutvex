import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/caption_styles.dart';
import '../core/editor_controller.dart';
import '../core/fonts.dart';
import '../core/media.dart';
import '../core/project.dart' as p;
import '../core/smart.dart';
import '../core/snap.dart';
import 'cutout_panels.dart';
import 'parts.dart';
import 'sticker_sheet.dart';

/// The live picture. A selected layer can be moved, scaled and turned with the fingers.
class PreviewView extends StatefulWidget {
  final EditorController controller;

  /// Set while the user draws on the picture.
  final Pen? pen;
  final VoidCallback onPen;

  /// The clip whose edges are being cropped, or null.
  final String? cropping;

  /// The clip whose mask is moved with the fingers, or null.
  final String? masking;

  /// Leaves out the frame and its buttons, so that nothing lies over the picture while the user types.
  final bool quiet;
  final ValueChanged<String>? onError;
  const PreviewView({super.key, required this.controller, this.pen, required this.onPen, this.cropping, this.masking, this.quiet = false, this.onError});
  @override
  State<PreviewView> createState() => _PreviewViewState();
}

class _PreviewViewState extends State<PreviewView> {
  Offset _move = Offset.zero;
  double _scale = 1, _turn = 0;
  bool _busy = false;

  EditorController get _c => widget.controller;

  Rect _box(p.Clip c, Size s) {
    final at = _at(c);
    double prop(String n) => c.valueAt(n, at);
    final canvas = _c.project.aspect;
    if (c.isText) {
      final style = c.style;
      if (_letters(c) case final Rect ink) {
        // Measured by the code that draws the letters: it fits every style, with edges, shadows and boxes.
        final k = prop('scale') * _scale * s.shortestSide, turn = prop('rotation') + _turn;
        final middle = Offset((prop('x') + .5) * s.width, (prop('y') + .5) * s.height) + _move;
        return Rect.fromCenter(center: middle + _turned(ink.center * k, turn), width: math.max(40, ink.width * k + 18), height: math.max(30, ink.height * k + 16));
      }
      final most = (style['perLine'] as num?)?.toInt() ?? 0, words = c.text.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
      if (most > 0 && style['wordMode'] != 'only' && words.isNotEmpty) return _hanging(c, s, words, most);
      final t = TextPainter(
        text: TextSpan(
            text: c.text,
            style: fontStyle(style['font'] as String? ?? '', bold: style['bold'] as bool? ?? true)
                .copyWith(fontSize: ((style['size'] as num?)?.toDouble() ?? .09) * s.shortestSide)),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: s.width * .92);
      final k = prop('scale') * _scale;
      return Rect.fromCenter(
          center: Offset((prop('x') + .5) * s.width + _move.dx, (prop('y') + .5) * s.height + _move.dy),
          width: math.max(40, t.width * k + 16),
          height: math.max(30, t.height * k + 10));
    }
    final k = prop('scale') * _scale;
    final w = (c.shownAspect >= canvas ? 1.0 : c.shownAspect / canvas) * k * s.width;
    final h = (c.shownAspect >= canvas ? canvas / c.shownAspect : 1.0) * k * s.height;
    return Rect.fromCenter(
        center: Offset((prop('x') + .5) * s.width + _move.dx, (prop('y') + .5) * s.height + _move.dy),
        width: w,
        height: h);
  }

  // The measured letters of every text and style seen so far. Until a new one is measured, the one before stands in.
  final _ink = <String, List<(int, Rect)>?>{};
  final _inkOf = <String, List<(int, Rect)>>{};
  bool _measuring = false;

  Rect? _letters(p.Clip c) {
    final style = jsonEncode(c.style), aspect = _c.project.aspect, key = '$aspect $style ${c.text}';
    if (_ink.containsKey(key)) {
      final r = _ink[key];
      if (r != null) _inkOf[c.id] = r;
      return _group(r, c);
    }
    if (!_measuring) unawaited(_measure(key, c.text, style, aspect));
    return _group(_inkOf[c.id], c);
  }

  Rect? _group(List<(int, Rect)>? all, p.Clip c) {
    final at = _at(c);
    return all == null ? null : all.lastWhere((g) => g.$1 <= at, orElse: () => all.first).$2;
  }

  Future<void> _measure(String key, String text, String style, double aspect) async {
    _measuring = true;
    List<(int, Rect)>? r;
    try {
      r = await Media.textBox(text, style, aspect);
    } catch (_) {
      // The frame is then worked out from the font alone.
    }
    _measuring = false;
    if (!mounted) return;
    if (_ink.length > 200) _ink.clear();
    setState(() => _ink[key] = r);
  }

  /// A caption whose lines have fixed places and hang on the first one, as Lettering.kt draws it.
  Rect _hanging(p.Clip c, Size s, List<String> words, int most) {
    final style = c.style, at = _at(c);
    double n(String k, double d) => (style[k] as num?)?.toDouble() ?? d;
    final face = fontStyle(style['font'] as String? ?? '', bold: style['bold'] as bool? ?? true).copyWith(fontSize: 100, letterSpacing: n('spacing', 0) * 100);
    double wide(String t) {
      final p = TextPainter(text: TextSpan(text: style['caps'] == true ? t.toUpperCase() : t, style: face), textDirection: TextDirection.ltr)..layout();
      final w = p.width;
      p.dispose();
      return w;
    }

    final size = n('size', .09) * s.shortestSide, all = [for (final w in words) wide(w)], gap = wide('a a') - wide('aa');
    final rows = wordRows(all, gap, n('wide', .92) * s.width / size * 100, most);
    var widest = 0.0, i = 0;
    for (final k in rows) {
      widest = math.max(widest, all.sublist(i, i + k).fold(0.0, (a, b) => a + b) + gap * (k - 1));
      i += k;
    }
    final k = c.valueAt('scale', at) * _scale, fit = math.min(1.0, .94 * s.width / (widest * size / 100)), z = size * fit;
    final pitch = n('line', 0) > 0 ? n('line', 0) * s.shortestSide : z * 1.36, high = (rows.length - 1) * pitch + z * 1.3;
    final hangs = style['anchor'] == 'top', middle = Offset((c.valueAt('x', at) + .5) * s.width, (c.valueAt('y', at) + .5) * s.height) + _move;
    return Rect.fromCenter(
        center: hangs ? middle + _turned(Offset(0, (high / 2 - z * .65) * k), c.valueAt('rotation', at) + _turn) : middle,
        width: math.max(40, (widest * z / 100 + z * .5) * k),
        height: math.max(30, high * k));
  }

  void _update(p.Clip c, ScaleUpdateDetails d, Size s) {
    setState(() {
      _move += d.focalPointDelta;
      _scale = (d.scale).clamp(.02 / c.valueAt('scale', _at(c)), 20 / c.valueAt('scale', _at(c)));
      _turn = d.rotation * 180 / math.pi;
      // Snaps to the middle and to straight angles.
      final centre = Offset(c.valueAt('x', _at(c)) * s.width, c.valueAt('y', _at(c)) * s.height) + _move;
      _snap = Offset(centre.dx.abs() < 6 ? -centre.dx : 0, centre.dy.abs() < 6 ? -centre.dy : 0);
    });
    _c.nudge({
      'id': c.id,
      'x': (_move.dx + _snap.dx) / s.width,
      'y': (_move.dy + _snap.dy) / s.height,
      'scale': _scale,
      'rotation': _turn,
    });
  }

  Offset _snap = Offset.zero;

  int _at(p.Clip c) => (_c.playhead.value - c.startUs).clamp(0, c.durationUs).toInt();

  void _end(p.Clip c, Size s) {
    if (!_busy) return;
    var turn = c.valueAt('rotation', _at(c)) + _turn;
    final straight = (turn / 90).round() * 90.0;
    if ((turn - straight).abs() < 4) turn = straight;
    final x = c.valueAt('x', _at(c)) + (_move.dx + _snap.dx) / s.width, y = c.valueAt('y', _at(c)) + (_move.dy + _snap.dy) / s.height;
    final scale = c.valueAt('scale', _at(c)) * _scale;
    setState(() {
      _busy = false;
      _move = _snap = Offset.zero;
      _scale = 1;
      _turn = 0;
    });
    final to = {'x': x, 'y': y, 'scale': scale, 'rotation': turn};
    if (c.style['caption'] != true) {
      _c.pose(c, to);
      return;
    }
    // One movement of the hand is one step for Undo, even when a second finger joined on the way.
    final error = _c.poseCaption(c, to, join: _hand);
    if (error != null) widget.onError?.call(error);
  }

  // A caption is moved by touching it, whatever is selected.
  p.Clip? _held;
  Object _hand = Object();
  DateTime _let = DateTime(2000);

  void _begin(ScaleStartDetails d, Size s, bool edits, bool masking) {
    final again = DateTime.now().difference(_let).inMilliseconds < 400, before = _held?.id;
    final k = masking ? null : _c.captionSeen;
    final hit = k != null && (again && before == k.id || _c.selectedId == k.id || _box(k, s).inflate(d.pointerCount > 1 ? 60 : 14).contains(d.localFocalPoint));
    if (!again) _hand = Object();
    setState(() => _held = hit ? k : null);
    if (_held == null && !edits) return;
    if (_c.playing) _c.pause();
    _busy = true;
  }

  // --------------------------------------------------------------- lasso

  /// Lays the line that was just drawn onto the edges of the picture.
  Future<void> _snapLine(Pen pen) async {
    final stroke = pen.strokes.last, a = _c.project.aspect, f = File('${_c.app.cache.path}/lasso.jpg');
    final w = a >= 1 ? (480 * a).round() : 480, h = a >= 1 ? 480 : (480 / a).round();
    try {
      await Media.still(jsonEncode(_c.project.json), _c.playhead.value, w, h, f.path);
      if (!f.existsSync()) return;
      final codec = await ui.instantiateImageCodec(f.readAsBytesSync()), frame = await codec.getNextFrame();
      final px = await frame.image.toByteData();
      final iw = frame.image.width, ih = frame.image.height;
      frame.image.dispose();
      if (px == null || !mounted || !pen.strokes.contains(stroke)) return;
      stroke['points'] = snapToEdges((stroke['points']! as List<double>), px.buffer.asUint8List(), iw, ih);
      widget.onPen();
    } on PlatformException catch (_) {
      // The line stays as it was drawn.
    }
  }

  // ---------------------------------------------------------------- mask

  static String? _maskType(p.Clip c) {
    final t = (c.look['mask'] as Map?)?['type'] as String?;
    return t == null || t == 'paint' ? null : t;
  }

  Map<String, double>? _mask;   // while the fingers move it

  Map<String, double> _maskPose(p.Clip c) =>
      _mask ?? {for (final n in const ['maskX', 'maskY', 'maskSize', 'maskRotation']) n: c.valueAt(n, _at(c))};

  void _maskMove(p.Clip c, ScaleUpdateDetails d, Size s) {
    final r = _box(c, s), v = _turned(d.focalPointDelta, -c.valueAt('rotation', _at(c)));
    final was = _maskPose(c), start = {for (final n in const ['maskSize', 'maskRotation']) n: c.valueAt(n, _at(c))};
    setState(() => _mask = {
          'maskX': (was['maskX']! + v.dx / r.width).clamp(-1.0, 1.0),
          'maskY': (was['maskY']! + v.dy / r.height).clamp(-1.0, 1.0),
          'maskSize': (start['maskSize']! * d.scale).clamp(.05, 10.0),
          'maskRotation': start['maskRotation']! + d.rotation * 180 / math.pi,
        });
    _c.nudge({'id': c.id, 'x': 0, 'y': 0, 'scale': 1, 'rotation': 0, ..._mask!});
  }

  void _maskDone(p.Clip c) {
    final m = _mask;
    if (m == null) return;
    setState(() {
      _mask = null;
      _busy = false;
    });
    final error = _c.poseMask(c, m);
    if (error != null) widget.onError?.call(error);
  }

  /// The outline of the mask, where the renderer draws it.
  Widget _maskFrame(p.Clip c, Size s) {
    final m = c.look['mask'] as Map, r = _box(c, s), at = _maskPose(c), turn = c.valueAt('rotation', _at(c));
    final unit = r.shortestSide * at['maskSize']!, type = _maskType(c)!;
    double n(String x) => (m[x] as num?)?.toDouble() ?? .7;
    final middle = r.center + _turned(Offset(at['maskX']! * r.width, at['maskY']! * r.height), turn);
    final box = Rect.fromCenter(center: middle, width: (type == 'line' || type == 'band' ? 1 : n('w')) * unit, height: (type == 'line' ? .5 : n('h')) * unit);
    return ClipRect(
      child: Stack(children: [
        Positioned.fromRect(
          rect: box,
          child: IgnorePointer(
            child: Transform.rotate(angle: (turn + at['maskRotation']!) * math.pi / 180, child: CustomPaint(painter: MaskShape(type))),
          ),
        ),
      ]),
    );
  }

  // ----------------------------------------------------- corner handle

  Offset _from = Offset.zero, _middle = Offset.zero;

  void _grab(p.Clip c, Offset global, Rect r, RenderBox box) {
    if (_c.playing) _c.pause();
    _busy = true;
    _hand = Object();
    _held = null;
    _middle = box.localToGlobal(r.center);
    _from = global - _middle;
  }

  void _pull(p.Clip c, Offset global, Size s) {
    final v = global - _middle;
    if (_from.distance < 1) return;
    final now = c.valueAt('scale', _at(c));
    setState(() {
      _scale = (v.distance / _from.distance).clamp(.02 / now, 20 / now);
      var turn = (v.direction - _from.direction) * 180 / math.pi;
      if (turn > 180) turn -= 360;
      if (turn < -180) turn += 360;
      // Holds on to straight angles.
      final whole = c.valueAt('rotation', _at(c)) + turn, straight = (whole / 90).round() * 90.0;
      _turn = (whole - straight).abs() < 4 ? turn + straight - whole : turn;
    });
    _c.nudge({'id': c.id, 'x': 0, 'y': 0, 'scale': _scale, 'rotation': _turn});
  }

  // ------------------------------------------------------------ cropping

  List<double>? _edges;

  static List<double> _cropOf(p.Clip c) =>
      [for (final v in (c.look['crop'] as List?) ?? const [0, 0, 0, 0]) (v as num).toDouble()];

  /// The edge of the file behind an edge of the picture: left, top, right, bottom are 0 to 3.
  static int _source(p.Clip c, int edge) {
    var e = edge;
    if (e.isEven && c.look['flipH'] == true) e = (e + 2) % 4;
    if (e.isOdd && c.look['flipV'] == true) e = (e + 2) % 4;
    return (e + 3 * (c.look['turn'] as int? ?? 0)) % 4;
  }

  /// The picture that stays, as it lies on the canvas before turning: its box, and how far its middle moved.
  (Rect, Offset) _left(p.Clip c, Size s) {
    final r = _box(c, s), was = _cropOf(c), now = _edges ?? was;
    final fullW = r.width / (1 - was[_source(c, 0)] - was[_source(c, 2)]);
    final fullH = r.height / (1 - was[_source(c, 1)] - was[_source(c, 3)]);
    double by(int e) => now[_source(c, e)] - was[_source(c, e)];
    final cut = Rect.fromLTRB(r.left + by(0) * fullW, r.top + by(1) * fullH, r.right - by(2) * fullW, r.bottom - by(3) * fullH);
    final d = cut.center - r.center, a = c.valueAt('rotation', _at(c)) * math.pi / 180;
    final moved = Offset(d.dx * math.cos(a) - d.dy * math.sin(a), d.dx * math.sin(a) + d.dy * math.cos(a));
    return (Rect.fromCenter(center: r.center + moved, width: cut.width, height: cut.height), moved);
  }

  void _cut(p.Clip c, List<int> edges, Offset delta, Size s) {
    final r = _box(c, s), was = _cropOf(c), a = -c.valueAt('rotation', _at(c)) * math.pi / 180;
    final d = Offset(delta.dx * math.cos(a) - delta.dy * math.sin(a), delta.dx * math.sin(a) + delta.dy * math.cos(a));
    final now = [...(_edges ?? was)];
    for (final e in edges) {
      final i = _source(c, e), other = _source(c, (e + 2) % 4);
      final full = e.isEven ? r.width / (1 - was[i] - was[other]) : r.height / (1 - was[i] - was[other]);
      final by = switch (e) { 0 => d.dx, 1 => d.dy, 2 => -d.dx, _ => -d.dy } / full;
      now[i] = (now[i] + by).clamp(0.0, .92 - now[other]);
    }
    setState(() => _edges = now);
    final (box, moved) = _left(c, s);
    _c.nudge({
      'id': c.id, 'x': moved.dx / s.width, 'y': moved.dy / s.height, 'scale': 1, 'rotation': 0,
      'crop': now, 'w': box.width / s.width, 'h': box.height / s.height,
    });
  }

  void _cutDone(p.Clip c, Size s) {
    final now = _edges;
    if (now == null) return;
    final (box, moved) = _left(c, s);
    final canvas = _c.project.aspect, a = box.width / box.height;
    final scale = box.width / ((a >= canvas ? 1.0 : a / canvas) * s.width);
    final grow = scale / c.valueAt('scale', _at(c));
    setState(() => _edges = null);
    final error = _c.crop(c, now, moved.dx / s.width, moved.dy / s.height, grow);
    if (error != null) widget.onError?.call(error);
  }

  static Offset _turned(Offset v, double degrees) {
    final a = degrees * math.pi / 180;
    return Offset(v.dx * math.cos(a) - v.dy * math.sin(a), v.dx * math.sin(a) + v.dy * math.cos(a));
  }

  /// A round button on the picture, kept inside it so it can always be reached.
  Widget _knob(Offset at, Size s, String label, IconData icon, {VoidCallback? onTap, GestureDragStartCallback? onStart, GestureDragUpdateCallback? onMove, VoidCallback? onEnd, double size = 30}) {
    final x = at.dx.clamp(size / 2, math.max(size / 2, s.width - size / 2)), y = at.dy.clamp(size / 2, math.max(size / 2, s.height - size / 2));
    return Positioned(
      key: ValueKey(label),
      left: x - 22,
      top: y - 22,
      width: 44,
      height: 44,
      child: Semantics(
        button: true,
        label: label,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          dragStartBehavior: DragStartBehavior.down, // follows the finger from the first point
          onTap: onTap,
          onPanStart: onStart,
          onPanUpdate: onMove,
          onPanEnd: onEnd == null ? null : (_) => onEnd(),
          onPanCancel: onEnd,
          child: Center(
            child: Container(
              width: size,
              height: size,
              decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle, boxShadow: [BoxShadow(blurRadius: 5, color: Colors.black54)]),
              child: Icon(icon, size: size * .62, color: Colors.black),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _cropFrame(p.Clip c, Size s) {
    final (box, _) = _left(c, s);
    final turn = c.valueAt('rotation', _at(c));
    Widget edge(List<int> edges, Offset corner, String label) {
      final at = box.center + _turned(Offset(corner.dx * box.width / 2, corner.dy * box.height / 2), turn);
      return _knob(at, s, label, edges.length == 2 ? Icons.crop_free_rounded : edges.first.isEven ? Icons.swap_horiz_rounded : Icons.swap_vert_rounded,
          onStart: (_) {
            if (_c.playing) _c.pause();
          },
          onMove: (d) => _cut(c, edges, d.delta, s),
          onEnd: () => _cutDone(c, s),
          size: 26);
    }

    return [
      Positioned.fromRect(
        rect: box,
        child: IgnorePointer(
          child: Transform.rotate(angle: turn * math.pi / 180, child: CustomPaint(painter: _Thirds())),
        ),
      ),
      edge(const [0, 1], const Offset(-1, -1), 'Crop top left'),
      edge(const [2, 1], const Offset(1, -1), 'Crop top right'),
      edge(const [0, 3], const Offset(-1, 1), 'Crop bottom left'),
      edge(const [2, 3], const Offset(1, 1), 'Crop bottom right'),
      edge(const [0], const Offset(-1, 0), 'Crop left edge'),
      edge(const [2], const Offset(1, 0), 'Crop right edge'),
      edge(const [1], const Offset(0, -1), 'Crop top edge'),
      edge(const [3], const Offset(0, 1), 'Crop bottom edge'),
    ];
  }

  @override
  Widget build(BuildContext context) => Center(
        child: AspectRatio(
          aspectRatio: _c.project.aspect,
          child: LayoutBuilder(builder: (context, box) {
            final size = box.biggest;
            _c.shownAt(size.shortestSide * MediaQuery.devicePixelRatioOf(context));
            final c = _c.selected;
            final edits = c != null && !c.isAudio && !c.isAdjust;
            final masking = edits && widget.masking == c.id && _maskType(c) != null;
            final pen = widget.pen;
            if (pen != null) {
              final mask = pen.maskFor != null;
              return GestureDetector(
                onTapUp: mask && pen.tool == 'pen'
                    ? (d) {
                        final q = [d.localPosition.dx / size.width, d.localPosition.dy / size.height];
                        if (pen.strokes.isNotEmpty && pen.strokes.last['smooth'] == true) {
                          (pen.strokes.last['points']! as List<double>).addAll(q);
                        } else {
                          pen.strokes.add({'color': '#884F8CFF', 'width': .01, 'closed': true, 'smooth': true, 'points': q});
                        }
                        widget.onPen();
                      }
                    : null,
                onPanStart: (d) {
                  final at = d.localPosition;
                  pen.strokes.add({
                    'color': !mask ? pen.color : pen.tool == 'erase' ? '#88FF3B30' : '#884F8CFF',
                    'width': pen.width, 'glow': pen.glow,
                    if (mask && pen.tool == 'erase') 'erase': true,
                    if (mask && (pen.tool == 'lasso' || pen.tool == 'pen')) 'closed': true,
                    'points': <double>[at.dx / size.width, at.dy / size.height],
                  });
                  widget.onPen();
                },
                onPanUpdate: (d) {
                  final at = d.localPosition;
                  (pen.strokes.last['points']! as List<double>).addAll([
                    (at.dx / size.width * 1000).round() / 1000,
                    (at.dy / size.height * 1000).round() / 1000,
                  ]);
                  widget.onPen();
                },
                onPanEnd: (_) {
                  if (mask && pen.tool == 'lasso' && pen.snap) unawaited(_snapLine(pen));
                },
                child: Stack(fit: StackFit.expand, children: [
                  if (_c.textureId != null) Texture(textureId: _c.textureId!),
                  CustomPaint(painter: PenPainter(pen)),
                ]),
              );
            }
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapUp: widget.cropping == null && widget.masking == null ? (d) => _c.select(_topmost(d.localPosition, size)) : null,
              onScaleStart: widget.cropping == null ? (d) => _begin(d, size, edits, masking) : null,
              onScaleUpdate: widget.cropping == null
                  ? (d) {
                      final k = _held ?? (edits ? c : null);
                      if (k != null && _busy) masking ? _maskMove(k, d, size) : _update(k, d, size);
                    }
                  : null,
              onScaleEnd: widget.cropping == null
                  ? (_) {
                      final k = _held ?? (edits ? c : null);
                      _let = DateTime.now();
                      if (k == null) return;
                      masking ? _maskDone(k) : _end(k, size);
                    }
                  : null,
              child: Stack(fit: StackFit.expand, clipBehavior: Clip.none, children: [
                const ColoredBox(color: Colors.black),
                if (_c.project.clips.isNotEmpty && _c.textureId != null) Texture(textureId: _c.textureId!),
                ValueListenableBuilder<bool>(
                  valueListenable: _c.drawn,
                  builder: (_, drawn, __) => drawn || _c.poster == null
                      ? const SizedBox.shrink()
                      : IgnorePointer(child: ColoredBox(color: Colors.black, child: Image(image: _c.poster!, fit: BoxFit.contain, gaplessPlayback: true))),
                ),
                ValueListenableBuilder<int?>(
                  valueListenable: _c.preparing,
                  builder: (_, percent, __) => percent == null
                      ? const SizedBox.shrink()
                      : Align(
                          alignment: Alignment.bottomCenter,
                          child: IgnorePointer(
                            child: Container(
                              margin: const EdgeInsets.all(8),
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                              decoration: BoxDecoration(color: Colors.black.withValues(alpha: .62), borderRadius: BorderRadius.circular(14)),
                              child: Text('Preparing video $percent%', maxLines: 1, style: const TextStyle(color: Colors.white, fontSize: 12)),
                            ),
                          ),
                        ),
                ),
                if (_c.importing)
                  const Center(
                      child: SizedBox.square(dimension: 26, child: CircularProgressIndicator(strokeWidth: 2.5))),
                if (edits && !widget.quiet)
                  Watch<int>(
                    on: _c.playhead,
                    // It only has to be drawn again while the clip itself moves.
                    read: () {
                      final us = _c.playhead.value;
                      return us < c.startUs || us > c.endUs ? -1 : c.animated || masking || (_inkOf[c.id]?.length ?? 1) > 1 ? us : 0;
                    },
                    build: (_, inside) {
                      if (inside < 0) return const SizedBox.shrink();
                      if (widget.cropping == c.id && (c.isVideo || c.isImage)) return Stack(clipBehavior: Clip.none, children: _cropFrame(c, size));
                      if (masking) return _maskFrame(c, size);
                      final r = _box(c, size).shift(_snap);
                      final angle = c.valueAt('rotation', _at(c)) + _turn;
                      return Stack(clipBehavior: Clip.none, children: [
                        Positioned.fromRect(
                          rect: r,
                          child: IgnorePointer(
                            child: Transform.rotate(
                              angle: (c.valueAt('rotation', _at(c)) + _turn) * math.pi / 180,
                              child: Container(decoration: BoxDecoration(border: Border.all(color: Colors.white, width: 2))),
                            ),
                          ),
                        ),
                        if (!c.onMain)
                          _knob(r.center + _turned(r.topLeft - r.center, angle), size, 'Delete layer', Icons.close_rounded,
                              onTap: () => _c.edit('deleteClip', {'clipId': c.id})),
                        _knob(r.center + _turned(r.bottomRight - r.center, angle), size, 'Resize and rotate', Icons.sync_rounded,
                            onStart: (d) => _grab(c, d.globalPosition, r, context.findRenderObject()! as RenderBox),
                            onMove: (d) => _pull(c, d.globalPosition, size),
                            onEnd: () => _end(c, size)),
                      ]);
                    },
                  ),
                if (_held != null && _busy && _held!.id != c?.id)
                  Positioned.fromRect(
                    rect: _box(_held!, size).shift(_snap),
                    child: IgnorePointer(
                      child: Transform.rotate(
                        angle: (_held!.valueAt('rotation', _at(_held!)) + _turn) * math.pi / 180,
                        child: Container(decoration: BoxDecoration(border: Border.all(color: Colors.white, width: 2))),
                      ),
                    ),
                  ),
                // A problem is told in one line; the picture itself always stays visible.
                if (_c.playerError != null || _c.missing.isNotEmpty)
                  Align(
                    alignment: Alignment.bottomCenter,
                    child: IgnorePointer(
                      child: Container(
                        width: double.infinity,
                        color: Colors.black54,
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        child: Text(
                            _c.playerError ?? 'This phone cannot draw: ${_c.missing.join(', ')}. Shown without it.',
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: const TextStyle(fontSize: 11.5)),
                      ),
                    ),
                  ),
              ]),
            );
          }),
        ),
      );

  /// The layer under a tap, topmost first; null for the main video.
  String? _topmost(Offset at, Size s) {
    final us = _c.playhead.value;
    for (final layer in _c.project.layers.reversed) {
      if (layer.index == 0 || layer.kind == 'audio') continue;
      for (final c in layer.clips) {
        if (!c.isAdjust && us >= c.startUs && us < c.endUs && _box(c, s).contains(at)) return c.id;
      }
    }
    return null;
  }
}

/// Frame with thirds, shown while cropping.
class _Thirds extends CustomPainter {
  @override
  void paint(Canvas canvas, Size s) {
    final thin = Paint()..color = Colors.white60;
    for (final k in const [1 / 3, 2 / 3]) {
      canvas.drawLine(Offset(s.width * k, 0), Offset(s.width * k, s.height), thin);
      canvas.drawLine(Offset(0, s.height * k), Offset(s.width, s.height * k), thin);
    }
    canvas.drawRect(Offset.zero & s, Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2);
  }

  @override
  bool shouldRepaint(_Thirds o) => false;
}
