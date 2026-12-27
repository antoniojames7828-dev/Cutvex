import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../core/editor_controller.dart';
import '../core/fonts.dart';
import '../core/look.dart';
import '../core/media.dart';
import '../core/photos.g.dart';
import '../core/project.dart' show easeAt;
import '../core/thumbs.dart';
import 'parts.dart';
import 'style_panels.dart' show Beat, MovingPicture;

/// The photo behind a card. Neighbours get different ones, and a card always keeps its own.
String photoOf(int i) => kPhotos[i % kPhotos.length];

/// A picture with its name below it: the shape of every choice of a look.
class StyleCard extends StatelessWidget {
  final String name;
  final bool selected;
  final VoidCallback onTap;
  final Widget child;
  const StyleCard({super.key, required this.name, required this.selected, required this.onTap, required this.child});

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        selected: selected,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Column(children: [
            Expanded(
              child: Container(
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(color: Look.black.line, borderRadius: BorderRadius.circular(9)),
                foregroundDecoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(9), border: Border.all(color: selected ? Colors.white : Colors.transparent, width: 2.2)),
                child: SizedBox.expand(child: RepaintBoundary(child: child)),
              ),
            ),
            const SizedBox(height: 3),
            SizedBox(
              height: 14,
              child: Text(name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textScaler: TextScaler.noScaling,
                  style: TextStyle(fontSize: 11, height: 1.1, color: selected ? Colors.white : Look.black.dim, fontWeight: selected ? FontWeight.w700 : FontWeight.w500)),
            ),
          ]),
        ),
      );
}

/// Cards in rows of three. Inside a list; only for a handful of choices.
class CardGrid extends StatelessWidget {
  final List<Widget> cards;
  final int columns;
  final double shape;
  const CardGrid(this.cards, {super.key, this.columns = 3, this.shape = usual});

  static const usual = 1.38; // 200 by 112 for the picture, and the name
  @override
  Widget build(BuildContext context) => GridView.count(
        crossAxisCount: columns,
        childAspectRatio: shape,
        mainAxisSpacing: 7,
        crossAxisSpacing: 8,
        shrinkWrap: true,
        primary: false,
        padding: EdgeInsets.zero,
        physics: const NeverScrollableScrollPhysics(),
        children: cards,
      );
}

/// A photo, a little darker, so that letters on it stay clear.
class CardPhoto extends StatelessWidget {
  final int index;
  final double shade;
  const CardPhoto(this.index, {super.key, this.shade = .3});
  @override
  Widget build(BuildContext context) => Image.asset(photoOf(index),
      fit: BoxFit.cover,
      cacheWidth: 240,
      color: Colors.black.withAlpha((255 * shade).round()),
      colorBlendMode: BlendMode.srcATop,
      errorBuilder: (_, __, ___) => const SizedBox.shrink());
}

/// Letters in a style, moving as they will in the video: the phone draws them with the same code, once, when the card first
/// comes on the screen.
class LetterCard extends StatefulWidget {
  final Map<String, Object?> style;
  final String says;
  final int photo;
  final Directory cache;
  final ValueListenable<int> frame;
  const LetterCard({super.key, required this.style, required this.says, required this.photo, required this.cache, required this.frame});
  @override
  State<LetterCard> createState() => _LetterCardState();
}

class _LetterCardState extends State<LetterCard> {
  String? _file;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void didUpdateWidget(LetterCard old) {
    super.didUpdateWidget(old);
    if (!mapEquals(old.style, widget.style) || old.says != widget.says) unawaited(_load());
  }

  Future<void> _load() async {
    final f = await _Strips.get(widget.cache, widget.style, widget.says, () => mounted);
    if (mounted && f != null && f != _file) setState(() => _file = f);
  }

