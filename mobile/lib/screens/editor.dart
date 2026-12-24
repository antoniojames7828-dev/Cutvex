import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/app_state.dart';
import '../core/editor_controller.dart';
import '../core/engine.dart';
import '../core/look.dart';
import '../core/project.dart' as p;
import '../core/thumbs.dart';
import 'audio_sheet.dart';
import 'export.dart';
import 'gallery.dart';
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
      final uris = await GalleryScreen.open(context);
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
      final uris = await GalleryScreen.open(context);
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

  /// A panel that takes the place of the timeline, so the video above stays free: its name and clip.
  (String, String)? _panel;
  bool _full = false;

  void _closePanel() {
    if (_panel == null) return;
    final c = _c!;
    if (_panel!.$1 == 'transition') c.pause();
    setState(() => _panel = null);
  }

  Widget? _panelBody(EditorController c) {
    final (kind, id) = _panel ?? ('', '');
    if (kind.isEmpty || c.clip(id) == null) return null;
    return switch (kind) {
      'transition' => TransitionPanel(key: ValueKey(id), controller: c, clipId: id, onDone: _closePanel),
      'crop' => Material(color: Look.black.card, child: CropSheet(controller: c, clipId: id, onDone: _closePanel)),
      _ => Material(color: Look.black.card, child: FrameSheet(controller: c, clipId: id, onDone: _closePanel)),
    };
  }

  /// Opens a panel for the selected clip, or the main clip under the playhead.
  void _open(String kind, {bool Function(p.Clip)? fits}) {
    final c = _c!, t = c.target;
    if (t == null) return;
    if (!(fits ?? _picture)(t)) {
      _say('Select a picture or video');
      return;
    }
    _glide.stop();
    if (c.playing) c.pause();
    if (c.selectedId != t.id) c.select(t.id);
    c.bringIntoView(t);
    setState(() => _panel = (kind, t.id));
  }

  void _keyframe() {
    final c = _c!, t = c.target;
    if (t == null || !_picture(t)) {
      _say('Select a picture, video or text first');
      return;
    }
    if (c.playing) c.pause();
    if (c.playhead.value < t.startUs || c.playhead.value > t.endUs) {
      _say('Move the timeline into this clip first');
      return;
    }
    final adding = c.keyframeHere(t) == null, first = t.keyframeTimes.isEmpty;
    c.select(t.id);
    _run(() => c.toggleKeyframe(t));
    if (adding && first) _say('Keyframe added. Move the timeline, then move, resize or turn the picture: Cutvex animates between the two.');
  }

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

  void _seam(p.Clip before) {
    _glide.stop();
    _c!.select(null);
    setState(() => _panel = ('transition', before.id));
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
    return ListenableBuilder(listenable: c, builder: (context, _) {
    final panel = _panelBody(c);
    if (panel == null) _panel = null; // its clip is gone
    return PopScope(
      canPop: panel == null && !_full,
      // Saved before the home screen reads the project list.
      onPopInvokedWithResult: (popped, _) {
        c.saveNow();
        if (popped) return;
        if (_full) {
          setState(() => _full = false);
        } else {
          _closePanel();
        }
      },
      child: Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: LayoutBuilder(builder: (context, box) => Column(children: [
            if (!_full) _top(c),
            Expanded(
              child: ClipRect(
                child: PreviewView(
                    controller: c,
                    pen: _pen,
                    onPen: () => setState(() {}),
                    onError: _say,
                    cropping: _panel?.$1 == 'crop' && panel != null ? _panel!.$2 : null),
              ),
            ),
            if (panel != null)
              SizedBox(height: (box.maxHeight * (_panel!.$1 == 'transition' ? .54 : .42)).clamp(280.0, 440.0), child: panel)
            else if (_full)
              _controls(c)
            else if (_pen != null)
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
              height: 236,
              child: Stack(fit: StackFit.expand, children: [
                TimelineView(
                controller: c,
                thumbs: _thumbs,
                onAdd: _pickMore,
                onTouch: _glide.stop,
                onSeam: _seam,
                onText: _addText,
                onAudio: _addAudio,
                onError: (m) => toast(context, m, above: kEditorPanel),
              ),
                Positioned(left: 12, bottom: 6, child: _agentButton()),
              ]),
            ),
            _toolbar(c),
            ],
          ])),
      ),
      ),
    );
    });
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

  /// The way to the AI Agent, always in the same place on the left.
  Widget _agentButton() => Semantics(
        button: true,
        label: 'AI Agent',
        excludeSemantics: true,
        onTap: _agent,
        child: Material(
          elevation: 6,
          shape: const CircleBorder(),
          clipBehavior: Clip.antiAlias,
          child: Ink(
            width: 52,
            height: 52,
            decoration: const BoxDecoration(gradient: kBrand),
            child: InkWell(
              onTap: _agent,
              child: const Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(Icons.auto_awesome_rounded, size: 21, color: Colors.white),
                Text('AI', textScaler: TextScaler.noScaling, style: TextStyle(fontSize: 11, height: 1.1, fontWeight: FontWeight.w800, color: Colors.white)),
              ]),
            ),
          ),
        ),
      );

  Widget _controls(EditorController c) => SizedBox(
        height: 48,
        child: Row(children: [
          SizedBox(
            width: 144,
            child: Align(
              alignment: Alignment.centerLeft,
              child: Padding(
                padding: const EdgeInsets.only(left: 4),
                child: IconButton(
                    onPressed: () => setState(() => _full = !_full),
                    icon: Icon(_full ? Icons.close_fullscreen_rounded : Icons.open_in_full_rounded,
                        size: 21, semanticLabel: _full ? 'Leave full screen' : 'Full screen')),
              ),
            ),
          ),
          Expanded(
            child: Center(
              child: IconButton(
                tooltip: c.playing ? 'Pause' : 'Play',
                iconSize: 34,
                padding: EdgeInsets.zero,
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
            width: 144,
            child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
              if (!_full)
                ValueListenableBuilder<int>(
                  valueListenable: c.playhead,
                  builder: (_, __, ___) {
                    final t = c.target, here = t != null && _picture(t) && c.keyframeHere(t) != null;
                    return IconButton(
                      onPressed: c.project.clips.isEmpty ? null : _keyframe,
                      icon: Stack(alignment: Alignment.center, children: [
                        Icon(here ? Icons.diamond_rounded : Icons.diamond_outlined,
                            size: 25, color: here ? kBlue : null, semanticLabel: here ? 'Remove keyframe' : 'Add keyframe'),
                        Icon(here ? Icons.remove_rounded : Icons.add_rounded, size: 12, color: here ? Colors.black : null),
                      ]),
                    );
                  },
                ),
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

  /// With nothing selected: what can be added to the video. With a clip selected: what can be done to it.
  Widget _toolbar(EditorController c) {
    final has = c.project.clips.isNotEmpty, k = c.selected;
    bool isPicture(p.Clip k) => k.isVideo || k.isImage;
    final tools = k == null
        ? [
            _button('Edit', Icons.content_cut_rounded, has ? () => c.select(c.target!.id) : null),
            _button('Split', Icons.vertical_split_rounded, has ? _split : null),
            _button('Audio', Icons.music_note_rounded, has ? _addAudio : null),
            _button('Text', Icons.title_rounded, has ? _addText : null),
            _button('Overlay', Icons.picture_in_picture_alt_rounded, has ? _overlay : null),
            _button('Stickers', Icons.emoji_emotions_outlined, has ? _sticker : null),
            _button('Filters', Icons.filter_vintage_outlined,
                has ? () => _tool((id) => LookSheet(controller: c, clipId: id), fits: (k) => !k.isAudio, why: 'Sound has no colour') : null),
            _button('Adjust all', Icons.layers_rounded, has ? _adjustLayer : null),
            _button('Canvas', Icons.aspect_ratio_rounded, has ? () => _sheet<void>(() => CanvasSheet(controller: c)) : null),
            _button('Draw', Icons.draw_rounded,
                has
                    ? () {
                        if (c.playing) c.pause();
                        setState(() => _pen = Pen());
                      }
                    : null),
            _button('Add media', Icons.add_photo_alternate_outlined, _pickMore),
          ]
        : [
            _button('Split', Icons.vertical_split_rounded, _split),
            _button('Delete', Icons.delete_outline_rounded, () => _run(c.delete)),
            if (k.isText || k.isSticker) _button(k.isText ? 'Edit text' : 'Animate', Icons.edit_rounded, _style),
            if ((k.isVideo || k.isAudio) && !k.frozen)
              _button('Speed', Icons.speed_rounded, () => _tool((id) => SpeedSheet(controller: c, clipId: id))),
            if (k.hasAudio) _button('Sound', Icons.volume_up_rounded, _sound),
            if (_picture(k)) _button('Blend', Icons.opacity_rounded, () => _open('blend')),
            if (isPicture(k)) _button('Crop', Icons.crop_rotate_rounded, () => _open('crop', fits: isPicture)),
            if (_picture(k))
              _button('Motion', Icons.animation_rounded, () => _tool((id) => MotionSheet(controller: c, clipId: id))),
            if (!k.isAudio) _button('Colour', Icons.tune_rounded, () => _tool((id) => LookSheet(controller: c, clipId: id))),
            if (isPicture(k))
              _button('Cutout', Icons.person_remove_alt_1_outlined,
                  () => _tool((id) => CutoutSheet(controller: c, clipId: id, onDraw: (tool) => setState(() => _pen = Pen()
                        ..maskFor = id
                        ..tool = tool
                        ..width = .1)))),
            if (!k.isAdjust)
              _button('Smart', Icons.auto_fix_high_rounded, () => _tool((id) => SmartSheet(controller: c, clipId: id))),
            _button('Duplicate', Icons.copy_rounded, () => _run(c.duplicate)),
            if (k.isVideo) _button('Reverse', Icons.fast_rewind_rounded, () => _run(c.reverse)),
            if (k.onMain) _button('Freeze', Icons.ac_unit_rounded, () => _run(c.freeze)),
            if (k.isVideo && k.hasAudio)
              _button('Extract audio', Icons.multitrack_audio_rounded, () => _run(() => c.edit('extractAudio', {'clipId': k.id}))),
            if (!k.onMain && c.project.layers[k.trackIndex].clips.length > 1)
              _button('Close gaps', Icons.compress_rounded, () => _run(() => c.edit('closeGaps', {'trackIndex': k.trackIndex}))),
          ];
    return Container(
      key: const ValueKey('toolbar'),
      height: 74,
      decoration: BoxDecoration(border: Border(top: BorderSide(color: Look.black.line))),
      child: Row(children: [
        if (k != null)
          Semantics(
            button: true,
            label: 'Back to all tools',
            child: InkWell(
              onTap: () => c.select(null),
              child: Container(
                width: 36,
                margin: const EdgeInsets.fromLTRB(6, 11, 2, 11),
                decoration: BoxDecoration(color: Look.black.line, borderRadius: BorderRadius.circular(10)),
                child: const Center(child: Icon(Icons.chevron_left_rounded)),
              ),
            ),
          ),
        Expanded(
          child: ListView(
              key: ValueKey(k == null ? 'all tools' : 'clip tools ${k.type}'),
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 4),
              children: tools),
        ),
      ]),
    );
  }

  Widget _button(String name, IconData icon, VoidCallback? onTap) {
    final color = onTap == null ? Look.black.dim : Colors.white;
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: SizedBox(
        width: 70,
        child: FittedBox(fit: BoxFit.scaleDown, child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 24, color: color),
          const SizedBox(height: 5),
          Text(name, maxLines: 1, style: TextStyle(fontSize: 12, color: color)),
        ])),
      ),
    );
  }
}
