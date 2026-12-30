import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/look.dart';
import '../core/media.dart';
import '../core/project.dart' as p;

/// All videos and photos of the phone. Several can be chosen; the numbers show their order.
class GalleryScreen extends StatefulWidget {
  final bool single, photos;

  /// What the choice is for.
  final String? title;
  const GalleryScreen({super.key, this.single = false, this.photos = false, this.title});

  /// Returns the chosen files in the order they were tapped.
  static Future<List<String>> open(BuildContext context, {bool single = false, bool photos = false, String? title}) async =>
      await Navigator.of(context).push(MaterialPageRoute<List<String>>(
          fullscreenDialog: true, builder: (_) => GalleryScreen(single: single, photos: photos, title: title))) ??
      const [];

  @override
  State<GalleryScreen> createState() => _GalleryScreenState();
}

class _GalleryScreenState extends State<GalleryScreen> with WidgetsBindingObserver {
  static const _page = 120;
  String? _access;
  final _items = {'video': <GalleryItem>[], 'image': <GalleryItem>[]};
  final _whole = <String>{}; // kinds read to the end
  final _reading = <String>{};
  final _chosen = <GalleryItem>[];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _start(ask: true);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Coming back from the phone's settings, where access may have been allowed.
    if (state == AppLifecycleState.resumed && _access != null && _access != 'full') _start();
  }

  Future<void> _start({bool ask = false}) async {
    final a = await Media.galleryAccess(ask: ask);
    if (!mounted) return;
    setState(() => _access = a);
    if (a == 'full') await Future.wait([_more('video'), _more('image')]);
  }

  Future<void> _more(String kind) async {
    if (_whole.contains(kind) || !_reading.add(kind)) return;
    try {
      final next = await Media.gallery(kind, _items[kind]!.length, _page);
      if (!mounted) return;
      setState(() {
        _items[kind]!.addAll(next);
        if (next.length < _page) _whole.add(kind);
      });
    } on PlatformException catch (e) {
      if (mounted) toast(context, e.message ?? 'The gallery could not be read');
      _whole.add(kind);
    } finally {
      _reading.remove(kind);
    }
  }

  Future<void> _system() async {
    try {
      final uris = await Media.pick();
      if (uris.isNotEmpty && mounted) Navigator.pop(context, uris);
    } on PlatformException catch (e) {
      if (mounted) toast(context, e.message ?? 'The gallery could not be opened');
    }
  }

  void _tap(GalleryItem i) {
    if (widget.single) {
      Navigator.pop(context, [i.uri]);
      return;
    }
    HapticFeedback.selectionClick();
    setState(() {
      final at = _chosen.indexWhere((c) => c.uri == i.uri);
      if (at >= 0) {
        _chosen.removeAt(at);
      } else {
        _chosen.add(i);
      }
    });
  }

  @override
  Widget build(BuildContext context) => DefaultTabController(
        length: 2,
        initialIndex: widget.photos ? 1 : 0,
        child: Scaffold(
          backgroundColor: Colors.black,
          body: SafeArea(
            child: Column(children: [
              SizedBox(
                height: 56,
                child: Row(children: [
                  IconButton(
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close_rounded, semanticLabel: 'Close gallery')),
                  const Expanded(
                    child: TabBar(dividerColor: Colors.transparent, tabs: [Tab(text: 'Videos'), Tab(text: 'Photos')]),
                  ),
                  const SizedBox(width: 48),
                ]),
              ),
              if (widget.title != null) Padding(padding: const EdgeInsets.fromLTRB(16, 10, 16, 12), child: Text(widget.title!, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700))),
              Expanded(
                child: switch (_access) {
                  null => const Center(child: CircularProgressIndicator()),
                  'full' => TabBarView(children: [_grid('video'), _grid('image')]),
                  _ => _refused(),
                },
              ),
              if (_chosen.isNotEmpty) _tray(),
            ]),
          ),
        ),
      );

  Widget _grid(String kind) {
    final all = _items[kind]!;
    if (all.isEmpty) {
      return Center(
          child: _whole.contains(kind)
              ? Text(kind == 'video' ? 'There are no videos on this phone' : 'There are no photos on this phone')
              : const CircularProgressIndicator());
    }
    return NotificationListener<ScrollNotification>(
      onNotification: (n) {
        if (n.metrics.extentAfter < 900) _more(kind);
        return false;
      },
      child: GridView.builder(
        key: PageStorageKey(kind),
        padding: const EdgeInsets.fromLTRB(2, 2, 2, 12),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 4, mainAxisSpacing: 2, crossAxisSpacing: 2),
        itemCount: all.length,
        itemBuilder: (_, i) => _tile(all[i], i),
      ),
    );
  }

  Widget _tile(GalleryItem item, int index) {
    final n = _chosen.indexWhere((c) => c.uri == item.uri) + 1;
    final length = p.clock(item.durationMs * 1000);
    return Semantics(
      button: true,
      selected: n > 0,
      excludeSemantics: true,
      label: '${item.video ? 'Video' : 'Photo'} ${index + 1}, ${item.name}${item.video ? ', $length' : ''}${n > 0 ? ', chosen as number $n' : ''}',
      onTap: () => _tap(item),
      child: GestureDetector(
        onTap: () => _tap(item),
        child: Stack(fit: StackFit.expand, children: [
          _Thumb(item, key: ValueKey(item.uri)),
          if (n > 0) const ColoredBox(color: Color(0x664F8CFF)),
          if (item.video)
            Positioned(
              right: 4,
              bottom: 3,
              child: Text(length,
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, shadows: [Shadow(blurRadius: 4), Shadow(blurRadius: 2)])),
            ),
          if (!widget.single)
            Positioned(
              right: 5,
              top: 5,
              child: Container(
                width: 24,
                height: 24,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: n > 0 ? kBlue : Colors.black38,
                  border: Border.all(color: Colors.white, width: 1.5),
                ),
                child: n > 0
                    ? Text('$n', style: const TextStyle(fontSize: 12, height: 1, fontWeight: FontWeight.w800, color: Colors.black))
                    : null,
              ),
            ),
        ]),
      ),
    );
  }

  /// What has been chosen, in order. A tap takes one out again.
  Widget _tray() => Container(
        height: 76,
        padding: const EdgeInsets.fromLTRB(10, 8, 12, 8),
        color: Look.black.card,
        child: Row(children: [
          Expanded(
            child: ListView(scrollDirection: Axis.horizontal, children: [
              for (final c in _chosen)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: Semantics(
                    button: true,
                    label: 'Take out ${c.name}',
                    child: GestureDetector(
                      onTap: () => _tap(c),
                      child: SizedBox.square(
                        dimension: 60,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: Stack(fit: StackFit.expand, children: [
                            _Thumb(c, key: ValueKey('tray ${c.uri}')),
                            const Align(
                                alignment: Alignment.topRight,
                                child: DecoratedBox(
                                    decoration: BoxDecoration(color: Colors.black54, shape: BoxShape.circle),
                                    child: Icon(Icons.close_rounded, size: 16))),
                          ]),
                        ),
                      ),
                    ),
                  ),
                ),
            ]),
          ),
          const SizedBox(width: 10),
          FilledButton(
            onPressed: () => Navigator.pop(context, [for (final c in _chosen) c.uri]),
            style: FilledButton.styleFrom(backgroundColor: kBlue, foregroundColor: Colors.black),
            child: Text('Add (${_chosen.length})', style: const TextStyle(fontWeight: FontWeight.w700)),
          ),
        ]),
      );

  Widget _refused() => Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(28),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const CutvexLogo(size: 52),
            const SizedBox(height: 18),
            const Text('Allow access to your videos and photos',
                textAlign: TextAlign.center, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            Text(
                _access == 'partial'
                    ? 'You allowed only some files. Android can take that access back, and your projects would lose their clips. Choose "Allow all", or use Android\'s own picker.'
                    : 'Cutvex shows them here so you can choose what to edit. Nothing leaves your phone.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Look.black.dim)),
            const SizedBox(height: 20),
            FilledButton(onPressed: () => _start(ask: true), child: const Text('Allow access')),
            TextButton(onPressed: Media.appSettings, child: const Text('Open the phone settings')),
            TextButton(onPressed: _system, child: const Text("Use Android's picker instead")),
          ]),
        ),
      );
}

