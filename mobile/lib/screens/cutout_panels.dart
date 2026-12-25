import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/editor_controller.dart';
import '../core/look.dart';
import '../core/project.dart' as p;
import 'look_sheet.dart';
import 'parts.dart';

/// Mask shapes: the renderer's name and ours.
const kMasks = {
  'none': 'None', 'line': 'Linear', 'band': 'Mirror', 'circle': 'Circle', 'rect': 'Rectangle', 'heart': 'Heart', 'star': 'Star',
};

/// Shows only a part of a clip. The shape can be dragged, pinched and turned on the video above.
class MaskPanel extends StatefulWidget {
  final EditorController controller;
  final String clipId;

  /// Starts drawing a mask on the picture with this tool.
  final ValueChanged<String> onDraw;
  const MaskPanel({super.key, required this.controller, required this.clipId, required this.onDraw});
  @override
  State<MaskPanel> createState() => _MaskPanelState();
}

class _MaskPanelState extends State<MaskPanel> with ClipEditing {
  @override
  EditorController get c => widget.controller;
  @override
  String get clipId => widget.clipId;

  void _put(p.Clip k, Map<String, double> v, {bool point = false}) {
    final error = c.poseMask(k, v, point: point);
    if (error != null) toast(context, error, above: 340);
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<int>(
      valueListenable: c.playhead,
      builder: (context, us, _) {
        final k = clip;
        if (k == null) return const SizedBox(height: 40);
        final m = k.look['mask'] as Map?;
        double mn(String x, double d) => (m?[x] as num?)?.toDouble() ?? d;
        final at = (us - k.startUs).clamp(0, k.durationUs).toInt();
        final type = m?['type'] as String? ?? 'none';
        final points = [for (final f in k.keyframes('maskX')) (f as Map)['tUs'] as int];
        final here = points.where((t) => (t - at).abs() <= c.frameUs ~/ 2).firstOrNull;
        return SheetFrame(
          title: 'Mask',
          child: ListView(padding: const EdgeInsets.fromLTRB(14, 0, 14, 16), children: [
            SizedBox(
              height: 84,
              child: ListView(scrollDirection: Axis.horizontal, children: [
                for (final e in kMasks.entries)
                  _Tile(
                    name: e.value,
                    on: type == e.key,
                    onTap: () => look({
                      'mask': e.key == 'none'
                          ? null
                          : {'type': e.key, 'w': mn('w', .7), 'h': mn('h', e.key == 'band' ? .4 : .7), 'feather': mn('feather', 0), 'strokes': null}
                    }),
                    child: e.key == 'none'
                        ? Icon(Icons.block_rounded, color: Look.black.dim)
                        : CustomPaint(size: const Size(34, 34), painter: MaskShape(e.key, fill: true)),
                  ),
              ]),
            ),
            if (type != 'none') ...[
              if (type != 'paint')
                Text('Drag the shape on the video. Pinch to resize or turn it.', style: TextStyle(color: Look.black.dim, fontSize: 12.5)),
              Setting('Feather', mn('feather', 0), 0, 1, (v) => look({'mask': {'feather': v}}), percent: true),
              Wrap(spacing: 8, children: [
                FilterChip(label: const Text('Invert'), selected: m?['invert'] as bool? ?? false, onSelected: (v) => look({'mask': {'invert': v}})),
                if (type != 'paint')
                  ActionChip(
                      avatar: Icon(here == null ? Icons.diamond_outlined : Icons.diamond_rounded, size: 16),
                      label: Text(here == null ? 'Add keyframe' : 'Delete keyframe'),
                      onPressed: () => here == null
                          ? _put(k, const {}, point: true)
                          : run('removeKeyframe', {'clipTimeSec': here / 1e6, 'mask': true})),
                ActionChip(
                    label: const Text('Reset'),
                    onPressed: () => c.edit('batch', {
                          'commands': [
                            {'command': 'setLook', 'params': {'clipId': k.id, 'look': {'mask': {'feather': 0, 'invert': false, 'w': .7, 'h': type == 'band' ? .4 : .7}}}},
                            {'command': 'setClipProperties', 'params': {'clipId': k.id, 'maskX': 0, 'maskY': 0, 'maskSize': 1, 'maskRotation': 0}},
                          ]
                        })),
              ]),
              if (type != 'paint') ...[
                if (type != 'line' && type != 'band') Setting('Width', mn('w', .7), .05, 2, (v) => look({'mask': {'w': v}}), percent: true),
                if (type != 'line') Setting(type == 'band' ? 'Opening' : 'Height', mn('h', .7), .05, 2, (v) => look({'mask': {'h': v}}), percent: true),
                Setting('Size', k.valueAt('maskSize', at).clamp(.1, 3), .1, 3, (v) => _put(k, {'maskSize': v}), percent: true),
                Setting('Turn', k.valueAt('maskRotation', at).clamp(-180, 180), -180, 180, (v) => _put(k, {'maskRotation': v}), unit: '°'),
              ],
            ],
            const Label('Cut out by hand'),
            Wrap(spacing: 8, children: [
              for (final (tool, name) in const [('keep', 'Brush'), ('lasso', 'Lasso'), ('pen', 'Pen'), ('erase', 'Eraser')])
                ActionChip(label: Text(name), onPressed: () => widget.onDraw(tool)),
            ]),
          ]),
        );
      });
}

class _Tile extends StatelessWidget {
  final String name;
  final bool on;
  final VoidCallback onTap;
  final Widget child;
  const _Tile({required this.name, required this.on, required this.onTap, required this.child});
  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        selected: on,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Container(
            width: 68,
            margin: const EdgeInsets.only(right: 8),
            child: Column(children: [
              Container(
                width: 62,
                height: 58,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                    color: Look.black.line,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: on ? Colors.white : Colors.transparent, width: 2.5)),
                child: child,
              ),
              const SizedBox(height: 4),
              Text(name, maxLines: 1, style: TextStyle(fontSize: 11.5, color: on ? Colors.white : Look.black.dim)),
            ]),
          ),
        ),
      );
}

