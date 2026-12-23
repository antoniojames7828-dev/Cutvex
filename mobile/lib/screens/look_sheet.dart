import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/editor_controller.dart';
import '../core/look.dart';
import '../core/media.dart';
import '../core/project.dart' as p;
import 'parts.dart';

const kFilters = {
  '': 'None', 'mono': 'Mono', 'noir': 'Noir', 'sepia': 'Sepia', 'vintage': 'Vintage', 'warm': 'Warm', 'cool': 'Cool',
  'vivid': 'Vivid', 'fade': 'Faded', 'cinema': 'Cinema', 'film': 'Film', 'sunset': 'Sunset', 'forest': 'Forest',
  'candy': 'Candy', 'cyber': 'Cyber', 'bleach': 'Bleach', 'dusk': 'Dusk',
};
const _adjust = {
  'brightness': 'Brightness', 'contrast': 'Contrast', 'saturation': 'Saturation', 'vibrance': 'Vibrance',
  'highlights': 'Highlights', 'shadows': 'Shadows', 'temperature': 'Temperature', 'tint': 'Tint',
  'sharpen': 'Sharpen', 'clarity': 'Clarity', 'texture': 'Texture', 'vignette': 'Vignette', 'grain': 'Film grain',
};
const _hues = {
  'Red': Color(0xFFE53935), 'Orange': Color(0xFFFB8C00), 'Yellow': Color(0xFFFDD835), 'Green': Color(0xFF43A047),
  'Teal': Color(0xFF00ACC1), 'Blue': Color(0xFF1E66F5), 'Purple': Color(0xFF8E44EC), 'Pink': Color(0xFFE91E8C),
};

mixin ClipEditing<T extends StatefulWidget> on State<T> {
  EditorController get c;
  String get clipId;
  p.Clip? get clip => c.clip(clipId);
  void run(String command, Map<String, Object?> params) {
    final error = c.edit(command, {'clipId': clipId, ...params});
    if (error != null) toast(context, error, above: 340);
  }

  void look(Map<String, Object?> change) => run('setLook', {'look': change});
}

/// Filters and every colour tool, for a clip or an adjustment layer.
class LookSheet extends StatefulWidget {
  final EditorController controller;
  final String clipId;
  const LookSheet({super.key, required this.controller, required this.clipId});
  @override
  State<LookSheet> createState() => _LookSheetState();
}

class _LookSheetState extends State<LookSheet> with ClipEditing {
  @override
  EditorController get c => widget.controller;
  @override
  String get clipId => widget.clipId;

  int _hue = 0;
  String _curve = 'm', _wheel = 'Shadows';

  Future<void> _lut() async {
    final f = await Media.openDocument(const ['application/octet-stream', 'text/plain', '*/*']);
    if (f == null || !mounted) return;
    if (!f.name.toLowerCase().endsWith('.cube')) {
      toast(context, 'Choose a .cube file', above: 340);
      return;
    }
    look({
      'lut': {'path': c.app.keep(c.draftId, f.path, f.name), 'name': f.name, 'mix': 1.0}
    });
  }

