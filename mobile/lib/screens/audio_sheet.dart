import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/editor_controller.dart';
import '../core/items.dart';
import '../core/look.dart';
import '../core/media.dart';
import '../core/project.dart' as p;
import '../core/smart.dart';
import 'gallery.dart';
import 'parts.dart';
import 'smart_sheet.dart';

const _music = {
  'music_sunny_walk': 'Sunny walk', 'music_night_drive': 'Night drive', 'music_soft_morning': 'Soft morning',
  'music_lofi_desk': 'Lo-fi desk', 'music_big_energy': 'Big energy', 'music_tension': 'Tension',
};
const _effects = {
  'sfx_whoosh': 'Whoosh', 'sfx_pop': 'Pop', 'sfx_click': 'Click', 'sfx_ding': 'Ding', 'sfx_boom': 'Boom',
  'sfx_riser': 'Riser', 'sfx_glitch': 'Glitch', 'sfx_shutter': 'Camera', 'sfx_typing': 'Typing', 'sfx_applause': 'Applause',
};

/// Music, effects, files from the phone and voice recording.
class AddAudioSheet extends StatefulWidget {
  final EditorController controller;
  final ValueChanged<String> onMessage;
  const AddAudioSheet({super.key, required this.controller, required this.onMessage});
  @override
  State<AddAudioSheet> createState() => _AddAudioSheetState();
}

class _AddAudioSheetState extends State<AddAudioSheet> {
  bool _busy = false, _recording = false;
  final _levels = <double>[];
  int _from = 0;
  final _watch = Stopwatch();

  EditorController get _c => widget.controller;

  @override
  void dispose() {
    if (_recording) unawaited(Media.stopRecording());
    super.dispose();
  }

  Future<void> _add(Future<String> source, {bool music = false}) async {
    if (_busy) return;
    setState(() => _busy = true);
    final error = await _c.addSound(await source, music: music);
    if (!mounted) return;
    PanelHost.close(context);
    if (error != null) widget.onMessage(error);
  }

  Future<void> _file() async {
    try {
      final f = await Media.openDocument(const ['audio/*', 'application/ogg', 'video/*']);
      if (f != null && mounted) {
        // Kept with the project, because the chosen file could move or disappear.
        await _add(Future.value(Uri.file(_c.app.keep(_c.draftId, f.path, f.name)).toString()), music: true);
      }
    } on PlatformException catch (e) {
      if (mounted) toast(context, e.message ?? 'The file could not be opened', above: 340);
    }
  }

  /// The sound of any video in the gallery.
  Future<void> _extract() async {
    try {
      final uris = await GalleryScreen.open(context, single: true);
      if (uris.isNotEmpty && mounted) await _add(Future.value(uris.first));
    } on PlatformException catch (e) {
      if (mounted) toast(context, e.message ?? 'The gallery could not be opened', above: 340);
    }
  }

  Widget _source(String what, IconData icon, String button, VoidCallback tap) => Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(18),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(what, textAlign: TextAlign.center, style: TextStyle(color: Look.black.dim)),
            const SizedBox(height: 14),
            FilledButton.icon(onPressed: _busy ? null : tap, icon: Icon(icon), label: Text(button)),
          ]),
        ),
      );

  Future<void> _record() async {
    if (_recording) {
      final path = await Media.stopRecording();
      _recording = false;
      if (!mounted || path == null) return;
      final error = await _c.addSound(Uri.file(path).toString(), atUs: _from);
      if (!mounted) return;
      PanelHost.close(context);
      if (error != null) widget.onMessage(error);
      return;
    }
    _from = _c.playhead.value >= _c.project.durationUs - 200000 ? 0 : _c.playhead.value;
    try {
      final path = _c.app.projectFile(_c.draftId, 'voice_${DateTime.now().millisecondsSinceEpoch}.wav');
      final ok = await Media.record(path, (l) {
        if (mounted) setState(() => _levels.add(l));
      });
      if (!mounted) return;
      if (!ok) {
        toast(context, 'Allow the microphone to record your voice', above: 340);
        return;
      }
      _levels.clear();
      _watch
        ..reset()
        ..start();
      setState(() => _recording = true);
    } on PlatformException catch (e) {
      if (mounted) toast(context, e.message ?? 'The microphone could not be opened', above: 340);
    }
  }

  Widget _list(Map<String, String> items, IconData icon, {required bool music}) => ListView(children: [
        for (final e in items.entries)
          ListTile(
            leading: Icon(icon, color: kBlue),
            title: Text(e.value),
            trailing: const Icon(Icons.add_rounded),
            onTap: _busy ? null : () => _add(_c.app.soundFile(e.key), music: music),
          ),
      ]);

  @override
  Widget build(BuildContext context) => DefaultTabController(
        length: 6,
        child: SheetFrame(
          tabs: const TabBar(
              isScrollable: true,
              tabAlignment: TabAlignment.start,
              tabs: [Tab(text: 'Music'), Tab(text: 'Effects'), Tab(text: 'Your files'), Tab(text: 'Extract'), Tab(text: 'Record'), Tab(text: 'Speech')]),
          child: TabBarView(children: [
            _list(_music, Icons.music_note_rounded, music: true),
            _list(_effects, Icons.graphic_eq_rounded, music: false),
            _source('Its whole length is added, also when your video is shorter.', Icons.folder_open_rounded, 'Choose a sound file', _file),
            _source('Takes only the sound out of a video in your gallery and puts it at the playhead.', Icons.multitrack_audio_rounded, 'Choose a video', _extract),
            Padding(
              padding: const EdgeInsets.all(18),
              child: Column(children: [
                Expanded(
                  child: _levels.isEmpty
                      ? Center(
                          child: Text(
                              _recording ? 'Listening...' : 'Your voice is placed at the playhead.',
                              style: TextStyle(color: Look.black.dim)))
                      : CustomPaint(size: Size.infinite, painter: LevelPainter(_levels)),
                ),
                Text(p.clock(_watch.elapsedMicroseconds, tenths: true)),
                const SizedBox(height: 10),
                FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: _recording ? Colors.white : const Color(0xFFE5383B),
                      foregroundColor: _recording ? Colors.black : Colors.white),
                  onPressed: _record,
                  icon: Icon(_recording ? Icons.stop_rounded : Icons.mic_rounded),
                  label: Text(_recording ? 'Stop and add' : 'Record'),
                ),
              ]),
            ),
            SpeechTab(controller: _c),
          ]),
        ),
      );
}