/// The outline of a mask, for the tiles and over the video.
class MaskShape extends CustomPainter {
  final String type;
  final bool fill;
  const MaskShape(this.type, {this.fill = false});

  @override
  void paint(Canvas canvas, Size s) {
    final paint = Paint()
      ..color = fill ? Colors.white : const Color(0xFFFFD60A)
      ..style = fill ? PaintingStyle.fill : PaintingStyle.stroke
      ..strokeWidth = 2;
    final r = Offset.zero & s, w = s.width, h = s.height;
    switch (type) {
      case 'line':
        if (fill) {
          canvas.drawRect(Rect.fromLTWH(0, h / 2, w, h / 2), paint);
        } else {
          canvas.drawLine(Offset(-w, h / 2), Offset(w * 2, h / 2), paint);
        }
      case 'band':
        if (fill) {
          canvas.drawRect(Rect.fromLTWH(0, h * .3, w, h * .4), paint);
        } else {
          canvas
            ..drawLine(Offset(-w, 0), Offset(w * 2, 0), paint)
            ..drawLine(Offset(-w, h), Offset(w * 2, h), paint);
        }
      case 'circle':
        canvas.drawOval(r, paint);
      case 'rect':
        canvas.drawRRect(RRect.fromRectAndRadius(r, Radius.circular(s.shortestSide * .06)), paint);
      case 'heart':
        canvas.drawPath(
            Path()
              ..moveTo(w / 2, h * .95)
              ..cubicTo(-w * .35, h * .4, w * .1, -h * .2, w / 2, h * .25)
              ..cubicTo(w * .9, -h * .2, w * 1.35, h * .4, w / 2, h * .95),
            paint);
      case 'star':
        final path = Path();
        for (var i = 0; i < 10; i++) {
          final a = -math.pi / 2 + i * math.pi / 5, k = i.isEven ? .5 : .21;
          final q = Offset(w / 2 + math.cos(a) * w * k, h / 2 + math.sin(a) * h * k);
          i == 0 ? path.moveTo(q.dx, q.dy) : path.lineTo(q.dx, q.dy);
        }
        canvas.drawPath(path..close(), paint);
    }
    if (!fill) {
      canvas.drawCircle(s.center(Offset.zero), 5, Paint()..color = const Color(0xFFFFD60A));
    }
  }

  @override
  bool shouldRepaint(MaskShape o) => o.type != type || o.fill != fill;
}

const kEases = {
  'linear': 'Even', 'easeIn': 'Slow start', 'easeOut': 'Slow end', 'easeInOut': 'Smooth', 'bounce': 'Bounce', 'hold': 'Jump',
};

