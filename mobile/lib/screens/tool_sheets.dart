import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/editor_controller.dart';
import '../core/look.dart';
import '../core/project.dart' as p;
import 'cards.dart';
import 'gallery.dart';
import 'look_sheet.dart';
import 'parts.dart';

/// Constant speed, or a curve that changes speed during the clip.
class SpeedSheet extends StatefulWidget {
  final EditorController controller;
  final String clipId;
  const SpeedSheet({super.key, required this.controller, required this.clipId});
  @override
  State<SpeedSheet> createState() => _SpeedSheetState();
}

class _SpeedSheetState extends State<SpeedSheet> with ClipEditing {
  @override
  EditorController get c => widget.controller;
  @override
  String get clipId => widget.clipId;

  static const _presets = <String, List<(double, double)>>{
    'Ramp up': [(0, .5), (.5, 1), (1, 3)],
    'Ramp down': [(0, 3), (.5, 1), (1, .5)],
    'Hero': [(0, 4), (.35, 4), (.45, .4), (.65, .4), (.75, 4), (1, 4)],
    'Bullet': [(0, 5), (.4, 5), (.5, .25), (.6, 5), (1, 5)],
    'Montage': [(0, 1), (.2, 5), (.4, .7), (.6, 5), (.8, .7), (1, 1)],
    'Jump cut': [(0, 1), (.3, 1), (.4, 6), (.6, 6), (.7, 1), (1, 1)],
  };

  // The curve is drawn on a scale where every step up doubles the speed: 1/8x to 8x.
  static double _up(double speed) => (math.log(speed) / math.ln2).clamp(-3, 3).toDouble();
  static double _speed(double up) => math.pow(2, up).toDouble().clamp(.1, 100).toDouble();

  /// Turns a few points into a smooth curve the engine can follow.
  void _send(List<Offset> pts) {
    final out = <Map<String, double>>[];
    for (var i = 0; i + 1 < pts.length; i++) {
      final a = pts[i], b = pts[i + 1];
      for (var k = 0; k < 8; k++) {
        final t = k / 8;
        out.add({'at': a.dx + (b.dx - a.dx) * t, 'speed': _speed(a.dy + (b.dy - a.dy) * t * t * (3 - 2 * t))});
      }
    }
    out.add({'at': 1, 'speed': _speed(pts.last.dy)});
    run('setSpeedCurve', {'points': out});
    _shape = pts;
  }

  List<Offset>? _shape;

  List<Offset> _points(p.Clip k) {
    if (_shape != null) return _shape!;
    final v = k.json['curve'] as List? ?? const [];
    if (v.length < 2) return const [Offset(0, 0), Offset(.5, 0), Offset(1, 0)];
    final len = (k.outUs - k.inUs).toDouble();
    final all = [
      for (final q in v)
        Offset(((((q as List)[0] as int) - k.inUs) / len).clamp(0.0, 1.0), _up((q[1] as num).toDouble()))
    ];
    // Every eighth point is one the user placed.
    final own = [for (var i = 0; i < all.length; i += 8) all[i]];
    final list = k.reversed ? [for (final o in own.reversed) Offset(1 - o.dx, o.dy)] : own;
    return [Offset(0, list.first.dy), ...list.sublist(1, list.length - 1), Offset(1, list.last.dy)];
  }

