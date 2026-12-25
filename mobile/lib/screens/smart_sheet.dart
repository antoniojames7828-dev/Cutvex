import 'package:flutter/material.dart';

import '../core/editor_controller.dart';
import '../core/look.dart';
import '../core/media.dart';
import '../core/smart.dart';
import '../core/project.dart' show clock;
import 'look_sheet.dart';
import 'parts.dart';

/// Recognition tools for one clip. They run on the phone and need no account.
class SmartSheet extends StatefulWidget {
  final EditorController controller;
  final String clipId;
  const SmartSheet({super.key, required this.controller, required this.clipId});
  @override
  State<SmartSheet> createState() => _SmartSheetState();
}

class _SmartSheetState extends State<SmartSheet> with ClipEditing {
  @override
  EditorController get c => widget.controller;
  @override
  String get clipId => widget.clipId;
  String? _busy, _listening;

  Future<String?> _takes() async {
    final r = await c.badTakes((v) {
      if (mounted) setState(() => _listening = 'Listening, ${(v * 100).round()}%');
    });
    if (!mounted) return null;
    setState(() => _listening = null);
    if (r.error != null) return r.error;
    if (r.takes.isEmpty) return 'No bad takes were found';
    final keep = {...r.takes};
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, set) => AlertDialog(
          title: const Text('Cut these out?'),
          content: SizedBox(
            width: 340,
            child: ListView(shrinkWrap: true, children: [
              for (final t in r.takes)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: keep.contains(t),
                  title: Text(t.text, maxLines: 2, overflow: TextOverflow.ellipsis),
                  subtitle: Text('${t.why}, at ${clock((t.start * 1e6).round(), tenths: true)}'),
                  onChanged: (v) => set(() => v! ? keep.add(t) : keep.remove(t)),
                ),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
            FilledButton(onPressed: keep.isEmpty ? null : () => Navigator.pop(context, true), child: const Text('Cut out')),
          ],
        ),
      ),
    );
    return yes == true ? c.cutOut([for (final t in r.takes) if (keep.contains(t)) t]) : null;
  }

  Future<void> _work(String name, Future<String?> Function() job, [String? done]) async {
    if (_busy != null) return;
    setState(() => _busy = name);
    final error = await job();
    if (!mounted) return;
    setState(() => _busy = null);
    if (error != null || done != null) toast(context, error ?? done!, above: 340);
  }

  Widget _button(String name, String about, IconData icon, Future<String?> Function() job, {String? done, bool on = false, VoidCallback? off}) =>
      ListTile(
        contentPadding: EdgeInsets.zero,
        leading: _busy == name
            ? const SizedBox.square(dimension: 24, child: CircularProgressIndicator(strokeWidth: 2.5))
            : Icon(icon, color: kBlue),
        title: Text(name),
        subtitle: Text(about),
        trailing: on ? TextButton(onPressed: off, child: const Text('Remove')) : null,
        onTap: _busy != null || on ? null : () => _work(name, job, done),
      );

  @override
  Widget build(BuildContext context) {
    final k = clip;
    if (k == null) return const SizedBox(height: 40);
    final l = k.look;
    final picture = k.isVideo || k.isImage;
    double n(String a, String b, double d) => ((l[a] as Map?)?[b] as num?)?.toDouble() ?? d;
    const pad = EdgeInsets.fromLTRB(16, 4, 16, 16);
    final people = ListView(padding: pad, children: [
      _button('Hide faces with mosaic', 'Follows every face', Icons.grid_on_rounded, () => c.withFaces(k, {'privacy': 'mosaic', 'retouch': null}),
          on: l['privacy'] == 'mosaic', off: () => look({'privacy': null})),
      _button('Hide faces with blur', 'Follows every face', Icons.blur_on_rounded, () => c.withFaces(k, {'privacy': 'blur', 'retouch': null}),
          on: l['privacy'] == 'blur', off: () => look({'privacy': null})),
      _button('Smooth skin', 'Only skin inside faces', Icons.face_retouching_natural_rounded,
          () => c.withFaces(k, {'retouch': {'smooth': .6, 'brighten': .15}, 'privacy': null}),
          on: l['retouch'] != null, off: () => look({'retouch': null})),
      if (l['retouch'] != null) ...[
        Setting('Smoothness', n('retouch', 'smooth', 0), 0, 1, (v) => look({'retouch': {'smooth': v}}), percent: true),
        Setting('Brightness', n('retouch', 'brighten', 0), 0, 1, (v) => look({'retouch': {'brighten': v}}), percent: true),
      ],
      _button('Shape the body', 'For one person, with shoulders and hips in the picture', Icons.accessibility_new_rounded, () => c.findBody(k),
          on: l['body'] != null, off: () => look({'body': null})),
      if (l['body'] != null) ...[
        Setting('Waist', n('body', 'waist', 0), 0, 1, (v) => look({'body': {'waist': v}}), percent: true),
        Setting('Slim', n('body', 'slim', 0), 0, 1, (v) => look({'body': {'slim': v}}), percent: true),
        Setting('Longer legs', n('body', 'legs', 0), 0, 1, (v) => look({'body': {'legs': v}}), percent: true),
        Setting('Shoulders', n('body', 'wide', 0), -1, 1, (v) => look({'body': {'wide': v}}), percent: true),
        Text('Straight lines close to the body bend a little. Legs change only when the feet are in the picture.', style: TextStyle(fontSize: 12, color: Look.black.dim)),
      ],
    ]);
    final video = ListView(padding: pad, children: [
      if (k.isVideo && !k.frozen) ...[
        _button('Steady the camera', 'Zooms in slightly to hide the edges', Icons.videocam_rounded, () => c.stabilise(k),
            on: l['steady'] != null, off: () => look({'steady': null})),
        _button('Remove flicker', 'For lamps that pulse and time-lapses', Icons.flare_rounded, () => c.removeFlicker(k),
            on: l['flicker'] != null, off: () => look({'flicker': null})),
        SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Smooth slow motion'),
            subtitle: const Text('Draws the missing frames. You see it when paused and in the export; playback leaves it out to stay smooth'),
            value: l['smoothSlow'] == true,
            onChanged: (v) => look({'smoothSlow': v ? true : null})),
        Setting('Motion blur', (l['motionBlur'] as num?)?.toDouble() ?? 0, 0, 1, (v) => look({'motionBlur': v < .03 ? null : v}), percent: true),
        _button('Fit to canvas', 'Fills ${c.project.ratio} and follows the face', Icons.center_focus_strong_rounded, () => c.reframe(k)),
      ],
      if (!k.onMain) _button('Follow what is under it', 'Pins this layer to a moving thing, from the playhead on', Icons.my_location_rounded, () => c.follow(k), done: 'It now follows'),
      if (picture) ...[
        if (k.source != c.project.clips.first.source)
          _button('Match colours to the first clip', 'Light, contrast and warmth', Icons.palette_rounded, () => c.matchTo(k, c.project.clips.first)),
        SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Sharp enlarging'),
            subtitle: const Text('For small or old videos and photos. You see it when paused and in the export'),
            value: l['enlarge'] != null,
            onChanged: (v) => look({'enlarge': v ? .5 : null})),
        if (l['enlarge'] != null) Setting('Detail', (l['enlarge'] as num).toDouble(), .05, 1, (v) => look({'enlarge': v}), percent: true),
        Setting('Less noise', (l['denoise'] as num?)?.toDouble() ?? 0, 0, 1, (v) => look({'denoise': v < .03 ? null : v}), percent: true),
        Setting('Lamp', n('light', 'strength', 0), 0, 1.5, (v) => look({'light': v < .03 ? null : {'strength': v}}), percent: true),
        if (l['light'] != null) ...[
          Setting('Lamp left - right', n('light', 'x', .3), 0, 1, (v) => look({'light': {'x': v}}), percent: true),
          Setting('Lamp up - down', n('light', 'y', .2), 0, 1, (v) => look({'light': {'y': v}}), percent: true),
          Setting('Lamp size', n('light', 'size', .5), .1, 1.5, (v) => look({'light': {'size': v}}), percent: true),
          Colors2(value: (l['light'] as Map)['color'] as String? ?? '#FFFFFF', onChanged: (v) => look({'light': {'color': v}})),
        ],
      ],
    ]);
    final file = k.sound['file'] as String? ?? '';
    final sound = ListView(padding: pad, children: [
      if (k.onMain && k.isVideo) _button('Cut out silence', 'Removes the quiet pauses', Icons.content_cut_rounded, () => c.removeSilence(k)),
      if (k.onMain && k.isVideo) _button('Find bad takes', _listening ?? 'Sentences you started again, and "um"', Icons.record_voice_over_rounded, _takes),
      for (final (mode, name, about, icon) in const [
        ('noise', 'Remove background noise', 'For speech in a noisy place', Icons.noise_aware_rounded),
        ('vocals', 'Keep only the voice', 'Works on stereo songs with the singer in the middle', Icons.mic_external_on_rounded),
        ('music', 'Keep only the music', 'Takes the middle voice out of a stereo song', Icons.library_music_rounded),
      ])
        _button(name, about, icon, () => c.cleanSound(k, mode), on: file.contains('/$mode'), off: () => _work('', () => c.cleanSound(k, ''))),
    ]);
    return DefaultTabController(
      length: (picture ? 1 : 0) + 1 + (k.hasAudio ? 1 : 0),
      child: SheetFrame(
        tabs: TabBar(tabs: [if (picture) const Tab(text: 'People'), const Tab(text: 'Picture'), if (k.hasAudio) const Tab(text: 'Sound')]),
        child: TabBarView(children: [if (picture) people, video, if (k.hasAudio) sound]),
      ),
    );
  }
}