/// Adds and deletes keyframes and chooses how the picture moves between them.
class KeyframePanel extends StatefulWidget {
  final EditorController controller;
  final String clipId;
  const KeyframePanel({super.key, required this.controller, required this.clipId});
  @override
  State<KeyframePanel> createState() => _KeyframePanelState();
}

class _KeyframePanelState extends State<KeyframePanel> with ClipEditing {
  @override
  EditorController get c => widget.controller;
  @override
  String get clipId => widget.clipId;
  String _ease = 'easeInOut';

  void _try(String? error) {
    if (error != null) toast(context, error, above: 340);
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<int>(
      valueListenable: c.playhead,
      builder: (context, us, _) {
        final k = clip;
        if (k == null) return const SizedBox(height: 40);
        final times = k.keyframeTimes, here = c.keyframeHere(k);
        final at = (us - k.startUs).clamp(0, k.durationUs).toInt();
        final before = times.where((t) => t < (here ?? at)).lastOrNull, after = times.where((t) => t > (here ?? at)).firstOrNull;
        // The movement that starts here, or the one that is going on at the playhead.
        final from = here ?? before;
        final moving = from != null && times.any((t) => t > from);
        String? ease;
        if (from != null) {
          for (final n in const ['x', 'y', 'scale', 'rotation', 'opacity']) {
            for (final f in k.keyframes(n)) {
              if ((f as Map)['tUs'] == from) ease ??= f['ease'] as String;
            }
          }
        }
        return SheetFrame(
          title: times.isEmpty ? 'Keyframes' : 'Keyframes: ${times.length}',
          child: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 16), children: [
            Row(children: [
              IconButton.filledTonal(
                  onPressed: before == null ? null : () => c.seek(k.startUs + before),
                  icon: const Icon(Icons.skip_previous_rounded, semanticLabel: 'Previous keyframe')),
              const SizedBox(width: 8),
              Expanded(
                child: here == null
                    ? FilledButton.icon(
                        onPressed: () => _try(c.addKeyframe(k, ease: _ease)),
                        icon: const Icon(Icons.diamond_outlined, size: 18),
                        label: const Text('Add keyframe'))
                    : FilledButton.icon(
                        style: FilledButton.styleFrom(backgroundColor: const Color(0xFFB3324A), foregroundColor: Colors.white),
                        onPressed: () => _try(c.toggleKeyframe(k)),
                        icon: const Icon(Icons.diamond_rounded, size: 18),
                        label: const Text('Delete keyframe')),
              ),
              const SizedBox(width: 8),
              IconButton.filledTonal(
                  onPressed: after == null ? null : () => c.seek(k.startUs + after),
                  icon: const Icon(Icons.skip_next_rounded, semanticLabel: 'Next keyframe')),
            ]),
            const SizedBox(height: 8),
            Text(
                times.isEmpty
                    ? 'Add a keyframe. Move the timeline. Then move, resize or turn the picture on the video: Cutvex animates between the two.'
                    : times.length == 1
                        ? 'Now move the timeline, then move, resize or turn the picture on the video.'
                        : 'Tap a yellow diamond in the timeline, or use the arrows, to go to a keyframe.',
                style: TextStyle(color: Look.black.dim, fontSize: 12.5)),
            Label(moving ? 'Movement to the next keyframe' : 'Movement for the next keyframe you add'),
            SizedBox(
              height: 84,
              child: ListView(scrollDirection: Axis.horizontal, children: [
                for (final e in kEases.entries)
                  _Tile(
                    name: e.value,
                    on: (moving ? ease : _ease) == e.key,
                    onTap: () {
                      setState(() => _ease = e.key);
                      if (moving) run('setEase', {'clipTimeSec': from / 1e6, 'ease': e.key});
                    },
                    child: CustomPaint(size: const Size(38, 32), painter: _EaseShape(e.key)),
                  ),
              ]),
            ),
            if (times.isNotEmpty)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                    onPressed: () => _try(c.clearAnimation(k)), icon: const Icon(Icons.delete_outline_rounded), label: const Text('Delete all keyframes')),
              ),
          ]),
        );
      });
}

class _EaseShape extends CustomPainter {
  final String ease;
  const _EaseShape(this.ease);
  @override
  void paint(Canvas canvas, Size s) {
    final path = Path()..moveTo(0, s.height);
    for (var i = 1; i <= 40; i++) {
      final x = i / 40;
      path.lineTo(x * s.width, s.height * (1 - (i == 40 ? 1 : p.easeAt(ease, x))));
    }
    canvas.drawPath(
        path,
        Paint()
          ..color = Colors.white
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.4
          ..strokeJoin = StrokeJoin.round);
  }

