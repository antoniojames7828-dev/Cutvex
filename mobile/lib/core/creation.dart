import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show PlatformException;

import 'editor_controller.dart';
import 'media.dart';
import 'server.dart';
import 'smart.dart';

enum ShotState { waiting, making, done, failed }

/// One scene of a video that is made from an idea.
class Shot {
  String title, picture, voice;
  int seconds;
  ShotState state;

  /// The number of the job at the video company. Kept, so that nothing is paid for twice.
  String? job, file, error;
  Shot(this.title, this.picture, this.voice, this.seconds, {this.state = ShotState.waiting, this.job, this.file, this.error});

  Shot.fromJson(Map<String, dynamic> m)
      : this(m['title'] as String? ?? '', m['picture'] as String, m['voice'] as String? ?? '', m['seconds'] as int,
            state: ShotState.values.byName(m['state'] as String? ?? 'waiting'), job: m['job'] as String?, file: m['file'] as String?, error: m['error'] as String?);
  Map<String, dynamic> toJson() => {
        'title': title, 'picture': picture, 'voice': voice, 'seconds': seconds, 'state': state.name,
        if (job != null) 'job': job, if (file != null) 'file': file, if (error != null) 'error': error,
      };
}

/// A video from an idea: first a scene list, then, only after a yes, the clips, and at last everything on the timeline.
class Creation extends ChangeNotifier {
  Creation(this.c) {
    final f = _file;
    if (!f.existsSync()) return;
    try {
      final m = jsonDecode(f.readAsStringSync()) as Map<String, dynamic>;
      idea = m['idea'] as String;
      title = m['title'] as String;
      character = m['character'] as String;
      style = m['style'] as String;
      music = m['music'] as String;
      language = m['language'] as String;
      modelId = m['model'] as String?;
      face = m['face'] as String?;
      approved = m['approved'] == true;
      placed = m['placed'] == true;
      shots = [for (final s in m['shots'] as List) Shot.fromJson((s as Map).cast<String, dynamic>())];
      // The app was closed while a clip was being made: its job still runs, or it was never started.
      for (final s in shots) {
        if (s.state == ShotState.making) s.state = s.job == null ? ShotState.waiting : ShotState.making;
        if (s.state == ShotState.done && (s.file == null || !File(s.file!).existsSync())) s.state = ShotState.waiting;
      }
    } catch (_) {
      shots = [];
    }
  }

  final EditorController c;
  String idea = '', title = '', character = '', style = '', music = 'sunny_walk', language = 'en';
  List<Shot> shots = [];

  /// The model that was agreed to, and the picture of the main character.
  String? modelId, face;
  bool approved = false, placed = false;

  /// What is missing from the result, in plain words.
  String? note;
  String? busy, error;
  bool _closed = false, _running = false;

  File get _file => File(c.app.projectFile(c.draftId, 'creation.json'));
  bool get running => _running;
  int get seconds => shots.fold(0, (n, s) => n + s.seconds);
  int get done => shots.where((s) => s.state == ShotState.done).length;
  bool get failed => shots.any((s) => s.state == ShotState.failed);
  AiModel get model => [...?c.app.models, ...kModels].firstWhere((m) => m.id == (approved ? modelId : null), orElse: () => c.app.model('video'));

  bool _shows(Shot s) => character.isNotEmpty && s.picture.toLowerCase().contains('main character');

  /// What the clips that are still missing will cost, in dollars.
  double cost(AiModel m) {
    if (m.free) return 0;
    var sum = m.character && face == null && shots.any(_shows) ? .003 : 0.0;
    for (final s in shots) {
      if (s.state == ShotState.done || s.job != null && s.state != ShotState.failed) continue;
      // A scene without the character goes to the cheaper model.
      sum += s.seconds * (m.character && !_shows(s) ? .04 : m.usd);
    }
    return sum;
  }

  void _tell() {
    if (_closed) return;
    if (shots.isNotEmpty) {
      _file.writeAsStringSync(jsonEncode({
        'idea': idea, 'title': title, 'character': character, 'style': style, 'music': music, 'language': language, 'model': modelId, 'face': face,
        'approved': approved, 'placed': placed, 'shots': [for (final s in shots) s.toJson()],
      }));
    }
    notifyListeners();
  }

  /// Writes the scene list. No clip is made yet.
  Future<void> write(String wish, int length, String ratio) async {
    if (busy != null) return;
    idea = wish;
    busy = 'Writing the scenes...';
    error = null;
    _tell();
    try {
      final m = await c.app.studio.storyboard(wish, length, ratio, c.app.model('text').id);
      if (_closed) return;
      title = m['title'] as String;
      character = m['character'] as String? ?? '';
      style = m['style'] as String? ?? '';
      music = m['music'] as String? ?? 'sunny_walk';
      language = m['language'] as String? ?? 'en';
      shots = [for (final s in m['scenes'] as List) Shot.fromJson((s as Map).cast<String, dynamic>())];
      face = null;
      approved = placed = false;
      if (c.project.clips.isEmpty) c.edit('setCanvas', {'ratio': ratio});
    } on ServerException catch (e) {
      error = e.message;
    }
    busy = null;
    _tell();
  }

