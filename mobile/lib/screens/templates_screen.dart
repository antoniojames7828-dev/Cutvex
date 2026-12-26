import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/app_state.dart';
import '../core/editor_controller.dart';
import '../core/engine.dart';
import '../core/look.dart';
import '../core/media.dart';
import '../core/project.dart' show ratioOf;
import '../core/template_kit.dart';
import '../core/templates.dart';
import 'parts.dart';

/// Draws the moving previews with the same renderer as real videos, one after the other and only for templates on the screen.
class TemplatePreviews {
  TemplatePreviews(this.app);
  final AppState app;
  static const frames = 16;
  Future<void> _last = Future.value();

  /// Pictures that suit a template best, by their name in assets/samples.
  static const _best = <String, List<Object>>{
    'bibleverse': ['church', 'mountains', 'sea'], 'morningprayer': ['mountains', 'flowers', 'church'], 'thankyougod': ['couple', 'road', 'sea', 'church'],
    'newyear': ['party', 'dancer', 'couple', 'concert', 'city'], 'memories': ['couple', 'beach', 'balloonsky', 'party', 'portrait', 'road'],
    'calendar': ['snowcabin', 'mountains', 'balloonsky', 'party', 'couple'], 'christmas': ['snowcabin', 'couple', 'party', 'portrait'],
    'filmstrip': ['couple', 'beach', 'road', 'balloonsky', 'sea'], 'giantword': ['flowers', 'dancer', 'beach', 'city'], 'logointro': ['portrait', 'cafe', 'food', 'city'],
    'baby': ['balloonsky', 'flowers', 'portrait', 'couple'], 'love': ['couple', 'sea', 'flowers', 'beach'], 'graduation': ['portrait', 'party', 'couple', 'balloonsky'],
    'sale': ['food', 'portrait', 'flowers', 'cafe'], 'invitation': ['party', 'dancer', 'concert'], 'cafe': ['cafe', 'food', 'cafe', 'flowers'],
    'matchday': ['boxer', 'concert', 'dancer', 'boxer', 'party'], 'pets': [6, 'flowers', 3, 'beach'], 'throwback': ['beach', 'couple', 'road', 'party', 'sea'],
    'nightout': ['night_portrait', 'concert', 'dancer', 'party', 'city', 'dancer'], 'podcast': ['portrait', 'night_portrait'],
    'topfive': ['beach', 'mountains', 'balloonsky', 'city', 'sea'], 'chatstory': ['cafe', 'portrait', 'city'], 'formum': ['portrait', 'flowers', 'couple', 'food'], 'carshow': ['road', 'city', 'night', 'road', 'mountains'],
    'birthday': [1, 5, 6, 3, 1], 'wedding': [5, 1, 2, 6, 5], 'food': [3, 7, 3, 1, 3], 'realestate': [7, 8, 7, 4, 7], 'fashion': [5, 1, 5, 4, 1],
    'business': [1, 4, 5, 7, 4], 'gym': [1, 0, 5, 4, 1], 'dance': [5, 4, 1, 4, 5, 1], 'gaming': [4, 1, 6, 5, 4], 'product': [6, 3, 6, 2], 'beforeafter': [8, 0],
    'quote': [0, 2], 'vlog': [2, 6, 4, 1], 'news': [4, 1, 0, 5], 'lyrics': [4, 5, 0, 2], 'motivation': [0, 1, 4, 5], 'gospel': [0, 8, 6, 0],
  };

  static (int, int) size(VideoTemplate t) {
    final a = ratioOf(t.ratio);
    return a >= 1 ? (270, (270 / a).round() ~/ 2 * 2) : ((288 * a).round() ~/ 2 * 2, 288);
  }

