import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/caption_styles.dart';
import '../core/editor_controller.dart';
import '../core/fonts.dart';
import '../core/look.dart';
import '../core/media.dart';
import '../core/project.dart' as p;
import '../core/smart.dart';
import '../core/subtitles.dart';
import 'parts.dart';
import 'style_panels.dart' show MovingPicture;
import 'text_sheet.dart' show FontList;

/// Languages the speech model knows well enough.
const kSpeech = {
  'auto': 'Find it out', 'en': 'English', 'it': 'Italian', 'es': 'Spanish', 'fr': 'French', 'de': 'German', 'pt': 'Portuguese', 'nl': 'Dutch',
  'pl': 'Polish', 'ro': 'Romanian', 'tr': 'Turkish', 'ru': 'Russian', 'uk': 'Ukrainian', 'ar': 'Arabic', 'hi': 'Hindi', 'id': 'Indonesian',
  'vi': 'Vietnamese', 'cs': 'Czech', 'sv': 'Swedish', 'el': 'Greek', 'hu': 'Hungarian', 'da': 'Danish', 'no': 'Norwegian', 'fi': 'Finnish',
  'bg': 'Bulgarian', 'hr': 'Croatian', 'sk': 'Slovak', 'ca': 'Catalan',
};

/// Automatic captions: made on the phone, then corrected, styled, placed and saved as a subtitle file.
class CaptionPanel extends StatefulWidget {
  final EditorController controller;
  final ValueChanged<String> onMessage;
  final VoidCallback onTranslate;

  /// Which part is open at first (lines, style, position, file) and the line that is meant.
  final int start;
  final String? line;
  const CaptionPanel({super.key, required this.controller, required this.onMessage, required this.onTranslate, this.start = 0, this.line});
  @override
  State<CaptionPanel> createState() => _CaptionPanelState();
}

class _CaptionPanelState extends State<CaptionPanel> with TickerProviderStateMixin {
  EditorController get c => widget.controller;
  String _language = 'auto', _from = 'videos';
  int _letters = 24;
  bool _making = false, _again = false;
  double _done = 0;
  String? _note;
  late final _tabs = TabController(length: 4, vsync: this, initialIndex: widget.start);
  final _style = Object();

  // The part of Style that is open, whether every line changes, and the clock of the moving previews.
  int _part = 0, _kind = 0;
  bool _every = true;
  late final _clock = AnimationController(vsync: this, duration: const Duration(milliseconds: 2000));
  final _frame = ValueNotifier<int>(0);
  String? _drawn; // the folder of the previews, once they are made

