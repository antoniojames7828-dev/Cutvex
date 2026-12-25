import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/editor_controller.dart';
import '../core/engine.dart';
import '../core/look.dart';
import '../core/media.dart';
import '../core/server.dart';
import '../core/smart.dart';
import '../core/takes.dart';
import '../core/project.dart' show clock;
import 'look_sheet.dart';
import 'parts.dart';
import 'server_guide.dart';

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

/// The AI Agent and everything that needs a paid service behind the user's own server.
class AgentSheet extends StatefulWidget {
  final EditorController controller;
  const AgentSheet({super.key, required this.controller});
  @override
  State<AgentSheet> createState() => _AgentSheetState();
}

class _AgentSheetState extends State<AgentSheet> {
  EditorController get c => widget.controller;
  late final _address = TextEditingController(text: c.app.server);
  late final _password = TextEditingController(text: c.app.password);
  final _wish = TextEditingController(), _prompt = TextEditingController();
  Map<String, List<String>>? _status;
  String? _busy, _said;

  StudioServer get _server => StudioServer(c.app.server, c.app.password);

  @override
  void initState() {
    super.initState();
    if (_server.isSet) _check();
  }

  @override
  void dispose() {
    for (final t in [_address, _password, _wish, _prompt]) {
      t.dispose();
    }
    super.dispose();
  }

  Future<void> _work(String name, Future<String?> Function() job) async {
    if (_busy != null) return;
    setState(() {
      _busy = name;
      _said = null;
    });
    String? said;
    try {
      said = await job();
    } on ServerException catch (e) {
      said = e.message;
    } on PlatformException catch (e) {
      said = e.message;
    }
    if (mounted) {
      setState(() {
        _busy = null;
        _said = said;
      });
    }
  }

  Future<void> _check() => _work('check', () async {
        _status = null;
        _status = await _server.status();
        return null;
      });

  Future<String?> _ask() async {
    final wish = _wish.text.trim();
    if (wish.isEmpty) return 'Write what you want to change.';
    // Only what the AI needs: no long point lists.
    final project = Map<String, dynamic>.from(c.project.json)
      ..['tracks'] = [
        for (final l in c.project.layers)
          {
            'trackIndex': l.index, 'kind': l.kind,
            'clips': [
              for (final k in l.clips)
                {
                  'id': k.id, 'type': k.type, 'startSec': k.startUs / 1e6, 'endSec': k.endUs / 1e6, 'sourceInSec': k.inUs / 1e6,
                  'sourceOutSec': k.outUs / 1e6, 'speed': k.speed, if (k.isText) 'text': k.text, if (k.transition != null) 'transition': k.transition,
                }
            ]
          }
      ];
    final r = await _server.agent(wish, project, CutvexEngine.tools());
    if (r.commands.isEmpty) return r.message.isEmpty ? 'The AI made no change.' : r.message;
    final error = c.edit('batch', {'commands': r.commands});
    return error == null ? '${r.message}\nTap Undo if you do not like it.'.trim() : 'The AI suggested something that is not possible: $error';
  }

  Future<String?> _make({required bool video, bool animate = false}) async {
    final text = _prompt.text.trim();
    if (text.isEmpty) return 'Describe the picture or video.';
    final k = c.target;
    if (animate && (k == null || !k.isImage)) return 'Choose a photo in the timeline first.';
    File? photo;
    if (animate) {
      photo = File('${c.app.cache.path}/animate.jpg');
      await Media.thumbnails(k!.source, [0], [photo.path], 1024);
    }
    final url = video
        ? await _server.video(text, c.project.ratio, photo: photo, stopped: () => !mounted)
        : await _server.image(text, c.project.ratio);
    final to = File(c.app.projectFile(c.draftId, 'ai_${DateTime.now().millisecondsSinceEpoch}.${video ? 'mp4' : 'jpg'}'));
    await StudioServer.download(url, to);
    final failed = await c.addMedia([Uri.file(to.path).toString()]);
    return failed.isEmpty ? 'Added at the end of your video' : failed.first;
  }

  /// Drawn on a green background, which the green screen tool then removes.
  Future<String?> _sticker() async {
    final text = _prompt.text.trim();
    if (text.isEmpty) return 'Describe the sticker.';
    if (c.project.clips.isEmpty) return 'Add a video first.';
    final url = await _server.image(
        'Die-cut sticker with a thick white border: $text. One object in the middle, on a completely plain, evenly lit, pure green background', '1:1');
    final to = File(c.app.projectFile(c.draftId, 'sticker_${DateTime.now().millisecondsSinceEpoch}.jpg'));
    await StudioServer.download(url, to);
    final failed = await c.addOverlay([Uri.file(to.path).toString()]);
    if (failed.isNotEmpty) return failed.first;
    final made = c.selected;
    if (made == null) return 'The sticker could not be added';
    return c.edit('setLook', {'clipId': made.id, 'look': {'key': {'color': '#28C840', 'reach': .2, 'soft': .06, 'spill': 1.0}}}) ?? 'Sticker added';
  }

  Future<String?> _script() async {
    final text = _prompt.text.trim();
    if (text.isEmpty) return 'Write what the video is about.';
    final s = await _server.script(text, (c.project.durationUs / 1e6).round().clamp(5, 600));
    await Clipboard.setData(ClipboardData(text: s));
    return '$s\n\nCopied. Paste it in Audio > Speech to hear it.';
  }

