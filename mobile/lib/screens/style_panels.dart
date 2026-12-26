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

/// The names in quotes on the left are the renderer's.
const kFilters = <String, List<(String, String)>>{
  'Film': [('cinema', 'Cinema'), ('film', 'Film'), ('vintage', 'Vintage'), ('fade', 'Faded'), ('bleach', 'Bleach')],
  'Mood': [('warm', 'Warm'), ('cool', 'Cool'), ('sunset', 'Sunset'), ('dusk', 'Dusk'), ('forest', 'Forest')],
  'Colour': [('vivid', 'Vivid'), ('candy', 'Candy'), ('cyber', 'Cyber')],
  'Black and white': [('mono', 'Mono'), ('noir', 'Noir'), ('sepia', 'Sepia')],
};

const kEffects = <String, List<(String, String)>>{
  'Light': [
    ('glow', 'Dream glow'), ('sunRays', 'Sun rays'), ('lightLeak', 'Warm leak'), ('bokeh', 'Light dots'), ('sparkle', 'Sparkle'),
    ('neon', 'Neon lines'), ('strobe', 'Strobe'),
  ],
  'Retro': [('vhs', 'Tape'), ('oldFilm', 'Old film'), ('oldTv', 'Old TV'), ('newsprint', 'Newsprint'), ('pixels', 'Pixels')],
  'Glitch': [('glitch', 'Glitch'), ('colourSplit', 'Colour split'), ('slices', 'Slices'), ('badSignal', 'Bad signal')],
  'Blur': [('softBlur', 'Soft blur'), ('speedBlur', 'Speed blur'), ('miniature', 'Miniature'), ('focus', 'Focus')],
  'Movement': [('shake', 'Shake'), ('heartbeat', 'Heartbeat'), ('water', 'Water'), ('swing', 'Swing')],
  'Shape': [
    ('mirror', 'Mirror'), ('kaleidoscope', 'Kaleidoscope'), ('fourScreens', 'Four screens'), ('threeStrips', 'Three strips'),
    ('fisheye', 'Fisheye'), ('ghosts', 'Ghosts'),
  ],
  'Weather': [('snow', 'Snow'), ('rain', 'Rain'), ('fog', 'Fog')],
  'Art': [('comic', 'Comic'), ('pencil', 'Pencil'), ('twoColours', 'Two colours'), ('heat', 'Heat camera'), ('negative', 'Negative')],
};

String effectName(String id) {
  for (final g in kEffects.values) {
    for (final (k, name) in g) {
      if (k == id) return name;
    }
  }
  return 'Effect';
}

/// A panel over the timeline: search and tick, category tabs, and a grid of moving previews that starts with None.
class StyleBrowser extends StatefulWidget {
  final Map<String, List<(String, String)>> groups;
  final String? value;
  final Map<String, ui.Image> strips;
  final int frames;

  /// Transitions rest a moment on each clip; other styles run on without a pause.
  final bool rests;
  final String hint;
  final ValueChanged<String?> onChoose;
  final VoidCallback onDone;
  final Widget header;
  const StyleBrowser(
      {super.key,
      required this.groups,
      required this.value,
      required this.strips,
      required this.frames,
      this.rests = false,
      required this.hint,
      required this.onChoose,
      required this.onDone,
      required this.header});
  @override
  State<StyleBrowser> createState() => _StyleBrowserState();
}

class _StyleBrowserState extends State<StyleBrowser> with SingleTickerProviderStateMixin {
  late final AnimationController _clock;
  final _search = TextEditingController();

  @override
  void initState() {
    super.initState();
    _clock = AnimationController(vsync: this, duration: const Duration(milliseconds: 1900))..repeat();
  }