class LevelPainter extends CustomPainter {
  final List<double> levels;
  final int count;
  LevelPainter(this.levels) : count = levels.length;
  @override
  void paint(Canvas canvas, Size s) {
    final paint = Paint()
      ..color = kBlue
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    final n = s.width ~/ 5;
    final from = count > n ? count - n : 0;
    for (var i = from; i < count; i++) {
      final h = (levels[i] * s.height * .9).clamp(2.0, s.height);
      final x = (i - from) * 5.0 + 2;
      canvas.drawLine(Offset(x, (s.height - h) / 2), Offset(x, (s.height + h) / 2), paint);
    }
  }

  @override
  bool shouldRepaint(LevelPainter o) => o.count != count;
}

/// Volume, fades, voice effects, equaliser and beats of one clip.
class SoundSheet extends StatefulWidget {
  final EditorController controller;
  final String clipId;
  const SoundSheet({super.key, required this.controller, required this.clipId});
  @override
  State<SoundSheet> createState() => _SoundSheetState();
}

class _SoundSheetState extends State<SoundSheet> {
  static const _voices = {
    'none': 'Normal', 'deep': 'Deep', 'chipmunk': 'Chipmunk', 'robot': 'Robot', 'monster': 'Monster',
    'echo': 'Echo', 'hall': 'Hall', 'phone': 'Phone', 'radio': 'Radio',
  };
  static const _bands = ['60 Hz', '230 Hz', '910 Hz', '3.6 kHz', '14 kHz'];
  bool _listening = false;

  EditorController get _c => widget.controller;

  void _do(String command, Map<String, Object?> params) {
    final error = _c.edit(command, {'clipId': widget.clipId, ...params});
    if (error != null) toast(context, error, above: 340);
  }

  bool _balancing = false;
  Future<void> _balance() async {
    setState(() => _balancing = true);
    String? error;
    var n = 0, quiet = 0;
    try {
      error = await _c.balance((k) => Media.loudness((k.sound['file'] as String?) ?? k.source, k.inUs, k.outUs), done: (a, b) {
        n = a;
        quiet = b;
      });
    } on PlatformException catch (e) {
      error = e.message ?? 'This sound could not be read';
    }
    if (!mounted) return;
    setState(() => _balancing = false);
    toast(context, error ?? '${n == 1 ? '1 clip now has the usual loudness' : '$n clips are equally loud now'}${quiet == 0 ? '' : '. $quiet stayed quieter, even at 1000%'}');
  }

  Future<void> _beats(p.Clip c) async {
    setState(() => _listening = true);
    final error = await _c.findBeats(c);
    if (!mounted) return;
    setState(() => _listening = false);
    if (error != null) toast(context, error, above: 340);
  }

  static const _keeping = [
    ('vocals', 'Keep only the voice', 'Takes the music away. Only for stereo songs', Icons.mic_external_on_rounded),
    ('music', 'Keep only the music', 'Takes the voice away. Only for stereo songs', Icons.library_music_rounded),
  ];
  String? _cleans, _cleaned;

  /// Open from the start when one of the tools in it is on: nobody should have to look for it.
  late bool _more = _keeping.any((k) => (_c.clip(widget.clipId)?.sound['file'] as String? ?? '').split('/').last.startsWith(k.$1));

  /// What was made since the panel opened, so that switching on and off to compare takes no time.
  final _made = <String, String>{};