  @override
  Widget build(BuildContext context) => Stack(fit: StackFit.expand, children: [
        CardPhoto(widget.photo),
        if (_file != null)
          MovingPicture(_file!, _Strips.frames, widget.frame, key: ValueKey(_file))
        else
          Center(
            child: Padding(
              padding: const EdgeInsets.all(5),
              child: ExcludeSemantics(
                child: FittedBox(
                  child: RichText(
                      text: TextSpan(
                          text: widget.style['caps'] == true ? widget.says.toUpperCase() : widget.says,
                          style: fontStyle(widget.style['font'] as String? ?? '', bold: false).copyWith(color: colorOf(widget.style['color'] as String? ?? '#FFFFFF'), fontSize: 17))),
                ),
              ),
            ),
          ),
      ]);
}

/// Draws the moving letters one after the other, the card that came last first, and keeps them on the phone.
class _Strips {
  static const frames = 12, width = 200, height = 112;
  static final _wishes = Queue<(String, Map<String, Object?>, String, bool Function(), Completer<String?>)>();
  static bool _busy = false;

  static Future<String?> get(Directory cache, Map<String, Object?> style, String says, bool Function() wanted) async {
    final path = '${cache.path}/styles/cards-3/${ThumbCache.hash('$says ${jsonEncode(style)}').toRadixString(16)}.webp';
    if (await File(path).exists()) return path;
    // A list that flies past is not worth the work.
    await Future<void>.delayed(const Duration(milliseconds: 90));
    if (!wanted()) return null;
    final done = Completer<String?>();
    _wishes.addFirst((path, style, says, wanted, done));
    unawaited(_work());
    return done.future;
  }

  static Future<void> _work() async {
    if (_busy) return;
    _busy = true;
    while (_wishes.isNotEmpty) {
      final (path, style, says, wanted, done) = _wishes.removeFirst();
      if (!wanted()) {
        done.complete(null);
        continue;
      }
      try {
        await Media.captionPreviews([style], says, [path], frames, width, height);
        done.complete(await File(path).exists() ? path : null);
      } catch (_) {
        done.complete(null); // the letters alone are shown
      }
    }
    _busy = false;
  }
}

/// How a photo comes in, goes out or moves all the time, by the same rules as Drawn.pose on the drawing side.
class MoveCard extends StatelessWidget {
  final String when, kind;
  final int photo;
  final ValueListenable<int> frame;
  const MoveCard({super.key, required this.when, required this.kind, required this.photo, required this.frame});

  @override
  Widget build(BuildContext context) {
    final image = Image.asset(photoOf(photo), fit: BoxFit.cover, cacheWidth: 240, errorBuilder: (_, __, ___) => const ColoredBox(color: kBlue));
    return ColoredBox(
      color: Colors.black,
      child: LayoutBuilder(
        builder: (_, box) => ValueListenableBuilder<int>(
          valueListenable: frame,
          child: image,
          builder: (_, f, child) {
            final (x, y, scale, turn, seen) = pose(when, kind, f / 12);
            return Opacity(
              opacity: seen.clamp(0, 1),
              child: Transform(
                alignment: Alignment.center,
                transform: Matrix4.identity()
                  ..translate(x * box.maxWidth, y * box.maxHeight)
                  ..rotateZ(turn * math.pi / 180)
                  ..scale(scale),
                child: child,
              ),
            );
          },
        ),
      ),
    );
  }

