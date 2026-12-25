import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/editor_controller.dart';
import '../core/fonts.dart';
import '../core/look.dart';
import '../core/media.dart';
import '../core/project.dart' as p;
import '../core/smart.dart';
import '../core/subtitles.dart';
import 'parts.dart';
import 'text_sheet.dart' show FontList;

/// Languages the speech model knows well enough.
const kSpeech = {
  'auto': 'Find it out', 'en': 'English', 'it': 'Italian', 'es': 'Spanish', 'fr': 'French', 'de': 'German', 'pt': 'Portuguese', 'nl': 'Dutch',
  'pl': 'Polish', 'ro': 'Romanian', 'tr': 'Turkish', 'ru': 'Russian', 'uk': 'Ukrainian', 'ar': 'Arabic', 'hi': 'Hindi', 'id': 'Indonesian',
  'vi': 'Vietnamese', 'cs': 'Czech', 'sv': 'Swedish', 'el': 'Greek', 'hu': 'Hungarian', 'da': 'Danish', 'no': 'Norwegian', 'fi': 'Finnish',
  'bg': 'Bulgarian', 'hr': 'Croatian', 'sk': 'Slovak', 'ca': 'Catalan',
};

/// Finished caption looks. Each one sets everything, so nothing of the look before stays behind.
const _plain = <String, Object?>{
  'font': 'asset:Poppins', 'bold': false, 'italic': false, 'caps': false, 'size': .075, 'color': '#FFFFFF', 'color2': '', 'stroke': 0.0,
  'strokeColor': '#000000', 'shadow': 0.0, 'shadowColor': '#000000', 'box': '', 'radius': .2, 'spacing': 0.0, 'wordMode': 'colour', 'wordColor': '#FFD60A',
};
const kCaptionLooks = <(String, Map<String, Object?>)>[
  ('Classic', {'stroke': .08}),
  ('Word box', {'wordMode': 'box', 'wordColor': '#8B5CFF', 'shadow': .1, 'font': 'asset:ArchivoBlack', 'size': .07}),
  ('Big pop', {'wordMode': 'grow', 'wordColor': '#FFD60A', 'stroke': .1, 'font': 'asset:TitanOne', 'size': .085}),
  ('One word', {'wordMode': 'only', 'stroke': .09, 'font': 'asset:Anton', 'caps': true, 'size': .15}),
  ('Headline', {'font': 'asset:Anton', 'caps': true, 'size': .1, 'stroke': .06, 'wordColor': '#34C759'}),
  ('Neon', {'color': '#7DF9FF', 'shadow': .35, 'shadowColor': '#00A2FF', 'wordColor': '#FF4D8D', 'font': 'asset:Righteous'}),
  ('Dark bar', {'box': '#CC101418', 'radius': .25, 'size': .06}),
  ('Paper', {'color': '#1A1A1A', 'box': '#FFFFFF', 'radius': .15, 'size': .06, 'wordColor': '#E02424'}),
  ('Comic', {'font': 'asset:Bangers', 'size': .1, 'stroke': .08, 'color': '#FFE29A', 'wordColor': '#FF5F6D'}),
  ('Calm', {'wordMode': 'off', 'shadow': .12, 'size': .06}),
];

/// Automatic captions: made on the phone, then corrected, styled, placed and saved as a subtitle file.
class CaptionPanel extends StatefulWidget {
  final EditorController controller;
  final ValueChanged<String> onMessage;
  final VoidCallback onTranslate;
  const CaptionPanel({super.key, required this.controller, required this.onMessage, required this.onTranslate});
  @override
  State<CaptionPanel> createState() => _CaptionPanelState();
}

class _CaptionPanelState extends State<CaptionPanel> with SingleTickerProviderStateMixin {
  EditorController get c => widget.controller;
  String _language = 'auto', _from = 'videos';
  int _letters = 24;
  bool _making = false, _again = false;
  double _done = 0;
  String? _note;
  late final _tabs = TabController(length: 4, vsync: this);
  final _style = Object();

  String? _open;               // the line being corrected
  final _text = TextEditingController();
  final _focus = FocusNode();

