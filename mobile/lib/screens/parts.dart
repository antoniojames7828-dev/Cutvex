import 'package:flutter/material.dart';

import '../core/editor_controller.dart';
import '../core/look.dart';

/// A drawer that takes the place of the timeline, so that the video above it stays free.
class PanelHost extends InheritedWidget {
  final void Function(Object? result) onClose;
  const PanelHost({super.key, required this.onClose, required super.child});

  static PanelHost? _of(BuildContext c) => c.getInheritedWidgetOfExactType<PanelHost>();

  /// Closes the drawer this widget is in, wherever it is shown.
  static void close(BuildContext c, [Object? result]) {
    final host = _of(c);
    // The keyboard of a search field goes with its drawer.
    FocusManager.instance.primaryFocus?.unfocus();
    host == null ? Navigator.pop(c, result) : host.onClose(result);
  }

  @override
  bool updateShouldNotify(PanelHost old) => false;
}

/// Rebuilds only when what it shows has changed, not with every move of the playhead.
class Watch<T> extends StatefulWidget {
  final Listenable on;
  final T Function() read;
  final Widget Function(BuildContext context, T value) build;
  const Watch({super.key, required this.on, required this.read, required this.build});
  @override
  State<Watch<T>> createState() => _WatchState<T>();
}

class _WatchState<T> extends State<Watch<T>> {
  late T _now = widget.read();
  void _look() {
    final v = widget.read();
    if (v != _now) setState(() => _now = v);
  }

  @override
  void initState() {
    super.initState();
    widget.on.addListener(_look);
  }

  @override
  void didUpdateWidget(Watch<T> old) {
    super.didUpdateWidget(old);
    if (old.on != widget.on) {
      old.on.removeListener(_look);
      widget.on.addListener(_look);
    }
    _now = widget.read();
  }

  @override
  void dispose() {
    widget.on.removeListener(_look);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.build(context, _now);
}

/// Asks before something big is removed.
Future<bool> confirm(BuildContext context, String title, String text, String yes) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(text),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(
              style: FilledButton.styleFrom(backgroundColor: const Color(0xFFE5383B), foregroundColor: Colors.white),
              onPressed: () => Navigator.pop(context, true),
              child: Text(yes)),
        ],
      ),
    ) ??
    false;

/// The common shape of every drawer above the timeline.
class SheetFrame extends StatelessWidget {
  final String? title;
  final Widget? tabs;
  final Widget child;
  final double height;

  /// Set when the drawer is part of the editor instead of lying on top of it.
  final VoidCallback? onDone;
  const SheetFrame({super.key, this.title, this.tabs, required this.child, this.height = 324, this.onDone});

  @override
  Widget build(BuildContext context) {
    final body = Column(children: [
            Row(children: [
              Expanded(
                child: tabs ??
                    Padding(
                      padding: const EdgeInsets.only(left: 18),
                      child: Text(title ?? '', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                    ),
              ),
              IconButton(
                  onPressed: onDone ?? () => PanelHost.close(context),
                  icon: const Icon(Icons.check_rounded, semanticLabel: 'Done')),
            ]),
            Expanded(child: child),
          ]);
    if (PanelHost._of(context) != null || onDone != null) return body;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SizedBox(height: height, child: body),
    );
  }
}

class Label extends StatelessWidget {
  final String text;
  const Label(this.text, {super.key});
  @override
  Widget build(BuildContext context) => Padding(
      padding: const EdgeInsets.only(top: 14, bottom: 8),
      child: Text(text, style: const TextStyle(fontWeight: FontWeight.w600)));
}

class Choices extends StatelessWidget {
  final Map<String, String> options;
  final String value;
  final ValueChanged<String> onChanged;
  const Choices({super.key, required this.options, required this.value, required this.onChanged});
  @override
  Widget build(BuildContext context) => Wrap(spacing: 8, runSpacing: 0, children: [
        for (final e in options.entries)
          ChoiceChip(label: Text(e.value), selected: e.key == value, onSelected: (_) => onChanged(e.key)),
      ]);
}

/// A named slider. The picture follows while the finger moves; the whole movement is one step back.
class Setting extends StatefulWidget {
  final String name, unit;
  final double value, min, max;
  final bool percent;
  final ValueChanged<double> onChanged;
  const Setting(this.name, this.value, this.min, this.max, this.onChanged,
      {super.key, this.unit = '', this.percent = false, this.show, this.live = true});

  /// False for changes that take long, such as the speed.
  final bool live;
  final String Function(double)? show;
  @override
  State<Setting> createState() => _SettingState();
}

class _SettingState extends State<Setting> {
  double? _live;
  Object _hold = Object();
  final _pause = Stopwatch()..start();

  void _move(double x) {
    setState(() => _live = x);
    if (!widget.live || _pause.elapsedMilliseconds < 70) return;
    _pause.reset();
    _tell(x);
  }

  void _tell(double x) {
    EditorController.holding = _hold;
    widget.onChanged(x);
    EditorController.holding = null;
  }

