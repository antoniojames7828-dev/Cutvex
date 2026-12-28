import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/editor_controller.dart';
import '../core/look.dart';
import '../core/media.dart';
import 'cards.dart';
import 'parts.dart';

/// Chooses a moment, adds a title, and saves the picture as cover and in the gallery.
class CoverScreen extends StatefulWidget {
  final EditorController controller;
  const CoverScreen({super.key, required this.controller});
  @override
  State<CoverScreen> createState() => _CoverScreenState();
}

class _CoverScreenState extends State<CoverScreen> {
  static const _looks = <String, Map<String, Object?>>{
    'Bold': {'size': .15, 'font': 'sans-serif-black', 'stroke': .09, 'strokeColor': '#000000'},
    'Label': {'size': .1, 'color': '#101010', 'box': '#FFD60A', 'radius': .12},
    'Sunset': {'size': .14, 'font': 'serif', 'italic': true, 'color': '#FFE29A', 'color2': '#FF5F6D', 'shadow': .14},
    'Neon': {'size': .13, 'color': '#7DF9FF', 'shadow': .35, 'shadowColor': '#00A2FF'},
    'Clean': {'size': .11, 'shadow': .15},
  };

  EditorController get _c => widget.controller;
  final _title = TextEditingController();
  late double _at = _c.playhead.value / math.max(1, _c.project.durationUs);
  String _look = 'Bold';
  double _y = .25;
  File? _shown;
  bool _busy = false, _again = false, _saving = false;

  @override
  void initState() {
    super.initState();
    _draw();
  }

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  /// The project with the title as one more layer. Only used for this picture.
  String get _json {
    final j = jsonDecode(jsonEncode(_c.project.json)) as Map<String, dynamic>;
    final text = _title.text.trim();
    if (text.isNotEmpty) {
      (j['tracks'] as List).add({
        'kind': 'text', 'muted': false, 'hidden': false,
        'clips': [
          {
            'id': 'cover-title', 'type': 'text', 'source': '', 'text': text, 'width': 0, 'height': 0, 'hasAudio': false,
            'sourceDurationUs': 0, 'sourceInUs': 0, 'sourceOutUs': _c.project.durationUs + 1000000, 'startUs': 0, 'freezeAtUs': -1,
            'speed': 1.0, 'reversed': false, 'muted': false, 'props': {'y': _y}, 'keyframes': <String, dynamic>{},
            'adjustments': <String, dynamic>{}, 'filter': '', 'filterIntensity': 1.0, 'blendMode': 'normal',
            'fadeInUs': 0, 'fadeOutUs': 0, 'style': _looks[_look],
          }
        ]
      });
    }
    return jsonEncode(j);
  }

  int get _us => (_at * _c.project.durationUs).round().clamp(0, math.max(0, _c.project.durationUs - 1000)).toInt();

  Future<File> _render(int side, String name) async {
    final a = _c.project.aspect;
    final w = a >= 1 ? (side * a).round() : side, h = a >= 1 ? side : (side / a).round();
    final f = File('${_c.app.cache.path}/$name');
    await Media.still(_json, _us, w, h, f.path);
    return f;
  }

  Future<void> _draw() async {
    if (_busy) {
      _again = true;
      return;
    }
    _busy = true;
    do {
      _again = false;
      try {
        final f = await _render(480, 'cover_${DateTime.now().microsecondsSinceEpoch}.jpg');
        final old = _shown;
        if (!mounted) return;
        setState(() => _shown = f);
        if (old != null && old.existsSync()) old.deleteSync();
      } on PlatformException catch (e) {
        if (mounted) toast(context, e.message ?? 'The picture could not be made');
      }
    } while (_again && mounted);
    _busy = false;
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      final f = await _render(1080, 'Cutvex_cover_${DateTime.now().millisecondsSinceEpoch}.jpg');
      await Media.publish(f.path, 'image/jpeg');
      f.copySync(_c.app.coverPath(_c.draftId));
      _c.app.ownCover(_c.draftId).writeAsStringSync('');
      _c.app.coverChanged();
      if (!mounted) return;
      toast(context, 'Cover saved to your gallery');
      Navigator.pop(context);
    } on PlatformException catch (e) {
      if (mounted) toast(context, e.message ?? 'The cover could not be saved');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: Colors.black,
          title: const Text('Cover'),
          actions: [
            Padding(padding: const EdgeInsets.only(right: 12), child: FilledButton(onPressed: _saving ? null : _save, child: Text(_saving ? 'Saving…' : 'Save cover')))
          ],
        ),
        body: SafeArea(
          child: Column(children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: _shown == null
                    ? const Center(child: CircularProgressIndicator())
                    : Image.file(_shown!, key: ValueKey(_shown!.path), gaplessPlayback: true),
              ),
            ),
            SizedBox(
              height: 270,
              child: ListView(padding: const EdgeInsets.symmetric(horizontal: 18), children: [
                Setting('Moment', _at, 0, 1, (v) {
                  _at = v;
                  setState(() {});
                  _draw();
                }, percent: true),
                TextField(
                    controller: _title,
                    maxLength: 80,
                    decoration: const InputDecoration(border: OutlineInputBorder(), labelText: 'Title on the cover'),
                    onChanged: (_) => _draw()),
                BeatBox(
                  controller: _c,
                  builder: (_, beat) => CardGrid([
                    for (final (i, e) in _looks.entries.indexed)
                      StyleCard(
                          key: ValueKey('card ${e.key}'),
                          name: e.key,
                          selected: e.key == _look,
                          onTap: () {
                            setState(() => _look = e.key);
                            _draw();
                          },
                          child: LetterCard(style: {'bold': true, 'color': '#FFFFFF', ...e.value, 'wordMode': 'off', 'size': .2}, says: 'Title', photo: i, cache: _c.app.cache, frame: beat.frame)),
                  ]),
                ),
                const SizedBox(height: 8),
                Setting('Height of the title', _y, -.42, .42, (v) {
                  setState(() => _y = v);
                  _draw();
                }, percent: true),
              ]),
            ),
          ]),
        ),
      );
}