  /// [at] runs from 0 to 1. Returns the way to the side and down, the size, the turn in degrees and how much of it can be seen.
  static (double, double, double, double, double) pose(String when, String kind, double at) {
    var x = 0.0, y = 0.0, scale = 1.0, turn = 0.0, seen = 1.0;
    if (when == 'loop') {
      final t = at * 1.6, a = 2 * math.pi * t;
      switch (kind) {
        case 'pulse': scale = 1 + .08 * math.sin(a * 1.2);
        case 'wiggle': turn = 7 * math.sin(a * 1.6);
        case 'float': y = .05 * math.sin(a * .6);
        case 'spin': turn = at * 360;
        case 'shake': x = .03 * math.sin(a * 9); y = .02 * math.sin(a * 11.3);
        case 'flash': seen = math.sin(a * 2) > -.2 ? 1 : .15;
        case 'bounce': y = -.12 * math.sin(a * .8).abs();
      }
      return (x, y, scale, turn, seen);
    }
    final k = (when == 'in' ? at / .5 : (1 - at) / .5).clamp(0.0, 1.0), e = 1 - math.pow(1 - k, 3).toDouble();
    if (k < 1) {
      switch (kind) {
        case 'fade': seen = k;
        case 'slideUp': y = (1 - e) * .5; seen = k;
        case 'slideDown': y = -(1 - e) * .5; seen = k;
        case 'slideLeft': x = (1 - e) * .6; seen = k;
        case 'slideRight': x = -(1 - e) * .6; seen = k;
        case 'zoom': scale = .2 + .8 * e; seen = k;
        case 'pop': final q = k - 1; scale = math.max(.01, 1 + 3.7 * q * q * q + 2.7 * q * q);
        case 'spin': turn = (1 - e) * -180; scale = math.max(.01, e); seen = k;
      }
    }
    return (x, y, scale, turn, seen);
  }
}

/// Letters that show a choice in the text and caption panels.
class LetterChoices extends StatelessWidget {
  final Map<String, String> options;
  final String value;
  final ValueChanged<String> onChanged;

  /// The style of a card, on top of plain large letters.
  final Map<String, Object?> Function(String key) look;

  /// What a card says; its own name when nothing is given.
  final String? says;
  final int first;
  final Directory cache;
  final Beat beat;
  const LetterChoices({super.key, required this.options, required this.value, required this.onChanged, required this.look, this.says, this.first = 0, required this.cache, required this.beat});

  /// Large letters without a mark on the spoken word.
  static const plain = <String, Object?>{'font': 'asset:ArchivoBlack', 'bold': false, 'size': .19, 'color': '#FFFFFF', 'shadow': .12, 'shadowColor': '#000000', 'wordMode': 'off'};

  @override
  Widget build(BuildContext context) => CardGrid([
        for (final (i, e) in options.entries.indexed)
          () {
            final words = says ?? (e.key == 'none' ? 'Plain' : e.value.split(' ').first);
            return StyleCard(
              key: ValueKey('card ${e.key}'),
              name: e.value,
              selected: e.key == value,
              onTap: () => onChanged(e.key),
              child: LetterCard(
                  // One word always stays on one line.
                  style: {...plain, 'size': says == null ? math.min(.2, 1.1 / words.length) : .115, ...look(e.key)},
                  says: words, photo: first + i, cache: cache, frame: beat.frame),
            );
          }(),
      ]);
}

/// Movements for a text or a picture.
class MoveChoices extends StatelessWidget {
  final String when;
  final Map<String, String> options;
  final String value;
  final ValueChanged<String> onChanged;

  /// For a text the letters move; for anything else a photo does.
  final bool letters;
  final int first;
  final Directory cache;
  final Beat beat;
  const MoveChoices({super.key, required this.when, required this.options, required this.value, required this.onChanged, required this.letters, this.first = 0, required this.cache, required this.beat});

  @override
  Widget build(BuildContext context) => letters
      ? LetterChoices(options: options, value: value, onChanged: onChanged, first: first, cache: cache, beat: beat,
          look: (k) => {when: k, 'animSec': .7, if (when == 'out') 'lastsUs': 1800000})
      : CardGrid([
          for (final (i, e) in options.entries.indexed)
            StyleCard(key: ValueKey('card $when ${e.key}'), name: e.value, selected: e.key == value, onTap: () => onChanged(e.key), child: MoveCard(when: when, kind: e.key, photo: first + i, frame: beat.frame)),
        ]);
}

/// Gives the cards in it a clock.
class BeatBox extends StatefulWidget {
  final EditorController controller;
  final Widget Function(BuildContext context, Beat beat) builder;
  const BeatBox({super.key, required this.controller, required this.builder});
  @override
  State<BeatBox> createState() => _BeatBoxState();
}

class _BeatBoxState extends State<BeatBox> {
  late final _beat = Beat(widget.controller);