  @override
  Widget build(BuildContext context) {
    final v = (_live ?? widget.value).clamp(widget.min, widget.max);
    final text = widget.show != null
        ? widget.show!(v)
        : widget.percent ? '${(v * 100).round()}%' : '${v.toStringAsFixed(widget.max >= 20 ? 0 : 1)}${widget.unit}';
    return Row(children: [
      SizedBox(width: 108, child: Text(widget.name, style: const TextStyle(fontSize: 13))),
      Expanded(
        child: Slider(
          value: v,
          min: widget.min,
          max: widget.max,
          semanticFormatterCallback: (_) => '${widget.name} $text',
          onChangeStart: (_) => _hold = Object(),
          onChanged: _move,
          onChangeEnd: (x) {
            setState(() => _live = null);
            _tell(x);
          },
        ),
      ),
      SizedBox(width: 50, child: Text(text, textAlign: TextAlign.end, style: const TextStyle(fontSize: 12.5))),
    ]);
  }
}

const kSwatches = {
  '#FFFFFF': 'White', '#000000': 'Black', '#9AA0AC': 'Grey', '#FF3B30': 'Red', '#FF9500': 'Orange', '#FFD60A': 'Yellow',
  '#34C759': 'Green', '#00C7BE': 'Teal', '#4F8CFF': 'Blue', '#8B5CFF': 'Violet', '#FF4D8D': 'Pink', '#A2672D': 'Brown',
};

Color colorOf(String hex) {
  final h = hex.replaceFirst('#', '');
  return Color(int.tryParse(h.length == 6 ? 'FF$h' : h, radix: 16) ?? 0);
}

/// A row of colours.
class Colors2 extends StatelessWidget {
  final String value;
  final bool none;
  final ValueChanged<String> onChanged;
  const Colors2({super.key, required this.value, required this.onChanged, this.none = false});
  @override
  Widget build(BuildContext context) => SizedBox(
        height: 44,
        child: ListView(scrollDirection: Axis.horizontal, children: [
          for (final e in {if (none) '': 'None', ...kSwatches}.entries)
            Semantics(
              button: true,
              label: e.value,
              selected: e.key.toUpperCase() == value.toUpperCase(),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => onChanged(e.key),
                child: Container(
                  width: 34,
                  height: 34,
                  margin: const EdgeInsets.only(right: 8, top: 5, bottom: 5),
                  decoration: BoxDecoration(
                    color: colorOf(e.key),
                    shape: BoxShape.circle,
                    border: Border.all(
                        color: e.key.toUpperCase() == value.toUpperCase() ? Colors.white : Look.black.line,
                        width: e.key.toUpperCase() == value.toUpperCase() ? 3 : 1.5),
                  ),
                  child: e.key.isEmpty ? Icon(Icons.block_rounded, size: 18, color: Look.black.dim) : null,
                ),
              ),
            ),
        ]),
      );
}

/// Cutvex's sign for a keyframe: a square on its corner. On buttons a second, faded edge stands behind it on the right,
/// and a plus or minus at the top left tells what a tap will do.
class KeyframeIcon extends StatelessWidget {
  final double size;
  final Color color;
  final bool filled, pair;

  /// A thin dark line around it, so that it can be seen on any picture.
  final bool edge;

  /// '+' or '-', or nothing.
  final String mark;
  final String? label;
  const KeyframeIcon(
      {super.key, this.size = 24, this.color = Colors.white, this.filled = false, this.pair = false, this.edge = false, this.mark = '', this.label});
  @override
  Widget build(BuildContext context) =>
      Semantics(label: label, child: CustomPaint(size: Size.square(size), painter: _KeyframePainter(color, filled, pair, edge, mark)));
}

class _KeyframePainter extends CustomPainter {
  final Color color;
  final bool filled, pair, edge;
  final String mark;
  const _KeyframePainter(this.color, this.filled, this.pair, this.edge, this.mark);

  @override
  void paint(Canvas canvas, Size s) {
    final u = s.width;
    Paint line(Color c, [double wide = .08]) => Paint()
      ..color = c
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round
      ..strokeWidth = u * wide;
    // On buttons it stands a little lower and to the right, which leaves the corner for the sign.
    final r = u * (pair ? .3 : .4), x = u * (pair ? .5 : .5), y = u * (pair ? .58 : .5);
    final square = Path()
      ..moveTo(x, y - r)
      ..lineTo(x + r, y)
      ..lineTo(x, y + r)
      ..lineTo(x - r, y)
      ..close();
    if (pair) {
      final b = x + u * .17;
      canvas.drawPath(
          Path()
            ..moveTo(b, y - r)
            ..lineTo(b + r, y)
            ..lineTo(b, y + r),
          line(color.withAlpha(110)));
    }
    if (edge) canvas.drawPath(square, line(Colors.black87, .3));
    if (filled) canvas.drawPath(square, Paint()..color = color);
    canvas.drawPath(square, line(color));
    if (mark.isEmpty) return;
    final m = u * .125, c = Offset(u * .16, u * .2), sign = line(color, .09);
    canvas.drawLine(c.translate(-m, 0), c.translate(m, 0), sign);
    if (mark == '+') canvas.drawLine(c.translate(0, -m), c.translate(0, m), sign);
  }

  @override
  bool shouldRepaint(_KeyframePainter o) => o.color != color || o.filled != filled || o.mark != mark;
}
