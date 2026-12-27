import 'dart:io';

import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/caption_styles.dart';
import '../core/editor_controller.dart';
import '../core/fonts.dart';
import '../core/look.dart';
import '../core/media.dart';
import '../core/project.dart' as p;
import '../core/subtitles.dart';
import 'parts.dart';

const captionStyle = {'caption': true, 'size': .062, 'bold': true, 'stroke': .07, 'strokeColor': '#000000'};

const _edges = {
  'none': 'None', 'fade': 'Fade', 'slideUp': 'Up', 'slideDown': 'Down', 'slideLeft': 'Left',
  'slideRight': 'Right', 'zoom': 'Zoom', 'pop': 'Pop', 'spin': 'Spin', 'type': 'Typewriter',
};
const _loops = {
  'none': 'None', 'pulse': 'Pulse', 'wiggle': 'Wiggle', 'float': 'Float', 'bounce': 'Bounce',
  'shake': 'Shake', 'flash': 'Flash', 'spin': 'Spin',
};

/// Finished looks: name, sample text, style, vertical place, horizontal place.
const _templates = <(String, String, Map<String, Object?>, double, double)>[
  ('Clean title', 'Your title', {'size': .12, 'bold': true, 'in': 'fade', 'out': 'fade'}, 0, 0),
  ('Outline', 'BIG NEWS', {'size': .15, 'font': 'sans-serif-black', 'stroke': .09, 'strokeColor': '#000000', 'in': 'pop'}, 0, 0),
  ('Sunset', 'Golden hour', {'size': .13, 'font': 'serif', 'italic': true, 'color': '#FFE29A', 'color2': '#FF5F6D', 'shadow': .12, 'in': 'zoom', 'out': 'fade'}, 0, 0),
  ('Note', 'Remember this', {'size': .075, 'color': '#1A1A1A', 'box': '#FFF3B0', 'radius': .15, 'in': 'slideUp', 'loop': 'wiggle'}, .2, 0),
  ('Neon', 'OPEN LATE', {'size': .12, 'color': '#7DF9FF', 'shadow': .35, 'shadowColor': '#00A2FF', 'loop': 'flash'}, 0, 0),
  ('Typed', 'Once upon a time...', {'size': .07, 'font': 'monospace', 'bold': false, 'in': 'type', 'animSec': 1.4}, 0, 0),
  ('Lower third', 'Name Surname\nWhat you do', {'size': .055, 'align': 'left', 'box': '#E6101418', 'radius': .1, 'in': 'slideRight', 'out': 'fade'}, .32, -.18),
  ('Social handle', '@yourname', {'size': .055, 'box': '#FFFF4D8D', 'radius': .9, 'in': 'slideUp', 'out': 'slideDown'}, .36, 0),
  ('Subscribe', 'Follow for more', {'size': .07, 'box': '#FFE02424', 'radius': .3, 'in': 'pop', 'loop': 'pulse'}, .3, 0),
  ('Location', 'City, Country', {'size': .05, 'spacing': .08, 'shadow': .15, 'in': 'fade', 'out': 'fade'}, .4, 0),
];

/// First step of "Text": plain text, a template, or a subtitle file.
class AddTextSheet extends StatelessWidget {
  final EditorController controller;
  final ValueChanged<String> onMessage;
  final VoidCallback onTranslate, onCaptions;
  const AddTextSheet({super.key, required this.controller, required this.onMessage, required this.onTranslate, required this.onCaptions});

  void _add(BuildContext context, String text, Map<String, Object?> style, double y, double x) {
    final error = controller.addText(text, style, props: {'y': y, 'x': x});
    PanelHost.close(context, error == null);
    if (error != null) onMessage(error);
  }

  Future<void> _import(BuildContext context) async {
    final f = await Media.openDocument(const ['application/x-subrip', 'text/*', 'application/octet-stream']);
    if (f == null || !context.mounted) return;
    String text;
    try {
      text = File(f.path).readAsStringSync();
    } on FileSystemException {
      text = String.fromCharCodes(File(f.path).readAsBytesSync()); // older, non-UTF-8 files
    }
    final cues = parseSubtitles(text);
    final error = controller.importCues(cues, captionStyle);
    PanelHost.close(context);
    onMessage(error ?? '${cues.length} subtitles added');
  }

