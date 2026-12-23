import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/editor_controller.dart';
import '../core/look.dart';
import '../core/media.dart';
import '../core/project.dart' as p;
import '../core/subtitles.dart';
import 'parts.dart';

const captionStyle = {'size': .062, 'bold': true, 'stroke': .07, 'strokeColor': '#000000'};

const _fonts = {
  '': 'Standard', 'sans-serif-black': 'Heavy', 'sans-serif-condensed': 'Narrow', 'serif': 'Serif',
  'monospace': 'Typewriter', 'cursive': 'Script', 'casual': 'Casual',
};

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
  final VoidCallback onTranslate;
  const AddTextSheet({super.key, required this.controller, required this.onMessage, required this.onTranslate});

  void _add(BuildContext context, String text, Map<String, Object?> style, double y, double x) {
    final error = controller.addText(text, style, props: {'y': y, 'x': x});
    Navigator.pop(context, error == null);
    if (error != null) onMessage(error);
  }

  Future<void> _import(BuildContext context) async {
    final nav = Navigator.of(context);
    final f = await Media.openDocument(const ['application/x-subrip', 'text/*', 'application/octet-stream']);
    if (f == null) return;
    String text;
    try {
      text = File(f.path).readAsStringSync();
    } on FileSystemException {
      text = String.fromCharCodes(File(f.path).readAsBytesSync()); // older, non-UTF-8 files
    }
    final cues = parseSubtitles(text);
    final error = controller.importCues(cues, captionStyle);
    nav.pop();
    onMessage(error ?? '${cues.length} subtitles added');
  }

  Future<void> _export(BuildContext context, bool vtt) async {
    final nav = Navigator.of(context);
    final cues = controller.cues;
    if (cues.isEmpty) {
      nav.pop();
      onMessage('There is no text in this project to export');
      return;
    }
    final name = 'Cutvex subtitles.${vtt ? 'vtt' : 'srt'}';
    final file = File('${controller.app.cache.path}/$name')..writeAsStringSync(writeSubtitles(cues, vtt: vtt));
    try {
      final done = await Media.saveDocument(name, vtt ? 'text/vtt' : 'application/x-subrip', file.path);
      nav.pop();
      if (done) onMessage('Subtitles saved');
    } on PlatformException catch (e) {
      nav.pop();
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
                  Navigator.pop(context, false);
                  onTranslate();
                }),
          ]),
        ]),
      );
}

/// Changes one text or sticker. Everything done while open is one undo step.
class StyleSheet extends StatefulWidget {
  final EditorController controller;
  final String clipId;
  const StyleSheet({super.key, required this.controller, required this.clipId});
  @override
  State<StyleSheet> createState() => _StyleSheetState();
}

class _StyleSheetState extends State<StyleSheet> {
  late final _session = EditSession(widget.controller);
  late final _text = TextEditingController(text: _clip?.text);

  p.Clip? get _clip => widget.controller.clip(widget.clipId);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _style(Map<String, Object?> change) =>
      _session.set('setClipProperties', {'clipId': widget.clipId, 'style': change});

  Future<void> _addFont() async {
    final f = await Media.openDocument(const ['font/*', 'application/x-font-ttf', 'application/x-font-otf', 'application/vnd.ms-opentype', 'application/octet-stream']);
    if (f == null || !mounted) return;
    if (!RegExp(r'\.(ttf|otf)$', caseSensitive: false).hasMatch(f.name)) {
      toast(context, 'Choose a .ttf or .otf file', above: 340);
      return;
    }
    _style({'font': widget.controller.app.addFont(f.path, f.name)});
  }

  @override
  Widget build(BuildContext context) {
    final c = _clip;
    if (c == null) return const SizedBox(height: 40);
    final s = c.style;
    double n(String k, double d) => (s[k] as num?)?.toDouble() ?? d;
    final animate = ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 16), children: [
      const Label('In'),
      Choices(options: {..._edges}..removeWhere((k, _) => k == 'type' && !c.isText), value: s['in'] as String? ?? 'none', onChanged: (v) => _style({'in': v})),
      const Label('Out'),
      Choices(options: {..._edges}..removeWhere((k, _) => k == 'type' && !c.isText), value: s['out'] as String? ?? 'none', onChanged: (v) => _style({'out': v})),
      const Label('All the time'),
      Choices(options: _loops, value: s['loop'] as String? ?? 'none', onChanged: (v) => _style({'loop': v})),
      Setting('In and out length', n('animSec', .5), .1, 3, (v) => _style({'animSec': v}), unit: ' s'),
      if (c.isDoodle) Setting('Draw itself for', n('drawSec', 0), 0, 5, (v) => _style({'drawSec': v}), unit: ' s'),
    ]);
    if (!c.isText) return SheetFrame(title: 'Animation', child: animate);
    return DefaultTabController(
      length: 3,
      child: SheetFrame(
        tabs: const TabBar(tabs: [Tab(text: 'Text'), Tab(text: 'Look'), Tab(text: 'Animation')]),
        child: TabBarView(children: [
          ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 16), children: [
            TextField(
              controller: _text,
              minLines: 1,
              maxLines: 4,
              decoration: const InputDecoration(border: OutlineInputBorder(), labelText: 'Text'),
              onChanged: (v) {
                if (v.trim().isNotEmpty) _session.set('setClipProperties', {'clipId': widget.clipId, 'text': v});
              },
            ),
            const Label('Font'),
            Choices(
                options: {..._fonts, ...widget.controller.app.fonts},
                value: s['font'] as String? ?? '',
                onChanged: (v) => _style({'font': v})),
            Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                    onPressed: _addFont, icon: const Icon(Icons.add_rounded), label: const Text('Add your own font'))),
          ]),
          ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 16), children: [
            Setting('Size', n('size', .09), .03, .3, (v) => _style({'size': v}), percent: true),
            const Label('Colour'),
            Colors2(value: s['color'] as String? ?? '#FFFFFF', onChanged: (v) => _style({'color': v})),
            const Label('Second colour'),
            Colors2(value: s['color2'] as String? ?? '', none: true, onChanged: (v) => _style({'color2': v})),
            Row(children: [
              FilterChip(label: const Text('Bold'), selected: s['bold'] as bool? ?? true, onSelected: (v) => _style({'bold': v})),
              const SizedBox(width: 8),
              FilterChip(label: const Text('Italic'), selected: s['italic'] as bool? ?? false, onSelected: (v) => _style({'italic': v})),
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
            const Label('Background'),
            Colors2(value: s['box'] as String? ?? '', none: true, onChanged: (v) => _style({'box': v})),
            Setting('Rounded corners', n('radius', .2), 0, 1, (v) => _style({'radius': v}), percent: true),
          ]),
          animate,
        ]),
      ),
    );
  }
}
