import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/editor_controller.dart';
import '../core/items.dart';
import '../core/look.dart';
import '../core/project.dart' as p;
import '../core/styles.g.dart';
import 'look_sheet.dart';
import 'parts.dart';

export '../core/styles.g.dart';

final _effectNames = {for (final e in kEffects) e.id: e.name};
String effectName(String id) => _effectNames[id] ?? 'Effect';

/// Groups in the order in which they appear in the list, after the tabs that every panel has.
Map<String, List<StyleInfo>> _groups(List<StyleInfo> all, List<dynamic> saved) {
  final by = <String, List<StyleInfo>>{};
  for (final s in all) {
    (by[s.group] ??= []).add(s);
  }
  return {
    'All': all,
    'Popular': [for (final s in all) if (s.popular) s],
    'New': [for (final s in all) if (s.fresh) s],
    'Saved': [for (final id in saved) ...all.where((s) => s.id == id)],
    ...by,
  };
}

/// A colour for the name of each group of filters.
const _labels = [Color(0xFF4F8CFF), Color(0xFFFF7A59), Color(0xFF17A9C4), Color(0xFF39A85B), Color(0xFFE86A9A), Color(0xFF6A5AE0), Color(0xFF5C8FC7),
  Color(0xFFD23B3B), Color(0xFFC79A2B), Color(0xFFA5714A), Color(0xFF6D7280), Color(0xFF2E8F8A)];

/// A panel over the timeline: search and tick, category tabs, and a grid of moving previews that starts with None.
class StyleBrowser extends StatefulWidget {
  /// effects, transitions or filters: also the folder of the previews.
  final String kind;
  final List<StyleInfo> styles;
  final EditorController controller;
  final String? value;
  /// Transitions rest a moment on each picture; other styles run on without a pause.
  final bool rests;
  final String hint;
  final ValueChanged<String?> onChoose;
  final VoidCallback? onDone;
  final Widget header;

  /// One more button next to the search field.
  final Widget? extra;
  const StyleBrowser(
      {super.key,
      required this.kind,
      required this.styles,
      required this.controller,
      required this.value,
      this.rests = false,
      required this.hint,
      required this.onChoose,
      this.onDone,
      this.extra,
      required this.header});
  @override
  State<StyleBrowser> createState() => _StyleBrowserState();
}

class _StyleBrowserState extends State<StyleBrowser> {
  static const frames = 12;
  late final _beat = Beat(widget.controller, rest: widget.rests ? 7 : 0);
  ValueNotifier<int> get _frame => _beat.frame;
  final _search = TextEditingController();
  bool _searching = false;

  @override
  void dispose() {
    _beat.dispose();
    _search.dispose();
    super.dispose();
  }

  List<dynamic> get _saved => widget.controller.app.kept[widget.kind] ?? const [];

  void _save() {
    final id = widget.value;
    if (id == null) return;
    final on = !_saved.contains(id);
    widget.controller.app.keepIn(widget.kind, id, on: on);
    setState(() {});
    toast(context, on ? 'Saved. You find it under Saved.' : 'No longer saved', above: 430);
  }