  @override
  Widget build(BuildContext context) {
    final k = clip;
    if (k == null) return const SizedBox(height: 40);
    final filter = k.json['filter'] as String;
    final adj = k.json['adjustments'] as Map<String, dynamic>;
    List<double> list(String name, int n) {
      final v = k.look[name] as List?;
      return List.generate(n, (i) => v == null ? 0 : (v[i] as num).toDouble());
    }

    final hsl = list('hsl', 24), wheels = list('wheels', 9);
    final lut = k.look['lut'] as Map?;
    final w = const ['Shadows', 'Midtones', 'Highlights'].indexOf(_wheel) * 3;
    return DefaultTabController(
      length: 6,
      child: SheetFrame(
        tabs: const TabBar(isScrollable: true, tabAlignment: TabAlignment.start, tabs: [
          Tab(text: 'Filters'), Tab(text: 'Adjust'), Tab(text: 'HSL'), Tab(text: 'Curves'), Tab(text: 'Wheels'), Tab(text: 'LUT'),
        ]),
        child: TabBarView(physics: const NeverScrollableScrollPhysics(), children: [
          ListView(padding: const EdgeInsets.fromLTRB(16, 10, 16, 16), children: [
            Choices(options: kFilters, value: filter, onChanged: (v) => run('setClipProperties', {'filter': v})),
            if (filter.isNotEmpty)
              Setting('Strength', (k.json['filterIntensity'] as num).toDouble(), 0, 1,
                  (v) => run('setClipProperties', {'filterIntensity': v}), percent: true),
          ]),
          ListView(padding: const EdgeInsets.fromLTRB(16, 6, 16, 16), children: [
            for (final e in _adjust.entries)
              Setting(e.value, (adj[e.key] as num?)?.toDouble() ?? 0, e.key == 'grain' ? 0 : -1, 1,
                  (v) => run('setAdjustment', {'name': e.key, 'value': v.abs() < .02 ? 0 : v}), percent: true),
          ]),
          ListView(padding: const EdgeInsets.fromLTRB(16, 10, 16, 16), children: [
            Wrap(spacing: 10, children: [
              for (final (i, e) in _hues.entries.indexed)
                Semantics(
                  button: true,
                  label: e.key,
                  selected: i == _hue,
                  child: GestureDetector(
                    onTap: () => setState(() => _hue = i),
                    child: Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                          color: e.value,
                          shape: BoxShape.circle,
                          border: Border.all(color: i == _hue ? Colors.white : Colors.transparent, width: 3)),
                    ),
                  ),
                ),
            ]),
            for (final (j, name) in const ['Hue', 'Saturation', 'Lightness'].indexed)
              Setting(name, hsl[_hue * 3 + j], -1, 1, (v) => look({'hsl': [...hsl]..[_hue * 3 + j] = v}), percent: true),
            TextButton(onPressed: () => look({'hsl': null}), child: const Text('Reset all colours')),
          ]),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
            child: Row(children: [
              Expanded(
                child: CurveEditor(
                  key: ValueKey(_curve),
                  points: [
                    for (final q in ((k.look['curves'] as Map?)?[_curve] as List?) ?? const [[0, 0], [1, 1]])
                      Offset(((q as List)[0] as num).toDouble(), (q[1] as num).toDouble())
                  ],
                  color: switch (_curve) { 'r' => Colors.redAccent, 'g' => Colors.greenAccent, 'b' => Colors.lightBlueAccent, _ => Colors.white },
                  onChanged: (v) => look({
                    'curves': {_curve: [for (final o in v) [o.dx, o.dy]]}
                  }),
                ),
              ),
              const SizedBox(width: 12),
              SizedBox(
                width: 104,
                child: ListView(children: [
                  Choices(options: const {'m': 'All', 'r': 'Red', 'g': 'Green', 'b': 'Blue'}, value: _curve, onChanged: (v) => setState(() => _curve = v)),
                  TextButton(onPressed: () => look({'curves': null}), child: const Text('Reset')),
                ]),
              ),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
            child: Row(children: [
              Expanded(
                child: ColorWheel(
                  rgb: wheels.sublist(w, w + 3),
                  onChanged: (v) => look({'wheels': [...wheels]..setRange(w, w + 3, v)}),
                ),
              ),
              SizedBox(
                width: 118,
                child: ListView(children: [
                  Choices(
                      options: const {'Shadows': 'Shadows', 'Midtones': 'Midtones', 'Highlights': 'Highlights'},
                      value: _wheel,
                      onChanged: (v) => setState(() => _wheel = v)),
                  TextButton(onPressed: () => look({'wheels': null}), child: const Text('Reset')),
                ]),
              ),
            ]),
          ),
          ListView(padding: const EdgeInsets.all(16), children: [
            Text(lut == null ? 'Use a colour table (.cube) from another app or camera.' : '${lut['name']}'),
            const SizedBox(height: 12),
            FilledButton.icon(onPressed: _lut, icon: const Icon(Icons.folder_open_rounded), label: const Text('Choose a .cube file')),
            if (lut != null) ...[
              Setting('Strength', (lut['mix'] as num).toDouble(), 0, 1, (v) => look({'lut': {'mix': v}}), percent: true),
              TextButton(onPressed: () => look({'lut': null}), child: const Text('Remove')),
            ],
          ]),
        ]),
      ),
    );
  }
}