  @override
  Widget build(BuildContext context) {
    final k = clip;
    if (k == null) return const SizedBox(height: 40);
    const steps = [.1, .25, .5, 1.0, 1.5, 2.0, 4.0, 10.0, 100.0];
    return DefaultTabController(
      length: 2,
      initialIndex: k.curved ? 1 : 0,
      child: SheetFrame(
        tabs: const TabBar(tabs: [Tab(text: 'Constant'), Tab(text: 'Curve')]),
        child: TabBarView(physics: const NeverScrollableScrollPhysics(), children: [
          ListView(padding: const EdgeInsets.fromLTRB(16, 10, 16, 16), children: [
            Setting('Speed', math.log(k.speed) / math.ln10, -1, 2, (v) {
              _shape = null;
              run('setSpeed', {'speed': double.parse(math.pow(10, v).toStringAsFixed(2)).clamp(.1, 100)});
            }, live: false, show: (v) => '${math.pow(10, v).toStringAsFixed(v < 1 ? 2 : 0)}x'),
            Choices(
              options: {for (final s in steps) '$s': '${s == s.roundToDouble() ? s.round() : s}x'},
              value: k.curved ? '' : '${k.speed}',
              onChanged: (v) {
                _shape = null;
                run('setSpeed', {'speed': double.parse(v)});
              },
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Keep the natural pitch'),
              value: k.sound['keepPitch'] as bool? ?? true,
              onChanged: k.hasAudio ? (v) => run('setSound', {'keepPitch': v}) : null,
            ),
            Text('New length ${p.clock(k.durationUs, tenths: true)}', style: TextStyle(color: Look.black.dim)),
          ]),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
            child: Column(children: [
              SizedBox(
                height: 42,
                child: ListView(scrollDirection: Axis.horizontal, children: [
                  for (final e in _presets.entries)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ActionChip(
                          label: Text(e.key), onPressed: () => _send([for (final (x, s) in e.value) Offset(x, _up(s))])),
                    ),
                ]),
              ),
              const SizedBox(height: 8),
              Expanded(
                child: CurveEditor(
                  points: _points(k),
                  minY: -3,
                  maxY: 3,
                  color: const Color(0xFFFFD60A),
                  label: (o) => '${_speed(o.dy).toStringAsFixed(2)}x',
                  onChanged: _send,
                ),
              ),
            ]),
          ),
        ]),
      ),
    );
  }
}

/// Keyframes and ready-made movement.
class MotionSheet extends StatefulWidget {
  final EditorController controller;
  final String clipId;
  const MotionSheet({super.key, required this.controller, required this.clipId});
  @override
  State<MotionSheet> createState() => _MotionSheetState();
}

class _MotionSheetState extends State<MotionSheet> with ClipEditing {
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
        final at = (us - k.startUs).clamp(0, k.durationUs).toInt();
        void set(Map<String, double> v) => _try(c.pose(k, v, ease: _ease));
        return SheetFrame(
          title: k.animated ? 'Animation: ${k.keyframes('scale').length} points' : 'Position and animation',
          child: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 16), children: [
            Wrap(spacing: 8, children: [
              FilledButton.icon(
                  onPressed: () => _try(c.addKeyframe(k, ease: _ease)),
                  icon: const KeyframeIcon(size: 16, filled: true, color: Colors.black),
                  label: const Text('Add point at playhead')),
              if (k.animated) TextButton(onPressed: () => _try(c.clearAnimation(k)), child: const Text('Remove all')),
            ]),
            const Label('Movement to the next point'),
            BeatBox(
              controller: c,
              builder: (_, beat) => CardGrid([
                for (final e in const {'linear': 'Even', 'easeIn': 'Ease in', 'easeOut': 'Ease out', 'easeInOut': 'Smooth', 'bounce': 'Bounce', 'hold': 'Jump'}.entries)
                  StyleCard(key: ValueKey('card ${e.key}'), name: e.value, selected: e.key == _ease, onTap: () => setState(() => _ease = e.key), child: EaseCard(e.key, beat.frame)),
              ]),
            ),
            const SizedBox(height: 8),
            Setting('Size', k.valueAt('scale', at).clamp(.05, 4), .05, 4, (v) => set({'scale': v}), percent: true),
            Setting('Turn', k.valueAt('rotation', at).clamp(-180, 180), -180, 180, (v) => set({'rotation': v}), unit: '°'),
            Setting('Left - right', k.valueAt('x', at).clamp(-1, 1), -1, 1, (v) => set({'x': v}), percent: true),
            Setting('Up - down', k.valueAt('y', at).clamp(-1, 1), -1, 1, (v) => set({'y': v}), percent: true),
            const Label('Slow camera move'),
            BeatBox(
              controller: c,
              builder: (_, beat) => CardGrid(columns: 4, [
                for (final (i, (name, a, b, x, y)) in const [('Zoom in', 1.0, 1.2, .0, .0), ('Zoom out', 1.2, 1.0, .0, .0), ('Drift left', 1.2, 1.2, .08, -.08), ('Drift right', 1.2, 1.2, -.08, .08)].indexed)
                  StyleCard(
                      name: name,
                      selected: false,
                      onTap: () => _try(c.drift(k, fromScale: a, toScale: b, fromX: x, toX: y)),
                      child: DriftCard(i + 4, beat.frame, fromScale: a, toScale: b, fromX: x, toX: y)),
              ]),
            ),
          ]),
        );
      });
}