class _Thumb extends StatefulWidget {
  final GalleryItem item;
  const _Thumb(this.item, {super.key});
  @override
  State<_Thumb> createState() => _ThumbState();
}

class _ThumbState extends State<_Thumb> {
  static final _kept = <String, Uint8List>{};
  Uint8List? _data;

  @override
  void initState() {
    super.initState();
    _data = _kept[widget.item.uri];
    if (_data == null) _load();
  }

  Future<void> _load() async {
    // Pictures that only fly past while scrolling are not worth loading.
    await Future<void>.delayed(const Duration(milliseconds: 60));
    if (!mounted) return;
    final d = await Media.galleryThumb(widget.item.uri, 256);
    if (d == null) return;
    if (_kept.length > 400) _kept.remove(_kept.keys.first);
    _kept[widget.item.uri] = d;
    if (mounted) setState(() => _data = d);
  }

  @override
  Widget build(BuildContext context) => _data == null
      ? ColoredBox(
          color: Look.black.line,
          child: Icon(widget.item.video ? Icons.movie_rounded : Icons.image_rounded, color: Look.black.dim, size: 22))
      : Image.memory(_data!, fit: BoxFit.cover, gaplessPlayback: true, errorBuilder: (_, __, ___) => ColoredBox(color: Look.black.line));
}
