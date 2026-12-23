import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';

import '../core/editor_controller.dart';
import '../core/look.dart';
import '../core/project.dart' as p;
import '../core/thumbs.dart';

/// Clips scroll under a fixed centre playhead. Neighbours touch, split only by a 2 px line.
class TimelineView extends StatefulWidget {
  final EditorController controller;
  final ThumbCache thumbs;
  final VoidCallback onAdd, onTouch;
  final ValueChanged<String> onError;
  const TimelineView(
      {super.key,
      required this.controller,
      required this.thumbs,
      required this.onAdd,
      required this.onTouch,
      required this.onError});
  @override
  State<TimelineView> createState() => _TimelineViewState();
}

class _TimelineViewState extends State<TimelineView> with SingleTickerProviderStateMixin {
  static const _clipH = 58.0, _clipTop = 30.0, _rowH = 34.0, _handleW = 20.0;

  double _pps = 60; // pixels per second
  double _startPps = 60, _dragPos = 0;
  late final AnimationController _fling;

  @override
  void initState() {
    super.initState();
    _fling = AnimationController.unbounded(vsync: this)
    ..addListener(() {
      if (!_fling.isAnimating) return;
      final v = _fling.value.round();
      _c.seek(v);
      if (v <= 0 || v >= _c.project.durationUs) _fling.stop();
    });
  }

  // A trim in progress: which edge moved and how far, before it is committed.
  String? _trimId;
  bool _trimLeft = false;
  double _trimPx = 0;

  EditorController get _c => widget.controller;
  double _x(int us) => us / 1e6 * _pps;

  @override
  void dispose() {
    _fling.dispose();
    super.dispose();
  }

  int get _trimUs {
    final c = _c.selected;
    if (c == null || c.id != _trimId) return 0;
    const shortest = 100000;
    final us = (_trimPx / _pps * 1e6).round();
    if (_trimLeft) {
      return us.clamp(-c.inUs, math.max(0, c.durationUs - shortest)).toInt();
    }
    final room = c.sourceDurationUs > 0 ? c.sourceDurationUs - c.outUs : 60000000;
    return us.clamp(math.min(0, shortest - c.durationUs), room).toInt();
  }

