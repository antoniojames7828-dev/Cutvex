import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/app_state.dart';
import '../core/editor_controller.dart';
import '../core/engine.dart';
import '../core/look.dart';
import '../core/media.dart';
import '../core/project.dart' as p;
import '../core/thumbs.dart';
import 'export.dart';
import 'timeline_view.dart';

class EditorScreen extends StatefulWidget {
  final AppState state;
  final String draftId;
  final List<String> importUris;
  final String? hint;
  const EditorScreen(
      {super.key, required this.state, required this.draftId, this.importUris = const [], this.hint});
  @override
  State<EditorScreen> createState() => _EditorScreenState();
}

class _EditorScreenState extends State<EditorScreen>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  EditorController? _c;
  String? _openError;
  late final _thumbs = ThumbCache(widget.state.cache);
  late final AnimationController _glide;

  @override
  void initState() {
    super.initState();
    _glide = AnimationController(vsync: this, duration: const Duration(milliseconds: 650));
    WidgetsBinding.instance.addObserver(this);
    try {
      _c = EditorController(widget.state, widget.draftId, this);
      _begin();
    } on EngineException catch (e) {
      _openError = e.message;
    }
  }

  Future<void> _begin() async {
    final c = _c!;
    await c.start();
    if (widget.importUris.isNotEmpty) await _add(widget.importUris);
    if (mounted && widget.hint != null && c.project.clips.isNotEmpty) toast(context, widget.hint!, above: kEditorPanel);
  }

  /// Appends media at the end and glides the timeline there.
  Future<void> _add(List<String> uris) async {
    final c = _c!;
    final failed = await c.addMedia(uris);
    if (!mounted) return;
    if (failed.isNotEmpty) {
      toast(context,
          failed.length == 1 ? '1 file could not be used: ${failed.first}' : '${failed.length} files could not be used',
          above: kEditorPanel);
    }
    if (c.project.clips.isEmpty) {
      Navigator.of(context).pop();
      return;
    }
    final from = c.playhead.value, to = c.project.durationUs;
    if (to <= from) return;
    final curve = CurvedAnimation(parent: _glide, curve: Curves.easeInOutCubic);
    void step() => c.playhead.value = (from + (to - from) * curve.value).round();
    curve.addListener(step);
    try {
      await _glide.forward(from: 0).orCancel;
      c.seek(to);
    } on TickerCanceled {
      // The user touched the timeline first; stay where they are.
    } finally {
      curve.removeListener(step);
      curve.dispose();
    }
  }

  Future<void> _pickMore() async {
    try {
      final uris = await Media.pick();
      if (uris.isNotEmpty && mounted) await _add(uris);
    } on PlatformException catch (e) {
      if (mounted) toast(context, e.message ?? 'The gallery could not be opened', above: kEditorPanel);
    }
  }

  void _split() {
    _glide.stop();
    final error = _c!.split();
    if (error != null) toast(context, 'Move the timeline into a clip first, then tap Split.', above: kEditorPanel);
  }

  Future<void> _export() async {
    final c = _c!;
    if (c.playing) c.togglePlay();
    c.saveNow();
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ExportScreen(controller: c)));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused || state == AppLifecycleState.inactive) _c?.saveNow();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _glide.dispose();
    _c?.dispose();
    _thumbs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = _c;
    if (c == null) {
      return Scaffold(
        appBar: AppBar(backgroundColor: Colors.black),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Text('This project could not be opened: $_openError', textAlign: TextAlign.center),
          ),
        ),
      );
    }
    return PopScope(
      // Saved before the home screen reads the project list.
      onPopInvokedWithResult: (popped, _) => c.saveNow(),
      child: Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: ListenableBuilder(
          listenable: c,
          builder: (context, _) => Column(children: [
            _top(c),
            Expanded(child: _preview(c)),
            _controls(c),
            SizedBox(
              height: 214,
              child: TimelineView(
                controller: c,
                thumbs: _thumbs,
                onAdd: _pickMore,
                onTouch: _glide.stop,
                onError: (m) => toast(context, m, above: kEditorPanel),
              ),
            ),
            _toolbar(c),
          ]),
        ),
      ),
      ),
    );
  }

  Widget _top(EditorController c) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 4, 12, 4),
        child: Row(children: [
          IconButton(
              tooltip: 'Close project',
              onPressed: () => Navigator.of(context).pop(),
              icon: const Icon(Icons.close_rounded, semanticLabel: 'Close project')),
          const Spacer(),
          FilledButton(
            onPressed: c.project.clips.isEmpty || c.importing ? null : _export,
            style: FilledButton.styleFrom(
                backgroundColor: kBlue,
                foregroundColor: Colors.black,
                padding: const EdgeInsets.symmetric(horizontal: 20)),
            child: const Text('Export', style: TextStyle(fontWeight: FontWeight.w700)),
          ),
        ]),
      );

  Widget _preview(EditorController c) => Center(
        child: AspectRatio(
          aspectRatio: c.project.aspect,
          child: ColoredBox(
            color: Colors.black,
            child: ValueListenableBuilder<int>(
              valueListenable: c.playhead,
              builder: (context, us, _) {
                if (c.project.clips.isEmpty || c.textureId == null) {
                  return c.importing
                      ? const Center(child: SizedBox.square(
                          dimension: 26, child: CircularProgressIndicator(strokeWidth: 2.5)))
                      : const SizedBox.expand();
                }
                final clip = c.project.clips[c.project.indexAt(us)];
                return Stack(fit: StackFit.expand, children: [
                  Center(
                    child: AspectRatio(
                      aspectRatio: clip.aspect,
                      child: clip.isImage
                          ? Image.file(c.photo(clip.source), fit: BoxFit.contain, gaplessPlayback: true,
                              errorBuilder: (_, __, ___) =>
                                  const Center(child: Text('This photo is no longer available')))
                          : RotatedBox(
                              quarterTurns: c.quarterTurns, child: Texture(textureId: c.textureId!)),
                    ),
                  ),
                  if (c.playerError != null)
                    ColoredBox(
                      color: Colors.black87,
                      child: Center(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Text(c.playerError!, textAlign: TextAlign.center),
                        ),
                      ),
                    ),
                ]);
              },
            ),
          ),
        ),
      );

  Widget _controls(EditorController c) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        child: Row(children: [
          SizedBox(
            width: 112,
            child: Padding(
              padding: const EdgeInsets.only(left: 8),
              child: ValueListenableBuilder<int>(
                valueListenable: c.playhead,
                builder: (_, us, __) => Text.rich(
                  TextSpan(children: [
                    TextSpan(text: p.clock(us)),
                    TextSpan(
                        text: ' / ${p.clock(c.project.durationUs)}',
                        style: TextStyle(color: Look.black.dim)),
                  ]),
                  maxLines: 1,
                  style: const TextStyle(fontSize: 13, fontFeatures: [FontFeature.tabularFigures()]),
                ),
              ),
            ),
          ),
          Expanded(
            child: Center(
              child: IconButton(
                tooltip: c.playing ? 'Pause' : 'Play',
                iconSize: 34,
                onPressed: c.project.clips.isEmpty
                    ? null
                    : () {
                        _glide.stop();
                        c.togglePlay();
                      },
                icon: Icon(c.playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                    semanticLabel: c.playing ? 'Pause' : 'Play'),
              ),
            ),
          ),
          SizedBox(
            width: 112,
            child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
              IconButton(
                  tooltip: 'Undo',
                  onPressed: c.canUndo ? c.undo : null,
                  icon: const Icon(Icons.undo_rounded, semanticLabel: 'Undo')),
              IconButton(
                  tooltip: 'Redo',
                  onPressed: c.canRedo ? c.redo : null,
                  icon: const Icon(Icons.redo_rounded, semanticLabel: 'Redo')),
            ]),
          ),
        ]),
      );

  Widget _toolbar(EditorController c) {
    final has = c.project.clips.isNotEmpty;
    return Container(
      height: 74,
      decoration: BoxDecoration(border: Border(top: BorderSide(color: Look.black.line))),
      child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 6), children: [
        _button('Add media', Icons.add_photo_alternate_outlined, _pickMore),
        _button('Split', Icons.vertical_split_rounded, has ? _split : null),
        _button('Delete', Icons.delete_outline_rounded, null, 2),
        _button('Transition', Icons.compare_rounded, null, 2),
        _button('Text', Icons.title_rounded, null, 3),
        _button('Audio', Icons.music_note_rounded, null, 3),
        _button('Speed', Icons.speed_rounded, null, 4),
        _button('Filters', Icons.tune_rounded, null, 4),
        _button('AI Agent', Icons.auto_awesome_rounded, null, 5),
      ]),
    );
  }

  Widget _button(String name, IconData icon, VoidCallback? onTap, [int phase = 0]) {
    final color = phase > 0 || onTap == null ? Look.black.dim : Colors.white;
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: phase > 0 ? () => notYet(context, name, phase, above: kEditorPanel) : onTap,
      child: SizedBox(
        width: 76,
        child: FittedBox(fit: BoxFit.scaleDown, child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 23, color: phase > 0 ? color.withValues(alpha: .6) : color),
          const SizedBox(height: 4),
          Text(name, maxLines: 1, style: TextStyle(fontSize: 12, color: color)),
          if (phase > 0) PhaseTag(phase, color: color),
        ])),
      ),
    );
  }
}