  @override
  Widget build(BuildContext context) {
    final groups = _groups(widget.styles, _saved);
    final wish = _search.text.trim().toLowerCase();
    // A word can also be the name of a category.
    final found = [
      for (final s in widget.styles)
        if (s.name.toLowerCase().contains(wish) || s.group.toLowerCase().split(' ').any((w) => w.startsWith(wish))) s
    ];
    final kept = widget.value != null && _saved.contains(widget.value);
    return Material(
      color: Look.black.card,
      child: DefaultTabController(
        length: groups.length,
        child: Column(children: [
          // One row for the categories or the search field: the room belongs to the pictures.
          SizedBox(
            height: 44,
            child: Row(children: [
              if (!_searching)
                IconButton(onPressed: () => setState(() => _searching = true), icon: Icon(Icons.search_rounded, size: 21, semanticLabel: widget.hint))
              else
                const SizedBox(width: 12),
              Expanded(
                child: !_searching
                    ? TabBar(
                        isScrollable: true,
                        tabAlignment: TabAlignment.start,
                        dividerColor: Colors.transparent,
                        labelPadding: const EdgeInsets.symmetric(horizontal: 11),
                        tabs: [for (final g in groups.keys) Tab(text: g)],
                      )
                    : SizedBox(
                        height: 38,
                        child: TextField(
                          controller: _search,
                          autofocus: true,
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
                            suffixIcon: IconButton(
                                padding: EdgeInsets.zero,
                                onPressed: () {
                                  FocusManager.instance.primaryFocus?.unfocus();
                                  setState(() {
                                    _search.clear();
                                    _searching = false;
                                  });
                                },
                                icon: const Icon(Icons.close_rounded, size: 18, semanticLabel: 'Clear search')),
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                          ),
                        ),
                      ),
              ),
              IconButton(
                  visualDensity: VisualDensity.compact,
                  onPressed: widget.value == null ? null : _save,
                  icon: Icon(kept ? Icons.bookmark_rounded : Icons.bookmark_border_rounded, color: kept ? kBlue : null, semanticLabel: kept ? 'Remove from Saved' : 'Save this one')),
              if (widget.extra != null) widget.extra!,
              if (widget.onDone != null) IconButton(onPressed: widget.onDone, icon: const Icon(Icons.check_rounded, semanticLabel: 'Done')),
            ]),
          ),
          Padding(padding: const EdgeInsets.only(left: 6, right: 14), child: SizedBox(height: 38, child: widget.header)),
          Expanded(
            child: _beat.around(wish.isNotEmpty
                ? found.isEmpty
                    ? const Center(child: Text('Nothing has that name'))
                    : _grid('search', found)
                : TabBarView(children: [
                    for (final g in groups.entries)
                      g.key == 'Saved' && g.value.isEmpty
                          ? const Center(child: Padding(padding: EdgeInsets.all(24), child: Text('Choose a style, then tap the bookmark to keep it here.', textAlign: TextAlign.center)))
                          : _grid(g.key, g.value)
                  ])),
          ),
        ]),
      ),
    );
  }

  /// Four in a row, and low enough for three rows. Only what is on the screen is there, so nothing else moves.
  Widget _grid(String key, List<StyleInfo> styles) => LayoutBuilder(
        builder: (_, box) => GridView.builder(
          key: PageStorageKey('${widget.kind} $key'),
          cacheExtent: 40,
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 4, mainAxisExtent: ((box.maxWidth - 28 - 24) / 4 * .76).clamp(56, 120) + (widget.kind == 'filters' ? 23 : 19), mainAxisSpacing: 6, crossAxisSpacing: 8),
          padding: const EdgeInsets.fromLTRB(14, 2, 14, 12),
          itemCount: styles.length + 1,
          itemBuilder: (_, i) => i == 0 ? _tile(null) : _tile(styles[i - 1]),
        ),
      );

  late final _order = {for (final s in widget.styles) s.group: 0}.keys.toList();

  Widget _tile(StyleInfo? s) {
    final on = s?.id == widget.value, name = s?.name ?? 'None', filter = widget.kind == 'filters';
    return Semantics(
      key: ValueKey('style ${s?.id}'),
      button: true,
      selected: on,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          FocusManager.instance.primaryFocus?.unfocus(); // the keyboard makes room
          widget.onChoose(s?.id);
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
                child: s == null
                    ? Icon(Icons.block_rounded, color: Look.black.dim, size: 28)
                    : Stack(fit: StackFit.expand, children: [
                        filter
                            ? Image.asset('assets/styles/filters/${s.id}.webp', fit: BoxFit.cover, cacheWidth: 240, errorBuilder: (_, __, ___) => const SizedBox.shrink())
                            : MovingPicture('assets/styles/${widget.kind}/${s.id}.webp', frames, _frame),
                        if (_saved.contains(s.id)) const Positioned(right: 5, top: 5, child: Icon(Icons.bookmark_rounded, size: 15, shadows: [Shadow(blurRadius: 3)])),
                        if (s.body) const Positioned(left: 5, top: 5, child: Icon(Icons.accessibility_new_rounded, size: 14, shadows: [Shadow(blurRadius: 3)])),
                      ]),
              ),
            ),
          ),
          const SizedBox(height: 3),
          if (filter && s != null)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 2),
              alignment: Alignment.center,
              decoration: BoxDecoration(color: _labels[_order.indexOf(s.group) % _labels.length], borderRadius: BorderRadius.circular(5)),
              child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 10.5, height: 1.2, fontWeight: FontWeight.w600, color: Colors.white)),
            )
          else
            Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, height: 1.2, color: on ? Colors.white : Look.black.dim)),
        ]),
      ),
    );
  }
}

