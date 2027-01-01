import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/app_state.dart';
import '../core/look.dart';
import '../core/templates.dart' show kTemplates;
import '../core/media.dart';
import '../core/project.dart' as p;
import '../core/template_kit.dart';
import 'ai_screen.dart' show AiPage;
import 'backup_screen.dart';
import 'editor.dart';
import 'gallery.dart';
import 'owner_screen.dart';
import 'templates_screen.dart';
import 'tools_screen.dart';

class HomeScreen extends StatefulWidget {
  final AppState state;
  const HomeScreen({super.key, required this.state});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _signedIn();
    _s.lookAround(); // so that only what works is shown
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _signedIn();
  }

  /// The browser may just have come back from signing in.
  Future<void> _signedIn() async {
    try {
      final said = await _s.finishSignIn();
      if (said != null && mounted) toast(context, said);
    } on PlatformException catch (_) {
      // Nobody was signing in.
    } on MissingPluginException catch (_) {
      // Tests have no Android behind them.
    }
  }

  /// Seven quick taps on the logo open the setup of the person who runs the server. Nobody else needs to know.
  static const _owner = String.fromEnvironment('CUTVEX_OWNER') != 'no';
  int _knocks = 0;
  DateTime _knocked = DateTime(0);
  void _knock() {
    final now = DateTime.now();
    _knocks = now.difference(_knocked).inMilliseconds < 4000 ? _knocks + 1 : 1;
    _knocked = now;
    if (!_owner || _knocks < 7) return;
    _knocks = 0;
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => OwnerScreen(_s)));
  }

  int _tab = 0;
  bool _picking = false;
  AppState get _s => widget.state;

  Future<void> _newVideo({String? hint}) async {
    if (_picking) return;
    _picking = true;
    try {
      final uris = await GalleryScreen.open(context);
      if (uris.isEmpty || !mounted) return;
      await _open(_s.newDraftId(), uris: uris, hint: hint);
    } on PlatformException catch (e) {
      if (mounted) toast(context, e.message ?? 'The gallery could not be opened');
    } finally {
      _picking = false;
    }
  }

  /// Template first, then the files, then the editor.
  Future<void> _template() async {
    if (_picking) return;
    _picking = true;
    try {
      final t = await TemplatesScreen.open(context, _s);
      if (t == null || !mounted) return;
      final uris = await GalleryScreen.open(context);
      if (uris.isEmpty || !mounted) return;
      await _open(_s.newDraftId(), uris: uris, template: t);
    } on PlatformException catch (e) {
      if (mounted) toast(context, e.message ?? 'The gallery could not be opened');
    } finally {
      _picking = false;
    }
  }

  Future<void> _open(String id, {List<String> uris = const [], String? hint, AiPage? ai, VideoTemplate? template}) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => EditorScreen(state: _s, draftId: id, importUris: uris, hint: hint, ai: ai, template: template)));
    // Nothing could be imported: leave no empty project behind.
    _s.reload();
    if (!_s.drafts.any((d) => d.id == id)) _s.delete(id);
  }

  Future<void> _confirmDelete(Draft d) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Delete this project?'),
        content: const Text('Your photos, videos and exports stay in the gallery. This cannot be undone.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Keep')),
          TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Delete')),
        ],
      ),
    );
    if (yes == true) _s.delete(d.id);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: _s,
        builder: (context, _) {
          final look = Look.of(_s.white);
          return AnnotatedRegion<SystemUiOverlayStyle>(
            value: _s.white ? SystemUiOverlayStyle.dark : SystemUiOverlayStyle.light,
            child: Scaffold(
              backgroundColor: look.bg,
              body: SafeArea(
                bottom: false,
                child: switch (_tab) { 0 => _studio(look), 1 => _assets(look), _ => _projects(look) },
              ),
              bottomNavigationBar: _menu(look),
            ),
          );
        },
      );

  // --------------------------------------------------------------- Studio

  Widget _studio(Look k) => ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 24), children: [
        Row(children: [
          GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _knock,
              child: const Padding(padding: EdgeInsets.symmetric(vertical: 8), child: CutvexLogo(size: 34))),
          const SizedBox(width: 10),
          Expanded(
            child: Text('Cutvex',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: k.text)),
          ),
          _themeSwitch(k),
        ]),
        const SizedBox(height: 22),
        IntrinsicHeight(child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(
            child: _BigCard(
              title: 'New Video',
              text: 'From your gallery',
              icon: Icons.add_rounded,
              gradient: kBrand,
              onTap: _newVideo,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: _BigCard(
              title: 'Make with AI',
              text: _s.hasAi ? 'Say what you want' : 'Coming soon',
              icon: Icons.auto_awesome_rounded,
              color: k.card,
              border: k.line,
              ink: k.text,
              onTap: () => _open(_s.newDraftId(), ai: AiPage.home),
            ),
          ),
        ])),
        const SizedBox(height: 12),
        IntrinsicHeight(child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(child: _wide('Templates', '${kTemplates.length} designs', Icons.dashboard_customize_rounded, k, _template)),
          if (_s.can('idea') != false) ...[const SizedBox(width: 12), Expanded(child: _wide('AI video', 'From an idea', Icons.movie_filter_rounded, k, () => _open(_s.newDraftId(), ai: AiPage.idea)))],
        ])),
        const SizedBox(height: 26),
        Row(children: [
          Expanded(child: _title('Quick tools', k)),
          TextButton(
              onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ToolsScreen(File('${widget.state.root.path}/speed.json')))),
              child: const Text('All 100 tools')),
        ]),
        const SizedBox(height: 12),
        GridView.count(
          crossAxisCount: 3,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 10,
          crossAxisSpacing: 10,
          childAspectRatio: 1.25,
          children: [
            _tool('Trim', Icons.content_cut_rounded, k,
                () => _newVideo(hint: 'Tap a clip, then drag its white edges to trim it.')),
            _tool('Split', Icons.vertical_split_rounded, k,
                () => _newVideo(hint: 'Move the timeline to a point, then tap Split.')),
            _tool('Text', Icons.title_rounded, k,
                () => _newVideo(hint: 'Tap Add text under the timeline.')),
            _tool('Audio', Icons.music_note_rounded, k,
                () => _newVideo(hint: 'Tap Add audio under the timeline.')),
            _tool('Speed', Icons.speed_rounded, k,
                () => _newVideo(hint: 'Tap a clip, then Speed in the bar below.')),
            _tool('Captions', Icons.closed_caption_rounded, k,
                () => _newVideo(hint: 'Tap Captions in the bar below. They are made on your phone.')),
          ],
        ),
        const SizedBox(height: 26),
        _title('Recent projects', k),
        const SizedBox(height: 12),
        if (_s.drafts.isEmpty)
          Text('Projects you start are saved here automatically.', style: TextStyle(color: k.dim))
        else
          _draftGrid(_s.drafts.take(4).toList(), k),
      ]);

  Widget _wide(String name, String about, IconData icon, Look k, VoidCallback onTap) => Material(
        color: k.card,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: BorderSide(color: k.line)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 13, 10, 13),
            child: Row(children: [
              Icon(icon, color: kPink, size: 25),
              const SizedBox(width: 11),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(name, style: TextStyle(fontWeight: FontWeight.w700, color: k.text)),
                  Text(about, style: TextStyle(fontSize: 12, color: k.dim)),
                ]),
              ),
            ]),
          ),
        ),
      );

  Widget _title(String t, Look k) =>
      Text(t, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: k.text));

  Widget _themeSwitch(Look k) {
    Widget half(String label, bool white) => Semantics(
          button: true,
          selected: _s.white == white,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => _s.setWhite(white),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
              decoration: BoxDecoration(
                color: _s.white == white ? k.text : Colors.transparent,
                borderRadius: BorderRadius.circular(18),
              ),
              child: Text(label,
                  style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: _s.white == white ? k.bg : k.dim)),
            ),
          ),
        );
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(color: k.card, borderRadius: BorderRadius.circular(21)),
      child: Row(children: [half('Black', false), half('White', true)]),
    );
  }

  Widget _tool(String name, IconData icon, Look k, VoidCallback onTap) => Material(
        color: k.card,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: FittedBox(fit: BoxFit.scaleDown, child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, color: kBlue),
            const SizedBox(height: 7),
            Text(name,
                style: TextStyle(
                    fontSize: 13, fontWeight: FontWeight.w600, color: k.text)),
          ])),
        ),
      );

  // ------------------------------------------------------------- Projects

  Widget _projects(Look k) => ListView(padding: const EdgeInsets.fromLTRB(16, 20, 16, 24), children: [
        Row(children: [
          Expanded(child: _title('Projects', k)),
          if (_s.cloud && _s.studio.isSet) // only when it works
            TextButton.icon(
                onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => BackupScreen(_s))),
                icon: const Icon(Icons.cloud_outlined, size: 19),
                label: const Text('Cloud backup')),
        ]),
        const SizedBox(height: 8),
        if (_s.drafts.isEmpty)
          Text('No projects yet. Start one with New Video in Studio.', style: TextStyle(color: k.dim))
        else
          _draftGrid(_s.drafts, k),
      ]);

  Widget _draftGrid(List<Draft> drafts, Look k) => GridView.count(
        crossAxisCount: 2,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        mainAxisSpacing: 14,
        crossAxisSpacing: 12,
        childAspectRatio: .86,
        children: [for (final d in drafts) _draftCard(d, k)],
      );

  Widget _draftCard(Draft d, Look k) => Semantics(
        button: true,
        label: 'Open project, ${p.clock(d.project.durationUs)}',
        child: GestureDetector(
          onTap: () => _open(d.id),
          onLongPress: () => _confirmDelete(d),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: Container(
                width: double.infinity,
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(color: k.card, borderRadius: BorderRadius.circular(16)),
                child: _picture(File(d.coverPath), k),
              ),
            ),
            const SizedBox(height: 7),
            Row(children: [
              Text(p.clock(d.project.durationUs),
                  style: TextStyle(fontWeight: FontWeight.w600, color: k.text)),
              const Spacer(),
              Semantics(
                label: 'Delete project',
                button: true,
                child: InkResponse(
                  onTap: () => _confirmDelete(d),
                  radius: 22,
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: Icon(Icons.delete_outline_rounded, size: 19, color: k.dim),
                  ),
                ),
              ),
            ]),
            Text(_when(d.edited), style: TextStyle(fontSize: 12, color: k.dim)),
          ]),
        ),
      );

  Widget _picture(File f, Look k) {
    if (!f.existsSync()) return Icon(Icons.movie_outlined, color: k.dim);
    // The key changes when the cover is rewritten, so an old picture is never shown.
    return Image.file(f,
        key: ValueKey('${f.path}${f.lastModifiedSync()}'),
        fit: BoxFit.cover,
        cacheWidth: 480,
        errorBuilder: (_, __, ___) => Icon(Icons.movie_outlined, color: k.dim));
  }

  static String _when(DateTime t) {
    final d = DateTime.now().difference(t);
    if (d.inMinutes < 1) return 'Edited just now';
    if (d.inHours < 1) return 'Edited ${d.inMinutes} min ago';
    if (d.inDays < 1) return 'Edited ${d.inHours} h ago';
    return 'Edited ${t.year}-${'${t.month}'.padLeft(2, '0')}-${'${t.day}'.padLeft(2, '0')}';
  }

  // --------------------------------------------------------------- Assets

  Widget _assets(Look k) {
    final sources = <String, Draft>{};
    for (final d in _s.drafts) {
      for (final c in d.project.clips) {
        sources.putIfAbsent(c.source, () => d);
      }
    }
    return ListView(padding: const EdgeInsets.fromLTRB(16, 20, 16, 24), children: [
      _title('Assets', k),
      const SizedBox(height: 6),
      Text(
          sources.isEmpty
              ? 'Photos and videos you use in projects show up here.'
              : 'Media from your projects. Tap one to start a new video with it.',
          style: TextStyle(color: k.dim)),
      const SizedBox(height: 14),
      GridView.count(
        crossAxisCount: 3,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        mainAxisSpacing: 8,
        crossAxisSpacing: 8,
        children: [
          for (final s in sources.keys)
            _AssetTile(
              key: ValueKey(s),
              source: s,
              cache: _s.cache,
              look: k,
              onTap: () => _open(_s.newDraftId(), uris: [s]),
            )
        ],
      ),
    ]);
  }

  Widget _menu(Look k) {
    Widget item(int i, String label, IconData icon) {
      final on = _tab == i;
      return Expanded(
        child: InkWell(
          onTap: () => setState(() => _tab = i),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 9),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Icon(icon, color: on ? k.text : k.dim),
              const SizedBox(height: 3),
              Text(label,
                  style: TextStyle(
                      fontSize: 12,
                      fontWeight: on ? FontWeight.w700 : FontWeight.w500,
                      color: on ? k.text : k.dim)),
            ]),
          ),
        ),
      );
    }

    return Material(
      color: k.bg,
      child: SafeArea(
        top: false,
        child: Container(
          decoration: BoxDecoration(border: Border(top: BorderSide(color: k.line))),
          child: Row(children: [
            item(0, 'Studio', Icons.auto_awesome_mosaic_rounded),
            item(1, 'Assets', Icons.photo_library_rounded),
            item(2, 'Projects', Icons.folder_rounded),
          ]),
        ),
      ),
    );
  }
}