  Widget _tool(String name, String tool, IconData icon, Future<String?> Function() job) {
    final need = _status?[tool];
    final ready = need != null && need.isEmpty;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: _busy == name
          ? const SizedBox.square(dimension: 24, child: CircularProgressIndicator(strokeWidth: 2.5))
          : Icon(icon, color: ready ? kBlue : Look.black.dim),
      title: Text(name),
      subtitle: ready ? null : Text(need == null ? 'Connect your server first: see the Server tab' : 'The server still needs ${need.join(', ')}'),
      enabled: ready && _busy == null,
      onTap: () => _work(name, job),
    );
  }

  @override
  Widget build(BuildContext context) => DefaultTabController(
        length: 3,
        initialIndex: 0,
        child: SheetFrame(
          tabs: const TabBar(tabs: [Tab(text: 'Agent'), Tab(text: 'Create'), Tab(text: 'Server')]),
          child: Column(children: [
            if (_said != null)
              Container(
                width: double.infinity,
                constraints: const BoxConstraints(maxHeight: 96),
                color: Look.black.line,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                child: SingleChildScrollView(child: Text(_said!)),
              ),
            Expanded(
              child: TabBarView(children: [
                ListView(padding: const EdgeInsets.fromLTRB(16, 10, 16, 16), children: [
                  FilledButton.icon(
                    onPressed: _busy != null || c.project.clips.isEmpty
                        ? null
                        : () => _work('polish', () async {
                              final d = await c.polish();
                              return d.isEmpty ? 'Nothing needed changing.' : d.join('\n');
                            }),
                    icon: const Icon(Icons.auto_fix_high_rounded),
                    label: Text(_busy == 'polish' ? 'Polishing...' : 'Polish the whole video'),
                  ),
                  const SizedBox(height: 4),
                  Text('Works on your phone: cuts silence, matches colours, adds transitions and music.',
                      style: TextStyle(fontSize: 12, color: Look.black.dim)),
                  const Label('Ask for a change'),
                  TextField(
                      controller: _wish,
                      minLines: 1,
                      maxLines: 4,
                      maxLength: 2000,
                      decoration: const InputDecoration(border: OutlineInputBorder(), hintText: 'For example: put the last clip first and speed it up')),
                  _tool('Ask the AI Agent', 'agent', Icons.auto_awesome_rounded, _ask),
                ]),
                ListView(padding: const EdgeInsets.fromLTRB(16, 10, 16, 16), children: [
                  TextField(
                      controller: _prompt,
                      minLines: 1,
                      maxLines: 4,
                      maxLength: 1500,
                      decoration: const InputDecoration(border: OutlineInputBorder(), labelText: 'Describe it')),
                  _tool('Make a picture', 'image', Icons.image_rounded, () => _make(video: false)),
                  _tool('Make a sticker', 'image', Icons.emoji_emotions_rounded, _sticker),
                  _tool('Make a video', 'video', Icons.movie_creation_rounded, () => _make(video: true)),
                  _tool('Bring the selected photo to life', 'video', Icons.animation_rounded, () => _make(video: true, animate: true)),
                  _tool('Write a voiceover text', 'script', Icons.notes_rounded, _script),
                ]),
                ServerGuide(
                  start: _server.isSet ? 5 : 0,
                  onPassword: (v) => _password.text = v,
                  connect: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Text('Enter the address of your server and the password you made. No other key belongs here.', style: TextStyle(color: Look.black.dim)),
                  const SizedBox(height: 10),
                  TextField(
                      controller: _address,
                      keyboardType: TextInputType.url,
                      autocorrect: false,
                      decoration: const InputDecoration(border: OutlineInputBorder(), labelText: 'Server address (https://...)')),
                  const SizedBox(height: 10),
                  TextField(
                      controller: _password,
                      obscureText: true,
                      autocorrect: false,
                      enableSuggestions: false,
                      decoration: const InputDecoration(border: OutlineInputBorder(), labelText: 'Server password (APP_TOKEN)')),
                  const SizedBox(height: 10),
                  FilledButton(
                      onPressed: _busy != null
                          ? null
                          : () {
                              // A key of an AI company is never stored on the phone.
                              if (RegExp(r'sk-|[0-9a-f-]{30,}:[0-9a-f]{20,}').hasMatch('${_address.text} ${_password.text}')) {
                                _password.clear();
                                setState(() => _said = 'That is a secret key of an AI company. It belongs on the server only. Enter the password you made in step 2.');
                                return;
                              }
                              c.app.setServer(_address.text, _password.text);
                              if (_server.isSet) {
                                _check();
                              } else {
                                setState(() => _said = 'Enter both the address and the password.');
                              }
                            },
                      child: Text(_busy == 'check' ? 'Connecting... this can take a minute' : 'Connect')),
                  for (final e in (_status ?? const <String, List<String>>{}).entries)
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(e.value.isEmpty ? Icons.check_circle_rounded : Icons.pending_rounded, color: e.value.isEmpty ? Colors.greenAccent : Look.black.dim),
                      title: Text(e.key.replaceAll('_', ' ')),
                      subtitle: e.value.isEmpty ? const Text('Ready') : Text('Needs ${e.value.join(', ')}'),
                    ),
                  ]),
                ),
              ]),
            ),
          ]),
        ),
      );
}