  Future<void> _export(BuildContext context, bool vtt) async {
    final cues = controller.cues;
    if (cues.isEmpty) {
      PanelHost.close(context);
      onMessage('There is no text in this project to export');
      return;
    }
    final name = 'Cutvex subtitles.${vtt ? 'vtt' : 'srt'}';
    final file = File('${controller.app.cache.path}/$name')..writeAsStringSync(writeSubtitles(cues, vtt: vtt));
    try {
      final done = await Media.saveDocument(name, vtt ? 'text/vtt' : 'application/x-subrip', file.path);
      if (context.mounted) PanelHost.close(context);
      if (done) onMessage('Subtitles saved');
    } on PlatformException catch (e) {
      if (context.mounted) PanelHost.close(context);
      onMessage(e.message ?? 'The file could not be saved');
    }
  }

  @override
  Widget build(BuildContext context) => SheetFrame(
        title: 'Text',
        child: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 16), children: [
          Row(children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: () => _add(context, 'Your text', const {'size': .09, 'bold': true}, 0, 0),
                icon: const Icon(Icons.add_rounded),
                label: const Text('Add text'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () {
                  PanelHost.close(context, false);
                  onCaptions();
                },
                icon: const Icon(Icons.closed_caption_rounded),
                label: const Text('Auto captions'),
              ),
            ),
          ]),
          const Label('Templates'),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final (name, text, style, y, x) in _templates)
              ActionChip(label: Text(name), onPressed: () => _add(context, text, style, y, x)),
          ]),
          const Label('Subtitle files'),
          Wrap(spacing: 8, runSpacing: 8, children: [
            ActionChip(label: const Text('Import .srt or .vtt'), onPressed: () => _import(context)),
            ActionChip(label: const Text('Export .srt'), onPressed: () => _export(context, false)),
            ActionChip(label: const Text('Export .vtt'), onPressed: () => _export(context, true)),
            ActionChip(
                label: const Text('Translate'),
                onPressed: () {
                  PanelHost.close(context, false);
                  onTranslate();
                }),
          ]),
        ]),
      );
}

/// Changes one text or sticker. Everything done while it is open is one undo step.
/// While the keyboard is open only the text field and the tabs are shown, so that the video stays large.
class TextPanel extends StatefulWidget {
  final EditorController controller;
  final String clipId;

  /// Opens the keyboard at once, for a text that was just added.
  final bool write;
  /// Only how it moves: in, out and in between.
  final bool moves;
  const TextPanel({super.key, required this.controller, required this.clipId, this.write = false, this.moves = false});

  /// Height of the field and the tabs, which is all that is shown while typing.
  static const compact = 116.0;
  @override
  State<TextPanel> createState() => _TextPanelState();
}

class _TextPanelState extends State<TextPanel> {
  late final _session = EditSession(widget.controller);
  late final _text = TextEditingController(text: _clip?.text);
  final _focus = FocusNode();
  int _tab = 0;

  p.Clip? get _clip => widget.controller.clip(widget.clipId);