  @override
  void dispose() {
    _clock.dispose();
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final groups = <String, List<(String, String)>>{'All': [for (final g in widget.groups.values) ...g], ...widget.groups};
    final wish = _search.text.trim().toLowerCase();
    // A word can also be the name of a category.
    final found = <(String, String)>{
      for (final g in widget.groups.entries)
        for (final s in g.value)
          if (s.$2.toLowerCase().contains(wish) || g.key.toLowerCase().startsWith(wish)) s
    }.toList();
    return Material(
      color: Look.black.card,
      child: DefaultTabController(
        length: groups.length,
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 2, 0),
            child: Row(children: [
              Expanded(
                child: SizedBox(
                  height: 38,
                  child: TextField(
                    controller: _search,
                    onChanged: (_) => setState(() {}),
                    textInputAction: TextInputAction.search,
                    style: const TextStyle(fontSize: 14),
                    decoration: InputDecoration(
                      isDense: true,
                      filled: true,
                      fillColor: Look.black.line,
                      hintText: widget.hint,
                      contentPadding: EdgeInsets.zero,
                      prefixIcon: const Icon(Icons.search_rounded, size: 20),
                      suffixIcon: _search.text.isEmpty
                          ? null
                          : IconButton(
                              padding: EdgeInsets.zero,
                              onPressed: () => setState(_search.clear),
                              icon: const Icon(Icons.close_rounded, size: 18, semanticLabel: 'Clear search')),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                    ),
                  ),
                ),
              ),
              IconButton(onPressed: widget.onDone, icon: const Icon(Icons.check_rounded, semanticLabel: 'Done')),
            ]),
          ),
          if (wish.isEmpty)
            SizedBox(
              height: 38,
              child: TabBar(
                isScrollable: true,
                tabAlignment: TabAlignment.start,
                dividerColor: Colors.transparent,
                tabs: [for (final g in groups.keys) Tab(text: g)],
              ),
            ),
          Padding(padding: const EdgeInsets.only(left: 6, right: 14), child: SizedBox(height: 42, child: widget.header)),
          Expanded(
            child: wish.isNotEmpty
                ? found.isEmpty
                    ? const Center(child: Text('Nothing has that name'))
                    : _grid('search', found)
                : TabBarView(children: [for (final g in groups.entries) _grid(g.key, g.value)]),
          ),
        ]),
      ),
    );
  }

  Widget _grid(String key, List<(String, String)> styles) => GridView.builder(
        key: PageStorageKey(key),
        gridDelegate:
            const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 4, childAspectRatio: .8, mainAxisSpacing: 8, crossAxisSpacing: 10),
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 14),
        itemCount: styles.length + 1,
        itemBuilder: (_, i) => i == 0 ? _tile(null, 'None') : _tile(styles[i - 1].$1, styles[i - 1].$2),
      );

  Widget _tile(String? type, String name) {
    final on = type == widget.value;
    final strip = widget.strips[type];
    return Semantics(
      button: true,
      selected: on,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          FocusManager.instance.primaryFocus?.unfocus(); // the keyboard makes room
          widget.onChoose(type);
        },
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
                        ? Icon(Icons.auto_awesome_motion_rounded, color: Look.black.dim, size: 24)
                        : RepaintBoundary(child: CustomPaint(painter: _Strip(strip, widget.frames, _clock, widget.rests))),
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

/// "Apply to all" and one slider next to it.
class StyleHeader extends StatelessWidget {
  final bool all;
  final VoidCallback onAll;
  final String name, text;
  final double value, min, max;
  final ValueChanged<double>? onMove, onSet;

  /// Set when a tap on the name switches to another slider.
  final VoidCallback? onName;
  const StyleHeader(
      {super.key,
      required this.all,
      required this.onAll,
      required this.name,
      required this.text,
      required this.value,
      this.min = 0,
      this.max = 1,
      required this.onMove,
      required this.onSet,
      this.onName});

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
    // Large system letters are made smaller here instead of pushing the slider away.
    Widget fit(double part, Widget child) =>
        ConstrainedBox(constraints: BoxConstraints(maxWidth: box.maxWidth * part), child: FittedBox(fit: BoxFit.scaleDown, child: child));
    return Row(children: [
        fit(.36, Semantics(
          button: true,
          selected: all,
          child: InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: onAll,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 8, 4, 8),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(all ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded, size: 21, color: all ? kBlue : Look.black.dim),
                const SizedBox(width: 6),
                const Text('Apply to all', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
              ]),
            ),
          ),
        )),
        const SizedBox(width: 4),
        fit(.22, InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: onName,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 9),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Text(name, style: TextStyle(fontSize: 12.5, color: onSet == null ? Look.black.dim : Colors.white)),
              if (onName != null) const Icon(Icons.unfold_more_rounded, size: 15),
            ]),
          ),
        )),
        Expanded(
          child: SliderTheme(
            data: const SliderThemeData(overlayShape: RoundSliderOverlayShape(overlayRadius: 13)), // more way for the finger
            child: Slider(
              value: value.clamp(min, max),
              min: min,
              max: max,
              semanticFormatterCallback: (_) => '$name $text',
              onChanged: onSet == null ? null : onMove,
              onChangeEnd: onSet,
            ),
          ),
        ),
        SizedBox(width: 38, child: Text(text, maxLines: 1, softWrap: false, textAlign: TextAlign.end, style: TextStyle(fontSize: 12.5, color: onSet == null ? Look.black.dim : Colors.white))),
      ]);
  });
}

