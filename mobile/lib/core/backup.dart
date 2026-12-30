import 'dart:convert';
import 'dart:io';

import 'app_state.dart';
import 'media.dart';
import 'server.dart';

/// One project that lies in the cloud.
class CloudProject {
  final String id, title;
  final DateTime? edited;
  final int bytes;
  CloudProject(Map<String, dynamic> m)
      : id = m['id'] as String, title = m['title'] as String, bytes = m['bytes'] as int, edited = DateTime.tryParse(m['edited'] as String);
}

/// Copies projects with all their videos, photos and sounds to the user's own cloud storage and back.
class Backup {
  final AppState app;
  Backup(this.app);

  static final _path = RegExp(r'^(file://|content://|/data/|/storage/)');

  /// Replaces every file name in a project, wherever it stands: clips, cleaned sound, fonts, masks.
  static Object? walk(Object? v, String Function(String) change) => switch (v) {
        String s => _path.hasMatch(s) ? change(s) : s,
        List l => [for (final x in l) walk(x, change)],
        Map m => {for (final e in m.entries) e.key as String: e.key == 'text' ? e.value : walk(e.value, change)},
        _ => v,
      };

  static String _uri(String s) => s.startsWith('/') ? Uri.file(s).toString() : s;

  /// Sends a project. Files that are there already are not sent again. [say] gets a line for the screen and the part that is done.
  Future<void> save(Draft d, void Function(String what, double? done) say) async {
    say('Looking at the files...', null);
    final studio = app.studio, draft = jsonDecode(File(app.draftPath(d.id)).readAsStringSync()) as Map<String, dynamic>;
    final found = <String>{};
    walk(draft, (s) {
      found.add(s);
      return s;
    });
    final cover = File(d.coverPath), own = app.ownCover(d.id).existsSync();
    if (cover.existsSync()) found.add(cover.path);
    final about = {for (final s in found) s: await Media.describe(_uri(s))};
    final files = {for (final a in about.values) a.name: a.bytes};
    // A name without a scheme was a plain path: it has to become one again.
    final packed = walk(draft, (s) => 'cutvex-file:${s.startsWith('/') ? 'path' : 'uri'}:${about[s]!.name}')! as Map<String, Object?>;
    final list = [for (final f in files.entries) {'name': f.key, 'bytes': f.value}];
    final send = ((await studio.cloudStart(d.id, list))['send'] as List).cast<Map<dynamic, dynamic>>();
    final total = send.fold<int>(0, (n, f) => n + files[f['name']]!);
    var before = 0;
    for (final (i, f) in send.indexed) {
      final name = f['name'] as String, from = _uri(about.entries.firstWhere((e) => e.value.name == name).key), size = files[name]!;
      void told(int sent) => say('Sending file ${i + 1} of ${send.length}. Keep Cutvex open.', total == 0 ? null : (before + sent) / total);
      told(0);
      await StudioServer.upload(f['url'] as String, size, (at, n) => Media.readPart(from, at, n), told);
      before += size;
    }
    say('Finishing...', null);
    await studio.cloudFinish(d.id, {
      'title': d.project.clips.isEmpty ? 'Project' : 'Project, ${d.project.clips.length} ${d.project.clips.length == 1 ? 'clip' : 'clips'}',
      'edited': d.edited.toIso8601String(), 'files': list,
      'draft': {...packed, if (cover.existsSync()) 'backupCover': about[cover.path]!.name, if (own) 'backupOwnCover': true},
    });
  }

  /// Brings a project back as a new one. What is on the phone is never overwritten.
  Future<void> restore(CloudProject p, void Function(String what, double? done) say) async {
    say('Asking the cloud...', null);
    final r = await app.studio.cloudFetch(p.id), files = (r['files'] as List).cast<Map<dynamic, dynamic>>();
    final id = app.newDraftId();
    try {
      final here = <String, String>{};
      var got = 0;
      for (final (i, f) in files.indexed) {
        final name = f['name'] as String;
        if (!RegExp(r'^[a-f0-9]{40}\.[a-z0-9]{2,5}$').hasMatch(name)) throw const ServerException('This backup cannot be read.');
        final to = File(app.projectFile(id, name));
        say('Fetching file ${i + 1} of ${files.length}. Keep Cutvex open.', p.bytes == 0 ? null : (got / p.bytes).clamp(0, 1));
        await StudioServer.download(f['url'] as String, to, (n) => say('Fetching file ${i + 1} of ${files.length}. Keep Cutvex open.', ((got += n) / p.bytes).clamp(0, 1)));
        here[name] = to.path;
      }
      final draft = _back(r['draft'], here)! as Map<String, dynamic>;
      final cover = draft.remove('backupCover') as String?, own = draft.remove('backupOwnCover') == true;
      if (cover != null && here[cover] != null) File(here[cover]!).renameSync(app.coverPath(id));
      if (own) app.ownCover(id).writeAsStringSync('');
      File(app.draftPath(id)).writeAsStringSync(jsonEncode(draft));
      app.reload();
      if (!app.drafts.any((d) => d.id == id)) throw const ServerException('This backup cannot be read.');
    } on FileSystemException {
      app.delete(id);
      throw const ServerException('The project could not be saved. Is there room on your phone?');
    } catch (_) {
      app.delete(id);
      rethrow;
    }
  }

  static Object? _back(Object? v, Map<String, String> here) => switch (v) {
        String s when s.startsWith('cutvex-file:') => _file(s.substring(12), here),
        List l => [for (final x in l) _back(x, here)],
        Map m => <String, dynamic>{for (final e in m.entries) e.key as String: _back(e.value, here)},
        _ => v,
      };

  static String _file(String s, Map<String, String> here) {
    final cut = s.indexOf(':'), path = here[s.substring(cut + 1)];
    if (path == null) throw const ServerException('This backup is not complete.');
    return s.startsWith('path') ? path : Uri.file(path).toString();
  }
}