  /// The strip of small pictures, made once and kept.
  Future<File?> strip(VideoTemplate t, {required bool Function() wanted}) async {
    final file = File('${app.cache.path}/templates5/${t.id}.jpg');
    if (file.existsSync()) return file;
    final before = _last, done = Completer<void>();
    _last = done.future;
    await before;
    try {
      if (file.existsSync()) return file;
      if (!wanted()) return null; // scrolled away meanwhile
      file.parent.createSync(recursive: true);
      final media = [
        for (final n in _best[t.id] ?? [for (var i = 0; i < t.best; i++) (i * 2) % 9 as Object]) Footage('image', await app.assetFile('samples/$n.jpg'), n is int ? 600 : 480, n is int ? 800 : 480)
      ];
      final draft = File('${app.cache.path}/template_draft.json');
      for (final f in [draft, File('${draft.path}.bak')]) {
        if (f.existsSync()) f.deleteSync();
      }
      final engine = CutvexEngine();
      final Map<String, dynamic> project;
      try {
        engine.open(draft.path);
        engine.run('batch', {'commands': t.commands(media)});
        project = engine.run('getProject');
      } finally {
        engine.close();
      }
      final (w, h) = size(t);
      final long = project['durationUs'] as int;
      await Media.filmstrip(jsonEncode(project), [for (var i = 0; i < frames; i++) ((i + .5) * long / frames).round()], w, h, file.path);
      return file.existsSync() ? file : null;
    } on EngineException {
      return null;
    } on PlatformException {
      return null;
    } finally {
      done.complete();
    }
  }
}

/// A preview that moves while it is on the screen.
class TemplateMovie extends StatefulWidget {
  final TemplatePreviews previews;
  final VideoTemplate template;

  /// Fills the whole place; edges may be left out.
  final bool cover;
  const TemplateMovie(this.previews, this.template, {super.key, this.cover = false});
  @override
  State<TemplateMovie> createState() => _TemplateMovieState();
}

class _TemplateMovieState extends State<TemplateMovie> with SingleTickerProviderStateMixin {
  late final AnimationController _clock;
  ui.Image? _film;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _clock = AnimationController(vsync: this, duration: const Duration(milliseconds: 420 * TemplatePreviews.frames));
    _load();
  }

  Future<void> _load() async {
    final f = await widget.previews.strip(widget.template, wanted: () => mounted);
    if (!mounted) return;
    if (f == null) {
      setState(() => _failed = true);
      return;
    }
    final codec = await ui.instantiateImageCodec(await f.readAsBytes()), image = (await codec.getNextFrame()).image;
    codec.dispose();
    if (!mounted) {
      image.dispose();
      return;
    }
    setState(() => _film = image);
    unawaited(_clock.repeat());
  }

  @override
  void dispose() {
    _clock.dispose();
    _film?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _film == null
      ? Center(
          child: _failed
              ? Icon(Icons.auto_awesome_motion_rounded, color: Look.black.dim)
              : const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2)))
      : RepaintBoundary(child: CustomPaint(size: Size.infinite, painter: _Film(_film!, _clock, widget.cover)));
}

class _Film extends CustomPainter {
  final ui.Image film;
  final Animation<double> clock;
  final bool cover;
  _Film(this.film, this.clock, this.cover) : super(repaint: clock);

  @override
  void paint(Canvas canvas, Size size) {
    const n = TemplatePreviews.frames;
    final w = film.width / n, at = (clock.value * n).floor() % n;
    final fit = applyBoxFit(cover ? BoxFit.cover : BoxFit.contain, Size(w, film.height.toDouble()), size);
    final from = Alignment.center.inscribe(fit.source, Rect.fromLTWH(at * w, 0, w, film.height.toDouble()));
    canvas.drawImageRect(film, from, Alignment.center.inscribe(fit.destination, Offset.zero & size),
        Paint()..filterQuality = FilterQuality.medium);
  }

  @override
  bool shouldRepaint(_Film old) => old.film != film;
}

/// Every template. Gives back the one that was chosen.
class TemplatesScreen extends StatefulWidget {
  final AppState state;

  /// True when the chosen template will be used on a project that is already open.
  final bool inProject;
  const TemplatesScreen({super.key, required this.state, this.inProject = false});