/// Loads the moving previews and frees them again.
mixin _Strips<T extends StatefulWidget> on State<T> {
  static const frames = 14, side = 112;
  final strips = <String, ui.Image>{};
  EditorController get editor;

  Future<void> drawStrips(String folderKey, List<String> types, Future<void> Function(String folder, List<String> paths) make) async {
    final folder = '${editor.app.cache.path}/styles/${ThumbCache.hash(folderKey)}';
    final paths = [for (final t in types) '$folder/$t.jpg'];
    try {
      if (!paths.every((f) => File(f).existsSync())) await make(folder, paths);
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
        strips[t] = image;
        // Several at a time, so that opening the panel stays smooth.
        if (k % 6 == 5 || k == types.length - 1) setState(() {});
      }
    } catch (_) {
      // Without previews every style can still be chosen and seen in the video above.
    }
  }

  @override
  void dispose() {
    for (final i in strips.values) {
      i.dispose();
    }
    super.dispose();
  }
}

/// Styles for one seam. The video above keeps repeating the two seconds around it.
class TransitionPanel extends StatefulWidget {
  final EditorController controller;
  final String clipId;
  final VoidCallback onDone;
  const TransitionPanel({super.key, required this.controller, required this.clipId, required this.onDone});
  @override
  State<TransitionPanel> createState() => _TransitionPanelState();
}

class _TransitionPanelState extends State<TransitionPanel> with _Strips {
  double _seconds = .5, _power = 1;
  bool _all = false, _showPower = false;

  @override
  EditorController get editor => widget.controller;
  EditorController get _c => widget.controller;
  p.Clip? get _clip => _c.clip(widget.clipId);

  @override
  void initState() {
    super.initState();
    final c = _clip;
    if (c != null && c.transitionUs > 0) {
      _seconds = c.transitionUs / 1e6;
      _power = c.transitionPower;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _loop());
    unawaited(_draw());
  }

  Future<void> _draw() async {
    final clips = _c.project.clips, i = clips.indexWhere((c) => c.id == widget.clipId);
    if (i < 0 || i + 1 >= clips.length) return;
    final from = clips[i], to = clips[i + 1];
    final ta = (from.sourceSecond((from.durationUs - 200000).clamp(0, from.durationUs)) * 1e6).round();
    final tb = (to.sourceSecond(200000.clamp(0, to.durationUs)) * 1e6).round();
    final types = [for (final g in kTransitions.values) for (final (t, _) in g) t];
    await drawStrips('${from.source} $ta ${to.source} $tb', types, (folder, paths) async {
      await Media.thumbnails(from.source, [from.isImage ? 0 : ta], ['$folder/a.jpg'], 240);
      await Media.thumbnails(to.source, [to.isImage ? 0 : tb], ['$folder/b.jpg'], 240);
      await Media.transitionPreviews(types, '$folder/a.jpg', '$folder/b.jpg', paths, _Strips.frames, _Strips.side);
    });
  }

  void _loop() {
    final c = _clip;
    if (mounted && c != null) _c.loopSeam(c);
  }

  /// All choices made while the panel is open become one undo step.
  void _set(String command, Map<String, Object?> params) {
    final error = _c.edit(command, params, this);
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
      _set('setTransitionAll', {'type': type, 'durationSec': _seconds, 'strength': _power});
      final skipped = _c.result['skipped'] as int? ?? 0;
      if (skipped > 0) toast(context, 'Used on every seam except $skipped with very short clips', above: 430);
      return;
    }
    if (type == null) {
      _set('removeTransition', {'clipId': widget.clipId});
    } else {
      _set('setTransition', {'clipId': widget.clipId, 'type': type, 'durationSec': _seconds, 'strength': _power});
    }
  }

  @override
  Widget build(BuildContext context) {
    final now = _clip?.transition;
    return StyleBrowser(
      groups: kTransitions,
      value: now,
      strips: strips,
      frames: _Strips.frames,
      rests: true,
      hint: 'Search transitions',
      onChoose: _choose,
      onDone: widget.onDone,
      header: StyleHeader(
        all: _all,
        onAll: () {
          setState(() => _all = !_all);
          _choose(now);
        },
        name: _showPower ? 'Strength' : 'Length',
        onName: () => setState(() => _showPower = !_showPower),
        text: _showPower ? '${(_power * 100).round()}%' : '${_seconds.toStringAsFixed(1)} s',
        value: _showPower ? _power : _seconds,
        min: _showPower ? 0 : .1,
        max: _showPower ? 1 : 3,
        onMove: (v) => setState(() {
          if (_showPower) {
            _power = v;
          } else {
            _seconds = (v * 10).round() / 10;
          }
        }),
        onSet: now == null ? null : (_) => _choose(now),
      ),
    );
  }
}

