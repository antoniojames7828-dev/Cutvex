import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';

import '../core/editor_controller.dart';
import '../core/look.dart';
import '../core/project.dart' as p;
import '../core/speed.dart';
import '../core/thumbs.dart';
import 'parts.dart';

/// Clips scroll under a fixed centre playhead. Neighbours touch, split only by a 2 px line.
/// Layers lie below the main track. Holding a clip picks it up.
class TimelineView extends StatefulWidget {
  final EditorController controller;
  final ThumbCache thumbs;
  final VoidCallback onAdd, onTouch, onText, onAudio;
  final ValueChanged<p.Clip> onSeam;
  final ValueChanged<String> onError;

  /// Copy, paste and the like for the clip that is chosen.
  final VoidCallback onCopy, onPaste, onDuplicate;

  /// The height in which every row can be seen.
  static double wanted(int layers) => _TimelineViewState._clipTop + _TimelineViewState._clipH + 12 + (layers + 2) * (_TimelineViewState._rowH + _TimelineViewState._rowGap) + 3;
  const TimelineView(
      {super.key,
      required this.controller,
      required this.thumbs,
      required this.onAdd,
      required this.onTouch,
      required this.onText,
      required this.onAudio,
      required this.onSeam,
      required this.onCopy,
      required this.onPaste,
      required this.onDuplicate,
      required this.onError});
  @override
  State<TimelineView> createState() => _TimelineViewState();
}

class _TimelineViewState extends State<TimelineView> with SingleTickerProviderStateMixin {
  static const _clipH = 60.0, _clipTop = 40.0, _rowH = 34.0, _rowGap = 7.0, _handleW = 20.0, _tile = 50.0;

  double _pps = 60; // pixels per second
  double _startPps = 60, _dragPos = 0, _down = 0;
  bool? _upDown;   // which way the finger goes, once that is clear
  String? _shownRow;
  late final AnimationController _fling;

  // A trim in progress: which edge moved and how far, before it is committed.
  String? _trimId;
  bool _trimLeft = false;
  double _trimPx = 0;

  // A clip being held and moved.
  p.Clip? _held;
  Offset _heldAt = Offset.zero, _heldFrom = Offset.zero;
  int _slot = 0;
  bool _dragged = false;

  @override
  void initState() {
    super.initState();
    _fling = AnimationController.unbounded(vsync: this)
      ..addListener(() {
        if (!_fling.isAnimating) return;
        final v = _fling.value.round();
        _c.scrub(v);
        if (v <= 0 || v >= _c.project.durationUs) _fling.stop();
      });
  }

  EditorController get _c => widget.controller;
  double _x(num us) => us / 1e6 * _pps;
  double _top(int track) => track == 0 ? _clipTop : _clipTop + _clipH + 12 + (track - 1) * (_rowH + _rowGap);
  double _height(int track) => track == 0 ? _clipH : _rowH;

  @override
  void dispose() {
    _fling.dispose();
    super.dispose();
  }

  // ----------------------------------------------------------------- trim

  int get _trimUs {
    final c = _c.selected;
    if (c == null || c.id != _trimId) return 0;
    const shortest = 100000;
    final us = (_trimPx / _pps * 1e6).round();
    final before = (c.reversed ? c.sourceDurationUs - c.outUs : c.inUs) / c.speed;
    final after = c.sourceDurationUs == 0 || c.frozen
        ? 60000000.0
        : (c.reversed ? c.inUs : c.sourceDurationUs - c.outUs) / c.speed;
    if (_trimLeft) {
      final room = c.onMain ? before : math.min<double>(before, c.startUs.toDouble());
      return us.clamp(-room.floor(), math.max(0, c.durationUs - shortest)).toInt();
    }
    return us.clamp(math.min(0, shortest - c.durationUs), after.floor()).toInt();
  }

  void _commitTrim(p.Clip c) {
    final delta = _trimUs, left = _trimLeft;
    setState(() => _trimId = null);
    final error = _c.trim(c, left: left, deltaUs: delta);
    if (error != null) widget.onError('That trim is not possible: $error');
  }

  // ----------------------------------------------------------------- hold

  p.Clip? _hit(Offset at, double origin) {
    for (final c in _c.project.all) {
      final l = origin + _x(c.startUs), t = _top(c.trackIndex) - _down;
      if (at.dx >= l && at.dx <= l + _x(c.durationUs) && at.dy >= t && at.dy <= t + _height(c.trackIndex)) return c;
    }
    return null;
  }

