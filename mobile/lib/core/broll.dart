import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import 'editor_controller.dart';
import 'media.dart';
import 'server.dart';
import 'smart.dart';

/// A free clip from a site like Pixabay, with the name of who made it.
class Film {
  final String id, url, thumb, by, page, from;
  final int seconds, bytes;
  Film(Map<String, dynamic> m)
      : id = m['id'] as String, url = m['url'] as String, thumb = m['thumb'] as String? ?? '', by = m['by'] as String? ?? '', page = m['page'] as String? ?? '',
        from = m['from'] as String, seconds = (m['seconds'] as num).round(), bytes = (m['bytes'] as num?)?.round() ?? 0;
}

/// A moment that is better shown than told.
class Moment {
  final double start, seconds;
  final String search;
  final List<Film> films;
  int pick = 0;
  bool on = true;
  Moment(Map<String, dynamic> m)
      : start = (m['start'] as num).toDouble(), seconds = (m['seconds'] as num).toDouble(), search = m['search'] as String,
        films = [for (final f in m['clips'] as List) Film((f as Map).cast<String, dynamic>())];
  Film get film => films[pick];
}

/// B-roll: free footage laid over the moments that somebody talks about.
class Broll extends ChangeNotifier {
  final EditorController c;
  Broll(this.c);
  List<Moment> moments = [];
  String? busy, said;
  bool _closed = false;

  void _tell([String? now]) {
    busy = now;
    if (!_closed) notifyListeners();
  }

  Future<void> find() async {
    if (busy != null) return;
    final lines = [for (final k in c.captions) (start: k.startUs / 1e6, end: k.endUs / 1e6, text: k.text.replaceAll('\n', ' '))];
    if (lines.isEmpty) {
      said = 'Make captions first: tap Captions, then Create captions. The AI reads them to know what is said.';
      _tell();
      return;
    }
    said = null;
    _tell('Reading what is said...');
    try {
      moments = [for (final m in await c.app.studio.broll(lines.take(400).toList(), c.project.aspect < 1, c.app.model('text').id)) Moment(m)];
      if (moments.isEmpty) said = 'No free footage was found for this video.';
    } on ServerException catch (e) {
      said = e.message;
    }
    _tell();
  }

  void change(Moment m, {bool? on, int step = 0}) {
    m
      ..on = on ?? m.on
      ..pick = (m.pick + step) % m.films.length;
    _tell();
  }

  /// Downloads the chosen clips and lays them over the video, silent and filling the picture. One step back takes all away.
  Future<void> place() async {
    final all = [for (final m in moments) if (m.on) m];
    if (busy != null || all.isEmpty) return;
    said = null;
    final files = <(Moment, MediaInfo)>[];
    try {
      for (final (i, m) in all.indexed) {
        _tell('Getting clip ${i + 1} of ${all.length}...');
        final to = File(c.app.projectFile(c.draftId, 'broll_${m.film.id.replaceAll(RegExp(r'[^a-z0-9-]'), '')}.mp4'));
        if (!to.existsSync()) {
          final part = File('${to.path}.part');
          await StudioServer.download(m.film.url, part);
          part.renameSync(to.path);
        }
        files.add((m, await Media.probe(Uri.file(to.path).toString())));
        if (_closed) return;
      }
    } on ServerException catch (e) {
      said = e.message;
      return _tell();
    } catch (_) {
      said = 'A clip could not be saved or read on this phone. Nothing was changed.';
      return _tell();
    }
    _tell('Putting them on the timeline...');
    said = await c.asOne(() async {
      for (final (m, f) in files) {
        final from = (m.start * 1e6).round(), long = [(m.seconds * 1e6).round(), f.durationUs, c.project.durationUs - from].reduce(math.min);
        if (long < 500000) continue;
        final a = f.width / f.height, canvas = c.project.aspect;
        final error = c.edit('batch', {
          'commands': [
            {
              'command': 'addClip',
              'params': {
                'type': 'video', 'source': f.uri, 'width': f.width, 'height': f.height, 'sourceDurationSec': f.durationUs / 1e6, 'hasAudio': f.hasAudio,
                'durationSec': long / 1e6, 'startSec': from / 1e6, 'underTexts': true,
              }
            },
            {'command': 'setClipProperties', 'params': {'clipId': r'$0.clipId', 'scale': math.max(a / canvas, canvas / a), 'muted': true}},
          ]
        });
        if (error != null) return error;
      }
      return null;
    });
    if (said == null) {
      _credit(all);
      said = 'Added. Each clip can be moved, cut or deleted, and Undo takes them all away.';
      moments = [];
    }
    _tell();
  }

  File get _file => File(c.app.projectFile(c.draftId, 'credits.json'));

  void _credit(List<Moment> all) => _file.writeAsStringSync(jsonEncode({...credits, for (final m in all) '${m.film.by} on ${m.film.from}: ${m.film.page}'}.toList()));

  /// Who made the clips of this project, to name under the finished video.
  List<String> get credits {
    try {
      return (jsonDecode(_file.readAsStringSync()) as List).cast<String>();
    } catch (_) {
      return const [];
    }
  }

  @override
  void dispose() {
    _closed = true;
    super.dispose();
  }
}