  @override
  void initState() {
    super.initState();
    if (widget.line != null) _every = false;
    _clock
      ..addListener(() => _frame.value = (_clock.value * _frames).floor() % _frames)
      ..repeat();
    unawaited(_draw());
    if (widget.start == 0 && widget.line != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final k = c.clip(widget.line);
        if (mounted && k != null) _edit(k);
      });
    }
  }

  static const _frames = 12;

  Future<void> _draw() async {
    final folder = '${c.app.cache.path}/styles/captions-1';
    try {
      final paths = [for (final (i, _) in kCaptionLooks.indexed) '$folder/$i.jpg'];
      if (!paths.every((f) => File(f).existsSync())) {
        await Media.captionPreviews([for (final l in kCaptionLooks) if (!l.many) l.whole], 'This is my story', [for (final (i, l) in kCaptionLooks.indexed) if (!l.many) paths[i]], _frames, 200, 112);
        await Media.captionPreviews([for (final l in kCaptionLooks) if (l.many) l.whole], 'Words come one by one', [for (final (i, l) in kCaptionLooks.indexed) if (l.many) paths[i]], _frames, 200, 112);
      }
      if (mounted) setState(() => _drawn = folder);
    } catch (_) {
      // The names are enough to choose; the video above shows the look.
    }
  }

  String? _open;               // the line being corrected
  final _text = TextEditingController();
  final _focus = FocusNode();

  @override
  void dispose() {
    if (_making) unawaited(Media.stopCaptions());
    _tabs.dispose();
    _clock.dispose();
    _frame.dispose();
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _say(String? m) {
    if (m != null && mounted) toast(context, m, above: 340);
  }

  Future<void> _make() async {
    if (c.playing) c.pause();
    setState(() {
      _making = true;
      _done = 0;
      _note = null;
    });
    final old = c.captions.firstOrNull;
    final r = await c.hear(_from, _language, (v) {
      if (mounted && v - _done > .01) setState(() => _done = v);
    });
    if (!mounted) return;
    setState(() => _making = false);
    if (r.words == null || r.error != null) {
      setState(() => _note = r.error);
      return;
    }
    if (r.words!.isEmpty) {
      setState(() => _note = 'No speech was found. Choose the language yourself, or listen to another sound.');
      return;
    }
    // New captions keep the look and place of the ones they replace.
    final error = old == null
        ? c.addCaptions(r.words!, maxLetters: _letters)
        : c.addCaptions(r.words!, maxLetters: _letters, replace: true, style: {...old.style}..remove('wordsUs'), x: old.prop('x'), y: old.prop('y'));
    if (error != null) {
      setState(() => _note = error);
      return;
    }
    setState(() => _again = false);
    _tabs.index = 0;
    final first = c.captions.firstOrNull;
    if (first != null) c.seek(first.startUs + 100000);
    _say('${c.captions.length} lines${kSpeech[r.language] == null ? '' : ' in ${kSpeech[r.language]}'}. Tap a line to correct it.');
  }

  Future<void> _save(bool vtt) async {
    final name = 'Cutvex captions.${vtt ? 'vtt' : 'srt'}';
    final file = File('${c.app.cache.path}/$name')..writeAsStringSync(writeSubtitles(c.cues, vtt: vtt));
    try {
      if (await Media.saveDocument(name, vtt ? 'text/vtt' : 'application/x-subrip', file.path)) _say('Captions saved');
    } on PlatformException catch (e) {
      _say(e.message ?? 'The file could not be saved');
    }
  }

  void _edit(p.Clip k) {
    _keep();
    setState(() => _open = k.id);
    _text.text = k.text;
    _text.selection = TextSelection.collapsed(offset: k.text.length);
    if (c.playing) c.pause();
    c.seek(k.startUs + k.durationUs ~/ 2);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
  }

  /// Takes over what was typed in the open line.
  void _keep() {
    final k = c.clip(_open);
    if (k != null && _text.text.trim() != k.text) _say(c.rewriteCaption(k, _text.text));
  }

  void _close() {
    _keep();
    _focus.unfocus();
    setState(() => _open = null);
  }

  @override
  Widget build(BuildContext context) {
    final lines = c.captions;
    if (_making) return _progress();
    if (lines.isEmpty || _again) return _form(lines.isNotEmpty);
    return SheetFrame(
      tabs: TabBar(
          controller: _tabs,
          labelPadding: EdgeInsets.zero,
          tabs: const [Tab(text: 'Lines'), Tab(text: 'Style'), Tab(text: 'Position'), Tab(text: 'File')]),
      onDone: () {
        _keep();
        PanelHost.close(context);
      },
      child: TabBarView(controller: _tabs, physics: const NeverScrollableScrollPhysics(), children: [
        _lines(lines),
        _looks(lines.first),
        _position(lines.first),
        _files(),
      ]),
    );
  }

  Widget _progress() => SheetFrame(
        title: 'Generating captions',
        onDone: () => PanelHost.close(context),
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              SizedBox.square(
                dimension: 92,
                child: Stack(fit: StackFit.expand, children: [
                  CircularProgressIndicator(value: _done < .02 ? null : _done, strokeWidth: 8, strokeCap: StrokeCap.round, backgroundColor: Look.black.line),
                  Center(child: Text('${(_done * 100).round()}%', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700))),
                ]),
              ),
              const SizedBox(height: 12),
              Text('Your phone is writing down the words. Keep Cutvex open.', textAlign: TextAlign.center, style: TextStyle(color: Look.black.dim)),
              const SizedBox(height: 10),
              OutlinedButton(onPressed: () => unawaited(Media.stopCaptions()), child: const Text('Cancel')),
            ]),
          ),
        ),
      );

  Widget _form(bool again) => SheetFrame(
        title: 'Automatic captions',
        onDone: () => again ? setState(() => _again = false) : PanelHost.close(context),
        child: Column(children: [
          Expanded(child: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 16), children: [
          if (_note != null) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(_note!, style: const TextStyle(color: Color(0xFFFFB4A9)))),
          Row(children: [
            const SizedBox(width: 92, child: Text('Language')),
            Expanded(
              child: DropdownButton<String>(
                  value: _language,
                  isExpanded: true,
                  items: [for (final e in kSpeech.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
                  onChanged: (v) => setState(() => _language = v!)),
            ),
          ]),
          const Label('Listen to'),
          Choices(
              options: const {'videos': 'Videos', 'voices': 'Added sounds and voices', 'all': 'Everything you hear'},
              value: _from,
              onChanged: (v) => setState(() => _from = v)),
          const Label('Words in one line'),
          Choices(
              options: const {'14': 'Few', '24': 'Normal', '38': 'Many'}, value: '$_letters', onChanged: (v) => setState(() => _letters = int.parse(v))),
          const SizedBox(height: 8),
          Text(
              again
                  ? 'This replaces the captions you have, with your corrections. Undo brings them back.'
                  : 'Works on your phone, without internet, account or cost. A long video takes a while.',
              style: TextStyle(color: Look.black.dim, fontSize: 12.5)),
          ])),
          // Always in reach, whatever the height.
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                  onPressed: _make,
                  icon: const Icon(Icons.closed_caption_rounded),
                  label: Text(again ? 'Make the captions again' : 'Create captions')),
            ),
          ),
        ]),
      );

  Widget _lines(List<p.Clip> lines) => ValueListenableBuilder<int>(
        valueListenable: c.playhead,
        builder: (context, us, _) => ListView.builder(
          padding: const EdgeInsets.fromLTRB(8, 2, 8, 14),
          itemCount: lines.length,
          itemBuilder: (context, i) {
            final k = lines[i], now = us >= k.startUs && us < k.endUs;
            if (k.id == _open) return _editor(k);
            return InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () => _edit(k),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
                decoration: BoxDecoration(color: now ? Look.black.line : null, borderRadius: BorderRadius.circular(10)),
                child: Row(children: [
                  SizedBox(width: 58, child: Text(p.clock(k.startUs, tenths: true), style: TextStyle(fontSize: 12, color: now ? kBlue : Look.black.dim))),
                  Expanded(child: Text(k.text)),
                  Icon(Icons.edit_rounded, size: 16, color: Look.black.dim, semanticLabel: 'Correct'),
                ]),
              ),
            );
          },
        ),
      );

  Widget _editor(p.Clip k) => Container(
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.fromLTRB(8, 6, 8, 2),
        decoration: BoxDecoration(color: Look.black.line, borderRadius: BorderRadius.circular(12)),
        child: Column(children: [
          TextField(
            controller: _text,
            focusNode: _focus,
            minLines: 1,
            maxLines: 3,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _close(),
            decoration: const InputDecoration(isDense: true, border: InputBorder.none, hintText: 'What is said here'),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: [
              TextButton(onPressed: _close, child: const Text('Done typing')),
              TextButton(
                  onPressed: () {
                    final at = _text.selection.baseOffset, before = at < 0 ? '' : _text.text.substring(0, at).trim();
                    _keep();
                    final now = c.clip(k.id);
                    if (now == null) return;
                    final n = before.isEmpty ? 0 : before.split(RegExp(r'\s+')).length;
                    _say(c.splitCaption(now, n));
                    _focus.unfocus();
                    setState(() => _open = null);
                  },
                  child: const Text('Split here')),
              TextButton(
                  onPressed: () {
                    _keep();
                    final now = c.clip(k.id);
                    if (now != null) _say(c.joinCaption(now));
                    _focus.unfocus();
                    setState(() => _open = null);
                  },
                  child: const Text('Join with next')),
              TextButton(
                  onPressed: () {
                    _focus.unfocus();
                    setState(() => _open = null);
                    _say(c.edit('deleteClip', {'clipId': k.id}));
                  },
                  child: const Text('Delete line')),
            ]),
          ),
        ]),
      );

  /// The line that is meant when not every line is changed.
  p.Clip? get _one {
    final all = c.captions, us = c.playhead.value;
    return c.clip(widget.line) ?? all.where((k) => us >= k.startUs && us < k.endUs).firstOrNull ?? all.firstOrNull;
  }

  void _all(Map<String, Object?> style) {
    final one = _one;
    _say(_every || one == null ? c.styleCaptions(style, join: _style) : c.edit('setClipProperties', {'clipId': one.id, 'style': style}, _style));
  }

  /// A finished look. Those that stack need longer pieces of speech, the others short ones.
  void _wear(Map<String, Object?> style, {required bool many}) {
    final all = c.captions;
    final stacked = all.any((k) => k.style['wordMode'] == 'stack');
    if (_every && many != stacked) {
      final at = c.playhead.value;
      _say(c.regroupCaptions(many ? 58 : _letters, style));
      c.seek(at);
    } else {
      _all(style);
    }
    if (!c.playing) c.togglePlay();
  }

  Widget _looks(p.Clip first) {
    final now = _every ? first : _one ?? first, s = now.style;
    double n(String k, double d) => (s[k] as num?)?.toDouble() ?? d;
    final mode = s['wordMode'] as String? ?? 'colour';
    const pad = EdgeInsets.fromLTRB(16, 4, 16, 16);
    final box = s['box'] as String? ?? '', boxMode = box.isEmpty ? 'none' : s['boxMode'] as String? ?? 'block';
    return Column(children: [
      SizedBox(
        height: 40,
        child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 10), children: [
          for (final (i, name) in const ['Presets', 'Font', 'Colours', 'Animation', 'Text effects', 'Background'].indexed)
            TextButton(
                onPressed: () => setState(() => _part = i),
                child: Text(name, style: TextStyle(fontSize: 13, color: _part == i ? Colors.white : Look.black.dim, fontWeight: _part == i ? FontWeight.w700 : FontWeight.w500))),
        ]),
      ),
      SizedBox(
        height: 38,
        child: Row(children: [
          const SizedBox(width: 12),
          // Large system letters are made smaller here.
          Expanded(child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: FilterChip(
              visualDensity: VisualDensity.compact, label: const Text('Apply to all'), selected: _every, onSelected: (v) {
                setState(() => _every = v);
                if (v) _all({...s}..remove('wordsUs'));
              }))),
          const SizedBox(width: 8),
          Expanded(child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerRight, child: TextButton.icon(
              onPressed: () {
                c.app.keepIn('captionStyles', {...s}..removeWhere((k, _) => k == 'wordsUs' || k == 'caption'), on: true);
                setState(() {
                  _part = 0;
                  _kind = 3;
                });
                _say('Saved under Presets, My styles');
              },
              icon: const Icon(Icons.bookmark_add_outlined, size: 18),
              label: const Text('Save my style')))),
          const SizedBox(width: 6),
        ]),
      ),
      Expanded(
        child: switch (_part) {
          0 => _presets(),
          1 => ListView(children: [
              for (final g in kFontGroups.entries) ...[
                Padding(padding: const EdgeInsets.only(left: 16), child: Label(g.key)),
                FontList(value: s['font'] as String? ?? '', only: {for (final e in g.value.entries) 'asset:${e.key}': e.value}, added: const {}, onChanged: (v) => _all(useFont(v)), physics: const NeverScrollableScrollPhysics()),
              ],
              const Padding(padding: EdgeInsets.only(left: 16), child: Label('On your phone')),
              FontList(value: s['font'] as String? ?? '', only: {...kPhoneFonts, ...c.app.fonts}, added: const {}, onChanged: (v) => _all(useFont(v)), physics: const NeverScrollableScrollPhysics()),
            ]),
          2 => ListView(padding: pad, children: [
              const Label('Text'),
              Colors2(value: s['color'] as String? ?? '#FFFFFF', onChanged: (v) => _all({'color': v})),
              const Label('Second colour'),
              Colors2(value: s['color2'] as String? ?? '', none: true, onChanged: (v) => _all({'color2': v})),
              const Label('Spoken word'),
              Choices(
                  options: const {'colour': 'Colour', 'box': 'Box', 'grow': 'Grow', 'only': 'One word', 'stack': 'Stack up', 'off': 'Off'},
                  value: mode,
                  onChanged: (v) => v == 'stack' || mode == 'stack' ? _wear({'wordMode': v, 'wide': v == 'stack' ? .66 : .92}, many: v == 'stack') : _all({'wordMode': v})),
              if (mode != 'off') Colors2(value: s['wordColor'] as String? ?? '#FFD60A', onChanged: (v) => _all({'wordColor': v})),
              Setting('Size', n('size', .075), .03, .25, (v) => _all({'size': v}), percent: true),
              Setting('Width', n('wide', .92), .3, .92, (v) => _all({'wide': v}), percent: true),
              Setting('Outline', n('stroke', 0), 0, .2, (v) => _all({'stroke': v}), percent: true),
              Colors2(value: s['strokeColor'] as String? ?? '#000000', onChanged: (v) => _all({'strokeColor': v})),
              FilterChip(label: const Text('CAPITALS'), selected: s['caps'] == true, onSelected: (v) => _all({'caps': v})),
            ]),
          3 => ListView(padding: pad, children: [
              const Label('Each word'),
              Choices(options: kWordIn, value: s['wordIn'] as String? ?? 'none', onChanged: (v) {
                _all({'wordIn': v});
                if (!c.playing) c.togglePlay();
              }),
              Text('Words come in like this when they stack up, when one word is shown at a time, and when they are spoken.', style: TextStyle(fontSize: 12, color: Look.black.dim)),
              const Label('The whole caption'),
              Choices(
                  options: const {'none': 'None', 'fade': 'Fade', 'pop': 'Pop', 'slideUp': 'Slide up', 'slideLeft': 'Slide in', 'zoom': 'Zoom', 'spin': 'Spin'},
                  value: s['in'] as String? ?? 'none',
                  onChanged: (v) => _all({'in': v})),
              const Label('All the time'),
              Choices(
                  options: const {'none': 'None', 'pulse': 'Pulse', 'wiggle': 'Wiggle', 'float': 'Float', 'bounce': 'Bounce', 'shake': 'Shake'},
                  value: s['loop'] as String? ?? 'none',
                  onChanged: (v) => _all({'loop': v})),
            ]),
          4 => ListView(padding: pad, children: [
              const Label('Text effect'),
              Choices(options: kTextFx, value: s['fx'] as String? ?? 'none', onChanged: (v) => _all({'fx': v})),
              if (const {'neon', 'glow', 'halo'}.contains(s['fx'])) ...[
                const Label('Colour of the light'),
                Colors2(value: s['glowColor'] as String? ?? '', onChanged: (v) => _all({'glowColor': v})),
              ],
              Setting('Shadow', n('shadow', 0), 0, .5, (v) => _all({'shadow': v}), percent: true),
              Colors2(value: s['shadowColor'] as String? ?? '#000000', onChanged: (v) => _all({'shadowColor': v})),
            ]),
          _ => ListView(padding: pad, children: [
              const Label('Shape'),
              Choices(
                  options: kBoxModes,
                  value: boxMode,
                  onChanged: (v) => _all(v == 'none' ? {'box': ''} : {'boxMode': v, 'box': box.isNotEmpty ? box : v == 'outline' || v == 'reverse' ? '#FFFFFF' : v == 'underline' ? '#FFD60A' : '#CC101418'})),
              const Label('Colour'),
              Colors2(value: box, none: true, onChanged: (v) => _all({'box': v})),
              Setting('Rounded corners', n('radius', .2), 0, 1, (v) => _all({'radius': v}), percent: true),
              Text('Reverse cuts the letters out of the box, so that your video shows through them.', style: TextStyle(fontSize: 12, color: Look.black.dim)),
            ]),
        },
      ),
    ]);
  }

  Widget _presets() {
    final mine = (c.app.kept['captionStyles'] ?? const []).cast<Map<dynamic, dynamic>>();
    final shown = [for (final (i, l) in kCaptionLooks.indexed) if (_kind == 0 || _kind == 1 && !l.many || _kind == 2 && l.many) (i, l)];
    return Column(children: [
      SizedBox(
        height: 36,
        child: Row(children: [
          const SizedBox(width: 10),
          for (final (i, name) in const ['All', 'One line', 'Multi-line', 'My styles'].indexed)
            Expanded(
              child: InkWell(
                onTap: () => setState(() => _kind = i),
                child: Center(child: Text(name, maxLines: 1, softWrap: false, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: _kind == i ? kBlue : Look.black.dim))),
              ),
            ),
        ]),
      ),
      Expanded(
        child: _kind == 3
            ? mine.isEmpty
                ? const Center(child: Text('Make a look you like, then tap Save my style.'))
                : ListView(padding: const EdgeInsets.fromLTRB(12, 0, 12, 12), children: [
                    for (final (i, m) in mine.indexed)
                      ListTile(
                        title: Text('My style ${mine.length - i}', style: fontStyle(m['font'] as String? ?? '', bold: false).copyWith(color: colorOf(m['color'] as String? ?? '#FFFFFF'), fontSize: 18)),
                        onTap: () => _wear({...kCaptionPlain, ...m.cast<String, Object?>()}, many: m['wordMode'] == 'stack'),
                        trailing: IconButton(
                            onPressed: () {
                              c.app.keepIn('captionStyles', m, on: false);
                              setState(() {});
                            },
                            icon: const Icon(Icons.delete_outline_rounded, semanticLabel: 'Delete this style')),
                      ),
                  ])
            : GridView.builder(
                key: PageStorageKey('captions $_kind'),
                padding: const EdgeInsets.fromLTRB(12, 2, 12, 12),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 3, childAspectRatio: 1.32, mainAxisSpacing: 6, crossAxisSpacing: 8),
                itemCount: shown.length,
                itemBuilder: (_, i) => _look(shown[i].$1, shown[i].$2),
              ),
      ),
    ]);
  }

  Widget _look(int i, CaptionLook l) => Semantics(
        key: ValueKey('caption ${l.name}'),
        button: true,
        label: l.name,
        excludeSemantics: true,
        onTap: () => _wear(l.whole, many: l.many),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _wear(l.whole, many: l.many),
          child: Column(children: [
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(9),
                child: ColoredBox(
                  color: const Color(0xFF5A6480),
                  child: SizedBox.expand(
                    child: _drawn == null
                        ? Center(
                            child: Text(l.whole['caps'] == true ? 'WORDS' : 'Words',
                                style: fontStyle(l.whole['font']! as String, bold: false).copyWith(color: colorOf(l.whole['color']! as String), fontSize: 17)))
                        : MovingPicture('$_drawn/$i.jpg', _frames, _frame),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 3),
            Text(l.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, color: Look.black.dim)),
          ]),
        ),
      );

  Widget _position(p.Clip first) {
    void put(Map<String, double> v) => _say(c.styleCaptions(const {}, place: v, join: _style));
    final y = first.prop('y');
    return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 16), children: [
      Choices(
          options: const {'-0.36': 'Top', '0.0': 'Centre', '0.3': 'Bottom'},
          value: '${(y * 100).round() / 100}',
          onChanged: (v) => put({'x': 0, 'y': double.parse(v)})),
      Setting('Up - down', y.clamp(-.48, .48), -.48, .48, (v) => put({'y': v}), percent: true),
      Setting('Left - right', first.prop('x').clamp(-.5, .5), -.5, .5, (v) => put({'x': v}), percent: true),
      Setting('Turn', first.prop('rotation').clamp(-45, 45), -45, 45, (v) => put({'rotation': v}), unit: '°'),
      Text('This moves every line. To move one line only, close this panel, tap the line in the timeline and drag it on the video.',
          style: TextStyle(color: Look.black.dim, fontSize: 12.5)),
    ]);
  }

  Widget _files() => ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 16), children: [
        for (final (name, about, icon, job) in [
          ('Save as .srt', 'For YouTube, Facebook and other editors', Icons.save_alt_rounded, () => unawaited(_save(false))),
          ('Save as .vtt', 'For websites', Icons.save_alt_rounded, () => unawaited(_save(true))),
          (
            'Translate',
            'On your phone; each language is downloaded once',
            Icons.translate_rounded,
            () {
              PanelHost.close(context);
              widget.onTranslate();
            }
          ),
          ('Make the captions again', 'With another language or line length', Icons.refresh_rounded, () => setState(() => _again = true)),
          (
            'Delete all captions',
            'Undo brings them back',
            Icons.delete_outline_rounded,
            () async {
              if (!await confirm(context, 'Delete all captions?', '${c.captions.length} lines will be removed. Undo brings them back.', 'Delete all')) return;
              _say(c.edit('batch', {
                'commands': [for (final k in c.captions) {'command': 'deleteClip', 'params': {'clipId': k.id}}]
              }));
            }
          ),
        ])
          ListTile(dense: true, contentPadding: EdgeInsets.zero, leading: Icon(icon, color: kBlue), title: Text(name), subtitle: Text(about), onTap: job),
      ]);
}