  Future<void> _clean(p.Clip c, String mode) async {
    setState(() {
      _cleans = mode;
      _cleaned = null;
    });
    final ready = _made[mode];
    final error = ready != null ? _c.edit('setSound', {'clipId': c.id, 'file': ready}) : await _c.cleanSound(c, mode);
    if (!mounted) return;
    if (error == null && mode.isNotEmpty) _made[mode] = _c.clip(c.id)?.sound['file'] as String? ?? '';
    setState(() {
      _cleans = null;
      _cleaned = error == null && mode.isNotEmpty ? mode : null;
    });
    if (error != null) toast(context, error, above: 340);
  }

  /// One line of what it does, and under it how far it is.
  Widget _about(String mode, String about) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(about),
        if (_cleans == mode || _cleaned == mode)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Row(children: [
              _cleans == mode
                  ? const SizedBox.square(dimension: 14, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.check_circle_rounded, size: 16, color: kBlue),
              const SizedBox(width: 8),
              Text(_cleans == mode ? 'Working...' : 'Done', style: const TextStyle(color: kBlue, fontWeight: FontWeight.w700)),
            ]),
          ),
      ]);

  @override
  Widget build(BuildContext context) {
    final c = _c.clip(widget.clipId);
    if (c == null) return const SizedBox(height: 40);
    final file = (c.sound['file'] as String? ?? '').split('/').last;
    final eq = [for (final v in (c.sound['eq'] as List?) ?? [0, 0, 0, 0, 0]) (v as num).toDouble()];
    return DefaultTabController(
      length: 3,
      child: SheetFrame(
        tabs: TabBar(labelPadding: const EdgeInsets.symmetric(horizontal: 8), tabs: [
          for (final name in const ['Volume', 'Voice', 'Equaliser']) Tab(child: FittedBox(fit: BoxFit.scaleDown, child: Text(name))), // never cut off
        ]),
        child: TabBarView(children: [
          ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 16), children: [
            Setting('Volume', volumeToPlace(c.prop('volume')), 0, 1, (at) => _do('setClipProperties', {'volume': placeToVolume(at)}),
                show: (at) => '${(placeToVolume(at) * 100).round()}%'),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Reduce noise'),
              subtitle: _about('noise', 'Makes fan and street sounds quieter'),
              value: _cleans == 'noise' || file.startsWith('noise'),
              onChanged: _cleans != null ? null : (v) => _clean(c, v ? 'noise' : ''),
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => setState(() => _more = !_more),
                style: TextButton.styleFrom(padding: const EdgeInsets.only(right: 12)),
                icon: Icon(_more ? Icons.expand_less_rounded : Icons.expand_more_rounded, size: 20),
                label: Text(_more ? 'Less' : 'More'),
              ),
            ),
            if (_more)
              for (final (mode, name, about, icon) in _keeping)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(icon, color: kBlue),
                  title: Text(name),
                  subtitle: _about(mode, about),
                  trailing: file.startsWith(mode) ? TextButton(onPressed: _cleans != null ? null : () => _clean(c, ''), child: const Text('Turn off')) : null,
                  onTap: _cleans != null || file.startsWith(mode) ? null : () => _clean(c, mode),
                ),
            Wrap(spacing: 8, children: [
              ActionChip(
                  avatar: _balancing ? const SizedBox.square(dimension: 14, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.balance_rounded, size: 16),
                  label: Text(_balancing ? 'Listening...' : 'Same loudness for all clips'),
                  onPressed: _balancing ? null : _balance),
              FilterChip(label: const Text('Mute'), selected: c.muted, onSelected: (v) => _do('setClipProperties', {'muted': v})),
            ]),
            Setting('Fade in', (c.json['fadeInUs'] as int) / 1e6, 0, 5, (v) => _do('setClipProperties', {'fadeInSec': v}), unit: ' s'),
            Setting('Fade out', (c.json['fadeOutUs'] as int) / 1e6, 0, 5, (v) => _do('setClipProperties', {'fadeOutSec': v}), unit: ' s'),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Quieter while others speak'),
              subtitle: const Text('For music under speech'),
              value: c.sound['duck'] as bool? ?? false,
              onChanged: (v) => _do('setSound', {'duck': v}),
            ),
            if (c.isAudio)
              FilledButton.tonalIcon(
                onPressed: _listening ? null : () => _beats(c),
                icon: const Icon(Icons.auto_graph_rounded),
                label: Text(_listening ? 'Listening...' : 'Find the beat'),
              ),
            if (c.markers.isNotEmpty)
              Text('${c.markers.length} beats marked. Clips snap to them when you move them.', style: TextStyle(color: Look.black.dim)),
          ]),
          ListView(padding: const EdgeInsets.all(16), children: [
            Choices(options: _voices, value: c.sound['voice'] as String? ?? 'none', onChanged: (v) => _do('setSound', {'voice': v})),
          ]),
          ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 16), children: [
            for (final (i, name) in _bands.indexed)
              Setting(name, eq[i], -15, 15, (v) => _do('setSound', {'eq': [...eq]..[i] = v}), unit: ' dB'),
            TextButton(onPressed: () => _do('setSound', {'eq': [0, 0, 0, 0, 0]}), child: const Text('Reset')),
          ]),
        ]),
      ),
    );
  }

}