  @override
  void dispose() {
    _beat.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _beat.around(widget.builder(context, _beat));
}

/// Every font written in its own letters on a photo, in groups. Only the ones on the screen are made.
class FontCards extends StatelessWidget {
  final String value;
  final Map<String, Map<String, String>> groups;
  final ValueChanged<String> onChanged;
  final VoidCallback? onAdd;
  const FontCards({super.key, required this.value, required this.groups, required this.onChanged, this.onAdd});

  @override
  Widget build(BuildContext context) {
    var before = 0;
    return CustomScrollView(key: const PageStorageKey('fonts'), slivers: [
      for (final g in groups.entries)
        if (g.value.isNotEmpty) ...[
          if (groups.length > 1) SliverPadding(padding: const EdgeInsets.symmetric(horizontal: 14), sliver: SliverToBoxAdapter(child: Label(g.key))),
          () {
            final fonts = g.value.entries.toList(), first = before;
            before += fonts.length;
            return SliverPadding(
              padding: EdgeInsets.fromLTRB(14, groups.length > 1 ? 0 : 8, 14, 6),
              sliver: SliverGrid.builder(
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 3, childAspectRatio: 1.7, mainAxisSpacing: 7, crossAxisSpacing: 8),
                itemCount: fonts.length,
                itemBuilder: (_, i) => StyleCard(
                  key: ValueKey('font ${fonts[i].key}'),
                  name: fonts[i].value,
                  selected: fonts[i].key == value,
                  onTap: () => onChanged(fonts[i].key),
                  child: Stack(fit: StackFit.expand, children: [
                    CardPhoto(first + i, shade: .42),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                      child: ExcludeSemantics(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: RichText(
                              text: TextSpan(
                                  text: fonts[i].value.split(' ').first,
                                  style: fontStyle(fonts[i].key, bold: false).copyWith(fontSize: 26, color: Colors.white, shadows: const [Shadow(blurRadius: 4)]))),
                        ),
                      ),
                    ),
                  ]),
                ),
              ),
            );
          }(),
        ],
      if (onAdd != null)
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(14, 4, 14, 16),
          sliver: SliverToBoxAdapter(child: OutlinedButton.icon(onPressed: onAdd, icon: const Icon(Icons.add_rounded), label: const Text('Your font'))),
        ),
    ]);
  }
}

/// Two photos laid over each other the way a blend mode does it.
class BlendCard extends StatelessWidget {
  final String mode;
  const BlendCard(this.mode, {super.key});
  static const _modes = {
    'normal': BlendMode.srcOver, 'overlay': BlendMode.overlay, 'screen': BlendMode.screen, 'multiply': BlendMode.multiply, 'lighten': BlendMode.lighten,
    'darken': BlendMode.darken, 'softLight': BlendMode.softLight,
  };

  @override
  Widget build(BuildContext context) => Stack(fit: StackFit.expand, children: [
        Image.asset(photoOf(4), fit: BoxFit.cover, cacheWidth: 240, errorBuilder: (_, __, ___) => const SizedBox.shrink()),
        // The upper picture leaves a part of the lower one free, so that both can be told apart.
        CustomPaint(painter: _Blend(const AssetImage('assets/photos/dusk_skylines_evening_lake.webp'), _modes[mode] ?? BlendMode.srcOver, createLocalImageConfiguration(context))),
      ]);
}

class _Blend extends CustomPainter {
  final ImageProvider image;
  final BlendMode mode;
  final ImageConfiguration where;
  final ValueNotifier<ImageInfo?> _seen;
  _Blend(ImageProvider image, BlendMode mode, ImageConfiguration where) : this._(image, mode, where, ValueNotifier(null));
  _Blend._(this.image, this.mode, this.where, this._seen) : super(repaint: _seen) {
    late final ImageStreamListener l;
    final stream = image.resolve(where);
    l = ImageStreamListener((i, _) {
      _seen.value = i;
      stream.removeListener(l);
    }, onError: (_, __) => stream.removeListener(l));
    stream.addListener(l);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final i = _seen.value?.image;
    if (i == null) return;
    final to = Rect.fromLTWH(size.width * .34, 0, size.width * .66, size.height), a = to.width / to.height;
    final w = a > i.width / i.height ? i.width.toDouble() : i.height * a;
    canvas.drawImageRect(i, Rect.fromCenter(center: Offset(i.width / 2, i.height / 2), width: w, height: w / a), to, Paint()..blendMode = mode);
  }

