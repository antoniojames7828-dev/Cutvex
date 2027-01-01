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
    server = homeServer;
    root = await getApplicationDocumentsDirectory();
    cache = await getTemporaryDirectory();
    CutvexEngine().close(); // loads the native library before the first edit
    final settings = File('${root.path}/settings.json');
    if (settings.existsSync()) {
      try {
        final m = jsonDecode(settings.readAsStringSync()) as Map;
        white = m['white'] == true;
        server = m['server'] as String? ?? '';
        if (server.isEmpty) server = homeServer;
        password = m['password'] as String? ?? '';
        account = m['account'] as String? ?? '';
        _verifier = m['signingIn'] as String? ?? '';
        chosen = ((m['models'] as Map?) ?? const {}).cast<String, String>();
        shares = m['shares'] == true;
        signInOpen = m['signInOpen'] as bool?;
        works = (m['works'] as List?)?.cast<String>().toSet();
        cloud = m['cloud'] == true;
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

  /// The Cutvex server. The AI keys stay there, never in the app. The password is the session of an account, or what the owner typed.
  String server = '', password = '';
  void setServer(String address, String secret) {
    server = address.trim().replaceFirst(RegExp(r'/+$'), '');
    password = secret.trim();
    account = '';
    _saveSettings();
  }

  /// The address built into a version for the app store, so that nobody has to type one.
  static const homeServer = String.fromEnvironment('CUTVEX_SERVER');

  /// Signing in with Google is switched off: for now the AI is only for the owner, whose phone knows the password of the server.
  /// Phones without it never ask the server for anything. Build with CUTVEX_SIGN_IN=yes to open it again; the tests do so here.
  static bool signIn = const String.fromEnvironment('CUTVEX_SIGN_IN') == 'yes';

  /// Whether the AI is for this phone at all.
  bool get hasAi => studio.isSet || signIn;

  /// The account that is signed in, or empty.
  String account = '';
  String _verifier = '';

  /// Opens Google's page in the browser. The app itself never sees a password.
  Future<void> beginSignIn(String address) async {
    final at = address.trim().replaceFirst(RegExp(r'/+$'), '');
    final can = await StudioServer(at, '-').signsIn();
    signInOpen = can.open;
    works = can.works ?? works;
    notifyListeners();
    if (!can.open) throw const ServerException('Signing in opens soon. You can already edit your videos without it.');
    final r = math.Random.secure();
    server = at;
    _verifier = base64Url.encode([for (var i = 0; i < 36; i++) r.nextInt(256)]);
    _write(); // Android may close the app while the browser is open
    await Media.openLink('$at/v1/signin/start?challenge=${await Media.fingerprint(_verifier)}');
  }

  /// Called whenever the app comes to the front. Returns what to tell, or null when nobody was signing in.
  Future<String?> finishSignIn() async {
    final link = await Media.takeLink();
    if (!signIn) return null;
    final code = link == null ? null : Uri.tryParse(link)?.queryParameters['code'];
    if (code == null || _verifier.isEmpty) return null;
    final secret = _verifier;
    _verifier = '';
    try {
      final r = await StudioServer(server, '-', studio.device).exchange(code, secret);
      account = r.email;
      password = r.session;
      _saveSettings();
      await loadModels();
      return modelsError ?? 'Signed in as ${r.email}';
    } on ServerException catch (e) {
      _write();
      return e.message;
    }
  }

  /// Whether signing in is open, and which tools work after it. Null until the answer has come.
  bool? signInOpen;
  Set<String>? works;

  /// Asks quietly what the AI can do, so that only that is shown.
  Future<void> lookAround() async {
    if (studio.isSet) return models == null ? loadModels() : null;
    if (server.isEmpty || !signIn) {
      signInOpen = false;
      return;
    }
    try {
      final can = await StudioServer(server, '-').signsIn();
      signInOpen = can.open;
      works = can.works;
      _saveSettings();
    } on ServerException {
      // No internet: what was known before stays.
    }
  }

  /// Whether a tool works: 'idea', 'picture' or 'voice'. Null while nobody knows.
  bool? can(String tool) {
    if (studio.isSet) {
      if (models == null) return null;
      bool has(String kind) => models!.any((m) => m.kind == kind && m.ready && !m.locked);
      return switch (tool) { 'idea' => has('text') && has('video'), 'picture' => has('image'), _ => has('text') };
    }
    if (!signIn) return false;
    if (signInOpen == null) return null;
    return signInOpen! && (works?.contains(tool) ?? true);
  }

  void signOut() {
    account = password = '';
    models = modelsError = null;
    footage = cloud = false;
    _saveSettings();
  }

  /// What else the server offers besides the models.
  bool footage = false, cloud = false;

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

  /// The same for the hidden owner page, with every detail.
  String? modelsDetail;

  /// The model chosen for text, image and video.
  Map<String, String> chosen = {};

  Future<void> loadModels() async {
    modelsError = null;
    if (!studio.isSet) {
      models = null;
      return;
    }
    try {
      final found = await studio.look(), all = found.models;
      footage = found.footage;
      cloud = found.cloud;
      if (!const ['text', 'image', 'video', 'animate'].every((k) => all.any((m) => m.kind == k))) {
        throw const ServerException('Your server runs an older version of Cutvex. Open it at your host and deploy it again.');
      }
      models = all;
      _write();
    } on ServerException catch (e) {
      models = null;
      modelsError = e.message;
      modelsDetail = e.detail;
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
        jsonEncode({'white': white, if (timelineShare != kTimeline) 'timelineSize': timelineShare, if (kept.isNotEmpty) 'kept': kept, if (server.isNotEmpty) 'server': server, if (password.isNotEmpty) 'password': password, if (account.isNotEmpty) 'account': account, if (_verifier.isNotEmpty) 'signingIn': _verifier, if (chosen.isNotEmpty) 'models': chosen, if (shares) 'shares': true, if (signInOpen != null && server.isNotEmpty) 'signInOpen': signInOpen, if (works != null) 'works': works!.toList(), if (cloud) 'cloud': true, if (server.isNotEmpty && _device.isNotEmpty) 'device': _device}));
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