  void _hold(LongPressStartDetails d, double centre) {
    final c = _hit(d.localPosition, centre - _x(_c.playhead.value));
    if (c == null) return;
    widget.onTouch();
    _fling.stop();
    HapticFeedback.mediumImpact();
    if (_c.playing) _c.pause();
    setState(() {
      _held = c;
      _heldAt = _heldFrom = d.localPosition;
      _dragged = false;
      _slot = c.onMain ? _c.project.clips.indexWhere((x) => x.id == c.id) : 0;
    });
  }

  void _moveHeld(Offset to, double width) {
    final c = _held;
    if (c == null || !_dragged && (to - _heldFrom).distance < 12) return;
    if (c.onMain && _c.project.clips.length < 2) return;
    setState(() {
      _dragged = true;
      _heldAt = to;
      if (c.onMain) {
        final n = _c.project.clips.length;
        final slot = ((to.dx - _tilesLeft(width)) / _tile).floor().clamp(0, n - 1);
        if (slot != _slot) HapticFeedback.selectionClick();
        _slot = slot;
      }
    });
  }

  double _tilesLeft(double width) {
    final total = _c.project.clips.length * _tile;
    // Long projects scroll with the finger so every slot can be reached.
    if (total <= width) return (width - total) / 2;
    return -(total - width) * ((_heldAt.dx - 40) / (width - 80)).clamp(0.0, 1.0);
  }

  int get _heldStart {
    final c = _held!;
    final raw = c.startUs + ((_heldAt.dx - _heldFrom.dx) / _pps * 1e6).round();
    final edges = <int>[0, _c.playhead.value, for (final m in _c.project.clips) ...[m.startUs, m.endUs],
      for (final m in _c.project.all) if (m.id != c.id) ...m.beats];
    for (final e in edges) {
      if (_x(raw - e).abs() < 8) return e;
      if (_x(raw + c.durationUs - e).abs() < 8) return math.max(0, e - c.durationUs);
    }
    return math.max(0, raw);
  }

  void _drop() {
    final c = _held;
    if (c == null) return;
    final start = _heldStart, slot = _slot;
    setState(() => _held = null);
    if (!_dragged) {
      // Held without moving: only shows what can be done with it.
      _c.chosen == null ? _c.select(c.id) : _c.choose(c.id);
      return;
    }
    String? error;
    if (c.onMain) {
      if (_c.project.clips[slot].id != c.id) error = _c.edit('moveClip', {'clipId': c.id, 'index': slot});
    } else if ((start - c.startUs).abs() > 1000) {
      error = _c.moveTo(c, start);
    }
    if (error != null) widget.onError('It cannot go there: $error');
  }