  @override
  bool shouldRepaint(_Blend o) => o.mode != mode;
}

/// A dot that runs along the curve of a movement.
class EaseCard extends StatelessWidget {
  final String ease;
  final ValueListenable<int> frame;
  const EaseCard(this.ease, this.frame, {super.key});
  @override
  Widget build(BuildContext context) => CustomPaint(painter: _Ease(ease, frame));
}

class _Ease extends CustomPainter {
  final String ease;
  final ValueListenable<int> frame;
  _Ease(this.ease, this.frame) : super(repaint: frame);

  @override
  void paint(Canvas canvas, Size s) {
    double y(double x) => x >= 1 ? 1 : easeAt(ease, x);
    Offset at(double x) => Offset(s.width * (.14 + .72 * x), s.height * (.84 - .66 * y(x)));
    final path = Path()..moveTo(at(0).dx, at(0).dy);
    for (var i = 1; i <= 40; i++) {
      path.lineTo(at(i / 40).dx, at(i / 40).dy);
    }
    canvas.drawPath(path, Paint()..color = Colors.white54..style = PaintingStyle.stroke..strokeWidth = 2);
    canvas.drawCircle(at(math.min(1, frame.value / 9)), 5, Paint()..color = kBlue);
  }

  @override
  bool shouldRepaint(_Ease o) => o.ease != ease;
}

/// A photo with the slow camera movement of a button.
class DriftCard extends StatelessWidget {
  final int photo;
  final double fromScale, toScale, fromX, toX;
  final ValueListenable<int> frame;
  const DriftCard(this.photo, this.frame, {super.key, this.fromScale = 1, this.toScale = 1.2, this.fromX = 0, this.toX = 0});
  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (_, box) => ClipRect(
          child: ValueListenableBuilder<int>(
            valueListenable: frame,
            child: Image.asset(photoOf(photo), fit: BoxFit.cover, cacheWidth: 240, errorBuilder: (_, __, ___) => const SizedBox.shrink()),
            builder: (_, f, child) => Transform.translate(
                offset: Offset((fromX + (toX - fromX) * f / 11) * box.maxWidth, 0), child: Transform.scale(scale: 1.02 + (fromScale + (toScale - fromScale) * f / 11 - 1) * 1.6, child: child)),
          ),
        ),
      );
}

/// A small picture lying on a large one.
class WindowCard extends StatelessWidget {
  final int photo;
  final double x, y, size;
  const WindowCard(this.photo, this.x, this.y, this.size, {super.key});
  @override
  Widget build(BuildContext context) => Stack(fit: StackFit.expand, children: [
        CardPhoto(photo, shade: .35),
        Align(
          alignment: Alignment(x * 2.6, y * 2.3),
          child: FractionallySizedBox(
            widthFactor: size,
            heightFactor: size,
            child: Container(
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(border: Border.all(color: Colors.white, width: 1.5), borderRadius: BorderRadius.circular(4)),
              child: CardPhoto(photo + 4, shade: 0),
            ),
          ),
        ),
      ]);
}

/// A photo cut to the shape of the video.
class ShapeCard extends StatelessWidget {
  final int photo;
  final double shape;
  const ShapeCard(this.photo, this.shape, {super.key});
  @override
  Widget build(BuildContext context) => Padding(
      padding: const EdgeInsets.all(5),
      child: Center(child: AspectRatio(aspectRatio: shape, child: ClipRRect(borderRadius: BorderRadius.circular(3), child: CardPhoto(photo, shade: 0)))));
}
