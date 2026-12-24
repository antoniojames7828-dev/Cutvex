import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../core/editor_controller.dart';
import '../core/look.dart';
import '../core/media.dart';
import '../core/project.dart' as p;
import '../core/thumbs.dart';

/// Styles in the order they are shown. The names in quotes on the left are the engine's.
const kTransitions = <String, List<(String, String)>>{
  'Basic': [
    ('dissolve', 'Mix'), ('fadeBlack', 'Fade black'), ('fadeWhite', 'Fade white'), ('slide', 'Slide'), ('push', 'Push'),
    ('squeeze', 'Squeeze'), ('wipe', 'Wipe'), ('wipeUp', 'Rise'), ('diagonal', 'Diagonal'), ('blinds', 'Blinds'),
    ('iris', 'Iris'), ('clock', 'Clock'), ('doors', 'Doors'), ('tiles', 'Tiles'),
  ],
  'Camera': [
    ('whipPan', 'Whip pan'), ('zoom', 'Zoom'), ('spin', 'Spin'), ('shake', 'Shake'), ('drop', 'Drop'), ('swirl', 'Swirl'),
  ],
  'Glitch': [('glitch', 'Glitch'), ('rgbSplit', 'RGB split'), ('pixelate', 'Pixels')],
  'Light': [
    ('lightLeak', 'Light leak'), ('flash', 'Flash'), ('blur', 'Blur'), ('ripple', 'Ripple'), ('burn', 'Burn'),
  ],
};

/// Panel for one seam. The video above it keeps repeating the two seconds around the seam.
class TransitionPanel extends StatefulWidget {
  final EditorController controller;
  final String clipId;
  final VoidCallback onDone;
  const TransitionPanel({super.key, required this.controller, required this.clipId, required this.onDone});
  @override
  State<TransitionPanel> createState() => _TransitionPanelState();
}

class _TransitionPanelState extends State<TransitionPanel> with SingleTickerProviderStateMixin {
  static const _frames = 14, _side = 112;
  late double _seconds;
  bool _changedHere = false, _all = false;
  late final AnimationController _clock;
  final _strips = <String, ui.Image>{};

  EditorController get _c => widget.controller;
  p.Clip? get _clip => _c.clip(widget.clipId);