  void change(Shot s, {String? picture, String? voice, int? length}) {
    s
      ..picture = picture ?? s.picture
      ..voice = voice ?? s.voice
      ..seconds = length ?? s.seconds;
    _tell();
  }

  void remove(Shot s) {
    shots.remove(s);
    _tell();
  }

  void startOver() {
    shots = [];
    approved = placed = false;
    face = error = null;
    if (_file.existsSync()) _file.deleteSync();
    notifyListeners();
  }

  /// The user has seen model, number of clips and cost, and said yes.
  Future<void> approve(AiModel m) {
    modelId = m.id;
    approved = true;
    return run();
  }

  /// Makes every clip that is missing. One that fails does not stop the others.
  Future<void> run() async {
    if (_running || !approved) return;
    _running = true;
    error = null;
    final m = model;
    for (final s in shots) {
      if (s.state == ShotState.failed) {
        s
          ..state = ShotState.waiting
          ..error = null;
      }
    }
    _tell();
    try {
      if (m.character && face == null && shots.any((s) => s.state != ShotState.done && _shows(s))) {
        busy = 'Drawing the main character...';
        _tell();
        // Whole body and a plain background: the video model takes the person from here.
        face = await c.app.studio.image('Full body portrait of one person, standing, facing the camera, plain light grey background. $character. $style', '4:5', 'fal-flux');
        busy = null;
        _tell();
      }
      // Two at a time: quick enough, and kind to the limits of small accounts.
      final queue = [for (final s in shots) if (s.state != ShotState.done) s];
      Future<void> worker() async {
        while (queue.isNotEmpty && !_closed) {
          await _make(queue.removeAt(0), m);
        }
      }

      await Future.wait([worker(), if (!m.still) worker()]);
    } on ServerException catch (e) {
      error = e.message;
    }
    busy = null;
    _running = false;
    _tell();
  }

  /// Makes one failed clip again, and no other.
  Future<void> retry(Shot s) async {
    if (s.state != ShotState.failed) return;
    final alone = !_running;
    if (alone) _running = true;
    await _make(s, model);
    if (alone) _running = false;
    _tell();
  }

  Future<void> _make(Shot s, AiModel m) async {
    s
      ..state = ShotState.making
      ..error = null;
    _tell();
    final studio = c.app.studio, ratio = c.project.ratio;
    // The model knows nothing of the other scenes, so every description is complete.
    final words = '${_shows(s) && !m.character ? s.picture.replaceAll(RegExp('the main character', caseSensitive: false), 'the main character ($character)') : s.picture}. $style'.trim();
    try {
      String url;
      if (m.still) {
        url = await studio.image(words, ratio, m.id);
      } else {
        // A job that was paid for is asked for again instead of starting a new one.
        if (s.job == null) {
          s.job = await studio.startVideo(words, ratio, seconds: s.seconds, model: m.id, character: m.character && _shows(s) ? face : null);
          _tell();
        }
        try {
          url = await studio.finished(s.job!, stopped: () => _closed);
        } on ServerException catch (e) {
          if (e.message != 'Stopped.' && !e.message.contains('cannot be reached') && !e.message.contains('too long')) s.job = null; // the company gave up on it
          rethrow;
        }
      }
      final to = File(c.app.projectFile(c.draftId, 'ai_${DateTime.now().microsecondsSinceEpoch}.${m.still ? 'jpg' : 'mp4'}'));
      await StudioServer.download(url, to);
      s
        ..file = to.path
        ..state = ShotState.done;
    } on ServerException catch (e) {
      if (_closed) return;
      s
        ..state = ShotState.failed
        ..error = e.message;
    } on FileSystemException {
      s
        ..state = ShotState.failed
        ..error = 'The clip could not be saved. Is there room on your phone?';
    }
    _tell();
  }