/// A curve: drag anywhere on it to bend it, double tap a point to remove it.
class CurveEditor extends StatefulWidget {
  final List<Offset> points;
  final Color color;
  final double minY, maxY;
  final ValueChanged<List<Offset>> onChanged;
  final String Function(Offset)? label;
  const CurveEditor({super.key, required this.points, required this.onChanged, this.color = Colors.white, this.minY = 0, this.maxY = 1, this.label});
  @override
  State<CurveEditor> createState() => _CurveEditorState();
}

class _CurveEditorState extends State<CurveEditor> {
  List<Offset>? _live;
  int _held = -1;
  List<Offset> get _now => _live ?? widget.points;

  Offset _toScreen(Offset q, Size s) => Offset(q.dx * s.width, (1 - (q.dy - widget.minY) / (widget.maxY - widget.minY)) * s.height);
  Offset _fromScreen(Offset q, Size s) =>
      Offset((q.dx / s.width).clamp(0.0, 1.0), widget.minY + (1 - q.dy / s.height).clamp(0.0, 1.0) * (widget.maxY - widget.minY));
  int _near(Offset at, Size s) {
    for (final (i, q) in _now.indexed) {
      if ((_toScreen(q, s) - at).distance < 26) return i;
    }
    return -1;
  }

  void _commit() {
    final v = _live;
    setState(() {
      _live = null;
      _held = -1;
    });
    if (v != null) widget.onChanged(v);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final s = box.biggest;
        return Semantics(
          label: 'Curve',
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onDoubleTapDown: (d) {
              final i = _near(d.localPosition, s);
              if (i > 0 && i < _now.length - 1) {
                widget.onChanged([..._now]..removeAt(i));
              }
            },
            onDoubleTap: () {},
            onPanDown: (d) {
              final v = [..._now];
              var i = _near(d.localPosition, s);
              if (i < 0 && v.length < 12) {
                final q = _fromScreen(d.localPosition, s);
                i = v.indexWhere((o) => o.dx > q.dx);
                if (i < 0) i = v.length;
                v.insert(i, q);
              }
              setState(() {
                _held = i;
                _live = v;
              });
            },
            onPanUpdate: (d) {
              final i = _held;
              if (i < 0) return;
              final v = [..._now];
              var q = _fromScreen(d.localPosition, s);
              final low = i == 0 ? 0.0 : v[i - 1].dx + .02, high = i == v.length - 1 ? 1.0 : v[i + 1].dx - .02;
              q = Offset(i == 0 ? 0 : i == v.length - 1 ? 1 : q.dx.clamp(low, math.max(low, high)), q.dy);
              v[i] = q;
              setState(() => _live = v);
            },
            onPanEnd: (_) => _commit(),
            onPanCancel: () => setState(() => _live = null),
            child: CustomPaint(
              size: s,
              painter: _CurvePainter([for (final q in _now) _toScreen(q, s)], widget.color, _held,
                  widget.label == null || _held < 0 ? null : widget.label!(_now[_held])),
            ),
          ),
        );
      });
}

class _CurvePainter extends CustomPainter {
  final List<Offset> pts;
  final Color color;
  final int held;
  final String? label;
  const _CurvePainter(this.pts, this.color, this.held, this.label);