  static Future<VideoTemplate?> open(BuildContext context, AppState state, {bool inProject = false}) =>
      Navigator.of(context).push<VideoTemplate>(MaterialPageRoute(builder: (_) => TemplatesScreen(state: state, inProject: inProject)));

  @override
  State<TemplatesScreen> createState() => _TemplatesScreenState();
}

class _TemplatesScreenState extends State<TemplatesScreen> {
  late final _previews = TemplatePreviews(widget.state);

  Future<void> _show(VideoTemplate t) async {
    final yes = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Look.black.card,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            SizedBox(
              height: MediaQuery.sizeOf(context).height * .5,
              child: AspectRatio(
                aspectRatio: ratioOf(t.ratio),
                child: ClipRRect(borderRadius: BorderRadius.circular(16), child: TemplateMovie(_previews, t)),
              ),
            ),
            const SizedBox(height: 14),
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Flexible(child: Text(t.name, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800))),
              if (t.premium) const Padding(padding: EdgeInsets.only(left: 8), child: _Premium()),
            ]),
            const SizedBox(height: 4),
            Text('${t.ratio}  ·  best with ${t.best} photos or videos', style: TextStyle(color: Look.black.dim)),
            if (t.premium) Text('Premium templates are free to try for now.', style: TextStyle(fontSize: 12.5, color: Look.black.dim)),
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              height: 50,
              child: FilledButton(
                style: FilledButton.styleFrom(backgroundColor: kBlue, foregroundColor: Colors.black),
                onPressed: () => Navigator.pop(context, true),
                child: Text(widget.inProject ? 'Use it for this video' : 'Choose photos and videos', style: const TextStyle(fontWeight: FontWeight.w700)),
              ),
            ),
            if (widget.inProject)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text('Texts, music and layers you have now are replaced. Undo brings them back.', style: TextStyle(fontSize: 12.5, color: Look.black.dim)),
              ),
          ]),
        ),
      ),
    );
    if (yes == true && mounted) Navigator.of(context).pop(t);
  }

  final _search = TextEditingController();
  String _group = 'All';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  List<VideoTemplate> get _found {
    final wish = _search.text.trim().toLowerCase(), ids = kTemplateGroups[_group];
    return [
      for (final t in kTemplates)
        if (wish.isEmpty ? ids == null || ids.contains(t.id) : '${t.name} ${t.about} ${kTemplateGroups.entries.where((g) => g.value.contains(t.id)).firstOrNull?.key}'.toLowerCase().contains(wish)) t
    ];
  }

  @override
  Widget build(BuildContext context) {
    final found = _found, wide = (MediaQuery.sizeOf(context).width - 34) / 2;
    // Two columns of different heights; each builds only what can be seen.
    Widget column(int side) {
      final mine = [for (final (i, t) in found.indexed) if (i % 2 == side) t];
      return SliverPadding(
        padding: EdgeInsets.only(left: side == 0 ? 12 : 5, right: side == 0 ? 5 : 12, bottom: 24),
        sliver: SliverList.builder(itemCount: mine.length, itemBuilder: (_, i) => _tile(mine[i], wide, (i + side).isEven)),
      );
    }

    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Column(children: [
          Row(children: [
            IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close_rounded, semanticLabel: 'Close templates')),
            const Text('Templates', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            const SizedBox(width: 12),
            Expanded(
              child: SizedBox(
                height: 38,
                child: TextField(
                  controller: _search,
                  onChanged: (_) => setState(() {}),
                  style: const TextStyle(fontSize: 14),
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(
                    isDense: true, filled: true, fillColor: Look.black.line, hintText: 'Search templates', contentPadding: EdgeInsets.zero,
                    prefixIcon: const Icon(Icons.search_rounded, size: 20),
                    suffixIcon: _search.text.isEmpty
                        ? null
                        : IconButton(padding: EdgeInsets.zero, onPressed: () => setState(_search.clear), icon: const Icon(Icons.close_rounded, size: 18, semanticLabel: 'Clear search')),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12),
          ]),
          if (_search.text.trim().isEmpty)
            SizedBox(
              height: 46,
              child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 10), children: [
                for (final g in ['All', ...kTemplateGroups.keys])
                  Padding(
                    padding: const EdgeInsets.only(right: 7),
                    child: ChoiceChip(label: Text(g), selected: g == _group, showCheckmark: false, visualDensity: VisualDensity.compact, onSelected: (_) => setState(() => _group = g)),
                  ),
              ]),
            ),
          const SizedBox(height: 4),
          Expanded(
            child: found.isEmpty
                ? const Center(child: Text('No template has that name'))
                : CustomScrollView(
                    key: ValueKey('$_group ${_search.text}'),
                    cacheExtent: 0, // previews are only made for what can be seen
                    slivers: [SliverCrossAxisGroup(slivers: [column(0), column(1)])],
                  ),
          ),
        ]),
      ),
    );
  }

  Widget _tile(VideoTemplate t, double wide, bool tall) => Semantics(
        button: true,
        label: '${t.name}${t.premium ? ', Premium' : ''}',
        excludeSemantics: true,
        onTap: () => _show(t),
        child: GestureDetector(
          onTap: () => _show(t),
          child: Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(
                width: double.infinity,
                height: wide * (ratioOf(t.ratio) >= 1 ? 1 / ratioOf(t.ratio) : tall ? 1.7 : 1.42),
                child: Stack(fit: StackFit.expand, children: [
                  Container(
                      clipBehavior: Clip.antiAlias,
                      decoration: BoxDecoration(color: Look.black.card, borderRadius: BorderRadius.circular(14)),
                      child: TemplateMovie(_previews, t, key: ValueKey(t.id), cover: true)),
                  Positioned(top: 7, right: 7, child: t.premium ? const _Premium() : const _Free()),
                ]),
              ),
              const SizedBox(height: 5),
              Text(t.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
              Text(t.about, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, height: 1.2, color: Look.black.dim)),
            ]),
          ),
        ),
      );
}

