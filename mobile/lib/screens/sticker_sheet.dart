import 'package:flutter/material.dart';

import 'parts.dart';

const _emoji = '😀 😂 🥰 😍 🤩 😎 🥳 😭 😱 🤯 😡 🤔 🙄 😴 🤫 🤪 👻 💀 🤖 👽 '
    '👍 👎 👏 🙌 🙏 💪 👋 ✌️ 🤞 👉 👈 👆 👇 ❤️ 🧡 💛 💚 💙 💜 🖤 💔 💯 '
    '🔥 ✨ ⭐ 🌟 💥 💫 💦 ⚡ ☀️ 🌙 🌈 ☁️ ❄️ 🌊 🌸 🌹 🌴 🍀 '
    '🎉 🎊 🎁 🎂 🎈 🏆 🥇 🎵 🎶 🎤 🎧 🎬 📷 📌 📍 ✅ ❌ ❓ ❗ ➡️ ⬅️ ⬆️ ⬇️ '
    '🐶 🐱 🦊 🐻 🐼 🦄 🐝 🦋 🍕 🍔 🍟 🍩 🍦 ☕ 🍓 🍉 ⚽ 🏀 🎮 🚀 ✈️ 🚗 🏠 💰 💎';

/// Emoji stickers. Returns the chosen one.
class StickerSheet extends StatelessWidget {
  const StickerSheet({super.key});
  @override
  Widget build(BuildContext context) => SheetFrame(
        title: 'Stickers',
        child: GridView.count(
          crossAxisCount: 7,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          children: [
            for (final e in _emoji.split(' '))
              InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => PanelHost.close(context, e),
                child: Center(child: Text(e, style: const TextStyle(fontSize: 28))),
              ),
          ],
        ),
      );
}

/// Pen settings while drawing on the picture.
class Pen {
  String color = '#FFD60A';
  double width = .015;
  bool glow = false, animate = true;
  final strokes = <Map<String, Object?>>[];

  /// Set when a mask is drawn for this clip instead of a drawing.
  String? maskFor;
  String tool = 'keep'; // keep | erase | lasso | pen

  /// The lasso looks for the edge of the thing it was drawn around.
  bool snap = true;
}

class MaskBar extends StatelessWidget {
  final Pen pen;
  final VoidCallback onChanged, onCancel, onDone;
  const MaskBar({super.key, required this.pen, required this.onChanged, required this.onCancel, required this.onDone});
  static const _help = {
    'keep': 'Paint over what should stay.', 'erase': 'Paint over what should go.',
    'lasso': 'Draw around what should stay.', 'pen': 'Tap points around what should stay.',
  };
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
        child: ListView(children: [
          Text(_help[pen.tool]!),
          Choices(options: const {'keep': 'Brush', 'erase': 'Eraser', 'lasso': 'Lasso', 'pen': 'Pen'}, value: pen.tool, onChanged: (v) { pen.tool = v; onChanged(); }),
          if (pen.tool == 'keep' || pen.tool == 'erase')
            Setting('Brush size', pen.width, .02, .3, (v) { pen.width = v; onChanged(); }, percent: true),
          if (pen.tool == 'lasso')
            SwitchListTile(
                contentPadding: EdgeInsets.zero, dense: true, title: const Text('Snap to edges'), value: pen.snap, onChanged: (v) { pen.snap = v; onChanged(); }),
          ActionChip(label: const Text('Undo last'), onPressed: pen.strokes.isEmpty ? null : () { pen.strokes.removeLast(); onChanged(); }),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(child: OutlinedButton(onPressed: onCancel, child: const Text('Cancel'))),
            const SizedBox(width: 10),
            Expanded(child: FilledButton(onPressed: pen.strokes.isEmpty ? null : onDone, child: const Text('Use mask'))),
          ]),
        ]),
      );
}

class PenBar extends StatelessWidget {
  final Pen pen;
  final VoidCallback onChanged, onCancel, onDone;
  const PenBar({super.key, required this.pen, required this.onChanged, required this.onCancel, required this.onDone});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
        child: ListView(children: [
          const Text('Draw on the picture above'),
          const SizedBox(height: 6),
          Colors2(value: pen.color, onChanged: (v) { pen.color = v; onChanged(); }),
          Setting('Thickness', pen.width, .004, .06, (v) { pen.width = v; onChanged(); }, percent: true),
          Wrap(spacing: 8, children: [
            FilterChip(label: const Text('Glow'), selected: pen.glow, onSelected: (v) { pen.glow = v; onChanged(); }),
            FilterChip(label: const Text('Draw itself'), selected: pen.animate, onSelected: (v) { pen.animate = v; onChanged(); }),
            ActionChip(
                label: const Text('Undo line'),
                onPressed: pen.strokes.isEmpty ? null : () { pen.strokes.removeLast(); onChanged(); }),
          ]),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(child: OutlinedButton(onPressed: onCancel, child: const Text('Cancel'))),
            const SizedBox(width: 10),
            Expanded(child: FilledButton(onPressed: pen.strokes.isEmpty ? null : onDone, child: const Text('Add drawing'))),
          ]),
        ]),
      );
}

class PenPainter extends CustomPainter {
  final Pen pen;
  final int version;
  PenPainter(this.pen) : version = pen.strokes.fold(pen.strokes.length, (n, s) => n + (s['points'] as List).length);
  @override
  void paint(Canvas canvas, Size size) {
    for (final s in pen.strokes) {
      final pts = (s['points'] as List).cast<double>();
      final path = Path()..moveTo(pts[0] * size.width, pts[1] * size.height);
      for (var i = 2; i + 1 < pts.length; i += 2) {
        path.lineTo(pts[i] * size.width, pts[i + 1] * size.height);
      }
      if (s['closed'] == true) {
        canvas.drawPath(path..close(), Paint()..color = const Color(0x664F8CFF));
        for (var i = 0; i + 1 < pts.length && s['smooth'] == true; i += 2) {
          canvas.drawCircle(Offset(pts[i] * size.width, pts[i + 1] * size.height), 5, Paint()..color = Colors.white);
        }
        continue;
      }
      canvas.drawPath(
          path,
          Paint()
            ..color = colorOf(s['color'] as String)
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round
            ..strokeWidth = (s['width'] as double) * size.shortestSide);
    }
  }

  @override
  bool shouldRepaint(PenPainter o) => o.version != version;
}
