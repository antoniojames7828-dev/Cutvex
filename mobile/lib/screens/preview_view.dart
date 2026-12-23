import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/editor_controller.dart';
import '../core/project.dart' as p;
import 'sticker_sheet.dart';

/// The live picture. A selected layer can be moved, scaled and turned with the fingers.
class PreviewView extends StatefulWidget {
  final EditorController controller;

  /// Set while the user draws on the picture.
  final Pen? pen;
  final VoidCallback onPen;
  const PreviewView({super.key, required this.controller, this.pen, required this.onPen});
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
      final t = TextPainter(
        text: TextSpan(
            text: c.text,
            style: TextStyle(
                fontSize: ((style['size'] as num?)?.toDouble() ?? .09) * s.shortestSide,
                fontWeight: style['bold'] as bool? ?? true ? FontWeight.bold : null)),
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
    _c.pose(c, {'x': x, 'y': y, 'scale': scale, 'rotation': turn});
  }

  @override
  Widget build(BuildContext context) => Center(
        child: AspectRatio(
          aspectRatio: _c.project.aspect,
          child: LayoutBuilder(builder: (context, box) {
            final size = box.biggest;
            final c = _c.selected;
            final edits = c != null && !c.isAudio && !c.isAdjust;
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
                child: Stack(fit: StackFit.expand, children: [
                  if (_c.textureId != null) Texture(textureId: _c.textureId!),
                  CustomPaint(painter: PenPainter(pen)),
                ]),
              );
            }
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapUp: (d) => _c.select(_topmost(d.localPosition, size)),
              onScaleStart: edits
                  ? (_) {
                      if (_c.playing) _c.pause();
                      _busy = true;
                    }
                  : null,
              onScaleUpdate: edits ? (d) => _update(c, d, size) : null,
              onScaleEnd: edits ? (_) => _end(c, size) : null,
              child: Stack(fit: StackFit.expand, clipBehavior: Clip.none, children: [
                const ColoredBox(color: Colors.black),
                if (_c.project.clips.isNotEmpty && _c.textureId != null) Texture(textureId: _c.textureId!),
                if (_c.importing)
                  const Center(
                      child: SizedBox.square(dimension: 26, child: CircularProgressIndicator(strokeWidth: 2.5))),
                if (edits)
                  ValueListenableBuilder<int>(
                    valueListenable: _c.playhead,
                    builder: (_, us, __) {
                      if (us < c.startUs || us > c.endUs) return const SizedBox.shrink();
                      final r = _box(c, size).shift(_snap);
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
                      ]);
                    },
                  ),
                if (_c.playerError != null)
                  ColoredBox(
                    color: Colors.black87,
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Text(_c.playerError!, textAlign: TextAlign.center),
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
