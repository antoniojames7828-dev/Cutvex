import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/app_state.dart';
import '../core/editor_controller.dart';
import '../core/engine.dart';
import '../core/look.dart';
import '../core/media.dart';
import '../core/project.dart' as p;
import '../core/thumbs.dart';
import 'audio_sheet.dart';
import 'export.dart';
import 'preview_view.dart';
import 'smart_sheet.dart';
import 'sticker_sheet.dart';
import 'look_sheet.dart';
import 'text_sheet.dart';
import 'timeline_view.dart';
import 'tool_sheets.dart';
import 'transition_sheet.dart';

class EditorScreen extends StatefulWidget {
  final AppState state;
  final String draftId;
  final List<String> importUris;
  final String? hint;

  /// Opens with the AI Agent drawer.
  final bool agent;
  const EditorScreen(
      {super.key, required this.state, required this.draftId, this.importUris = const [], this.hint, this.agent = false});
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
    if (mounted && widget.agent && c.project.clips.isNotEmpty) await _agent();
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

  void _run(String? Function() tool) {
    _glide.stop();
    final error = tool();
    if (error != null) toast(context, error, above: kEditorPanel);
  }

  void _split() => _run(
      () => _c!.split() == null ? null : 'Move the timeline into a clip first, then tap Split.');

  Future<void> _overlay() async {
    try {
      final uris = await Media.pick();
      if (uris.isEmpty || !mounted) return;
      _glide.stop();
      final failed = await _c!.addOverlay(uris);
      if (failed.isNotEmpty && mounted) {
        toast(context, 'Some files could not be used: ${failed.first}', above: kEditorPanel);
      }
    } on PlatformException catch (e) {
      if (mounted) toast(context, e.message ?? 'The gallery could not be opened', above: kEditorPanel);
    }
  }

  Pen? _pen;

  void _say(String m) {
    if (mounted) toast(context, m, above: kEditorPanel);
  }