class _BigCard extends StatelessWidget {
  final String title, text;
  final IconData icon;
  final Gradient? gradient;
  final Color? color, border;
  final Color ink;
  final VoidCallback onTap;
  const _BigCard(
      {required this.title,
      required this.text,
      required this.icon,
      required this.onTap,
      this.gradient,
      this.color,
      this.border,
      this.ink = Colors.white});

  @override
  Widget build(BuildContext context) => Material(
        color: Colors.transparent,
        child: Ink(
          decoration: BoxDecoration(
            gradient: gradient,
            color: color,
            border: border == null ? null : Border.all(color: border!),
            borderRadius: BorderRadius.circular(22),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(22),
            onTap: onTap,
            child: Container(
              constraints: const BoxConstraints(minHeight: 164),
              padding: const EdgeInsets.all(16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                Icon(icon, size: 34, color: ink),
                Padding(
                  padding: const EdgeInsets.only(top: 14),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(title, style: TextStyle(fontSize: 19, height: 1.15, fontWeight: FontWeight.w800, color: ink)),
                    const SizedBox(height: 4),
                    Text(text, style: TextStyle(fontSize: 13, color: ink)),
                  ]),
                ),
              ]),
            ),
          ),
        ),
      );
}

class _AssetTile extends StatefulWidget {
  final String source;
  final Directory cache;
  final Look look;
  final VoidCallback onTap;
  const _AssetTile(
      {super.key, required this.source, required this.cache, required this.look, required this.onTap});
  @override
  State<_AssetTile> createState() => _AssetTileState();
}

class _AssetTileState extends State<_AssetTile> {
  File? _file;

  @override
  void initState() {
    super.initState();
    final f = File('${widget.cache.path}/assets/${widget.source.hashCode}.jpg');
    if (f.existsSync()) {
      _file = f;
    } else {
      Media.thumbnails(widget.source, [0], [f.path], 240).then((_) {
        if (mounted && f.existsSync()) setState(() => _file = f);
      }, onError: (_) {});
    }
  }

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: 'Start a new video with this',
        child: GestureDetector(
          onTap: widget.onTap,
          child: Container(
            clipBehavior: Clip.antiAlias,
            decoration:
                BoxDecoration(color: widget.look.card, borderRadius: BorderRadius.circular(12)),
            child: _file == null
                ? Icon(Icons.image_outlined, color: widget.look.dim)
                : Image.file(_file!, fit: BoxFit.cover),
          ),
        ),
      );
}