class _Free extends StatelessWidget {
  const _Free();
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
        decoration: BoxDecoration(color: const Color(0xCC101418), borderRadius: BorderRadius.circular(8)),
        child: const Text('Free', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: Colors.white)),
      );
}

class _Premium extends StatelessWidget {
  const _Premium();
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
        decoration: BoxDecoration(color: const Color(0xFFFFD60A), borderRadius: BorderRadius.circular(8)),
        child: const Text('Premium', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: Colors.black)),
      );
}

/// All texts of the video below each other, so that a template is filled in quickly.
class TextsPanel extends StatefulWidget {
  final EditorController controller;
  const TextsPanel({super.key, required this.controller});
  @override
  State<TextsPanel> createState() => _TextsPanelState();
}

class _TextsPanelState extends State<TextsPanel> {
  final _fields = <String, TextEditingController>{};
  EditorController get c => widget.controller;

  @override
  void dispose() {
    for (final t in _fields.values) {
      t.dispose();
    }
    super.dispose();
  }

  void _save(String id, String text) {
    final k = c.clip(id);
    if (k == null || text.trim().isEmpty || text == k.text) return;
    c.edit('setClipProperties', {'clipId': id, 'text': text}, 'texts $id');
  }

  @override
  Widget build(BuildContext context) {
    final all = c.texts;
    return SheetFrame(
      title: 'Edit texts',
      child: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 16), children: [
        if (all.isEmpty) const Text('There are no texts in this video yet.'),
        for (final k in all)
          Padding(
            padding: const EdgeInsets.only(bottom: 9),
            child: TextField(
              controller: _fields.putIfAbsent(k.id, () => TextEditingController(text: k.text)),
              minLines: 1,
              maxLines: 3,
              onTap: () => c.seek(k.startUs + (k.durationUs * .6).round()), // where it can be read
              onChanged: (v) => _save(k.id, v),
              decoration: InputDecoration(isDense: true, filled: true, fillColor: Look.black.line, border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none)),
            ),
          ),
        Text('To change font, colour or place, close this and tap the text in the video.', style: TextStyle(fontSize: 12, color: Look.black.dim)),
      ]),
    );
  }
}