/// Typed text becomes speech with the phone's own voice.
class SpeechTab extends StatefulWidget {
  final EditorController controller;
  const SpeechTab({super.key, required this.controller});
  @override
  State<SpeechTab> createState() => _SpeechTabState();
}

const kLanguages = {
  'en': 'English', 'de': 'Deutsch', 'es': 'Español', 'fr': 'Français', 'it': 'Italiano', 'pt': 'Português', 'nl': 'Nederlands',
  'pl': 'Polski', 'tr': 'Türkçe', 'ru': 'Русский', 'ar': 'العربية', 'hi': 'हिन्दी', 'zh': '中文', 'ja': '日本語', 'ko': '한국어',
};

class _SpeechTabState extends State<SpeechTab> {
  final _text = TextEditingController();
  String _language = 'en';
  double _rate = 1, _pitch = 1;
  bool _captions = true, _busy = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _go() async {
    if (_text.text.trim().isEmpty) return;
    setState(() => _busy = true);
    final error = await widget.controller.speak(_text.text.trim(), _language, _rate, _pitch, captions: _captions);
    if (!mounted) return;
    setState(() => _busy = false);
    if (error != null) {
      toast(context, error, above: 340);
    } else {
      PanelHost.close(context);
    }
  }

  @override
  Widget build(BuildContext context) => ListView(padding: const EdgeInsets.fromLTRB(16, 10, 16, 16), children: [
        TextField(
            controller: _text,
            minLines: 2,
            maxLines: 5,
            maxLength: 3900,
            decoration: const InputDecoration(border: OutlineInputBorder(), labelText: 'What should the voice say?')),
        DropdownButton<String>(
            value: _language,
            isExpanded: true,
            items: [for (final e in kLanguages.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
            onChanged: (v) => setState(() => _language = v!)),
        Setting('Speed', _rate, .5, 2, (v) => setState(() => _rate = v), unit: 'x'),
        Setting('Pitch', _pitch, .5, 2, (v) => setState(() => _pitch = v), unit: 'x'),
        SwitchListTile(
            contentPadding: EdgeInsets.zero, title: const Text('Add captions too'), value: _captions, onChanged: (v) => setState(() => _captions = v)),
        FilledButton(onPressed: _busy ? null : _go, child: Text(_busy ? 'Creating the voice...' : 'Add voiceover')),
      ]);
}

class TranslateSheet extends StatefulWidget {
  final EditorController controller;
  const TranslateSheet({super.key, required this.controller});
  @override
  State<TranslateSheet> createState() => _TranslateSheetState();
}

class _TranslateSheetState extends State<TranslateSheet> {
  String _from = 'en', _to = 'de';
  bool _both = true, _busy = false;

  @override
  Widget build(BuildContext context) => SheetFrame(
        title: 'Translate all text',
        child: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 16), children: [
          for (final (name, value, set) in [
            ('From', _from, (String v) => _from = v),
            ('To', _to, (String v) => _to = v),
          ])
            Row(children: [
              SizedBox(width: 60, child: Text(name)),
              Expanded(
                child: DropdownButton<String>(
                    value: value,
                    isExpanded: true,
                    items: [for (final e in kLanguages.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
                    onChanged: (v) => setState(() => set(v!))),
              ),
            ]),
          SwitchListTile(
              contentPadding: EdgeInsets.zero, title: const Text('Show both languages'), value: _both, onChanged: (v) => setState(() => _both = v)),
          Text('Translation runs on your phone. Each language is downloaded once, about 30 MB.', style: TextStyle(color: Look.black.dim)),
          const SizedBox(height: 10),
          FilledButton(
              onPressed: _busy || _from == _to
                  ? null
                  : () async {
                      setState(() => _busy = true);
                      final error = await widget.controller.translateTexts(_from, _to, both: _both);
                      if (!context.mounted) return;
                      setState(() => _busy = false);
                      if (error != null) {
                        toast(context, error, above: 340);
                      } else {
                        PanelHost.close(context);
                      }
                    },
              child: Text(_busy ? 'Translating...' : 'Translate')),
        ]),
      );
}