  @override
  void paint(Canvas canvas, Size s) {
    final grid = Paint()..color = Look.black.line;
    canvas.drawRRect(RRect.fromRectAndRadius(Offset.zero & s, const Radius.circular(10)), Paint()..color = const Color(0xFF0C0D12));
    for (var i = 1; i < 4; i++) {
      canvas
        ..drawLine(Offset(s.width * i / 4, 0), Offset(s.width * i / 4, s.height), grid)
        ..drawLine(Offset(0, s.height * i / 4), Offset(s.width, s.height * i / 4), grid);
    }
    final path = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (var i = 0; i + 1 < pts.length; i++) {
      final a = pts[i], b = pts[i + 1], m = (a.dx + b.dx) / 2;
      path.cubicTo(m, a.dy, m, b.dy, b.dx, b.dy);
    }
    canvas.drawPath(path, Paint()..color = color..style = PaintingStyle.stroke..strokeWidth = 2.5);
    for (final (i, q) in pts.indexed) {
      canvas.drawCircle(q, i == held ? 9 : 6, Paint()..color = color);
    }
    if (label != null) {
      TextPainter(text: TextSpan(text: label, style: const TextStyle(fontSize: 13)), textDirection: TextDirection.ltr)
        ..layout()
        ..paint(canvas, const Offset(10, 8));
    }
  }

  @override
  bool shouldRepaint(_CurvePainter o) => true;
}

/// Drag from the centre towards a colour.
class ColorWheel extends StatefulWidget {
  final List<double> rgb;
  final ValueChanged<List<double>> onChanged;
  const ColorWheel({super.key, required this.rgb, required this.onChanged});
  @override
  State<ColorWheel> createState() => _ColorWheelState();
}

class _ColorWheelState extends State<ColorWheel> {
  Offset? _live;

  // The three primaries point 120 degrees apart and always add up to zero, so brightness stays.
  static const _r = Offset(1, 0), _g = Offset(-.5, .866), _b = Offset(-.5, -.866);
  static List<double> _rgb(Offset v) => [for (final a in [_r, _g, _b]) v.dx * a.dx + v.dy * a.dy];
  static Offset _vec(List<double> c) => (_r * c[0] + _g * c[1] + _b * c[2]) * (2 / 3);

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final d = math.min(box.maxWidth, box.maxHeight) - 8, r = d / 2;
        final at = _live ?? _vec(widget.rgb);
        Offset read(Offset q) {
          final v = Offset(q.dx - r, r - q.dy) / r;
          return v.distance > 1 ? v / v.distance : v;
        }

        return Center(
          child: Semantics(
            label: 'Colour wheel',
            child: GestureDetector(
              onPanDown: (e) => setState(() => _live = read(e.localPosition)),
              onPanUpdate: (e) => setState(() => _live = read(e.localPosition)),
              onPanEnd: (_) {
                final v = _live!;
                setState(() => _live = null);
                widget.onChanged(_rgb(v.distance < .04 ? Offset.zero : v));
              },
              child: Container(
                width: d,
                height: d,
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: SweepGradient(colors: [
                    Color(0xFFFF0000), Color(0xFFFF00FF), Color(0xFF0000FF), Color(0xFF00FFFF), Color(0xFF00FF00), Color(0xFFFFFF00), Color(0xFFFF0000),
                  ]),
                ),
                child: Container(
                  decoration: const BoxDecoration(
                      shape: BoxShape.circle, gradient: RadialGradient(colors: [Color(0xFF777777), Color(0x00777777)])),
                  child: Align(
                    alignment: Alignment(at.dx * .9, -at.dy * .9),
                    child: Container(
                        width: 22,
                        height: 22,
                        decoration: BoxDecoration(
                            shape: BoxShape.circle, color: Colors.white, border: Border.all(width: 2))),
                  ),
                ),
              ),
            ),
          ),
        );
      });
}