  /// Opens a drawer that leaves the preview visible.
  Future<T?> _sheet<T>(Widget Function() child) {
    _glide.stop();
    final c = _c!;
    if (c.playing) c.pause();
    return showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Look.black.card,
      barrierColor: Colors.transparent,
      builder: (_) => ListenableBuilder(listenable: c, builder: (_, __) => child()),
    );
  }

  Future<void> _addText() async {
    final c = _c!;
    final added = await _sheet<bool>(() => AddTextSheet(
        controller: c, onMessage: _say, onTranslate: () => _sheet<void>(() => TranslateSheet(controller: c))));
    if (added == true && mounted) await _style();
  }

  Future<void> _addAudio() => _sheet<void>(() => AddAudioSheet(controller: _c!, onMessage: _say));

  Future<void> _style() async {
    final id = _c!.selectedId;
    final t = _c!.selected;
    if (t != null) _c!.bringIntoView(t);
    if (id != null) await _sheet<void>(() => StyleSheet(controller: _c!, clipId: id));
  }

  Future<void> _sound() async {
    final t = _c!.target;
    if (t == null || !t.hasAudio) {
      _say('This clip has no sound');
      return;
    }
    await _sheet<void>(() => SoundSheet(controller: _c!, clipId: t.id));
  }

  /// Opens a drawer for the selected clip, or the main clip under the playhead.
  Future<void> _tool(Widget Function(String id) child, {bool Function(p.Clip)? fits, String why = ''}) async {
    final t = _c!.target;
    if (t == null) return;
    if (fits != null && !fits(t)) {
      _say(why);
      return;
    }
    if (_c!.selectedId != t.id) _c!.select(t.id);
    _c!.bringIntoView(t);
    await _sheet<void>(() => child(t.id));
  }

  static bool _picture(p.Clip c) => !c.isAudio && !c.isAdjust;

  Future<void> _adjustLayer() async {
    final error = _c!.addAdjustment();
    if (error != null) {
      _say(error);
      return;
    }
    await _tool((id) => LookSheet(controller: _c!, clipId: id));
  }

  Future<void> _agent() => _sheet<void>(() => AgentSheet(controller: _c!));

  Future<void> _sticker() async {
    final e = await _sheet<String>(() => const StickerSheet());
    if (e != null && mounted) _run(() => _c!.addSticker(e));
  }

  Future<void> _seam(p.Clip before) async {
    _glide.stop();
    final c = _c!;
    c.select(null);
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Look.black.card,
      barrierColor: Colors.transparent,
      builder: (_) => ListenableBuilder(
          listenable: c, builder: (_, __) => TransitionSheet(controller: c, clipId: before.id)),
    );
    if (mounted) c.pause();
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
            Expanded(child: ClipRect(child: PreviewView(controller: c, pen: _pen, onPen: () => setState(() {})))),
            if (_pen != null)
              SizedBox(
                height: 330,
                child: _pen!.maskFor != null
                    ? MaskBar(
                        pen: _pen!,
                        onChanged: () => setState(() {}),
                        onCancel: () => setState(() => _pen = null),
                        onDone: () {
                          final pen = _pen!, k = c.clip(pen.maskFor);
                          setState(() => _pen = null);
                          if (k != null) _run(() => c.paintMask(k, pen.strokes));
                        },
                      )
                    : PenBar(
                  pen: _pen!,
                  onChanged: () => setState(() {}),
                  onCancel: () => setState(() => _pen = null),
                  onDone: () {
                    final pen = _pen!;
                    setState(() => _pen = null);
                    _run(() => c.addDoodle(pen.strokes, animate: pen.animate));
                  },
                ),
              )
            else ...[
            _controls(c),
            SizedBox(
              height: 214,
              child: TimelineView(
                controller: c,
                thumbs: _thumbs,
                onAdd: _pickMore,
                onTouch: _glide.stop,
                onSeam: _seam,
                onText: _addText,
                onAudio: _addAudio,
                onError: (m) => toast(context, m, above: kEditorPanel),
              ),
            ),
            _toolbar(c),
            ],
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
      child: ListView(key: const ValueKey('toolbar'), scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 6), children: [
        if (c.selected != null && (c.selected!.isText || c.selected!.isSticker))
          _button(c.selected!.isText ? 'Edit text' : 'Animate', Icons.edit_rounded, _style),
        _button('Add media', Icons.add_photo_alternate_outlined, _pickMore),
        _button('Split', Icons.vertical_split_rounded, has ? _split : null),
        _button('Delete', Icons.delete_outline_rounded, has ? () => _run(c.delete) : null),
        _button('Duplicate', Icons.copy_rounded, has ? () => _run(c.duplicate) : null),
        _button('Overlay', Icons.picture_in_picture_alt_rounded, has ? _overlay : null),
        _button('Freeze', Icons.ac_unit_rounded, has ? () => _run(c.freeze) : null),
        _button('Reverse', Icons.fast_rewind_rounded, has ? () => _run(c.reverse) : null),
        if (c.selected != null && !c.selected!.onMain && c.project.layers[c.selected!.trackIndex].clips.length > 1)
          _button('Close gaps', Icons.compress_rounded,
              () => _run(() => c.edit('closeGaps', {'trackIndex': c.selected!.trackIndex}))),
        _button('Text', Icons.title_rounded, has ? _addText : null),
        _button('Audio', Icons.music_note_rounded, has ? _addAudio : null),
        _button('Stickers', Icons.emoji_emotions_outlined, has ? _sticker : null),
        _button('Draw', Icons.draw_rounded, has ? () { if (c.playing) c.pause(); setState(() => _pen = Pen()); } : null),
        _button('Sound', Icons.volume_up_rounded, has ? _sound : null),
        _button('Extract audio', Icons.multitrack_audio_rounded,
            has ? () => _run(() => c.edit('extractAudio', {'clipId': c.target!.id})) : null),
        _button('Speed', Icons.speed_rounded,
            has ? () => _tool((id) => SpeedSheet(controller: c, clipId: id),
                fits: (k) => (k.isVideo || k.isAudio) && !k.frozen, why: 'Only video and sound have a speed') : null),
        _button('Colour', Icons.tune_rounded,
            has ? () => _tool((id) => LookSheet(controller: c, clipId: id), fits: (k) => !k.isAudio, why: 'Sound has no colour') : null),
        _button('Adjust all', Icons.layers_rounded, has ? _adjustLayer : null),
        _button('Motion', Icons.animation_rounded,
            has ? () => _tool((id) => MotionSheet(controller: c, clipId: id), fits: _picture, why: 'Select a picture or video') : null),
        _button('Cutout', Icons.content_cut_rounded,
            has ? () => _tool(
                (id) => CutoutSheet(controller: c, clipId: id, onDraw: (tool) => setState(() => _pen = Pen()
                      ..maskFor = id
                      ..tool = tool
                      ..width = .1)),
                fits: (k) => k.isVideo || k.isImage, why: 'Select a picture or video') : null),
        _button('Layer look', Icons.filter_frames_rounded,
            has ? () => _tool((id) => FrameSheet(controller: c, clipId: id), fits: _picture, why: 'Select a picture or video') : null),
        _button('Crop', Icons.crop_rotate_rounded,
            has ? () => _tool((id) => CropSheet(controller: c, clipId: id), fits: (k) => k.isVideo || k.isImage, why: 'Select a picture or video') : null),
        _button('Canvas', Icons.aspect_ratio_rounded, has ? () => _sheet<void>(() => CanvasSheet(controller: c)) : null),
        _button('Smart', Icons.auto_fix_high_rounded,
            has ? () => _tool((id) => SmartSheet(controller: c, clipId: id), fits: (k) => !k.isAdjust, why: 'Select a clip') : null),
        _button('AI Agent', Icons.auto_awesome_rounded, _agent),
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