  @override
  void dispose() {
    if (_making) unawaited(Media.stopCaptions());
    _tabs.dispose();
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
        title: 'Listening...',
        onDone: () => PanelHost.close(context),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 16),
          child: Column(children: [
            LinearProgressIndicator(value: _done < .02 ? null : _done, minHeight: 6, borderRadius: BorderRadius.circular(3)),
            const SizedBox(height: 12),
            Text('${(_done * 100).round()}%', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            Text('Your phone is writing down the words. Keep Cutvex open.', textAlign: TextAlign.center, style: TextStyle(color: Look.black.dim)),
            const SizedBox(height: 12),
            OutlinedButton(onPressed: () => unawaited(Media.stopCaptions()), child: const Text('Cancel')),
          ]),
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

  void _all(Map<String, Object?> style) => _say(c.styleCaptions(style, join: _style));

  Widget _looks(p.Clip first) {
    final s = first.style;
    double n(String k, double d) => (s[k] as num?)?.toDouble() ?? d;
    final mode = s['wordMode'] as String? ?? 'colour';
    return ListView(padding: const EdgeInsets.fromLTRB(0, 6, 0, 16), children: [
      SizedBox(
        height: 74,
        child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 14), children: [
          for (final (name, look) in kCaptionLooks) _look(name, {..._plain, ...look}),
        ]),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Label('Spoken word'),
          Choices(
              options: const {'colour': 'Colour', 'box': 'Box', 'grow': 'Grow', 'only': 'One word', 'off': 'Off'},
              value: mode,
              onChanged: (v) => _all({'wordMode': v})),
          if (mode != 'off') Colors2(value: s['wordColor'] as String? ?? '#FFD60A', onChanged: (v) => _all({'wordColor': v})),
          Setting('Size', n('size', .075), .03, .25, (v) => _all({'size': v}), percent: true),
          const Label('Text colour'),
          Colors2(value: s['color'] as String? ?? '#FFFFFF', onChanged: (v) => _all({'color': v})),
          Setting('Outline', n('stroke', 0), 0, .2, (v) => _all({'stroke': v}), percent: true),
          Colors2(value: s['strokeColor'] as String? ?? '#000000', onChanged: (v) => _all({'strokeColor': v})),
          const Label('Background'),
          Colors2(value: s['box'] as String? ?? '', none: true, onChanged: (v) => _all({'box': v})),
          FilterChip(label: const Text('CAPITALS'), selected: s['caps'] == true, onSelected: (v) => _all({'caps': v})),
          const Label('Font'),
        ]),
      ),
      FontList(
          value: s['font'] as String? ?? '', added: c.app.fonts, onChanged: (v) => _all(useFont(v)), physics: const NeverScrollableScrollPhysics()),
    ]);
  }

  Widget _look(String name, Map<String, Object?> s) {
    final box = s['box']! as String, mode = s['wordMode'], word = colorOf(s['wordColor']! as String), color = colorOf(s['color']! as String);
    final style = fontStyle(s['font']! as String, bold: false).copyWith(
        fontSize: 17,
        shadows: [if ((s['stroke']! as num) > 0 || (s['shadow']! as num) > 0) Shadow(blurRadius: 3, color: colorOf(s['shadowColor']! as String))]);
    return Semantics(
      button: true,
      label: name,
      excludeSemantics: true,
      onTap: () => _all(s),
      child: GestureDetector(
        onTap: () => _all(s),
        child: Container(
          width: 104,
          margin: const EdgeInsets.only(right: 8),
          child: Column(children: [
            Container(
              height: 50,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: const Color(0xFF3A4254), borderRadius: BorderRadius.circular(10)),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(color: box.isEmpty ? null : colorOf(box), borderRadius: BorderRadius.circular(5)),
                child: FittedBox(fit: BoxFit.scaleDown, child: Row(mainAxisSize: MainAxisSize.min, children: [
                  if (mode != 'only') Text('Say ', style: style.copyWith(color: color)),
                  Container(
                    padding: EdgeInsets.symmetric(horizontal: mode == 'box' ? 4 : 0),
                    decoration: BoxDecoration(color: mode == 'box' ? word : null, borderRadius: BorderRadius.circular(4)),
                    child: Text(s['caps'] == true ? 'IT' : 'it',
                        style: style.copyWith(
                            color: mode == 'box' ? Colors.white : mode == 'off' ? color : word, fontSize: mode == 'grow' ? 21 : mode == 'only' ? 24 : 17)),
                  ),
                ])),
              ),
            ),
            const SizedBox(height: 4),
            Text(name, maxLines: 1, style: TextStyle(fontSize: 11.5, color: Look.black.dim)),
          ]),
        ),
      ),
    );
  }

  Widget _position(p.Clip first) {
    void put(Map<String, double> v) => _say(c.styleCaptions(const {}, place: v, join: _style));
    final y = first.prop('y');
    return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 16), children: [
      Choices(
          options: const {'-0.36': 'Top', '0.0': 'Middle', '0.3': 'Bottom'},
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
            () => _say(c.edit('batch', {
                  'commands': [for (final k in c.captions) {'command': 'deleteClip', 'params': {'clipId': k.id}}]
                }))
          ),
        ])
          ListTile(dense: true, contentPadding: EdgeInsets.zero, leading: Icon(icon, color: kBlue), title: Text(name), subtitle: Text(about), onTap: job),
      ]);
}
