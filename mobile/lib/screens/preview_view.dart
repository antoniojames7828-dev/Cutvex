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
      final k = c.prop('scale') * _scale;
      return Rect.fromCenter(
          center: Offset((c.prop('x') + .5) * s.width + _move.dx, (c.prop('y') + .5) * s.height + _move.dy),
          width: math.max(40, t.width * k + 16),
          height: math.max(30, t.height * k + 10));
    }
    final k = c.prop('scale') * _scale;
    final w = (c.aspect >= canvas ? 1.0 : c.aspect / canvas) * k * s.width;
    final h = (c.aspect >= canvas ? canvas / c.aspect : 1.0) * k * s.height;
    return Rect.fromCenter(
        center: Offset((c.prop('x') + .5) * s.width + _move.dx, (c.prop('y') + .5) * s.height + _move.dy),
        width: w,
        height: h);
  }

  void _update(p.Clip c, ScaleUpdateDetails d, Size s) {
    setState(() {
      _move += d.focalPointDelta;
      _scale = (d.scale).clamp(.02 / c.prop('scale'), 20 / c.prop('scale'));
      _turn = d.rotation * 180 / math.pi;
      // Snaps to the middle and to straight angles.
      final centre = Offset(c.prop('x') * s.width, c.prop('y') * s.height) + _move;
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

  void _end(p.Clip c, Size s) {
    if (!_busy) return;
    var turn = c.prop('rotation') + _turn;
    final straight = (turn / 90).round() * 90.0;
    if ((turn - straight).abs() < 4) turn = straight;
    final x = c.prop('x') + (_move.dx + _snap.dx) / s.width, y = c.prop('y') + (_move.dy + _snap.dy) / s.height;
    final scale = c.prop('scale') * _scale;
    setState(() {
      _busy = false;
      _move = _snap = Offset.zero;
      _scale = 1;
      _turn = 0;
    });
    _c.edit('setClipProperties', {'clipId': c.id, 'x': x, 'y': y, 'scale': scale, 'rotation': turn});
  }

  @override
  Widget build(BuildContext context) => Center(
        child: AspectRatio(
          aspectRatio: _c.project.aspect,
          child: LayoutBuilder(builder: (context, box) {
            final size = box.biggest;
            final c = _c.selected;
            final edits = c != null && !c.onMain && c.type != 'audio';
            final pen = widget.pen;
            if (pen != null) {
              return GestureDetector(
                onPanStart: (d) {
                  final at = d.localPosition;
                  pen.strokes.add({
                    'color': pen.color, 'width': pen.width, 'glow': pen.glow,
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
                              angle: (c.prop('rotation') + _turn) * math.pi / 180,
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
        if (us >= c.startUs && us < c.endUs && _box(c, s).contains(at)) return c.id;
      }
    }
    return null;
  }
}