  @override
  void initState() {
    super.initState();
    if (_clip?.isText != true) _tab = 3;
    if (widget.write) {
      // A first letter replaces the sample text.
      _text.selection = TextSelection(baseOffset: 0, extentOffset: _text.text.length);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _focus.requestFocus();
      });
    }
    _focus.addListener(() {
      if (_focus.hasFocus && _tab != 0) setState(() => _tab = 0);
    });
  }

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _style(Map<String, Object?> change) =>
      _session.set('setClipProperties', {'clipId': widget.clipId, 'style': change});

  /// Chooses a movement and plays the part of the clip where it can be seen.
  void _move(String when, String kind) {
    _style({when: kind});
    final c = _clip;
    if (c == null || kind == 'none') return;
    final long = ((c.style['animSec'] as num?)?.toDouble() ?? .5) * 1e6 + 900000;
    final from = when == 'out' ? math.max(c.startUs, c.endUs - long.round()) : c.startUs;
    widget.controller.loopPart(from, math.min(c.endUs, from + math.max(long.round(), when == 'loop' ? 2500000 : 0)));
  }

  Future<void> _addFont() async {
    final f = await Media.openDocument(const ['font/*', 'application/x-font-ttf', 'application/x-font-otf', 'application/vnd.ms-opentype', 'application/octet-stream']);
    if (f == null || !mounted) return;
    if (!RegExp(r'\.(ttf|otf)$', caseSensitive: false).hasMatch(f.name)) {
      toast(context, 'Choose a .ttf or .otf file', above: 340);
      return;
    }
    _style({'font': widget.controller.app.addFont(f.path, f.name)});
  }

  void _choose(int tab) {
    if (tab == 0) {
      _focus.requestFocus();
    } else {
      _focus.unfocus();
    }
    setState(() => _tab = tab);
  }

  @override
  Widget build(BuildContext context) {
    final c = _clip;
    if (c == null) return const SizedBox(height: 40);
    final s = c.style;
    double n(String k, double d) => (s[k] as num?)?.toDouble() ?? d;
    final animate = ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 16), children: [
      const Label('In'),
      Choices(options: {..._edges}..removeWhere((k, _) => k == 'type' && !c.isText), value: s['in'] as String? ?? 'none', onChanged: (v) => _move('in', v)),
      const Label('Out'),
      Choices(options: {..._edges}..removeWhere((k, _) => k == 'type' && !c.isText), value: s['out'] as String? ?? 'none', onChanged: (v) => _move('out', v)),
      const Label('All the time'),
      Choices(options: _loops, value: s['loop'] as String? ?? 'none', onChanged: (v) => _move('loop', v)),
      Setting('In and out length', n('animSec', .5), .1, 3, (v) => _style({'animSec': v}), unit: ' s'),
      if (c.isDoodle) Setting('Draw itself for', n('drawSec', 0), 0, 5, (v) => _style({'drawSec': v}), unit: ' s'),
    ]);
    if (!c.isText || widget.moves) return SheetFrame(title: 'Animations', child: animate);
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 2, 0),
        child: Row(children: [
          Expanded(
            child: TextField(
              controller: _text,
              focusNode: _focus,
              minLines: 1,
              maxLines: 2,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                isDense: true,
                filled: true,
                fillColor: Look.black.line,
                hintText: 'Write your text',
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
              ),
              onChanged: (v) {
                if (v.trim().isNotEmpty) _session.set('setClipProperties', {'clipId': widget.clipId, 'text': v});
              },
            ),
          ),
          IconButton(onPressed: () => PanelHost.close(context), icon: const Icon(Icons.check_rounded, semanticLabel: 'Done')),
        ]),
      ),
      SizedBox(
        height: 44,
        child: Row(children: [
          for (final (i, name) in const ['Text', 'Font', 'Look', 'Animation'].indexed)
            Expanded(
              child: Semantics(
                button: true,
                selected: _tab == i,
                child: InkWell(
                  onTap: () => _choose(i),
                  child: Center(
                      child: Text(name,
                          maxLines: 1, style: TextStyle(fontWeight: FontWeight.w600, color: _tab == i ? kBlue : Look.black.dim))),
                ),
              ),
            ),
        ]),
      ),
      Expanded(
        child: switch (_tab) {
          1 => FontList(
              value: s['font'] as String? ?? '',
              added: widget.controller.app.fonts,
              onChanged: (v) => _style(useFont(v)),
              onAdd: _addFont),
          2 => ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 16), children: [
              Setting('Size', n('size', .09), .03, .3, (v) => _style({'size': v}), percent: true),
              const Label('Colour'),
              Colors2(value: s['color'] as String? ?? '#FFFFFF', onChanged: (v) => _style({'color': v})),
              const Label('Second colour'),
              Colors2(value: s['color2'] as String? ?? '', none: true, onChanged: (v) => _style({'color2': v})),
              Wrap(spacing: 8, children: [
                FilterChip(label: const Text('Bold'), selected: s['bold'] as bool? ?? true, onSelected: (v) => _style({'bold': v})),
                FilterChip(label: const Text('Italic'), selected: s['italic'] as bool? ?? false, onSelected: (v) => _style({'italic': v})),
                FilterChip(label: const Text('CAPITALS'), selected: s['caps'] as bool? ?? false, onSelected: (v) => _style({'caps': v})),
              ]),
              const SizedBox(height: 8),
              Choices(
                  options: const {'left': 'Left', 'center': 'Centre', 'right': 'Right'},
                  value: s['align'] as String? ?? 'center',
                  onChanged: (v) => _style({'align': v})),
              Setting('Letter spacing', n('spacing', 0), -.05, .4, (v) => _style({'spacing': v}), percent: true),
              Setting('Outline', n('stroke', 0), 0, .2, (v) => _style({'stroke': v}), percent: true),
              Colors2(value: s['strokeColor'] as String? ?? '#000000', onChanged: (v) => _style({'strokeColor': v})),
              Setting('Shadow', n('shadow', 0), 0, .5, (v) => _style({'shadow': v}), percent: true),
              Colors2(value: s['shadowColor'] as String? ?? '#000000', onChanged: (v) => _style({'shadowColor': v})),
              const Label('Text effect'),
              Choices(options: kTextFx, value: s['fx'] as String? ?? 'none', onChanged: (v) => _style({'fx': v})),
              if (const {'neon', 'glow', 'halo'}.contains(s['fx'])) Colors2(value: s['glowColor'] as String? ?? '', onChanged: (v) => _style({'glowColor': v})),
              const Label('Words come in'),
              Choices(options: kWordIn, value: s['wordIn'] as String? ?? 'none', onChanged: (v) => _style({'wordIn': v})),
              const Label('Background'),
              Choices(
                  options: {...kBoxModes}..remove('none'),
                  value: s['boxMode'] as String? ?? 'block',
                  onChanged: (v) => _style({'boxMode': v, if ((s['box'] as String? ?? '').isEmpty) 'box': '#CC101418'})),
              Colors2(value: s['box'] as String? ?? '', none: true, onChanged: (v) => _style({'box': v})),
              Setting('Rounded corners', n('radius', .2), 0, 1, (v) => _style({'radius': v}), percent: true),
            ]),
          3 => animate,
          _ => ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 16), children: [
              const Label('Ready-made looks'),
              Wrap(spacing: 8, runSpacing: 4, children: [
                for (final (name, _, look, _, _) in _templates)
                  ActionChip(label: Text(name), onPressed: () => _style({..._blank, ...look})),
              ]),
            ]),
        },
      ),
    ]);
  }
}

