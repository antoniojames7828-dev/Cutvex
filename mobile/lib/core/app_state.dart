import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:path_provider/path_provider.dart';

import 'engine.dart';
import 'media.dart';
import 'project.dart';
import 'server.dart';

class Draft {
  final String id;
  final Project project;
  final DateTime edited;
  final String coverPath;
  const Draft(this.id, this.project, this.edited, this.coverPath);
}

/// The part of the screen height that the timeline has at first.
const kTimeline = .25;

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
        chosen = ((m['models'] as Map?) ?? const {}).cast<String, String>();
        shares = m['shares'] == true;
        _device = m['device'] as String? ?? '';
        timelineShare = ((m['timelineSize'] as num?) ?? timelineShare).toDouble();
        kept = ((m['kept'] as Map?) ?? const {}).map((k, v) => MapEntry(k as String, (v as List).toList()));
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

  /// How much of the editor's height the timeline has. The user can drag its edge.
  double timelineShare = kTimeline;
  void setTimelineShare(double v) {
    timelineShare = v;
    _write();
  }

  /// What the user saved in each panel (effects, transitions, filters, caption styles), newest first.
  Map<String, List<dynamic>> kept = {};
  void keepIn(String panel, Object? what, {required bool on}) {
    final all = [...?kept[panel]]..removeWhere((x) => jsonEncode(x) == jsonEncode(what));
    kept = {...kept, panel: [if (on) what, ...all]};
    _saveSettings();
  }

  /// Your own Cutvex server for the paid AI tools. The AI keys stay there, never in the app.
  String server = '', password = '';
  void setServer(String address, String secret) {
    server = address.trim().replaceFirst(RegExp(r'/+$'), '');
    password = secret.trim();
    _saveSettings();
  }

  /// The user has read what is sent to the AI companies and agreed.
  bool shares = false;
  void agreeToShare() {
    shares = true;
    _saveSettings();
  }

  String _device = '';
  StudioServer get studio {
    if (_device.isEmpty) {
      final r = math.Random.secure();
      _device = List.generate(20, (_) => r.nextInt(36).toRadixString(36)).join();
      if (server.isNotEmpty) _write();
    }
    return StudioServer(server, password, _device);
  }

  /// The models of the server, once it has answered.
  List<AiModel>? models;
  String? modelsError;

  /// The model chosen for text, image and video.
  Map<String, String> chosen = {};

  Future<void> loadModels() async {
    modelsError = null;
    if (!studio.isSet) {
      models = null;
      return;
    }
    try {
      final all = await studio.status();
      if (!const ['text', 'image', 'video', 'animate'].every((k) => all.any((m) => m.kind == k))) {
        throw const ServerException('Your server runs an older version of Cutvex. Open it at your host and deploy it again.');
      }
      models = all;
    } on ServerException catch (e) {
      models = null;
      modelsError = e.message;
    }
    notifyListeners();
  }

  /// The chosen model of a kind, or else the first that is ready, free ones first. A locked one only when there is no other.
  AiModel model(String kind) {
    final all = [for (final m in models ?? kModels) if (m.kind == kind) m];
    final open = all.where((m) => !m.locked);
    return open.where((m) => m.id == chosen[kind]).firstOrNull ?? open.where((m) => m.ready).firstOrNull ?? open.firstOrNull ?? all.first;
  }

  void chooseModel(AiModel m) {
    chosen = {...chosen, m.kind: m.id};
    _saveSettings();
  }

  void _saveSettings() {
    _write();
    notifyListeners();
  }

  void _write() {
    File('${root.path}/settings.json').writeAsStringSync(
        jsonEncode({'white': white, if (timelineShare != kTimeline) 'timelineSize': timelineShare, if (kept.isNotEmpty) 'kept': kept, if (server.isNotEmpty) 'server': server, if (password.isNotEmpty) 'password': password, if (chosen.isNotEmpty) 'models': chosen, if (shares) 'shares': true, if (server.isNotEmpty && _device.isNotEmpty) 'device': _device}));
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
            if (p.clips.isNotEmpty || File(projectFile(id, 'creation.json')).existsSync()) found.add(Draft(id, p, file.lastModifiedSync(), coverPath(id)));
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

  /// Any other file packed inside the app, for the renderer.
  Future<String> assetFile(String name) async {
    final f = File('${cache.path}/assets/$name');
    if (!f.existsSync()) {
      f.parent.createSync(recursive: true);
      final data = await rootBundle.load('assets/$name');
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