/// The clock of the moving previews in a panel: eight steps a second, fewer while the phone is busy with the video,
/// and none while the list moves under a finger.
class Beat {
  final EditorController controller;
  final int frames;

  /// Steps for which it stands still, half of them on the first picture and half on the last.
  final int rest;
  final frame = ValueNotifier<int>(0);
  Timer? _timer;
  int _at = 0, _skip = 0;
  bool _moving = false;

  Beat(this.controller, {this.frames = 12, this.rest = 0}) {
    _timer = Timer.periodic(const Duration(milliseconds: 125), (_) => _step());
  }

  void _step() {
    if (_moving || controller.heavy && ++_skip % (controller.lean ? 6 : 3) != 0) return;
    _at = (_at + 1) % (frames + rest);
    frame.value = (_at - rest ~/ 2).clamp(0, frames - 1);
  }

  /// Watches the lists in [child].
  Widget around(Widget child) => NotificationListener<ScrollNotification>(
      onNotification: (n) {
        if (n is ScrollStartNotification) _moving = true;
        if (n is ScrollEndNotification) _moving = false;
        return false;
      },
      child: child);

  void dispose() {
    _timer?.cancel();
    frame.dispose();
  }
}

/// Plays a preview from the app's own files or from a file on the phone: its steps stand side by side. It is read when it comes on the screen and let go when it leaves.
class MovingPicture extends StatefulWidget {
  final String asset;
  final int frames;
  final ValueListenable<int> frame;
  const MovingPicture(this.asset, this.frames, this.frame, {super.key});
  @override
  State<MovingPicture> createState() => _MovingPictureState();
}

class _MovingPictureState extends State<MovingPicture> {
  ui.Image? _image;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      // A list that flies past is not worth reading.
      await Future<void>.delayed(const Duration(milliseconds: 60));
      if (!mounted) return;
      final Uint8List bytes;
      if (widget.asset.startsWith('/')) {
        bytes = await File(widget.asset).readAsBytes();
      } else {
        final data = await rootBundle.load(widget.asset);
        bytes = data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
      }
      if (!mounted) return;
      final codec = await ui.instantiateImageCodec(bytes);
      final image = (await codec.getNextFrame()).image;
      codec.dispose();
      if (!mounted) return image.dispose();
      setState(() => _image = image);
    } catch (_) {
      // Without its preview a style can still be chosen and seen in the video above.
    }
  }

  @override
  void dispose() {
    _image?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _image == null
      ? const SizedBox.expand()
      : RepaintBoundary(child: CustomPaint(painter: _Strip(_image!, widget.frames, widget.frame), size: Size.infinite));
}

/// "Apply to all" and one slider next to it.
class StyleHeader extends StatelessWidget {
  final bool all;
  final VoidCallback onAll;
  final String allName;
  final String name, text;
  final double value, min, max;
  final ValueChanged<double>? onMove, onSet;