  @override
  bool shouldRepaint(_EaseShape o) => o.ease != ease;
}

/// Takes the background away: by itself around people, by colour, or by hand. Works for photos and videos, on the phone.
class RemoveBgPanel extends StatefulWidget {
  final EditorController controller;
  final String clipId;
  final ValueChanged<String> onDraw;
  const RemoveBgPanel({super.key, required this.controller, required this.clipId, required this.onDraw});
  @override
  State<RemoveBgPanel> createState() => _RemoveBgPanelState();
}

class _RemoveBgPanelState extends State<RemoveBgPanel> with ClipEditing {
  @override
  EditorController get c => widget.controller;
  @override
  String get clipId => widget.clipId;

  @override
  Widget build(BuildContext context) {
    final k = clip;
    if (k == null) return const SizedBox(height: 40);
    final cut = k.look['cutout'] as Map?, key = k.look['key'] as Map?;
    double kn(String x, double d) => (key?[x] as num?)?.toDouble() ?? d;
    const pad = EdgeInsets.fromLTRB(16, 8, 16, 16);
    return DefaultTabController(
      length: 3,
      initialIndex: cut == null && key != null ? 1 : 0,
      child: SheetFrame(
        tabs: const TabBar(tabs: [Tab(text: 'Automatic'), Tab(text: 'Colour'), Tab(text: 'By hand')]),
        child: TabBarView(children: [
          ListView(padding: pad, children: [
            if (cut == null)
              FilledButton.icon(
                  onPressed: () => look({'cutout': {'soft': .2}}),
                  icon: const Icon(Icons.person_rounded),
                  label: const Text('Remove background'))
            else ...[
              OutlinedButton.icon(
                  onPressed: () => look({'cutout': null}), icon: const Icon(Icons.undo_rounded), label: const Text('Bring the background back')),
              Setting('Soft edge', (cut['soft'] as num?)?.toDouble() ?? .2, 0, 1, (v) => look({'cutout': {'soft': v}}), percent: true),
            ],
            const SizedBox(height: 6),
            Text(
                'Keeps the people in a photo or video. It works on your phone; nothing is sent anywhere. '
                '${k.onMain ? 'Choose what is behind them in Aspect ratio, under Background.' : 'The video under this layer shows through.'} '
                'For objects and animals use By hand.',
                style: TextStyle(color: Look.black.dim, fontSize: 12.5)),
          ]),
          ListView(padding: pad, children: [
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Remove one colour'),
              subtitle: const Text('For a green or blue screen'),
              value: key != null,
              onChanged: (v) => look({'key': v ? {'color': '#28C840', 'reach': .14, 'soft': .06, 'spill': 1.0} : null}),
            ),
            if (key != null) ...[
              Wrap(spacing: 8, children: [
                for (final (name, hex) in const [('Green', '#28C840'), ('Dark green', '#1E8A38'), ('Blue', '#1E50DC'), ('Red', '#D8202A')])
                  ChoiceChip(label: Text(name), selected: key['color'] == hex, onSelected: (_) => look({'key': {'color': hex}})),
              ]),
              Setting('Strength', kn('reach', .14), .02, .5, (v) => look({'key': {'reach': v}}), percent: true),
              Setting('Soft edge', kn('soft', .06), 0, .3, (v) => look({'key': {'soft': v}}), percent: true),
              Setting('Remove colour glow', kn('spill', 1), 0, 1, (v) => look({'key': {'spill': v}}), percent: true),
            ],
          ]),
          ListView(padding: pad, children: [
            for (final (tool, name, about, icon) in const [
              ('keep', 'Brush', 'Paint over what should stay', Icons.brush_rounded),
              ('lasso', 'Lasso', 'Draw around what should stay', Icons.gesture_rounded),
              ('pen', 'Pen', 'Tap points around what should stay', Icons.polyline_rounded),
              ('erase', 'Eraser', 'Paint over what should go', Icons.auto_fix_normal_rounded),
            ])
              ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(icon, color: kBlue),
                  title: Text(name),
                  subtitle: Text(about),
                  onTap: () => widget.onDraw(tool)),
          ]),
        ]),
      ),
    );
  }
}