/// Every setting of a look at its starting value, so that nothing of the look before stays behind.
const _blank = <String, Object?>{
  'font': '', 'bold': true, 'italic': false, 'color': '#FFFFFF', 'color2': '', 'stroke': 0.0, 'strokeColor': '#000000', 'shadow': 0.0,
  'shadowColor': '#000000', 'box': '', 'radius': .2, 'spacing': 0.0, 'align': 'center', 'in': 'none', 'out': 'none', 'loop': 'none',
  'fx': 'none', 'glowColor': '', 'boxMode': 'block', 'wordIn': 'none',
};

/// Every font, written in itself.
class FontList extends StatelessWidget {
  final String value;
  final Map<String, String> added;
  final ValueChanged<String> onChanged;
  final VoidCallback? onAdd;
  final ScrollPhysics? physics;

  /// Shows only these.
  final Map<String, String>? only;
  const FontList({super.key, this.only, required this.value, required this.added, required this.onChanged, this.onAdd, this.physics});

  @override
  Widget build(BuildContext context) {
    final fonts = only ?? allFonts(added);
    return GridView.count(
      crossAxisCount: 3,
      childAspectRatio: 2.4,
      mainAxisSpacing: 8,
      crossAxisSpacing: 8,
      shrinkWrap: physics != null,
      physics: physics,
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 14),
      children: [
        for (final e in fonts.entries)
          Semantics(
            button: true,
            selected: e.key == value,
            child: InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () => onChanged(e.key),
              child: Container(
                alignment: Alignment.center,
                padding: const EdgeInsets.symmetric(horizontal: 6),
                decoration: BoxDecoration(
                    color: Look.black.line,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: e.key == value ? Colors.white : Colors.transparent, width: 2)),
                child: FittedBox(fit: BoxFit.scaleDown, child: Text(e.value, maxLines: 1, style: fontStyle(e.key, bold: false).copyWith(fontSize: 16))),
              ),
            ),
          ),
        if (onAdd != null)
          InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: onAdd,
            child: Container(
              alignment: Alignment.center,
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(10), border: Border.all(color: Look.black.dim)),
              child: const Row(mainAxisAlignment: MainAxisAlignment.center, children: [Icon(Icons.add_rounded, size: 18), Text(' Your font')]),
            ),
          ),
      ],
    );
  }
}