  void _commitTrim(p.Clip c) {
    final delta = _trimUs, left = _trimLeft;
    setState(() => _trimId = null);
    final error = _c.trim(c, left: left, deltaUs: delta);
    if (error != null) widget.onError('That trim is not possible: $error');
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final width = box.maxWidth, centre = width / 2;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _c.select(null),
          onScaleStart: (d) {
            widget.onTouch();
            _fling.stop();
            _startPps = _pps;
            _dragPos = _c.playhead.value.toDouble();
          },
          onScaleUpdate: (d) {
            if (d.pointerCount > 1) {
              setState(() => _pps = (_startPps * d.scale).clamp(8.0, 400.0));
              return;
            }
            _dragPos = (_dragPos - d.focalPointDelta.dx / _pps * 1e6)
                .clamp(0, _c.project.durationUs.toDouble());
            _c.seek(_dragPos.round());
          },
          onScaleEnd: (d) {
            final v = -d.velocity.pixelsPerSecond.dx / _pps * 1e6;
            if (d.pointerCount == 0 && v.abs() * _pps / 1e6 > 80) {
              _fling
                  .animateWith(FrictionSimulation(.05, _c.playhead.value.toDouble(), v,
                      tolerance: Tolerance(velocity: 20 / _pps * 1e6, distance: 1000)))
                  .whenCompleteOrCancel(_c.savePlayhead);
            } else {
              _c.savePlayhead();
            }
          },
          child: ClipRect(
            child: AnimatedBuilder(
              animation: Listenable.merge([_c.playhead, widget.thumbs]),
              builder: (context, _) {
                final origin = centre - _x(_c.playhead.value);
                return Stack(clipBehavior: Clip.hardEdge, children: [
                  Positioned.fill(
                      child: CustomPaint(painter: _Ruler(origin: origin, pps: _pps, color: Look.black.dim))),
                  ..._clips(origin, width),
                  _row('Add audio', Icons.music_note_rounded, _clipTop + _clipH + 14, origin, width),
                  _row('Add text', Icons.title_rounded, _clipTop + _clipH + 14 + _rowH + 8, origin, width),
                  Positioned(
                    left: centre - 1,
                    top: 18,
                    bottom: 8,
                    width: 2,
                    child: const IgnorePointer(child: ColoredBox(color: Colors.white)),
                  ),
                  Positioned(
                    right: 10,
                    top: _clipTop + (_clipH - 44) / 2,
                    child: Semantics(
                      button: true,
                      label: 'Add clip',
                      child: Material(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(12),
                        child: InkWell(
                          onTap: widget.onAdd,
                          borderRadius: BorderRadius.circular(12),
                          child: const SizedBox.square(
                              dimension: 44, child: Icon(Icons.add_rounded, color: Colors.black)),
                        ),
                      ),
                    ),
                  ),
                ]);
              },
            ),
          ),
        );
      });

  List<Widget> _clips(double origin, double width) {
    final out = <Widget>[];
    final clips = _c.project.clips;
    // While the left edge is dragged, the right edge and everything after it stay in place.
    var shift = _trimId != null && _trimLeft ? _x(_trimUs) : 0.0;
    for (var i = 0; i < clips.length; i++) {
      final c = clips[i];
      final trimming = c.id == _trimId;
      final change = trimming ? (_trimLeft ? -_trimUs : _trimUs) : 0;
      final left = origin + _x(c.startUs) + shift;
      final w = _x(c.durationUs + change);
      shift += _x(change);
      if (left + w >= -_handleW && left <= width + _handleW) {
        out.add(Positioned(
          left: left,
          top: _clipTop,
          width: w,
          height: _clipH,
          child: Semantics(
            label: 'Clip ${i + 1}, ${p.clock(c.durationUs + change, tenths: true)}',
            button: true,
            selected: c.id == _c.selectedId,
            child: GestureDetector(
              onTap: () {
                widget.onTouch();
                _c.select(c.id == _c.selectedId ? null : c.id);
              },
              child: _strip(c, left, w, width, trimming && _trimLeft ? _trimUs : 0),
            ),
          ),
        ));
        if (i > 0) {
          out.add(Positioned(
            left: left - 1,
            top: _clipTop,
            width: 2,
            height: _clipH,
            child: const IgnorePointer(child: ColoredBox(color: Colors.white)),
          ));
        }
      }
      if (c.id == _c.selectedId) {
        out.addAll(_selection(c, left, w, c.durationUs + change));
      }
    }
    // The frame of the selected clip must lie above its neighbours.
    return [...out.where((x) => x.key == null), ...out.where((x) => x.key != null)];
  }

  Widget _strip(p.Clip c, double left, double w, double view, int skippedUs) {
    const tile = _clipH;
    // Seconds of source per tile, rounded up so that zooming reuses pictures.
    final perTile = tile / _pps;
    final step = [1, 2, 5, 10, 30, 60, 300].firstWhere((s) => s >= perTile, orElse: () => 600);
    final first = math.max(0, (-left / tile).floor()), last = math.min((w / tile).ceil(), ((view - left) / tile).ceil());
    return ClipRect(
      child: ColoredBox(
        color: const Color(0xFF23252F),
        child: Stack(children: [
          for (var i = first; i < last; i++)
            Positioned(
              left: i * tile,
              top: 0,
              width: tile,
              height: _clipH,
              child: _tile(c, c.isImage ? 0 : ((c.inUs + skippedUs) / 1e6 + i * perTile) ~/ step * step),
            ),
        ]),
      ),
    );
  }

  Widget _tile(p.Clip c, int second) {
    final f = widget.thumbs.get(c.source, second);
    return f == null
        ? const SizedBox.shrink()
        : Image.file(f, fit: BoxFit.cover, cacheHeight: 120, gaplessPlayback: true,
            errorBuilder: (_, __, ___) => const SizedBox.shrink());
  }

  List<Widget> _selection(p.Clip c, double left, double w, int durationUs) {
    Widget handle(bool isLeft) => Positioned(
          key: ValueKey('trim-${isLeft ? 'start' : 'end'}'),
          left: isLeft ? left - _handleW : left + w,
          top: _clipTop - 3,
          width: _handleW,
          height: _clipH + 6,
          child: Semantics(
            label: isLeft ? 'Trim start' : 'Trim end',
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onHorizontalDragStart: (_) {
                widget.onTouch();
                _fling.stop();
                HapticFeedback.selectionClick();
                setState(() {
                  _trimId = c.id;
                  _trimLeft = isLeft;
                  _trimPx = 0;
                });
              },
              onHorizontalDragUpdate: (d) => setState(() => _trimPx += d.delta.dx),
              onHorizontalDragEnd: (_) => _commitTrim(c),
              onHorizontalDragCancel: () => setState(() => _trimId = null),
              child: Container(
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: isLeft
                      ? const BorderRadius.horizontal(left: Radius.circular(8))
                      : const BorderRadius.horizontal(right: Radius.circular(8)),
                ),
                child: Icon(isLeft ? Icons.chevron_left_rounded : Icons.chevron_right_rounded,
                    size: 18, color: Colors.black),
              ),
            ),
          ),
        );
    return [
      Positioned(
        key: const ValueKey('selection'),
        left: left,
        top: _clipTop - 3,
        width: w,
        height: _clipH + 6,
        child: IgnorePointer(
          child: Container(
            alignment: Alignment.bottomLeft,
            decoration: const BoxDecoration(
                border: Border.symmetric(horizontal: BorderSide(color: Colors.white, width: 3))),
            child: w < 48
                ? null
                : Container(
                    margin: const EdgeInsets.all(4),
                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                    color: Colors.black87,
                    child: Text(p.clock(durationUs, tenths: true), style: const TextStyle(fontSize: 11)),
                  ),
          ),
        ),
      ),
      handle(true),
      handle(false),
    ];
  }

  Widget _row(String name, IconData icon, double top, double origin, double width) {
    final left = math.max(8.0, origin);
    return Positioned(
      left: left,
      top: top,
      height: _rowH,
      width: math.max(150, math.min(_x(_c.project.durationUs) + origin, width + 40) - left),
      child: GestureDetector(
        onTap: () => notYet(context, name, 3, above: kEditorPanel),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(color: Look.black.card, borderRadius: BorderRadius.circular(8)),
          child: Row(children: [
            Icon(icon, size: 16, color: Look.black.dim),
            const SizedBox(width: 7),
            Text(name, style: TextStyle(fontSize: 12.5, color: Look.black.dim)),
            const SizedBox(width: 8),
            Flexible(child: PhaseTag(3, color: Look.black.dim)),
          ]),
        ),
      ),
    );
  }
}

class _Ruler extends CustomPainter {
  final double origin, pps;
  final Color color;
  const _Ruler({required this.origin, required this.pps, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final step = [1, 2, 5, 10, 30, 60, 300].firstWhere((s) => s * pps >= 64, orElse: () => 600);
    final paint = Paint()..color = color;
    final first = math.max(0, (-origin / pps / step).floor());
    for (var i = first; origin + i * step * pps < size.width; i++) {
      final x = origin + i * step * pps;
      final t = TextPainter(
        text: TextSpan(text: p.clock(i * step * 1000000), style: TextStyle(fontSize: 10, color: color)),
        textDirection: TextDirection.ltr,
      )..layout();
      t.paint(canvas, Offset(x - t.width / 2, 3));
      canvas.drawCircle(Offset(x + step * pps / 2, 10), 1, paint);
    }
  }

  @override
  bool shouldRepaint(_Ruler o) => o.origin != origin || o.pps != pps;
}