  @override
  void initState() {
    super.initState();
    final us = _clip?.transitionUs ?? 0;
    _seconds = us == 0 ? .5 : us / 1e6;
    _clock = AnimationController(vsync: this, duration: const Duration(milliseconds: 1900))..repeat();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loop());
    unawaited(_draw());
  }

  @override
  void dispose() {
    _clock.dispose();
    for (final i in _strips.values) {
      i.dispose();
    }
    super.dispose();
  }

  /// Makes the moving previews from the two clips at this seam.
  Future<void> _draw() async {
    final clips = _c.project.clips, i = clips.indexWhere((c) => c.id == widget.clipId);
    if (i < 0 || i + 1 >= clips.length) return;
    final from = clips[i], to = clips[i + 1];
    final ta = (from.sourceSecond((from.durationUs - 200000).clamp(0, from.durationUs)) * 1e6).round();
    final tb = (to.sourceSecond(200000.clamp(0, to.durationUs)) * 1e6).round();
    final folder = '${_c.app.cache.path}/transitions/${ThumbCache.hash('${from.source} $ta ${to.source} $tb')}';
    final types = [for (final g in kTransitions.values) for (final (t, _) in g) t];
    final paths = [for (final t in types) '$folder/$t.jpg'];
    try {
      if (!paths.every((f) => File(f).existsSync())) {
        await Media.thumbnails(from.source, [from.isImage ? 0 : ta], ['$folder/a.jpg'], 240);
        await Media.thumbnails(to.source, [to.isImage ? 0 : tb], ['$folder/b.jpg'], 240);
        await Media.transitionPreviews(types, '$folder/a.jpg', '$folder/b.jpg', paths, _frames, _side);
      }
      for (final (k, t) in types.indexed) {
        final f = File(paths[k]);
        if (!mounted) return;
        if (!f.existsSync()) continue;
        final codec = await ui.instantiateImageCodec(await f.readAsBytes());
        final image = (await codec.getNextFrame()).image;
        codec.dispose();
        if (!mounted) {
          image.dispose();
          return;
        }
        setState(() => _strips[t] = image);
      }
    } catch (_) {
      // Without previews every style can still be chosen and seen in the video above.
    }
  }

  void _loop() {
    final c = _clip;
    if (mounted && c != null) _c.loopSeam(c);
  }

  /// All choices made while the panel is open become one undo step.
  void _set(String command, Map<String, Object?> params) {
    if (_changedHere) _c.undo();
    final error = _c.edit(command, params);
    _changedHere = error == null;
    if (error != null) toast(context, error, above: 430);
    final c = _clip;
    if (c != null && c.transitionUs > 0) _seconds = c.transitionUs / 1e6;
    setState(() {});
    _loop();
  }

  void _choose(String? type) {
    if (_all) {
      if (type == null) {
        _set('batch', {
          'commands': [
            for (final c in _c.project.clips)
              if (c.transition != null || c.id == widget.clipId) {'command': 'removeTransition', 'params': {'clipId': c.id}}
          ]
        });
        return;
      }
      _set('setTransitionAll', {'type': type, 'durationSec': _seconds});
      final skipped = _c.result['skipped'] as int? ?? 0;
      if (skipped > 0) toast(context, 'Used on every seam except $skipped with very short clips', above: 430);
      return;
    }
    if (type == null) {
      _set('removeTransition', {'clipId': widget.clipId});
    } else {
      _set('setTransition', {'clipId': widget.clipId, 'type': type, 'durationSec': _seconds});
    }
  }

  void _toggleAll() {
    final now = _clip?.transition;
    setState(() => _all = !_all);
    _choose(now);
  }

  @override
  Widget build(BuildContext context) {
    final now = _clip?.transition;
    final groups = <String, List<(String, String)>>{'All': [for (final g in kTransitions.values) ...g], ...kTransitions};
    return Material(
      color: Look.black.card,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(18)),
      child: DefaultTabController(
        length: groups.length,
        child: Column(children: [
          Row(children: [
            Expanded(
              child: TabBar(
                isScrollable: true,
                tabAlignment: TabAlignment.start,
                dividerColor: Colors.transparent,
                tabs: [for (final g in groups.keys) Tab(text: g)],
              ),
            ),
            IconButton(
                onPressed: widget.onDone, icon: const Icon(Icons.check_rounded, semanticLabel: 'Done')),
          ]),
          Padding(
            padding: const EdgeInsets.only(left: 6, right: 14),
            child: Row(children: [
              Semantics(
                button: true,
                selected: _all,
                child: InkWell(
                  borderRadius: BorderRadius.circular(20),
                  onTap: _toggleAll,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(10, 10, 8, 10),
                    child: Row(children: [
                      Icon(_all ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
                          size: 22, color: _all ? kBlue : Look.black.dim),
                      const SizedBox(width: 7),
                      const Text('Apply to all', style: TextStyle(fontWeight: FontWeight.w600)),
                    ]),
                  ),
                ),
              ),
              Expanded(
                child: Slider(
                  value: _seconds.clamp(.1, 3),
                  min: .1,
                  max: 3,
                  divisions: 29,
                  semanticFormatterCallback: (v) => 'Length ${v.toStringAsFixed(1)} seconds',
                  onChanged: now == null ? null : (v) => setState(() => _seconds = v),
                  onChangeEnd: (_) => _choose(now),
                ),
              ),
              Text('${_seconds.toStringAsFixed(1)} s', style: TextStyle(color: now == null ? Look.black.dim : Colors.white)),
            ]),
          ),
          Expanded(
            child: TabBarView(children: [
              for (final g in groups.entries)
                GridView.count(
                  key: PageStorageKey(g.key),
                  crossAxisCount: 4,
                  childAspectRatio: .8,
                  mainAxisSpacing: 8,
                  crossAxisSpacing: 10,
                  padding: const EdgeInsets.fromLTRB(14, 6, 14, 14),
                  children: [_tile(null, 'None', now), for (final (t, name) in g.value) _tile(t, name, now)],
                ),
            ]),
          ),
        ]),
      ),
    );
  }

  Widget _tile(String? type, String name, String? now) {
    final on = type == now;
    final strip = _strips[type];
    return Semantics(
      button: true,
      selected: on,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _choose(type),
        child: Column(children: [
          Expanded(
            child: Container(
              foregroundDecoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: on ? Colors.white : Colors.transparent, width: 2.5),
              ),
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(color: Look.black.line, borderRadius: BorderRadius.circular(12)),
              child: SizedBox.expand(
                child: type == null
                    ? Icon(Icons.block_rounded, color: Look.black.dim, size: 28)
                    : strip == null
                        ? Icon(Icons.compare_rounded, color: Look.black.dim, size: 24)
                        : CustomPaint(painter: _Strip(strip, _frames, _clock)),
              ),
            ),
          ),
          const SizedBox(height: 4),
          Text(name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11.5, color: on ? Colors.white : Look.black.dim)),
        ]),
      ),
    );
  }
}

/// Plays the steps of one style, resting a moment on each clip.
class _Strip extends CustomPainter {
  final ui.Image image;
  final int frames;
  final Animation<double> clock;
  _Strip(this.image, this.frames, this.clock) : super(repaint: clock);

  @override
  void paint(Canvas canvas, Size size) {
    final t = ((clock.value - .22) / .56).clamp(0.0, 1.0);
    final i = (t * (frames - 1)).round();
    final w = image.width / frames, h = image.height.toDouble();
    // The middle of the square picture fills the tile without being squashed.
    final a = size.width / size.height;
    final sw = a >= 1 ? w : w * a, sh = a >= 1 ? h / a : h;
    canvas.drawImageRect(image, Rect.fromCenter(center: Offset((i + .5) * w, h / 2), width: sw - 1, height: sh), Offset.zero & size,
        Paint()..filterQuality = FilterQuality.medium);
  }

  @override
  bool shouldRepaint(_Strip o) => o.image != image;
}