  // ---------------------------------------------------------------- build

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final width = box.maxWidth, centre = width / 2;
        final rows = _c.project.layers.length + 2;
        final maxDown = math.max(0.0, _top(rows) + 3 - box.maxHeight);
        final chosen = _c.selected;
        if (chosen?.id != _shownRow) {
          // The row of a clip that was just chosen comes into view.
          _shownRow = chosen?.id;
          if (chosen != null && !chosen.onMain) {
            final top = _top(chosen.trackIndex);
            _down = _down.clamp(math.max(0.0, top + _rowH + 8 - box.maxHeight), math.max(0.0, top - _clipTop));
          }
        }
        _down = math.min(_down, maxDown);
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _c.select(null),
          onLongPressStart: (d) => _hold(d, centre),
          onLongPressMoveUpdate: (d) => _moveHeld(d.localPosition, width),
          onLongPressEnd: (_) => _drop(),
          onLongPressCancel: () => setState(() => _held = null),
          onScaleStart: (d) {
            widget.onTouch();
            _fling.stop();
            _startPps = _pps;
            _upDown = null;
            _dragPos = _c.playhead.value.toDouble();
          },
          onScaleUpdate: (d) {
            Speed.doing(d.pointerCount > 1 ? 'zoom' : 'scroll');
            if (d.pointerCount > 1) {
              setState(() => _pps = (_startPps * d.scale).clamp(8.0, 400.0));
              return;
            }
            final move = d.focalPointDelta;
            if (move.distance > 0) _upDown ??= maxDown > 0 && move.dy.abs() > move.dx.abs();
            if (_upDown ?? false) {
              setState(() => _down = (_down - move.dy).clamp(0.0, maxDown));
              return;
            }
            _dragPos = (_dragPos - move.dx / _pps * 1e6).clamp(0, _c.project.durationUs.toDouble());
            _c.scrub(_dragPos.round());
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
            child: ListenableBuilder(
              listenable: widget.thumbs,
              builder: (context, _) {
              _strips = null;   // something changed: draw the clips anew
              return ValueListenableBuilder<int>(
              valueListenable: _c.playhead,
              builder: (context, _, __) {
                final origin = centre - _x(_c.playhead.value);
                final sorting = _dragged && (_held?.onMain ?? false);
                return Stack(clipBehavior: Clip.hardEdge, children: [
                  Positioned(
                    left: 0,
                    right: 0,
                    top: -_down,
                    height: math.max(box.maxHeight + _down, _top(rows)),
                    child: Stack(clipBehavior: Clip.none, children: [
                      Positioned.fill(
                          child: CustomPaint(painter: _Ruler(origin: origin, pps: _pps, color: Look.black.dim))),
                      if (sorting) ..._sortTiles(width) else _moving(origin, width),
                      if (!sorting) ..._extra(origin, width),
                    ]),
                  ),
                  if (!sorting)
                    Positioned(
                      left: centre - 1,
                      top: 22,
                      bottom: 4,
                      width: 2,
                      child: const IgnorePointer(child: ColoredBox(color: Colors.white)),
                    ),
                  if (!sorting)
                    Positioned(
                      right: 10,
                      top: _clipTop + (_clipH - 44) / 2 - _down,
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
                  if (maxDown > 0 && !sorting)
                    Positioned(
                      right: 2,
                      top: _clipTop + (box.maxHeight - _clipTop) * _down / (maxDown + box.maxHeight),
                      width: 3,
                      height: (box.maxHeight - _clipTop) * box.maxHeight / (maxDown + box.maxHeight),
                      child: IgnorePointer(child: DecoratedBox(decoration: BoxDecoration(color: Colors.white54, borderRadius: BorderRadius.circular(2)))),
                    ),
                  if (_c.selected != null && _held == null && _trimId == null) Positioned(left: 6, right: 6, top: 1, child: Center(child: _menu())),
                ]);
              });
              },
            ),
          ),
        );
      });

  // The clips are drawn once for a stretch three screens wide. While the timeline moves, that drawing is only shifted,
  // which costs next to nothing. It is made again when it runs out or something in it changes.
  Widget? _strips;
  double _base = 0;
  int? _lit;

  Widget _moving(double origin, double width) {
    final here = _c.selected == null ? null : _c.keyframeHere(_c.selected!);
    if (_strips == null || (origin - _base).abs() > width * .9 || here != _lit) {
      _base = origin;
      _lit = here;
      _strips = RepaintBoundary(child: Stack(clipBehavior: Clip.none, children: _clips(origin + width, width * 3)));
    }
    return Positioned(
      left: -width,
      width: width * 3,
      top: 0,
      bottom: 0,
      child: Transform.translate(offset: Offset(origin - _base, 0), child: _strips),
    );
  }

  /// What can be done with the chosen clip, in the row of the ruler so that no clip is covered.
  Widget _menu() {
    Widget item(String name, VoidCallback? tap) => Semantics(
          button: true,
          enabled: tap != null,
          child: InkWell(
            onTap: tap,
            borderRadius: BorderRadius.circular(18),
            child: Container(
              height: 36,
              constraints: const BoxConstraints(minWidth: 48),
              padding: const EdgeInsets.symmetric(horizontal: 11),
              alignment: Alignment.center,
              child: Text(name, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: tap == null ? Look.black.dim.withAlpha(120) : Colors.white)),
            ),
          ),
        );
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Material(
        key: const ValueKey('clip menu'),
        color: const Color(0xFF2A2C36),
        borderRadius: BorderRadius.circular(18),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          item('Copy', widget.onCopy),
          item('Paste', _c.clipboard.isEmpty ? null : widget.onPaste),
          item('Duplicate', widget.onDuplicate),
          item('Select more', _c.startChoosing),
        ]),
      ),
    );
  }

  /// While a main clip is held, every clip shrinks to a tile so any place is close.
  List<Widget> _sortTiles(double width) {
    final order = [..._c.project.clips]..removeWhere((c) => c.id == _held!.id);
    order.insert(_slot, _held!);
    final left = _tilesLeft(width);
    return [
      for (final (i, c) in order.indexed)
        AnimatedPositioned(
          key: ValueKey('sort-${c.id}'),
          duration: const Duration(milliseconds: 140),
          left: left + i * _tile,
          top: c.id == _held!.id ? _clipTop - 6 : _clipTop,
          width: _tile - 2,
          height: _clipH,
          child: Container(
            foregroundDecoration: c.id == _held!.id
                ? BoxDecoration(border: Border.all(color: Colors.white, width: 3))
                : null,
            child: _tileOf(c, c.sourceSecond(0).floor()),
          ),
        ),
      Positioned(
        left: 0,
        right: 0,
        top: _clipTop + _clipH + 14,
        child: const Text('Drag to a new place, then let go', textAlign: TextAlign.center),
      ),
    ];
  }

  List<Widget> _clips(double origin, double width) {
    final under = <Widget>[], seams = <Widget>[], over = <Widget>[];
    for (final layer in _c.project.layers) {
      final main = layer.index == 0;
      // While the left edge of a main clip is dragged, what follows stays in place.
      final trimmed = _c.selected;
      final inThis = trimmed != null && trimmed.id == _trimId && trimmed.trackIndex == layer.index;
      var shift = main && inThis && _trimLeft ? _x(_trimUs) : 0.0;
      for (final (i, c) in layer.clips.indexed) {
        final trimming = c.id == _trimId;
        final change = trimming ? (_trimLeft ? -_trimUs : _trimUs) : 0;
        var left = origin + _x(c.startUs) + shift;
        if (!main && trimming && _trimLeft) left += _x(_trimUs);
        if (c.id == _held?.id) left = origin + _x(_heldStart);
        final w = _x(c.durationUs + change);
        if (main) shift += _x(change);
        final top = _top(layer.index), h = _height(layer.index);
        if (left + w >= -_handleW && left <= width + _handleW) {
          under.add(Positioned(
            left: left,
            top: top,
            width: w,
            height: h,
            child: Semantics(
              label: main
                  ? 'Clip ${i + 1}, ${p.clock(c.durationUs + change, tenths: true)}'
                  : 'Layer ${layer.index} clip ${i + 1}, ${p.clock(c.durationUs + change, tenths: true)}',
              button: true,
              selected: c.id == _c.selectedId || (_c.chosen?.contains(c.id) ?? false),
              child: GestureDetector(
                onTap: () {
                  widget.onTouch();
                  if (_c.chosen != null) {
                    _c.choose(c.id);
                    return;
                  }
                  _c.select(c.id == _c.selectedId ? null : c.id);
                },
                child: Opacity(
                  opacity: c.id == _held?.id ? .75 : 1,
                  child: _strip(c, left, w, h, width, trimming && _trimLeft ? _trimUs : 0),
                ),
              ),
            ),
          ));
        }
        if (main && i + 1 < layer.clips.length && _trimId == null) {
          final next = layer.clips[i + 1];
          // The trimming handles of a selected clip need this place.
          if (c.id != _c.selectedId && next.id != _c.selectedId && _c.chosen == null) {
            seams.addAll(_seam(c, i, origin + _x(c.seamUs), math.min(_x(c.durationUs), _x(next.durationUs))));
          }
        }
        if (_c.chosen != null && _held == null && left + w >= 0 && left <= width) {
          final on = _c.chosen!.contains(c.id);
          over.add(Positioned(
            left: left,
            top: top,
            width: w,
            height: h,
            child: IgnorePointer(
              child: Container(
                alignment: Alignment.topLeft,
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(color: on ? const Color(0x334F8CFF) : null, border: Border.all(color: on ? kBlue : Colors.white24, width: on ? 3 : 1), borderRadius: BorderRadius.circular(main ? 0 : 6)),
                child: w < 26 ? null : Icon(on ? Icons.check_circle_rounded : Icons.circle_outlined, size: 17, color: on ? kBlue : Colors.white, shadows: const [Shadow(blurRadius: 4)]),
              ),
            ),
          ));
        }
        if (c.id == _c.selectedId && _held == null) {
          over.addAll(_selection(c, left, w, top, h, c.durationUs + change));
        }
        if (_held == null) over.addAll(_diamonds(c, left, trimming && _trimLeft ? _trimUs : 0, top, h, width));
      }
    }
    return [...under, ...seams, ...over];
  }

  /// The line between two clips and the button for its transition. [room] is the width of the shorter clip.
  List<Widget> _seam(p.Clip c, int i, double x, double room) => [
        Positioned(
          left: x - 1,
          top: _clipTop,
          width: 2,
          height: _clipH,
          child: const IgnorePointer(child: ColoredBox(color: Colors.black)),
        ),
        Positioned(
          left: x - 18,
          top: _clipTop,
          width: 36,
          height: _clipH,
          child: Semantics(
            button: true,
            label: c.transition == null ? 'Seam ${i + 1}' : 'Seam ${i + 1}, ${c.transition}',
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                widget.onTouch();
                _fling.stop();
                widget.onSeam(c);
              },
              child: Center(
                child: Container(
                  width: room < 34 ? 16 : 27,
                  height: room < 34 ? 16 : 27,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    gradient: c.transition == null ? null : kBrand,
                    borderRadius: BorderRadius.circular(8),
                    border: c.transition == null ? null : Border.all(color: Colors.white, width: 1.5),
                    boxShadow: const [BoxShadow(blurRadius: 4, color: Colors.black45)],
                  ),
                  child: Icon(c.transition == null ? Icons.add_link_rounded : Icons.compare_rounded,
                      size: room < 34 ? 10 : 17, color: c.transition == null ? Colors.black : Colors.white),
                ),
              ),
            ),
          ),
        ),
      ];

  Widget _strip(p.Clip c, double left, double w, double h, double view, int skippedUs) {
    if (c.isImage || c.isVideo) {
      // Seconds of source per tile, rounded so that zooming reuses pictures.
      final perTile = h / _pps * c.speed;
      final step = [1, 2, 5, 10, 30, 60, 300].firstWhere((s) => s >= perTile, orElse: () => 600);
      final first = math.max(0, (-left / h).floor()), last = math.min((w / h).ceil(), ((view - left) / h).ceil());
      return ClipRRect(
        borderRadius: BorderRadius.circular(c.onMain ? 0 : 6),
        child: ColoredBox(
          color: const Color(0xFF23252F),
          child: Stack(children: [
            for (var i = first; i < last; i++)
              Positioned(
                left: i * h,
                top: 0,
                width: h,
                height: h,
                child: _tileOf(c, c.sourceSecond(skippedUs + (i * h / _pps * 1e6).round()) ~/ step * step),
              ),
            if (c.reversed)
              const Positioned(left: 4, bottom: 3, child: Icon(Icons.fast_rewind_rounded, size: 15)),
            if (c.frozen) const Positioned(left: 4, bottom: 3, child: Icon(Icons.ac_unit_rounded, size: 14)),
            if (c.isVideo && c.hasAudio && c.muted)
              const Positioned(
                  right: 4,
                  top: 3,
                  child: Icon(Icons.volume_off_rounded, size: 14, color: Color(0xFFFF6B7D), shadows: [Shadow(blurRadius: 3)])),
          ]),
        ),
      );
    }
    final first = Color(switch (c.type) { 'text' => 0xFF6B4BD8, 'audio' => 0xFF1F6F5C, 'adjust' => 0xFF3A4A78, _ => 0xFFB4583A });
    return ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: Container(
        color: first,
        alignment: Alignment.centerLeft,
        child: c.isAudio
            ? CustomPaint(
                size: Size(w, h),
                painter: _Wave(c, widget.thumbs.wave(c.source), _pps, left, view, skippedUs))
            : Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Text(
                    c.isText ? c.text.replaceAll('\n', ' ') : c.isDoodle ? 'Drawing' : c.source.startsWith('shape:') ? 'Shape' : c.isAdjust ? 'Adjustment' : c.source.replaceFirst('emoji:', ''),
                    maxLines: 1,
                    overflow: TextOverflow.clip,
                    softWrap: false,
                    style: const TextStyle(fontSize: 12.5)),
              ),
      ),
    );
  }

  /// Keyframes. On the selected clip a tap moves the playhead to one.
  List<Widget> _diamonds(p.Clip c, double left, int skippedUs, double top, double h, double view) {
    final here = _c.keyframeHere(c), mine = c.id == _c.selectedId;
    return [
      for (final t in {...c.keyframeTimes, for (final f in c.keyframes('maskX')) (f as Map)['tUs'] as int})
        if (t >= skippedUs && t <= c.durationUs && left + _x(t) > -20 && left + _x(t) < view + 20)
          Positioned(
            left: left + _x(t - skippedUs) - 14,
            top: top + h / 2 - 14,
            width: 28,
            height: 28,
            child: IgnorePointer(
              ignoring: !mine,
              child: Semantics(
                button: mine,
                label: 'Keyframe at ${p.clock(t, tenths: true)}',
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => _c.seek(c.startUs + t),
child: Center(child: KeyframeIcon(filled: true, size: t == here ? 20 : 13, color: t == here ? kBlue : Colors.white, edge: true)),
                ),
              ),
            ),
          ),
    ];
  }

  Widget _tileOf(p.Clip c, int second) {
    final f = widget.thumbs.get(c.source, c.isImage ? 0 : second);
    return f == null
        ? const ColoredBox(color: Color(0xFF23252F))
        : Image.file(f, fit: BoxFit.cover, cacheHeight: 120, gaplessPlayback: true,
            errorBuilder: (_, __, ___) => const SizedBox.shrink());
  }

  List<Widget> _selection(p.Clip c, double left, double w, double top, double h, int durationUs) {
    Widget handle(bool isLeft) => Positioned(
          key: ValueKey('trim-${isLeft ? 'start' : 'end'}'),
          left: isLeft ? left - _handleW : left + w,
          top: top - 3,
          width: _handleW,
          height: h + 6,
          child: Semantics(
            label: isLeft ? 'Trim start' : 'Trim end',
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onHorizontalDragStart: (_) {
                widget.onTouch();
                _fling.stop();
                HapticFeedback.selectionClick();
                setState(() {
                  Speed.doing('trim');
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
        top: top - 3,
        width: w,
        height: h + 6,
        child: IgnorePointer(
          child: Container(
            alignment: Alignment.bottomLeft,
            decoration: const BoxDecoration(
                border: Border.symmetric(horizontal: BorderSide(color: Colors.white, width: 3))),
            child: w < 48
                ? null
                : Container(
                    margin: const EdgeInsets.all(3),
                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                    color: Colors.black87,
                    child: ExcludeSemantics(child: Text(p.clock(durationUs, tenths: true), style: const TextStyle(fontSize: 11))),
                  ),
          ),
        ),
      ),
      handle(true),
      handle(false),
    ];
  }

  List<Widget> _extra(double origin, double width) {
    final n = _c.project.layers.length;
    return [
      _row('Add audio', Icons.music_note_rounded, _top(n), origin, width, widget.onAudio),
      _row('Add text', Icons.title_rounded, _top(n + 1), origin, width, widget.onText),
    ];
  }

  Widget _row(String name, IconData icon, double top, double origin, double width, VoidCallback onTap) {
    final left = math.max(8.0, origin);
    return Positioned(
      left: left,
      top: top,
      height: _rowH,
      width: math.max(150, math.min(_x(_c.project.durationUs) + origin, width + 40) - left),
      child: GestureDetector(
        onTap: _c.project.clips.isEmpty ? null : onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(color: Look.black.card, borderRadius: BorderRadius.circular(8)),
          child: Row(children: [
            Icon(icon, size: 16, color: Look.black.dim),
            const SizedBox(width: 7),
            Flexible(
                child: Text(name,
                    maxLines: 1, overflow: TextOverflow.clip, softWrap: false, style: TextStyle(fontSize: 12.5, color: Look.black.dim))),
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

/// Loudness of a sound clip, with its beat markers.
class _Wave extends CustomPainter {
  final p.Clip c;
  final List<int>? peaks;
  final double pps, left, view;
  final int skipped;
  const _Wave(this.c, this.peaks, this.pps, this.left, this.view, this.skipped);

  @override
  void paint(Canvas canvas, Size s) {
    final paint = Paint()
      ..color = const Color(0xFF8FE3CB)
      ..strokeWidth = 1.6;
    final w = peaks;
    if (w != null) {
      for (var x = math.max(0.0, -left); x < math.min(s.width, view - left); x += 2.5) {
        final us = skipped + x / pps * 1e6;
        final at = ((c.reversed ? c.outUs - us * c.speed : c.inUs + us * c.speed) / 40000).floor();
        if (at < 0 || at >= w.length) continue;
        final h = math.max(1.5, w[at] / 255 * s.height * .9);
        canvas.drawLine(Offset(x, (s.height - h) / 2), Offset(x, (s.height + h) / 2), paint);
      }
    }
    final dot = Paint()..color = const Color(0xFFFFD60A);
    for (final b in c.beats) {
      final x = (b - c.startUs - skipped) / 1e6 * pps;
      if (x >= -left && x <= view - left) canvas.drawCircle(Offset(x, s.height - 4), 2.4, dot);
    }
  }

  @override
  bool shouldRepaint(_Wave o) => true;
}
