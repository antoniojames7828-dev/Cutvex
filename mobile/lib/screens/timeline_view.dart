import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show PointMode;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';

import '../core/editor_controller.dart';
import '../core/items.dart';
import '../core/look.dart';
import '../core/project.dart' as p;
import '../core/speed.dart';
import '../core/thumbs.dart';
import 'parts.dart';
import 'style_panels.dart' show effectName;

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
  static const _ruler = 20.0, _menuH = 32.0;
  static const _clipH = 46.0, _clipTop = _ruler + 4, _rowH = 34.0, _rowGap = 5.0, _handleW = 24.0, _tile = 46.0;

  double _pps = 60; // pixels per second
  double _startPps = 60, _dragPos = 0, _down = 0;
  bool? _upDown;   // which way the finger goes, once that is clear
  Offset _way = Offset.zero; // how far it went since then
  bool _zooming = false;
  String? _shownRow;
  late final AnimationController _fling;

  // A trim in progress: which edge moved and how far, before it is committed.
  String? _trimId;
  bool _trimLeft = false;
  double _trimPx = 0;

  // A volume point under the finger: where it was, how far it moved.
  int? _pointAt;
  Offset _pointBy = Offset.zero;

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
        _scrub(v);
        if (v <= 0 || v >= _c.project.durationUs) _fling.stop();
      });
  }

  EditorController get _c => widget.controller;

  Timer? _calm;

  /// While the timeline moves, the phone's video decoders belong to the big picture.
  void _scrub(int us) {
    widget.thumbs.resting = true;
    _calm?.cancel();
    _calm = Timer(const Duration(milliseconds: 180), () => widget.thumbs.resting = _c.playing);
    _c.scrub(us);
  }
  double _x(num us) => us / 1e6 * _pps;
  double _top(int track) => track == 0 ? _clipTop : _clipTop + _clipH + 7 + (track - 1) * (_rowH + _rowGap);
  double _height(int track) => track == 0 ? _clipH : _rowH;

  @override
  void dispose() {
    _calm?.cancel();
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
  Widget build(BuildContext context) => LayoutBuilder(builder: _tracks);

  /// The empty rows that invite to add something: only for what the project does not have yet.
  List<String> get _empty => [
        if (!_c.project.all.any((c) => c.isAudio)) 'audio',
        if (!_c.project.all.any((c) => c.isText)) 'text',
      ];

  Widget _tracks(BuildContext context, BoxConstraints box) {
    final width = box.maxWidth, centre = width / 2;
    final rows = _c.project.layers.length + _empty.length;
    final menu = _c.selected != null && _c.chosen == null && _held == null && _trimId == null;
    final under = menu ? _menuH + 8 : 0.0;
    final maxDown = math.max(0.0, _top(rows) + 3 + under - box.maxHeight);
    final chosen = _c.selected ?? _c.clip(_c.chosen?.firstOrNull);
    if (chosen?.id != _shownRow) {
      // The row of a clip that was just chosen comes into view.
      _shownRow = chosen?.id;
      if (chosen != null && !chosen.onMain) {
        final top = _top(chosen.trackIndex);
        _down = _down.clamp(math.min(math.max(0.0, top + _rowH + 8 + under - box.maxHeight), top - _clipTop), math.max(0.0, top - _clipTop));
      }
    }
    _down = math.min(_down, maxDown);
    _strips = null; // something changed: draw the clips anew
    _rowsFor = null;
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
        _way = Offset.zero;
        _dragPos = _c.playhead.value.toDouble();
      },
      onScaleUpdate: (d) {
        Speed.doing(d.pointerCount > 1 ? 'zoom' : 'scroll');
        if (d.pointerCount > 1) {
          final to = (_startPps * d.scale).clamp(3.0, 400.0);
          if ((to - _pps).abs() > _pps * .002) {
            setState(() {
              _zooming = true;
              _pps = to;
            });
          }
          return;
        }
        final move = d.focalPointDelta;
        _way += move;
        // Fingers never move quite straight. Only a clearly upright swipe goes through the rows, and it can still turn sideways.
        if (_upDown == null && _way.distance > 6) {
          _upDown = maxDown > 0 && _way.dy.abs() > _way.dx.abs() * 1.7;
          _way = Offset.zero;
        } else if ((_upDown ?? false) && _way.dx.abs() > 24 && _way.dx.abs() > _way.dy.abs()) {
          _upDown = false;
        }
        if (_upDown ?? false) {
          final to = (_down - move.dy).clamp(0.0, maxDown);
          if (to != _down) setState(() => _down = to);
          return;
        }
        _dragPos = (_dragPos - move.dx / _pps * 1e6).clamp(0, _c.project.durationUs.toDouble());
        _scrub(_dragPos.round());
      },
      onScaleEnd: (d) {
        if (_zooming) setState(() => _zooming = false);
        final v = (_upDown ?? false) ? 0.0 : -d.velocity.pixelsPerSecond.dx / _pps * 1e6;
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
        child: Stack(children: [
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            height: _ruler,
            child: RepaintBoundary(child: CustomPaint(painter: _Ruler(playhead: _c.playhead, pps: _pps, color: Look.black.dim))),
          ),
          Positioned.fill(
            top: _ruler,
            child: ClipRect(
              child: ValueListenableBuilder<int>(
                valueListenable: _c.playhead,
                builder: (context, us, _) {
                  final origin = centre - _x(us);
                  final sorting = _dragged && (_held?.onMain ?? false);
                  return Stack(clipBehavior: Clip.none, children: [
                    Positioned(
                      left: 0,
                      right: 0,
                      top: -_ruler - _down,
                      height: math.max(box.maxHeight + _down, _top(rows)),
                      child: Stack(clipBehavior: Clip.none, children: [
                        if (sorting) ..._sortTiles(width) else _moving(origin, width),
                        if (!sorting) ..._extra(origin, width),
                      ]),
                    ),
                  ]);
                },
              ),
            ),
          ),
          if (!(_dragged && (_held?.onMain ?? false)))
            Positioned(
              left: centre - 1,
              top: _ruler - 2,
              bottom: 4,
              width: 2,
              child: const IgnorePointer(child: ColoredBox(color: Colors.white)),
            ),
          if (_held == null && _trimId == null && _down < _clipH)
            Positioned(right: 8, top: _clipTop + (_clipH - 32) / 2 - _down, child: Watch<bool>(
                // It makes way for the handle of a chosen clip.
                on: _c.playhead,
                read: () => _c.selected?.onMain == true && (centre + _x(_c.selected!.endUs - _c.playhead.value) - (width - 26)).abs() < 44,
                build: (_, near) => near ? const SizedBox.shrink() : _add())),
          if (menu) Positioned(left: 6, right: 6, bottom: 4, height: _menuH, child: Center(child: _menu())),
          if (maxDown > 0 && _held == null)
            Positioned(
              right: 2,
              top: _ruler + (box.maxHeight - _ruler) * _down / (maxDown + box.maxHeight),
              width: 3,
              height: (box.maxHeight - _ruler) * box.maxHeight / (maxDown + box.maxHeight),
              child: IgnorePointer(child: DecoratedBox(decoration: BoxDecoration(color: Colors.white54, borderRadius: BorderRadius.circular(2)))),
            ),
        ]),
      ),
    );
  }

  // The clips are drawn once for a stretch wider than the screen. While the timeline moves, that drawing is only shifted,
  // which costs next to nothing. It is made again when it runs out or something in it changes.
  Widget? _strips;
  double _base = 0, _spare = 0;
  int? _lit;

  Widget _moving(double origin, double width) {
    final here = _c.selected == null ? null : _c.keyframeHere(_c.selected!) ?? _c.volumeHere(_c.selected!);
    if (_strips == null || (origin - _base).abs() > _spare * .9 || here != _lit) {
      // Under a finger that zooms, trims or carries a clip it changes with every frame: then only what can be seen is made.
      _spare = _zooming || _trimId != null || _held != null || _pointAt != null ? 24 : width * .8;
      _base = origin;
      _lit = here;
      _strips = RepaintBoundary(child: Stack(clipBehavior: Clip.none, children: _clips(origin + _spare, width + _spare * 2)));
    }
    return Positioned(
      left: -_spare,
      width: width + _spare * 2,
      top: 0,
      bottom: 0,
      child: Transform.translate(offset: Offset(origin - _base, 0), child: _strips),
    );
  }

  /// What can be done with the clip that was just tapped or held. It floats under the rows, and they can be scrolled above it.
  Widget _menu() {
    Widget item(String name, IconData icon, VoidCallback? tap) => Semantics(
          button: true,
          enabled: tap != null,
          child: InkWell(
            onTap: tap,
            borderRadius: BorderRadius.circular(16),
            child: Container(
              height: _menuH,
              padding: const EdgeInsets.symmetric(horizontal: 9),
              alignment: Alignment.center,
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(icon, size: 15, color: tap == null ? Look.black.dim.withAlpha(120) : Colors.white),
                const SizedBox(width: 5),
                Text(name, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: tap == null ? Look.black.dim.withAlpha(120) : Colors.white)),
              ]),
            ),
          ),
        );
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Material(
        key: const ValueKey('clip menu'),
        elevation: 4,
        color: const Color(0xFF2A2C36),
        borderRadius: BorderRadius.circular(16),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          item('Copy', Icons.copy_rounded, widget.onCopy),
          item('Paste', Icons.content_paste_rounded, _c.clipboard.isEmpty ? null : widget.onPaste),
          item('Duplicate', Icons.control_point_duplicate_rounded, widget.onDuplicate),
          item('Select clips', Icons.checklist_rounded, _c.startChoosing),
        ]),
      ),
    );
  }

  /// The button for more clips, always at the right edge of the video row.
  Widget _add() => Semantics(
        button: true,
        label: 'Add clip',
        child: Material(
          color: Colors.white,
          elevation: 3,
          borderRadius: BorderRadius.circular(9),
          child: InkWell(
            onTap: widget.onAdd,
            borderRadius: BorderRadius.circular(9),
            child: const SizedBox(width: 34, height: 32, child: Icon(Icons.add_rounded, size: 22, color: Colors.black)),
          ),
        ),
      );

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
        // What lies outside costs nothing, however long the project is.
        final seen = left + w >= -_handleW && left <= width + _handleW;
        if (seen) {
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
        if (main && i + 1 < layer.clips.length && _trimId == null && left + w >= -40 && left + w - _x(c.transitionUs) <= width + 40) {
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
        if (!seen) continue;
        if (c.id == _c.selectedId && _held == null) {
          over.addAll(_selection(c, left, w, top, h, c.durationUs + change));
        }
        if (_c.fresh.contains(c.id)) over.add(_glow(c, left, top, w, h));
        if (_held == null && c.hasAudio) over.addAll(_volume(c, left, w, trimming && _trimLeft ? _trimUs : 0, top, h, width));
        if (_held == null && _c.volumeOf != c.id) over.addAll(_diamonds(c, left, trimming && _trimLeft ? _trimUs : 0, top, h, width));
      }
    }
    return [...under, ...seams, ...over];
  }

  /// Shows for a moment what was just put here.
  Widget _glow(p.Clip c, double left, double top, double w, double h) => Positioned(
        left: left,
        top: top - 3,
        width: w,
        height: h + 6,
        child: IgnorePointer(
          child: TweenAnimationBuilder<double>(
            key: ValueKey('glow ${c.id}'),
            tween: Tween(begin: 1, end: 0),
            duration: const Duration(milliseconds: 1600),
            curve: Curves.easeInCubic,
            builder: (_, v, __) => DecoratedBox(
              decoration: BoxDecoration(
                color: kBlue.withAlpha((90 * v).round()),
                border: Border.all(color: Color.lerp(const Color(0x00FFFFFF), const Color(0xFFFFD60A), v)!, width: 3),
                borderRadius: BorderRadius.circular(6),
              ),
            ),
          ),
        ),
      );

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
      return ClipRRect(
        borderRadius: BorderRadius.circular(c.onMain ? 0 : 6),
        child: ColoredBox(
          color: const Color(0xFF23252F),
          child: Stack(children: [
            Positioned.fill(child: CustomPaint(painter: _Film(c, widget.thumbs, _pps, left, view, skippedUs, !_zooming, MediaQuery.devicePixelRatioOf(context)))),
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
    final first = Color(switch (c.type) { 'text' => 0xFF6B4BD8, 'audio' => 0xFF1F6F5C, 'adjust' => c.look['effect'] == null ? 0xFF3A4A78 : 0xFF8A3B9E, _ => 0xFFB4583A });
    return ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: Container(
        color: first,
        alignment: Alignment.centerLeft,
        child: c.isAudio
            ? Stack(children: [
                CustomPaint(size: Size(w, h), painter: _Wave(c, widget.thumbs.wave(c.source), _pps, left, view, skippedUs)),
                if (w > 60)
                  Positioned(
                    left: math.max(6, 6 - left),
                    top: 2,
                    child: Text('${kindOf(c).one[0].toUpperCase()}${kindOf(c).one.substring(1)} ${p.clock(c.durationUs)}', maxLines: 1, softWrap: false, style: const TextStyle(fontSize: 10, color: Color(0xE6FFFFFF), shadows: [Shadow(blurRadius: 3)])),
                  ),
              ])
            : w < 20 ? null : Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Text(
                    c.isText ? c.text.replaceAll('\n', ' ') : c.isDoodle ? 'Drawing' : c.source.startsWith('shape:') ? 'Shape' : c.isAdjust ? nameOfAdjust(c) : c.source.replaceFirst('emoji:', ''),
                    maxLines: 1,
                    overflow: TextOverflow.clip,
                    softWrap: false,
                    style: const TextStyle(fontSize: 12.5)),
              ),
      ),
    );
  }

  /// The volume of a sound as a line over its clip: silent at the bottom, 100% in the middle, 1000% at the top.
  /// On the chosen clip its points can be dragged: up and down for the volume, sideways for the time.
  List<Widget> _volume(p.Clip c, double left, double w, int skippedUs, double top, double h, double view) {
    final keys = c.keyframes('volume'), mine = c.id == _c.selectedId && (c.isAudio || _c.volumeOf == c.id);
    if (keys.isEmpty && !mine || left + w < 0 || left > view) return const [];
    var points = [for (final k in keys) ((k as Map)['tUs'] as int, (k['v'] as num).toDouble())];
    (int, double)? moving;
    if (mine && _pointAt != null) {
      final was = points.where((k) => k.$1 == _pointAt).firstOrNull;
      if (was != null) {
        moving = _moved(c, was, h);
        points = [for (final k in points) k.$1 == was.$1 ? moving : k]..sort((a, b) => a.$1.compareTo(b.$1));
      }
    }
    double y(double v) => h - 5 - volumeToPlace(v) * (h - 10);
    double x(int t) => _x(t - skippedUs);
    return [
      Positioned(
        left: left,
        top: top,
        width: w,
        height: h,
        child: IgnorePointer(
          child: ColoredBox(
            color: mine && !c.isAudio ? const Color(0x77000000) : const Color(0x00000000),
            child: CustomPaint(
              painter: _VolumeLine([
                Offset(0, y(points.isEmpty ? c.prop('volume') : points.first.$2)),
                for (final k in points) Offset(x(k.$1), y(k.$2)),
                Offset(w, y(points.isEmpty ? c.prop('volume') : points.last.$2)),
              ], mine ? const Color(0xFFFFD60A) : const Color(0xCCFFFFFF), !mine),
            ),
          ),
        ),
      ),
      if (mine)
        for (final k in points)
          if (k.$1 >= skippedUs && k.$1 <= c.durationUs && left + x(k.$1) > -24 && left + x(k.$1) < view + 24)
            Positioned(
              key: ValueKey('volume ${k == moving ? _pointAt : k.$1}'),
              left: left + x(k.$1) - 22,
              top: top - 4,
              width: 44,
              height: h + 8,
              child: Semantics(
                button: true,
                label: 'Volume point ${(k.$2 * 100).round()}% at ${p.clock(k.$1, tenths: true)}',
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => _c.seek(c.startUs + k.$1),
                  onVerticalDragStart: (_) => _take(k.$1),
                  onVerticalDragUpdate: (d) => setState(() => _pointBy += d.delta),
                  onVerticalDragEnd: (_) => _put(c, h),
                  onVerticalDragCancel: () => setState(() => _pointAt = null),
                  onHorizontalDragStart: (_) => _take(k.$1),
                  onHorizontalDragUpdate: (d) => setState(() => _pointBy += d.delta),
                  onHorizontalDragEnd: (_) => _put(c, h),
                  onHorizontalDragCancel: () => setState(() => _pointAt = null),
                  child: Stack(clipBehavior: Clip.none, children: [
                    Positioned(
                      left: 13,
                      top: y(k.$2) + 4 - 9,
                      child: KeyframeIcon(filled: true, size: 18, edge: true, color: k == moving || _c.volumeHere(c) == k.$1 ? kBlue : const Color(0xFFFFD60A)),
                    ),
                  ]),
                ),
              ),
            ),
      if (moving != null)
        Positioned(
          left: left + x(moving.$1) - 26,
          top: top - 26,
          width: 52,
          child: IgnorePointer(
            child: Container(
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(vertical: 2),
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(6)),
              child: Text('${(moving.$2 * 100).round()}%', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Colors.black)),
            ),
          ),
        ),
    ];
  }

  void _take(int at) {
    widget.onTouch();
    _fling.stop();
    HapticFeedback.selectionClick();
    setState(() {
      _pointAt = at;
      _pointBy = Offset.zero;
    });
  }

  (int, double) _moved(p.Clip c, (int, double) was, double h) => (
        (was.$1 + _pointBy.dx / _pps * 1e6).round().clamp(0, c.durationUs),
        placeToVolume((volumeToPlace(was.$2) - _pointBy.dy / (h - 10)).clamp(0.0, 1.0)),
      );

  void _put(p.Clip c, double h) {
    final was = [for (final k in c.keyframes('volume')) if ((k as Map)['tUs'] == _pointAt) (k['tUs'] as int, (k['v'] as num).toDouble())].firstOrNull;
    final to = was == null ? null : _moved(c, was, h);
    setState(() => _pointAt = null);
    if (was == null || to == null || was == to) return;
    final error = _c.moveVolume(c, was.$1, to.$1, to.$2);
    if (error != null) widget.onError(error);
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

  Widget _tileOf(p.Clip c, int second) => ValueListenableBuilder<File?>(
        valueListenable: widget.thumbs.at(c.source, c.isImage ? 0 : second, ask: !_zooming),
        builder: (_, f, __) => f == null
            ? const ColoredBox(color: Color(0xFF2B3040))
            : Image.file(f, fit: BoxFit.cover, gaplessPlayback: true, errorBuilder: (_, __, ___) => const SizedBox.shrink()),
      );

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
                    size: 24, color: Colors.black),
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
            alignment: c.onMain ? Alignment.bottomLeft : Alignment.bottomRight, // the name of a layer stands on the left
            decoration: const BoxDecoration(
                border: Border.symmetric(horizontal: BorderSide(color: Colors.white, width: 3))),
            child: w < (c.onMain ? 48 : 110)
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

  // While the timeline moves, the two buttons mostly stay where they are; then nothing is built again.
  List<Widget> _rows = const [];
  (double, double, int, bool)? _rowsFor;
  List<Widget> _extra(double origin, double width) {
    final n = _c.project.layers.length, left = math.max(8.0, origin);
    final key = (left, math.max<double>(150, math.min(_x(_c.project.durationUs) + origin, width + 40) - left), n, _c.project.clips.isEmpty);
    if (key == _rowsFor) return _rows;
    _rowsFor = key;
    return _rows = [
      for (final (i, what) in _empty.indexed)
        what == 'audio'
            ? _row('Add audio', Icons.music_note_rounded, _top(n + i), origin, width, widget.onAudio)
            : _row('Add text', Icons.title_rounded, _top(n + i), origin, width, widget.onText),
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

/// The pictures of a video or photo, side by side. They are drawn in one piece from pictures that stay ready in memory:
/// a widget for each of them made the timeline stop for a moment whenever new ones came on the screen.
class _Film extends CustomPainter {
  final p.Clip c;
  final ThumbCache thumbs;
  final double pps, left, view, dots;
  final int skipped;
  final bool ask;
  _Film(this.c, this.thumbs, this.pps, this.left, this.view, this.skipped, this.ask, this.dots) : super(repaint: thumbs.news);

  @override
  void paint(Canvas canvas, Size s) {
    final h = s.height;
    // Seconds of source per picture, rounded so that zooming uses them again.
    final each = h / pps * c.speed;
    final step = [1, 2, 5, 10, 30, 60, 300].firstWhere((n) => n >= each, orElse: () => 600);
    final first = math.max(0, (-left / h).floor()), last = math.min((s.width / h).ceil(), ((view - left) / h).ceil());
    final paint = Paint()..filterQuality = FilterQuality.low;
    canvas.clipRect(Offset.zero & s);
    for (var i = first; i < last; i++) {
      final second = c.isImage ? 0 : c.sourceSecond(skipped + (i * h / pps * 1e6).round()) ~/ step * step;
      final image = thumbs.picture(c.source, second, (h * dots).round(), ask: ask);
      if (image == null) continue;
      final side = math.min(image.width, image.height).toDouble();
      canvas.drawImageRect(image, Rect.fromCenter(center: Offset(image.width / 2, image.height / 2), width: side, height: side), Rect.fromLTWH(i * h, 0, h, h), paint);
    }
  }

  @override
  bool shouldRepaint(_Film o) => !identical(o.c, c) || o.pps != pps || o.left != left || o.view != view || o.skipped != skipped || o.ask != ask;
}

/// The effect of a block of its own, or what it is for.
String nameOfAdjust(p.Clip c) {
  final id = (c.look['effect'] as Map?)?['id'] as String?;
  return id == null ? 'Adjustment' : effectName(id);
}

class _VolumeLine extends CustomPainter {
  final List<Offset> points;
  final Color color;
  final bool dots;
  const _VolumeLine(this.points, this.color, this.dots);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    final path = Path()..addPolygon(points, false);
    canvas.drawPath(path, Paint()..color = Colors.black54..style = PaintingStyle.stroke..strokeWidth = 4);
    canvas.drawPath(path, Paint()..color = color..style = PaintingStyle.stroke..strokeWidth = 2);
    if (!dots) return;
    for (final o in points.skip(1).take(points.length - 2)) {
      canvas.drawCircle(o, 3, Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(_VolumeLine o) => o.color != color || !listEquals(o.points, points);
}

class _Ruler extends CustomPainter {
  final ValueListenable<int> playhead;
  final double pps;
  final Color color;
  _Ruler({required this.playhead, required this.pps, required this.color}) : super(repaint: playhead);

  // Laying out text is the slow part, and the same few labels come back in every frame.
  static final _labels = <(int, Color), TextPainter>{};
  TextPainter _label(int second) {
    if (_labels.length > 400) _labels.clear();
    return _labels[(second, color)] ??= TextPainter(
      text: TextSpan(text: p.clock(second * 1000000), style: TextStyle(fontSize: 10, color: color)),
      textDirection: TextDirection.ltr,
    )..layout();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final origin = size.width / 2 - playhead.value / 1e6 * pps;
    final step = [1, 2, 5, 10, 30, 60, 300].firstWhere((s) => s * pps >= 64, orElse: () => 600);
    final paint = Paint()..color = color;
    canvas.clipRect(Offset.zero & size);
    final first = math.max(0, (-origin / pps / step).floor());
    for (var i = first; origin + i * step * pps < size.width + 20; i++) {
      final x = origin + i * step * pps, t = _label(i * step);
      t.paint(canvas, Offset(x - t.width / 2, 3));
      canvas.drawCircle(Offset(x + step * pps / 2, 10), 1, paint);
    }
  }

  @override
  bool shouldRepaint(_Ruler o) => o.pps != pps || o.playhead != playhead;
}

/// Loudness of a sound clip, with its beat markers. All bars go to the screen in one piece:
/// one by one, a song and a voice are more than a thousand separate drawings for every frame.
class _Wave extends CustomPainter {
  final p.Clip c;
  final ValueListenable<Uint8List?> peaks;
  final double pps, left, view;
  final int skipped;
  _Wave(this.c, this.peaks, this.pps, this.left, this.view, this.skipped) : super(repaint: peaks);

  @override
  void paint(Canvas canvas, Size s) {
    final w = peaks.value, from = math.max(0.0, -left), to = math.min(s.width, view - left);
    if (w != null && to > from) {
      final points = Float32List((((to - from) / 3).ceil() + 1) * 4);
      var n = 0;
      // Whole steps, so that the bars stand still while the timeline moves.
      for (var x = (from / 3).ceil() * 3.0; x < to; x += 3) {
        final us = skipped + x / pps * 1e6;
        final at = ((c.reversed ? c.outUs - us * c.speed : c.inUs + us * c.speed) / 40000).floor();
        if (at < 0 || at >= w.length) continue;
        final h = math.max(1.5, w[at] / 255 * s.height * .9);
        points[n++] = x;
        points[n++] = (s.height - h) / 2;
        points[n++] = x;
        points[n++] = (s.height + h) / 2;
      }
      canvas.drawRawPoints(
          PointMode.lines,
          Float32List.sublistView(points, 0, n),
          Paint()
            ..color = const Color(0xFF8FE3CB)
            ..isAntiAlias = false
            ..strokeWidth = 1.8);
    }
    final dot = Paint()..color = const Color(0xFFFFD60A);
    for (final b in c.beats) {
      final x = (b - c.startUs - skipped) / 1e6 * pps;
      if (x >= -left && x <= view - left) canvas.drawCircle(Offset(x, s.height - 4), 2.4, dot);
    }
  }

  @override
  bool shouldRepaint(_Wave o) => !identical(o.c, c) || o.pps != pps || o.left != left || o.view != view || o.skipped != skipped || o.peaks != peaks;
}