  /// Puts what is finished on the timeline, with voice, captions, transitions and music, all as ordinary clips and one step back.
  Future<String?> place({bool voice = true, bool captions = true, bool song = true}) async {
    final ready = [for (final s in shots) if (s.state == ShotState.done) s];
    if (ready.isEmpty) return 'No clip is ready yet';
    busy = 'Putting it on the timeline...';
    note = null;
    notifyListeners();
    final result = await c.asOne(() async {
      final infos = <MediaInfo>[for (final s in ready) await Media.probe(Uri.file(s.file!).toString())];
      final first = c.project.clips.length, commands = <Map<String, Object?>>[];
      for (final (i, s) in ready.indexed) {
        final m = infos[i], video = m.type == 'video', n = commands.length;
        commands.add({
          'command': 'addClip',
          'params': {
            'type': m.type, 'source': m.uri, 'width': m.width, 'height': m.height,
            if (video) ...{'sourceDurationSec': m.durationUs / 1e6, 'hasAudio': m.hasAudio} else 'durationSec': s.seconds.toDouble(),
          }
        });
        // Fills the canvas; its own sound steps back behind the voice.
        final a = m.width / m.height, canvas = c.project.aspect, fill = math.max(a / canvas, canvas / a);
        commands.add({'command': 'setClipProperties', 'params': {'clipId': '\$$n.clipId', 'scale': fill, if (video && voice && s.voice.isNotEmpty) 'volume': .3}});
        if (!video) {
          for (final (t, k) in [(0.0, i.isEven ? 1.0 : 1.18), (s.seconds.toDouble(), i.isEven ? 1.18 : 1.0)]) {
            commands.add({'command': 'setKeyframe', 'params': {'clipId': '\$$n.clipId', 'property': 'scale', 'clipTimeSec': t, 'value': fill * k}});
          }
        }
      }
      var error = c.edit('batch', {'commands': commands});
      if (error != null) return error;
      if (ready.length > 1) {
        error = c.edit('batch', {
          'commands': [
            for (var i = first; i + 1 < first + ready.length; i++)
              {'command': 'setTransition', 'params': {'clipId': c.project.clips[i].id, 'type': 'dissolve', 'durationSec': .5}}
          ]
        });
        if (error != null) return error;
      }
      final words = <({String text, double start, double end})>[];
      if (voice) {
        for (final (i, s) in ready.indexed) {
          if (s.voice.trim().isEmpty) continue;
          final clip = c.project.clips[first + i], from = clip.startUs + (i == 0 ? 300000 : 550000);
          final room = clip.endUs - from - 200000;
          final path = c.app.projectFile(c.draftId, 'voice_${DateTime.now().microsecondsSinceEpoch}.wav'), uri = Uri.file(path).toString();
          var marks = const <int>[], long = 0;
          if (note == null) {
            try {
              marks = await Media.speak(s.voice, path, language, 1, 1);
              long = (await Media.probe(uri)).durationUs;
            } on PlatformException catch (e) {
              note = 'There is no voice over: ${e.message ?? 'it could not be made'}. The clips${captions ? ', captions' : ''} and the rest are on the timeline. '
                  'Check the voice under Text-to-speech in the settings of your phone, or record your own voice.';
            }
          }
          if (note != null) {
            // Without a voice the words are spread over the scene.
            final parts = s.voice.trim().split(RegExp(r'\s+')), each = math.min(450000, room ~/ parts.length);
            for (final (k, w) in parts.indexed) {
              words.add((text: w, start: (from + k * each) / 1e6, end: (from + (k + 1) * each) / 1e6));
            }
            continue;
          }
          // A little faster when the sentence is longer than its scene.
          if (long > room) marks = await Media.speak(s.voice, path, language, math.min(1.6, long / room + .05), 1);
          error = await c.addSound(uri, atUs: from);
          if (error != null) return error;
          final end = c.selected?.endUs ?? clip.endUs;
          for (var k = 0; k + 2 < marks.length; k += 3) {
            words.add((
              text: s.voice.substring(marks[k], marks[k + 1]),
              start: (from + marks[k + 2]) / 1e6,
              end: math.min((from + (k + 5 < marks.length ? marks[k + 5] : marks[k + 2] + 450000)) / 1e6, end / 1e6),
            ));
          }
        }
        if (note != null) {
          final louder = [
            for (final (i, s) in ready.indexed)
              if (infos[i].type == 'video' && s.voice.isNotEmpty) {'command': 'setClipProperties', 'params': {'clipId': c.project.clips[first + i].id, 'volume': 1.0}}
          ];
          if (louder.isNotEmpty) error = c.edit('batch', {'commands': louder});
          if (error != null) return error;
        }
        if (captions && words.isNotEmpty) {
          error = c.addCaptions(words);
          if (error != null) return error;
        }
      }
      if (song && !c.project.all.any((k) => k.isAudio && k.source.contains('/sounds/music_'))) {
        error = await c.addSound(await c.app.soundFile('music_$music'), music: true);
        if (error != null) return error;
        final id = c.selectedId;
        error = c.edit('setSound', {'clipId': id, 'duck': true}) ?? c.edit('setClipProperties', {'clipId': id, 'volume': .45});
      }
      return error;
    });
    busy = null;
    if (result == null) placed = true;
    error = result;
    _tell();
    return result;
  }

  @override
  void dispose() {
    _closed = true;
    super.dispose();
  }
}

/// "\$2.40", or "under 1 cent".
String dollars(double v) => v == 0 ? r'$0' : v < .01 ? 'under 1 cent' : '\$${v.toStringAsFixed(2)}';