  /// Set when a tap on the name switches to another slider.
  final VoidCallback? onName;
  const StyleHeader(
      {super.key,
      required this.all,
      required this.onAll,
      this.allName = 'Apply to all',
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
                Text(allName, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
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

/// Changes the name of the slider: what can be changed one after the other.
class _Dial {
  final String name, key;
  final double min, max;
  const _Dial(this.name, this.key, this.min, this.max);
  static const strength = _Dial('Strength', 'mix', 0, 1), speed = _Dial('Speed', 'speed', .25, 3), size = _Dial('Size', 'size', .4, 2);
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

class _TransitionPanelState extends State<TransitionPanel> {
  double _seconds = .5, _power = 1;
  bool _all = false, _showPower = false;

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
      kind: 'transitions',
      styles: kTransitions,
      controller: _c,
      value: now,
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
        max: _showPower ? 1 : 4,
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

/// Effects for a clip, for every picture, or as a block of their own on the timeline that can be moved and trimmed.
class EffectPanel extends StatefulWidget {
  final EditorController controller;

  /// The clip or block to change. Null: the first effect that is chosen becomes a block of its own.
  final String? clipId;
  final VoidCallback onDone;
  const EffectPanel({super.key, required this.controller, required this.clipId, required this.onDone});
  @override
  State<EffectPanel> createState() => _EffectPanelState();
}

class _EffectPanelState extends State<EffectPanel> {
  late String? _id = widget.clipId;
  bool _all = false;
  _Dial _dial = _Dial.strength;
  bool _colour = false;
  double? _live;

  EditorController get _c => widget.controller;
  p.Clip? get _clip => _c.clip(_id);
  Map<dynamic, dynamic> get _fx => (_clip?.look['effect'] as Map?) ?? const {};
  String? get _style => _fx['id'] as String?;
  bool get _block => _id == null || (_clip?.isAdjust ?? true);
  StyleInfo? get _info => kEffects.where((e) => e.id == _style).firstOrNull;
  double _value(_Dial d) => (_fx[d.key] as num?)?.toDouble() ?? 1;

  Map<String, Object?> _look(String? style, [Map<String, Object?> change = const {}]) => {
        'effect': style == null
            ? null
            : {
                'id': style, 'mix': _value(_Dial.strength),
                // Another effect starts with its own speed, size, colour and words.
                for (final k in const ['speed', 'size', 'color', 'words']) k: style == _style ? _fx[k] : null,
                ...change,
              }
      };

  void _choose(String? style, [Map<String, Object?> change = const {}]) {
    String? error;
    if (widget.clipId == null && _clip == null) _id = null; // its block was removed meanwhile
    if (_id == null) {
      if (style == null) return;
      error = _c.addEffect(style, kEffects.firstWhere((e) => e.id == style).seconds, this);
      if (error == null) _id = _c.selectedId;
    } else if (style == null && _block && _clip != null) {
      error = _c.edit('deleteClip', {'clipId': _id}, this);
      _id = null;
    } else {
      final look = _look(style, change), c = _clip;
      if (c == null) return;
      error = _c.edit('batch', {
        'commands': [
          {'command': 'setLook', 'params': {'clipId': c.id, 'look': look}},
          if (_all && !_block)
            for (final k in _c.project.all)
              if (k.id != c.id && (k.isVideo || k.isImage)) {'command': 'setLook', 'params': {'clipId': k.id, 'look': look}}
        ]
      }, this);
    }
    if (error != null) toast(context, error, above: 430);
    setState(() {});
    _play();
  }

  /// An effect only shows its movement while the video runs.
  void _play() {
    final c = _clip;
    if (c == null || _style == null) return;
    if (c.isAdjust) {
      _c.loopClip(c);
    } else if (!_c.playing) {
      _c.togglePlay();
    }
  }

  Future<void> _words() async {
    final field = TextEditingController(text: (_fx['words'] as String? ?? _info!.words!).replaceAll(r'\n', '\n').replaceAll(';', '\n\n'));
    final rows = _info!.words!.split(';').length;
    final text = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Words of this effect'),
        content: TextField(
            controller: field, autofocus: true, minLines: 1, maxLines: 8,
            decoration: InputDecoration(helperText: rows > 1 ? 'An empty line between the $rows parts' : null)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, field.text), child: const Text('Use')),
        ],
      ),
    );
    field.dispose();
    if (text == null || !mounted || text.trim().isEmpty) return;
    var parts = rows > 1 ? text.trim().split(RegExp(r'\n\s*\n')) : [text.trim()];
    parts = [for (var i = 0; i < rows; i++) i < parts.length ? parts[i] : ' '];
    _choose(_style, {'words': [for (final q in parts) q.trim().replaceAll(';', ',').replaceAll('\n', r'\n')].join(';')});
  }

  void _next() {
    final s = _info;
    final dials = [_Dial.strength, if (s?.speed ?? false) _Dial.speed, if (s?.size ?? false) _Dial.size];
    setState(() {
      if (_colour) {
        _colour = false;
        _dial = dials.first;
      } else {
        final i = dials.indexOf(_dial) + 1;
        if (i < dials.length) {
          _dial = dials[i];
        } else if (s?.tint != null) {
          _colour = true;
        } else {
          _dial = dials.first;
        }
      }
    });
  }

  final _pause = Stopwatch()..start();

  @override
  Widget build(BuildContext context) {
    final now = _style, s = _info, v = _live ?? _value(_dial);
    final many = s != null && (s.speed || s.size || s.tint != null);
    if (!many && (_dial != _Dial.strength || _colour)) {
      _dial = _Dial.strength;
      _colour = false;
    }
    final whole = _clip != null && _clip!.isAdjust && _clip!.startUs == 0 && _clip!.endUs >= _c.project.durationUs - _c.frameUs;
    void all() {
      if (_block) {
        final c = _clip;
        if (c == null) return toast(context, 'Choose an effect first', above: 430);
        final error = _c.stretchEffect(c, whole: !whole, join: this);
        if (error != null) toast(context, error, above: 430);
        setState(() {});
      } else {
        setState(() => _all = !_all);
        if (_all) _choose(now);
      }
    }

    return StyleBrowser(
      kind: 'effects',
      styles: kEffects,
      controller: _c,
      value: now,
      hint: 'Search ${kEffects.length} effects',
      onChoose: _choose,
      onDone: widget.onDone,
      extra: !_block
          ? null
          : IconButton(
              onPressed: _clip == null
                  ? null
                  : () {
                      _c.select(null);
                      setState(() => _id = null);
                      toast(context, 'Choose one more. It lies on top of the first.', above: 430);
                    },
              icon: const Icon(Icons.library_add_outlined, semanticLabel: 'Add another effect')),
      header: _colour && s?.tint != null
          ? Row(children: [
              TextButton.icon(onPressed: _next, icon: const Icon(Icons.unfold_more_rounded, size: 15), label: const Text('Colour')),
              Expanded(child: Colors2(value: _fx['color'] as String? ?? s!.tint!, onChanged: (v) => _choose(now, {'color': v}))),
            ])
          : Row(children: [
              Expanded(
                child: StyleHeader(
                  all: _block ? whole : _all,
                  allName: _block ? 'Whole video' : 'Apply to all',
                  onAll: all,
                  name: _dial.name,
                  onName: many ? _next : null,
                  text: '${(v * 100).round()}%',
                  value: v,
                  min: _dial.min,
                  max: _dial.max,
                  onMove: (x) {
                    setState(() => _live = x);
                    if (_pause.elapsedMilliseconds < 120) return;
                    _pause.reset();
                    if (!_c.playing) _choose(now, {_dial.key: x});
                  },
                  onSet: now == null
                      ? null
                      : (x) {
                          _live = null;
                          _choose(now, {_dial.key: x});
                        },
                ),
              ),
              if (s?.words != null) IconButton(onPressed: _words, icon: const Icon(Icons.edit_note_rounded, semanticLabel: 'Words of this effect')),
            ]),
    );
  }
}

/// Own looks, filters, light and colour, and the quality of the picture, for a clip or an adjustment layer.
class FilterPanel extends StatefulWidget {
  final EditorController controller;
  final String clipId;
  final VoidCallback onDone;
  const FilterPanel({super.key, required this.controller, required this.clipId, required this.onDone});
  @override
  State<FilterPanel> createState() => _FilterPanelState();
}

class _FilterPanelState extends State<FilterPanel> with SingleTickerProviderStateMixin {
  late final _tabs = TabController(length: 4, vsync: this, initialIndex: 1);
  bool _all = false;
  late double _power = _clip == null ? 1 : (_clip!.json['filterIntensity'] as num).toDouble();
  final _pause = Stopwatch()..start();

  EditorController get _c => widget.controller;
  p.Clip? get _clip => _c.clip(widget.clipId);

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  void _on(List<Map<String, Object?>> Function(p.Clip) commands) {
    final c = _clip;
    if (c == null) return;
    // The clip itself is always meant, also when it is a layer that the others do not include.
    final error = _c.edit('batch', {
      'commands': [
        ...commands(c),
        if (_all)
          for (final k in _c.project.all)
            if (k.id != c.id && (k.isVideo || k.isImage)) ...commands(k)
      ]
    }, this);
    if (error != null) toast(context, error, above: 430);
    setState(() {});
  }

  void _choose(String? style) => _on((k) => [
        {'command': 'setClipProperties', 'params': {'clipId': k.id, 'filter': style ?? '', 'filterIntensity': _power}}
      ]);

  // -------------------------------------------------------- own looks

  Map<String, dynamic> _mine() {
    final c = _clip!;
    return {
      'filter': c.json['filter'], 'mix': c.json['filterIntensity'], 'adjustments': c.json['adjustments'],
      'look': {for (final k in const ['hsl', 'curves', 'wheels']) if (c.look[k] != null) k: c.look[k]},
    };
  }

  Future<void> _keep() async {
    final field = TextEditingController(text: 'My look ${(_c.app.kept['looks']?.length ?? 0) + 1}');
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Save this look'),
        content: TextField(controller: field, autofocus: true),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, field.text.trim()), child: const Text('Save')),
        ],
      ),
    );
    field.dispose();
    if (name == null || name.isEmpty || !mounted || _clip == null) return;
    _c.app.keepIn('looks', {'name': name, ..._mine()}, on: true);
    setState(() {});
  }

  void _use(Map<dynamic, dynamic> look) => _on((k) => [
        {'command': 'setClipProperties', 'params': {'clipId': k.id, 'filter': look['filter'], 'filterIntensity': look['mix']}},
        for (final n in {...(k.json['adjustments'] as Map).keys, ...(look['adjustments'] as Map).keys})
          {'command': 'setAdjustment', 'params': {'clipId': k.id, 'name': n, 'value': (look['adjustments'] as Map)[n] ?? 0}},
        {'command': 'setLook', 'params': {'clipId': k.id, 'look': {for (final n in const ['hsl', 'curves', 'wheels']) n: (look['look'] as Map?)?[n]}}},
      ]);

  Widget _presets() {
    final all = _c.app.kept['looks'] ?? const [];
    return ListView(padding: const EdgeInsets.fromLTRB(16, 10, 16, 16), children: [
      FilledButton.icon(onPressed: _keep, icon: const Icon(Icons.add_rounded), label: const Text('Save the look of this clip')),
      const SizedBox(height: 6),
      if (all.isEmpty)
        Padding(
          padding: const EdgeInsets.all(12),
          child: Text('A look is a filter with everything you changed under Adjust. Save it once and use it in every project.', style: TextStyle(color: Look.black.dim)),
        ),
      for (final l in all.cast<Map<dynamic, dynamic>>())
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: '${l['filter']}'.isEmpty
                ? const SizedBox.square(dimension: 44, child: Icon(Icons.tune_rounded))
                : Image.asset('assets/styles/filters/${l['filter']}.webp', width: 44, height: 44, fit: BoxFit.cover),
          ),
          title: Text('${l['name']}'),
          onTap: () => _use(l),
          trailing: IconButton(
              onPressed: () {
                _c.app.keepIn('looks', l, on: false);
                setState(() {});
              },
              icon: const Icon(Icons.delete_outline_rounded, semanticLabel: 'Delete this look')),
        ),
    ]);
  }

  // ------------------------------------------------------------ quality

  Widget _quality(p.Clip k) {
    final adj = k.json['adjustments'] as Map<String, dynamic>, l = k.look;
    void set(String command, Map<String, Object?> params) => _on((c) => [{'command': command, 'params': {'clipId': c.id, ...params}}]);
    double a(String n) => (adj[n] as num?)?.toDouble() ?? 0;
    return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 16), children: [
      FilledButton.tonalIcon(
        onPressed: () => _on((c) => [
              {'command': 'setAdjustment', 'params': {'clipId': c.id, 'name': 'sharpen', 'value': .25}},
              {'command': 'setAdjustment', 'params': {'clipId': c.id, 'name': 'clarity', 'value': .2}},
              {'command': 'setAdjustment', 'params': {'clipId': c.id, 'name': 'vibrance', 'value': .15}},
              if (c.isVideo || c.isImage) {'command': 'setLook', 'params': {'clipId': c.id, 'look': {'denoise': .3}}},
            ]),
        icon: const Icon(Icons.hd_outlined),
        label: const Text('Improve the picture'),
      ),
      Setting('Sharpness', a('sharpen'), 0, 1, (v) => set('setAdjustment', {'name': 'sharpen', 'value': v}), percent: true),
      Setting('Clarity', a('clarity'), 0, 1, (v) => set('setAdjustment', {'name': 'clarity', 'value': v}), percent: true),
      if (k.isVideo || k.isImage) ...[
        Setting('Less noise', (l['denoise'] as num?)?.toDouble() ?? 0, 0, 1, (v) => set('setLook', {'look': {'denoise': v < .03 ? null : v}}), percent: true),
        SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Sharp enlarging'),
            subtitle: const Text('For small or old videos and photos. You see it when paused and in the export'),
            value: l['enlarge'] != null,
            onChanged: (v) => set('setLook', {'look': {'enlarge': v ? .5 : null}})),
      ],
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final c = _clip;
    if (c == null) return const SizedBox.shrink();
    final now = (c.json['filter'] as String).isEmpty ? null : c.json['filter'] as String;
    final plain = now == null && (c.json['adjustments'] as Map).isEmpty;
    return Column(children: [
      Row(children: [
        Expanded(
          child: TabBar(
              controller: _tabs, isScrollable: true, tabAlignment: TabAlignment.start, dividerColor: Colors.transparent, labelPadding: const EdgeInsets.symmetric(horizontal: 11),
              tabs: const [Tab(text: 'Presets'), Tab(text: 'Filters'), Tab(text: 'Adjust'), Tab(text: 'Video quality')]),
        ),
        Semantics(
          button: true,
          label: 'Hold to compare',
          child: Listener(
            onPointerDown: plain ? null : (_) => _c.compare(true),
            onPointerUp: (_) => _c.compare(false),
            onPointerCancel: (_) => _c.compare(false),
            child: Padding(padding: const EdgeInsets.all(12), child: Icon(Icons.compare_rounded, size: 22, color: plain ? Look.black.dim : Colors.white)),
          ),
        ),
      ]),
      Expanded(
        child: TabBarView(controller: _tabs, physics: const NeverScrollableScrollPhysics(), children: [
          _presets(),
          StyleBrowser(
            kind: 'filters',
            styles: kFilters,
            controller: _c,
            value: now,
            hint: 'Search ${kFilters.length} filters',
            onChoose: _choose,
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
          ),
          LookSheet(controller: _c, clipId: widget.clipId),
          Column(children: [
            Align(alignment: Alignment.centerRight, child: IconButton(onPressed: widget.onDone, icon: const Icon(Icons.check_rounded, semanticLabel: 'Done'))),
            Expanded(child: _quality(c)),
          ]),
        ]),
      ),
    ]);
  }
}

/// Plays the steps of one style.
class _Strip extends CustomPainter {
  final ui.Image image;
  final int frames;
  final ValueListenable<int> frame;
  _Strip(this.image, this.frames, this.frame) : super(repaint: frame);

  @override
  void paint(Canvas canvas, Size size) {
    final w = image.width / frames, h = image.height.toDouble();
    // The middle of the picture fills the tile without being squashed, whatever shape the picture has.
    final a = size.width / size.height, wide = a >= w / h;
    final sw = wide ? w : h * a, sh = wide ? w / a : h;
    canvas.drawImageRect(image, Rect.fromCenter(center: Offset((frame.value + .5) * w, h / 2), width: sw - 1, height: sh), Offset.zero & size,
        Paint()..filterQuality = FilterQuality.medium);
  }

  @override
  bool shouldRepaint(_Strip o) => o.image != image;
}
