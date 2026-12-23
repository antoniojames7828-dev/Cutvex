import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'engine.dart';
import 'media.dart';
import 'project.dart';

class Draft {
  final String id;
  final Project project;
  final DateTime edited;
  final String coverPath;
  const Draft(this.id, this.project, this.edited, this.coverPath);
}

/// Saved projects on this phone, the theme choice and what start-up found out.
class AppState extends ChangeNotifier {
  late final Directory root;
  late final Directory cache;
  int maxShortSide = 1080;
  bool white = false;
  List<Draft> drafts = const [];

  /// The start-up work shown by the splash screen's loading bar.
  Future<void> warmUp() async {
    root = await getApplicationDocumentsDirectory();
    cache = await getTemporaryDirectory();
    CutvexEngine().close(); // loads the native library before the first edit
    final settings = File('${root.path}/settings.json');
    if (settings.existsSync()) {
      try {
        white = (jsonDecode(settings.readAsStringSync()) as Map)['white'] == true;
      } catch (_) {}
    }
    try {
      maxShortSide = await Media.maxShortSide();
    } catch (_) {}
    reload();
  }

  void setWhite(bool v) {
    white = v;
    File('${root.path}/settings.json').writeAsStringSync(jsonEncode({'white': v}));
    notifyListeners();
  }

  Directory get _projects => Directory('${root.path}/projects');
  String draftPath(String id) => '${_projects.path}/$id/draft.json';
  String coverPath(String id) => '${_projects.path}/$id/cover.jpg';

  String newDraftId() {
    final id = DateTime.now().microsecondsSinceEpoch.toString();
    Directory('${_projects.path}/$id').createSync(recursive: true);
    return id;
  }

  void reload() {
    final found = <Draft>[];
    if (_projects.existsSync()) {
      for (final d in _projects.listSync().whereType<Directory>()) {
        final id = d.uri.pathSegments.lastWhere((s) => s.isNotEmpty);
        for (final file in [File(draftPath(id)), File('${draftPath(id)}.bak')]) {
          if (!file.existsSync()) continue;
          try {
            final p = Project.fromJson(jsonDecode(file.readAsStringSync()) as Map<String, dynamic>);
            if (p.clips.isNotEmpty) found.add(Draft(id, p, file.lastModifiedSync(), coverPath(id)));
            break;
          } catch (_) {
            // Damaged: try the backup copy next.
          }
        }
      }
    }
    found.sort((a, b) => b.edited.compareTo(a.edited));
    drafts = found;
    notifyListeners();
  }

  void delete(String id) {
    final d = Directory('${_projects.path}/$id');
    if (d.existsSync()) d.deleteSync(recursive: true);
    reload();
  }
}