/// Opacity, blending, fades, and picture-in-picture frames.
class FrameSheet extends StatefulWidget {
  final EditorController controller;
  final String clipId;
  final VoidCallback? onDone;
  const FrameSheet({super.key, required this.controller, required this.clipId, this.onDone});
  @override
  State<FrameSheet> createState() => _FrameSheetState();
}

class _FrameSheetState extends State<FrameSheet> with ClipEditing {
  @override
  EditorController get c => widget.controller;
  @override
  String get clipId => widget.clipId;

  static const _places = {
    'Top left': (-.29, -.33), 'Top right': (.29, -.33), 'Bottom left': (-.29, .33), 'Bottom right': (.29, .33), 'Centre': (0.0, 0.0),
  };

  @override
  Widget build(BuildContext context) {
    final k = clip;
    if (k == null) return const SizedBox(height: 40);
    final f = k.look['frame'] as Map? ?? const {};
    double n(String x) => (f[x] as num?)?.toDouble() ?? 0;
    final at = (c.playhead.value - k.startUs).clamp(0, k.durationUs).toInt();
    return SheetFrame(
      title: 'Opacity and blend',
      onDone: widget.onDone,
      child: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 16), children: [
        Setting('Opacity', k.valueAt('opacity', at), 0, 1, (v) {
          final error = c.pose(k, {'opacity': v});
          if (error != null) toast(context, error, above: 340);
        }, percent: true),
        const Label('Mix with the picture below'),
        CardGrid([
          for (final e in const {'normal': 'Normal', 'overlay': 'Overlay', 'screen': 'Screen', 'multiply': 'Multiply', 'lighten': 'Lighten', 'darken': 'Darken', 'softLight': 'Soft light'}.entries)
            StyleCard(key: ValueKey('card ${e.key}'), name: e.value, selected: e.key == k.json['blendMode'], onTap: () => run('setClipProperties', {'blendMode': e.key}), child: BlendCard(e.key)),
        ]),
        const SizedBox(height: 8),
        Setting('Fade in', (k.json['fadeInUs'] as int) / 1e6, 0, 5, (v) => run('setClipProperties', {'fadeInSec': v}), unit: ' s'),
        Setting('Fade out', (k.json['fadeOutUs'] as int) / 1e6, 0, 5, (v) => run('setClipProperties', {'fadeOutSec': v}), unit: ' s'),
        if (!k.onMain && !k.isText) ...[
          const Label('Small window'),
          CardGrid([
            for (final (i, e) in _places.entries.indexed)
              StyleCard(
                  name: e.key,
                  selected: false,
                  child: WindowCard(i, e.value.$1, e.value.$2, e.key == 'Centre' ? .7 : .4),
                  onTap: () {
                    final error = c.edit('batch', {
                      'commands': [
                        {
                          'command': 'setClipProperties',
                          'params': {'clipId': k.id, 'x': e.value.$1, 'y': e.value.$2, 'scale': e.key == 'Centre' ? .7 : .36}
                        },
                        {
                          'command': 'setLook',
                          'params': {
                            'clipId': k.id,
                            'look': {'frame': {'radius': .12, 'border': .02, 'shadow': .6, 'color': '#FFFFFF'}}
                          }
                        },
                      ]
                    });
                    if (error != null) toast(context, error, above: 340);
                  }),
          ]),
        ],
        Setting('Rounded corners', n('radius'), 0, .5, (v) => look({'frame': {'radius': v}}), percent: true),
        Setting('Border', n('border'), 0, .1, (v) => look({'frame': {'border': v}}), percent: true),
        Colors2(value: f['color'] as String? ?? '#FFFFFF', onChanged: (v) => look({'frame': {'color': v}})),
        Setting('Shadow', n('shadow'), 0, 1, (v) => look({'frame': {'shadow': v}}), percent: true),
      ]),
    );
  }
}

class CropSheet extends StatefulWidget {
  final EditorController controller;
  final String clipId;
  final VoidCallback? onDone;
  const CropSheet({super.key, required this.controller, required this.clipId, this.onDone});
  @override
  State<CropSheet> createState() => _CropSheetState();
}

class _CropSheetState extends State<CropSheet> with ClipEditing {
  @override
  EditorController get c => widget.controller;
  @override
  String get clipId => widget.clipId;

