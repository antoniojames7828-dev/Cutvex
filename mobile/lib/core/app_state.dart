import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter/services.dart' show rootBundle;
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
  bool hevc = false;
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
        final m = jsonDecode(settings.readAsStringSync()) as Map;
        white = m['white'] == true;
        server = m['server'] as String? ?? '';
        password = m['password'] as String? ?? '';
      } catch (_) {}
    }
    try {
      final can = await Media.capabilities();
      maxShortSide = can.shortSide;
      hevc = can.hevc;
    } catch (_) {}
    reload();
  }

  void setWhite(bool v) {
    white = v;
    _saveSettings();
  }

  /// Your own Cutvex server for the paid AI tools. The AI keys stay there, never in the app.
  String server = '', password = '';
  void setServer(String address, String secret) {
    server = address.trim().replaceFirst(RegExp(r'/+$'), '');
    password = secret.trim();
    _saveSettings();
  }

  void _saveSettings() {
    File('${root.path}/settings.json').writeAsStringSync(
        jsonEncode({'white': white, if (server.isNotEmpty) 'server': server, if (password.isNotEmpty) 'password': password}));
    notifyListeners();
  }

  Directory get _projects => Directory('${root.path}/projects');
  String draftPath(String id) => '${_projects.path}/$id/draft.json';
  String coverPath(String id) => '${_projects.path}/$id/cover.jpg';

  /// A file that lives and dies with the project.
  String projectFile(String id, String name) => '${_projects.path}/$id/$name';

  String keep(String id, String path, String name) {
    final to = projectFile(id, '${DateTime.now().millisecondsSinceEpoch}_${name.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_')}');
    File(path).copySync(to);
    return to;
  }

  /// Present once the user has designed a cover, which must then not be replaced.
  File ownCover(String id) => File(projectFile(id, 'cover.own'));

  String newDraftId() {
    final id = DateTime.now().microsecondsSinceEpoch.toString();
    Directory('${_projects.path}/$id').createSync(recursive: true);
    return id;
  }

  /// A cover was rewritten under the same name: Flutter would go on showing the old one from memory.
  void coverChanged() {
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
    reload();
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

  /// Fonts the user has added: file path to name.
  Map<String, String> get fonts {
    final d = Directory('${root.path}/fonts');
    if (!d.existsSync()) return const {};
    return {
      for (final f in d.listSync().whereType<File>())
        f.path: f.uri.pathSegments.last.replaceFirst(RegExp(r'\.[^.]+$'), '')
    };
  }

  String addFont(String path, String name) {
    final to = '${root.path}/fonts/$name';
    Directory('${root.path}/fonts').createSync(recursive: true);
    File(path).copySync(to);
    return to;
  }

  /// Library sounds are packed inside the app; the engine needs them as files.
  Future<String> soundFile(String name) async {
    final f = File('${root.path}/sounds/$name.m4a');
    if (!f.existsSync()) {
      f.parent.createSync(recursive: true);
      final data = await rootBundle.load('assets/sounds/$name.m4a');
      f.writeAsBytesSync(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes));
    }
    return Uri.file(f.path).toString();
  }

  void delete(String id) {
    final d = Directory('${_projects.path}/$id');
    if (d.existsSync()) d.deleteSync(recursive: true);
    reload();
  }
}