/// Filters or video effects for a clip, for every picture, or for an adjustment layer.
class LookStylePanel extends StatefulWidget {
  final EditorController controller;
  final String clipId;
  final bool effects;
  final VoidCallback onDone;
  const LookStylePanel({super.key, required this.controller, required this.clipId, required this.effects, required this.onDone});
  @override
  State<LookStylePanel> createState() => _LookStylePanelState();
}

class _LookStylePanelState extends State<LookStylePanel> with _Strips {
  bool _all = false;
  late double _power = _strength(_clip);

  @override
  EditorController get editor => widget.controller;
  EditorController get _c => widget.controller;
  p.Clip? get _clip => _c.clip(widget.clipId);
  bool get _fx => widget.effects;

  String? _style(p.Clip? c) {
    if (c == null) return null;
    final id = _fx ? ((c.look['effect'] as Map?)?['id'] as String?) : (c.json['filter'] as String);
    return id == null || id.isEmpty ? null : id;
  }

  double _strength(p.Clip? c) => c == null
      ? 1
      : _fx
          ? ((c.look['effect'] as Map?)?['mix'] as num?)?.toDouble() ?? 1
          : (c.json['filterIntensity'] as num).toDouble();

  @override
  void initState() {
    super.initState();
    unawaited(_draw());
  }

  Future<void> _draw() async {
    // An adjustment layer or text shows the video under it.
    final own = _clip, c = own != null && (own.isVideo || own.isImage) ? own : _c.mainHere;
    if (c == null) return;
    final at = c.isImage ? 0 : (c.sourceSecond((_c.playhead.value - c.startUs).clamp(0, c.durationUs)) * 1e6).round() ~/ 500000 * 500000;
    final types = [for (final g in (_fx ? kEffects : kFilters).values) for (final (t, _) in g) t];
    await drawStrips('${_fx ? 'effect' : 'filter'} ${c.source} $at', types, (folder, paths) async {
      await Media.thumbnails(c.source, [at], ['$folder/picture.jpg'], 240);
      await Media.lookPreviews(_fx ? 'effect' : 'filter', types, '$folder/picture.jpg', paths, _Strips.frames, _Strips.side);
    });
  }

  List<Map<String, Object?>> _commands(p.Clip c, String? style) => [
        if (_fx)
          {'command': 'setLook', 'params': {'clipId': c.id, 'look': {'effect': style == null ? null : {'id': style, 'mix': _power}}}}
        else
          {'command': 'setClipProperties', 'params': {'clipId': c.id, 'filter': style ?? '', 'filterIntensity': _power}},
      ];

  void _choose(String? style) {
    final c = _clip;
    if (c == null) return;
    // The clip itself is always meant, also when it is a layer that the others do not include.
    final error = _all
        ? _c.edit('batch', {
            'commands': [
              ..._commands(c, style),
              for (final k in _c.project.all)
                if (k.id != c.id && (k.isVideo || k.isImage)) ..._commands(k, style)
            ]
          }, this)
        : _c.edit('batch', {'commands': _commands(c, style)}, this);
    if (error != null) toast(context, error, above: 430);
    setState(() {});
  }

  final _pause = Stopwatch()..start();

  @override
  Widget build(BuildContext context) {
    final now = _style(_clip);
    return StyleBrowser(
      groups: _fx ? kEffects : kFilters,
      value: now,
      strips: strips,
      frames: _Strips.frames,
      hint: _fx ? 'Search effects' : 'Search filters',
      onChoose: (s) {
        _choose(s);
        // An effect only shows its movement while the video runs.
        if (_fx && s != null && !_c.playing) _c.togglePlay();
      },
      onDone: widget.onDone,
      header: StyleHeader(
        all: _all,
        onAll: () {
          setState(() => _all = !_all);
          if (_all) _choose(now);
        },
        name: 'Strength',
        text: '${(_power * 100).round()}%',
        value: _power,
        onMove: (v) {
          setState(() => _power = v);
          if (_pause.elapsedMilliseconds < 80) return;
          _pause.reset();
          _choose(now);
        },
        onSet: now == null
            ? null
            : (v) {
                _power = v;
                _choose(now);
              },
      ),
    );
  }
}

/// Plays the steps of one style.
class _Strip extends CustomPainter {
  final ui.Image image;
  final int frames;
  final Animation<double> clock;
  final bool rests;
  _Strip(this.image, this.frames, this.clock, this.rests) : super(repaint: clock);

  @override
  void paint(Canvas canvas, Size size) {
    final t = ((clock.value - .22) / .56).clamp(0.0, 1.0);
    final i = rests ? (t * (frames - 1)).round() : (clock.value * frames).floor() % frames;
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