  @override
  Widget build(BuildContext context) {
    final k = clip;
    if (k == null) return const SizedBox(height: 40);
    final q = [for (final v in (k.look['crop'] as List?) ?? [0, 0, 0, 0]) (v as num).toDouble()];
    final turn = k.look['turn'] as int? ?? 0;
    final h = k.look['flipH'] as bool? ?? false, v = k.look['flipV'] as bool? ?? false;
    void crop(int i, double x) {
      final other = q[(i + 2) % 4];
      look({'crop': [...q]..[i] = math.min(x, .9 - other)});
    }

    /// The largest centred part with this shape.
    void shape(double want) {
      final a = k.aspect;
      final w = a > want ? (1 - want / a) / 2 : 0.0, t = a > want ? 0.0 : (1 - a / want) / 2;
      look({'crop': [w, t, w, t]});
    }

    return SheetFrame(
      title: 'Crop and turn',
      onDone: widget.onDone,
      child: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 16), children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Text('Drag the edges of the picture above, or use the tools here.', style: TextStyle(color: Look.black.dim, fontSize: 12.5)),
        ),
        Wrap(spacing: 8, children: [
          ActionChip(avatar: const Icon(Icons.rotate_right_rounded), label: const Text('Turn 90°'), onPressed: () => look({'turn': (turn + 1) % 4})),
          FilterChip(label: const Text('Mirror'), selected: h, onSelected: (x) => look({'flipH': x})),
          FilterChip(label: const Text('Flip'), selected: v, onSelected: (x) => look({'flipV': x})),
        ]),
        const Label('Crop to a shape'),
        Wrap(spacing: 8, children: [
          for (final r in const ['9:16', '16:9', '1:1', '4:5', '2.35:1'])
            ActionChip(label: Text(r), onPressed: () => shape(p.ratioOf(r))),
          ActionChip(label: const Text('Whole picture'), onPressed: () => look({'crop': null})),
        ]),
        for (final (i, name) in const ['Left', 'Top', 'Right', 'Bottom'].indexed)
          Setting(name, q[i], 0, .9, (x) => crop(i, x), percent: true),
      ]),
    );
  }
}

/// Shape and background of the whole video.
class RatioSheet extends StatelessWidget {
  final EditorController controller;
  const RatioSheet({super.key, required this.controller});

  static const _gradients = {
    'Night': ('#1B2A5B', '#05060A'), 'Sunset': ('#FF7A59', '#5B2A86'), 'Mint': ('#7BE0C3', '#1F5F8B'), 'Candy': ('#FF9AD5', '#7A5CFF'), 'Sand': ('#F4E3C1', '#C08457'),
  };

  @override
  Widget build(BuildContext context) {
    final bg = controller.project.json['background'] as Map;
    void set(Map<String, Object?> v) {
      final error = controller.edit('setCanvas', v);
      if (error != null) toast(context, error, above: 340);
    }

    return SheetFrame(
      title: 'Aspect ratio',
      child: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 16), children: [
        CardGrid(columns: 5, shape: 1, [
          for (final (i, r) in const ['9:16', '16:9', '1:1', '4:5', '2.35:1'].indexed)
            StyleCard(name: r, selected: r == controller.project.ratio, onTap: () => set({'ratio': r}), child: ShapeCard(i, p.ratioOf(r))),
        ]),
        const Label('Background'),
        Wrap(spacing: 8, children: [
          ChoiceChip(label: const Text('Blurred video'), selected: bg['type'] == 'blur', onSelected: (_) => set({'background': {'type': 'blur'}})),
          ActionChip(
              label: const Text('Your photo'),
              onPressed: () async {
                final uris = await GalleryScreen.open(context, single: true, photos: true);
                if (uris.isNotEmpty) set({'background': {'type': 'image', 'source': uris.first}});
              }),
        ]),
        const Label('Colour'),
        Colors2(
            value: bg['type'] == 'solid' ? bg['color'] as String? ?? '' : '',
            onChanged: (v) => set({'background': {'type': 'solid', 'color': v}})),
        const Label('Two colours'),
        CardGrid(columns: 5, shape: 1, [
          for (final e in _gradients.entries)
            StyleCard(
                name: e.key,
                selected: bg['type'] == 'gradient' && bg['from'] == e.value.$1,
                onTap: () => set({'background': {'type': 'gradient', 'from': e.value.$1, 'to': e.value.$2}}),
                child: DecoratedBox(
                    decoration: BoxDecoration(
                        gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [colorOf(e.value.$1), colorOf(e.value.$2)])))),
        ]),
      ]),
    );
  }
}
