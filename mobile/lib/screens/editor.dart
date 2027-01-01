import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/agent.dart';
import '../core/app_state.dart';
import '../core/creation.dart';
import '../core/editor_controller.dart';
import '../core/engine.dart';
import '../core/features.dart';
import '../core/items.dart';
import '../core/look.dart';
import '../core/project.dart' as p;
import '../core/speed.dart';
import '../core/template_kit.dart';
import '../core/thumbs.dart';
import 'agent_panel.dart';
import 'ai_screen.dart';
import 'audio_sheet.dart';
import 'caption_panel.dart';
import 'cutout_panels.dart';
import 'export.dart';
import 'gallery.dart';
import 'parts.dart';
import 'preview_view.dart';
import 'smart_sheet.dart';
import 'sticker_sheet.dart';
import 'style_panels.dart';
import 'look_sheet.dart';
import 'templates_screen.dart';
import 'text_sheet.dart';
import 'timeline_view.dart';
import 'tool_sheets.dart';


class EditorScreen extends StatefulWidget {
  final AppState state;
  final String draftId;
  final List<String> importUris;
  final String? hint;

  /// Begins with the full AI screen. The editor itself appears only when there is a video to show.
  final AiPage? ai;

  /// Fills this template with the files of [importUris].
  final VideoTemplate? template;
  const EditorScreen(
      {super.key, required this.state, required this.draftId, this.importUris = const [], this.hint, this.ai, this.template});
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
    Speed.start(File('${widget.state.root.path}/speed.json'));
    try {
      _c = EditorController(widget.state, widget.draftId, this);
      _c!.addListener(() => _thumbs.resting = _c!.playing);
      Speed.place = () => _panel?.kind;
      _ai = widget.ai ?? (widget.state.hasAi && _creation.shots.isNotEmpty && !_creation.placed ? AiPage.idea : null);
      _begin();
    } on EngineException catch (e) {
      _openError = e.message;
    }
  }

  Future<void> _begin() async {
    final c = _c!;
    await c.start();
    if (c.lean) _thumbs.keep = 60;
    if (widget.template != null) {
      await _fill(widget.template!, widget.importUris);
    } else if (widget.importUris.isNotEmpty) {
      await _add(widget.importUris);
    }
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

  /// The page of the AI screen that is shown instead of the editor. A video that was being made when the project was closed goes on there.
  AiPage? _ai;

  Widget _aiScreen(AiPage page, {required VoidCallback leave, required VoidCallback close}) => AiScreen(
        controller: _c!,
        creation: _creation,
        start: page,
        onClose: close,
        onVideo: leave,
        onEdit: (wish) async {
          if (await _withVideo('Choose the video to edit', leave)) await _talk(wish);
        },
        onVoice: (uri) async {
          if (!await _withVideo('Choose the video for the voice', leave)) return;
          final c = _c!, error = await c.addSound(uri, atUs: 0);
          if (!mounted) return;
          c.seek(0);
          if (error != null) return _say(error);
          final over = (c.selected?.endUs ?? 0) - c.project.clips.last.endUs;
          _say(over > 500000
              ? 'The voice is added. It is ${(over / 1e6).ceil()} s longer than your video: add another clip, or cut the voice.'
              : 'The voice is added to your video.');
        },
      );

  /// Leaves the AI screen for the open video. Without one it is chosen first; false when nothing was.
  Future<bool> _withVideo(String title, VoidCallback leave) async {
    if (_c!.project.clips.isEmpty) {
      try {
        final uris = await GalleryScreen.open(context, title: title);
        if (uris.isEmpty || !mounted) return false;
        leave();
        await _add(uris);
        if (!mounted || _c!.project.clips.isEmpty) return false;
        _c!.seek(0); // the beginning is what everybody wants to see now
      } on PlatformException catch (e) {
        if (mounted) toast(context, e.message ?? 'The gallery could not be opened');
        return false;
      }
    } else {
      leave();
    }
    return true;
  }

  /// The conversation, under the video it changes.
  Future<void> _talk([String wish = '']) async {
    if (_c!.playing) _c!.pause();
    await _show<void>(
        'agent',
        () => AgentPanel(controller: _c!, chat: _chat, wish: wish, onAll: () => _agent(AiPage.home), onSignIn: () => _agent(AiPage.account)),
        share: .56);
  }

  late final _chat = AgentChat(_c!);
  late final _creation = Creation(_c!);

  /// Puts new files into a template, then plays it from the start.
  Future<void> _fill(VideoTemplate t, List<String> uris) async {
    final c = _c!;
    unawaited(c.showFirst(uris.first));
    setState(() => c.importing = true);
    final (media, failed) = await c.readFootage(uris);
    if (!mounted) return;
    c.importing = false;
    final error = media.isEmpty ? failed.firstOrNull ?? 'No photo or video was chosen' : await c.asOne(() => c.useTemplate(t, media: media));
    if (!mounted) return;
    if (error != null) {
      toast(context, error, above: kEditorPanel);
      if (c.project.clips.isEmpty) Navigator.of(context).pop();
      return;
    }
    if (failed.isNotEmpty) toast(context, failed.length == 1 ? '1 file could not be used: ${failed.first}' : '${failed.length} files could not be used', above: kEditorPanel);
    _afterTemplate();
  }

  void _afterTemplate() {
    final c = _c!;
    c.seek(0);
    _texts();
    unawaited(() async {
      await c.settled();
      if (mounted && !c.playing && c.playhead.value == 0) c.togglePlay();
    }());
  }

  void _texts() => _show<void>('texts', () => TextsPanel(controller: _c!), share: .42);

  Future<void> _templates() async {
    final c = _c!;
    if (c.playing) c.pause();
    final t = await TemplatesScreen.open(context, widget.state, inProject: true);
    if (t == null || !mounted) return;
    final error = await c.asOne(() => c.useTemplate(t));
    if (!mounted) return;
    error == null ? _afterTemplate() : _say(error);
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

  /// The drawer that takes the place of the timeline, so that the video above stays free.
  _Panel? _panel;
  bool _full = false;

  void _closePanel([Object? result]) {
    final p = _panel;
    if (p == null) return;
    if (_c!.playing) _c!.pause();
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _panel = null);
    p.done(result);
  }

  /// Opens a drawer. A drawer for a [clip] closes when that clip is gone.
  Future<T?> _show<T>(String kind, Widget Function() build, {String? clip, double share = .44}) {
    _glide.stop();
    final before = _panel, p = _Panel<T>(kind, clip, share, build);
    setState(() {
      _panel = p;
      _lift = 0;
    });
    before?.done(null);
    return p.result.future;
  }

  /// Opens a drawer for the selected clip, or the main clip under the playhead.
  Future<void> _open(String kind, Widget Function(String id) build,
      {bool Function(p.Clip)? fits, String why = 'Select a picture or video', double share = .44}) async {
    final c = _c!, t = c.target;
    if (t == null) return;
    if (!(fits ?? _picture)(t)) {
      _say(why);
      return;
    }
    if (c.playing) c.pause();
    if (c.selectedId != t.id) c.select(t.id);
    c.bringIntoView(t);
    await _show<void>(kind, () => build(t.id), clip: t.id, share: share);
  }

  static bool _isPicture(p.Clip k) => k.isVideo || k.isImage;

  void _drawMask(String id, String tool) {
    _closePanel();
    setState(() => _pen = Pen()
      ..maskFor = id
      ..tool = tool
      ..width = .1);
  }

  void _maskPanel() =>
      _open('mask', (id) => MaskPanel(controller: _c!, clipId: id, onDraw: (tool) => _drawMask(id, tool)), fits: _isPicture);
  void _removeBg() =>
      _open('removeBg', (id) => RemoveBgPanel(controller: _c!, clipId: id, onDraw: (tool) => _drawMask(id, tool)), fits: _isPicture);
  void _keyframes() => _open('keyframes', (id) => KeyframePanel(controller: _c!, clipId: id), why: 'Select a picture, video or text first');
  void _styles({required bool effects}) {
    final c = _c!, k = c.selected;
    if (!effects) {
      _open('filters', (id) => FilterPanel(key: ValueKey('filters $id'), controller: c, clipId: id, onDone: _closePanel),
          fits: (k) => !k.isAudio && !k.isText, why: 'Select a picture or video', share: .6);
    } else if (k == null || k.isAudio || k.isText) {
      // Without a chosen picture an effect becomes a block of its own on the timeline.
      if (c.playing) c.pause();
      c.select(null);
      _show<void>('effects', () => EffectPanel(controller: c, clipId: null, onDone: _closePanel), share: .6);
    } else {
      _open('effects', (id) => EffectPanel(key: ValueKey('effects $id'), controller: c, clipId: id, onDone: _closePanel), fits: (_) => true, share: .6);
    }
  }
  Future<void> _captions({int start = 0, String? line}) async {
    if (_c!.playing) _c!.pause();
    final k = _c!.clip(line);
    _c!.select(null);
    if (k != null) _c!.bringIntoView(k);
    await _show<void>('captions', () => CaptionPanel(key: ValueKey('captions $start $line'), controller: _c!, onMessage: _say, onTranslate: _translate, start: start, line: line), share: .52);
  }

  void _translate() => _show<void>('translate', () => TranslateSheet(controller: _c!));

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

  Future<void> _addText() async {
    final c = _c!;
    if (c.playing) c.pause();
    final added = await _show<bool>(
        'text', () => AddTextSheet(controller: c, onMessage: _say, onTranslate: _translate, onCaptions: _captions));
    if (added == true && mounted) await _style(write: true);
  }

  Future<void> _addAudio() => _show<void>('audio', () => AddAudioSheet(controller: _c!, onMessage: _say));

  Future<void> _style({bool write = false}) =>
      _open('write', (id) => TextPanel(key: ValueKey('text $id'), controller: _c!, clipId: id, write: write), fits: (k) => k.isText || k.isSticker);

  /// How a picture, sticker or text comes in, goes out and moves in between.
  Future<void> _animations() =>
      _open('animations', (id) => TextPanel(key: ValueKey('animations $id'), controller: _c!, clipId: id, moves: true), fits: _picture, why: 'Select a picture or video');

  Future<void> _sound() => _open('sound', (id) => SoundSheet(controller: _c!, clipId: id), fits: (k) => k.hasAudio, why: 'This clip has no sound');

  static bool _picture(p.Clip c) => !c.isAudio && !c.isAdjust;

  Future<void> _adjustLayer() async {
    final error = _c!.addAdjustment();
    if (error != null) {
      _say(error);
      return;
    }
    await _open('adjust', (id) => LookSheet(controller: _c!, clipId: id), fits: (k) => k.isAdjust);
  }

  /// The AI button: back into a conversation that has begun, otherwise the full AI screen on top of the editor.
  Future<void> _agent([AiPage? page]) async {
    if (_c!.playing) _c!.pause();
    if (page == null && (_chat.lines.isNotEmpty || _chat.busy != null)) return _talk();
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (route) {
      void back() => Navigator.of(route).pop();
      return _aiScreen(page ?? AiPage.home, leave: () {
        back();
        _closePanel();
      }, close: back);
    }));
  }

  Future<void> _sticker() async {
    final e = await _show<String>('stickers', () => const StickerSheet());
    if (e != null && mounted) _run(() => _c!.addSticker(e));
  }

  void _seam(p.Clip before) {
    _glide.stop();
    _c!.select(null);
    _c!.loopSeam(before); // at once: the panel needs a moment
    _show<void>('transition',
        () => TransitionPanel(key: ValueKey(before.id), controller: _c!, clipId: before.id, onDone: _closePanel), clip: before.id, share: .6);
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
    Speed.stop();
    _glide.dispose();
    if (_c != null) {
      _chat.dispose();
      _creation.dispose();
    }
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
    if (_ai != null) {
      return _aiScreen(_ai!, leave: () => setState(() => _ai = null), close: () {
        c.saveNow();
        c.project.clips.isEmpty ? Navigator.of(context).pop() : setState(() => _ai = null);
      });
    }
    // The Scaffold takes this away from what is inside it.
    final typing = MediaQuery.viewInsetsOf(context).bottom > 80;
    return ListenableBuilder(listenable: c, builder: (context, _) {
    final gone = _panel;
    if (gone?.clip != null && c.clip(gone!.clip) == null) {
      _panel = null; // its clip is gone
      gone.done(null);
    }
    final panel = _panel;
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
      body: AbsorbPointer(
        absorbing: c.working, // a plan is changing the timeline
        child: SafeArea(
        child: LayoutBuilder(builder: (context, box) => Column(children: [
            if (!_full && !typing) SizedBox(height: _topH, child: _top(c)),
            Expanded(
              child: ClipRect(
                child: PreviewView(
                    controller: c,
                    pen: _pen,
                    onPen: () => setState(() {}),
                    onError: _say,
                    quiet: typing,
                    masking: panel?.kind == 'mask' ? panel!.clip : null,
                    cropping: panel?.kind == 'crop' ? panel!.clip : null),
              ),
            ),
            if (panel != null) ...[
              if (!typing) _controls(c),
              SizedBox(
                height: _panelHeight(panel, box, typing),
                child: PanelHost(
                  onClose: _closePanel,
                  child: Material(
                    color: Look.black.card,
                    borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
                    clipBehavior: Clip.antiAlias,
                    // Drawers show the clip as it is now, also after an undo.
                    child: Column(children: [
                      if (_grids.contains(panel.kind) && !typing) _grip(box),
                      Expanded(child: ListenableBuilder(listenable: c, builder: (_, __) => panel.build())),
                    ]),
                  ),
                ),
              ),
            ]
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
            _divider(c, box),
            SizedBox(
              height: _timelineHeight(box),
              child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                _side(c),
                Expanded(
                  child: TimelineView(
                    controller: c,
                    thumbs: _thumbs,
                    onAdd: _pickMore,
                    onTouch: _glide.stop,
                    onSeam: _seam,
                    onText: _addText,
                    onAudio: _addAudio,
                    onCopy: _copy,
                    onError: (m) => toast(context, m, above: kEditorPanel),
                  ),
                ),
              ]),
            ),
            _toolbar(c),
            ],
          ])),
      ),
      ),
      ),
    );
    });
  }

  // ------------------------------------------------------ the edge between video and timeline

  /// How much of the height the timeline has while its edge is dragged; what was chosen last is remembered.
  double? _share;

  double _timelineHeight(BoxConstraints box) {
    final h = box.maxHeight, bars = _topH + _barH + _toolsH;
    // One whole row of clips always stays, and the video never gets smaller than a stamp.
    final most = math.max(150.0, h - bars - 110);
    return (_whole * (_share ?? widget.state.timelineShare)).clamp(math.min(150.0, most), most);
  }

  /// The height of the whole screen: a quarter of it is a quarter for the eye, with or without Android's own buttons.
  double get _whole => MediaQuery.sizeOf(context).height;
  static const _topH = 44.0, _barH = 44.0, _toolsH = 62.0;

  /// The row with the play button, with a grip: dragging it makes the timeline larger or smaller. Two taps bring back a quarter of the screen.
  Widget _divider(EditorController c, BoxConstraints box) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onVerticalDragUpdate: (d) {
          final now = _timelineHeight(box) / _whole;
          setState(() => _share = (_share ?? now) - d.delta.dy / _whole);
        },
        onVerticalDragEnd: (_) {
          widget.state.setTimelineShare(_timelineHeight(box) / _whole);
          setState(() => _share = null);
        },
        onVerticalDragCancel: () => setState(() => _share = null),
        child: Container(
          height: _barH,
          decoration: BoxDecoration(border: Border(bottom: BorderSide(color: Look.black.line))),
          child: Column(children: [
            Semantics(
              label: 'Timeline size',
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onDoubleTap: () => setState(() => widget.state.setTimelineShare(kTimeline)),
                child: SizedBox(
                  height: 7,
                  width: 140,
                  child: Center(
                    child: Container(width: 40, height: 4, decoration: BoxDecoration(color: _share == null ? Look.black.dim : kBlue, borderRadius: BorderRadius.circular(3))),
                  ),
                ),
              ),
            ),
            Expanded(child: _controls(c)),
          ]),
        ),
      );

  /// Removes everything of the same kind, after asking.
  Future<void> _deleteAll(p.Clip k) async {
    final c = _c!, n = c.alike(k).length, name = kindOf(k);
    if (c.playing) c.pause();
    final yes = await confirm(context, 'Delete all ${name.many}?', '${n == 1 ? '1 ${name.one}' : '$n ${name.many}'} will be removed. Undo brings ${n == 1 ? 'it' : 'them'} back.', 'Delete all');
    if (!yes || !mounted) return;
    _run(() => c.deleteAll(k));
    if (mounted) _say('Deleted. Undo brings ${n == 1 ? 'it' : 'them'} back.');
  }

  /// The sound of the chosen video, or of the one under the line, as a clip of its own.
  void _extractAudio(p.Clip k) {
    if (k.muted) return _say('This video is muted. Turn its sound on first, then extract it.');
    final error = _c!.edit('extractAudio', {'clipId': k.id});
    if (error != null) return _say(error);
    _c!.select(_c!.result['clipId'] as String?);
    _say('The sound is now a clip of its own, and the video is muted.');
  }

  /// Panels with a grid of pictures can be pulled up by their edge: 0 is their usual height, 1 leaves only a small video.
  static const _grids = {'effects', 'filters', 'transition'};
  double _lift = 0;

  Widget _grip(BoxConstraints box) => Semantics(
        label: 'Panel size',
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => setState(() => _lift = _lift > .5 ? 0 : 1),
          onVerticalDragUpdate: (d) => setState(() => _lift = (_lift - d.delta.dy / (box.maxHeight * .32)).clamp(0.0, 1.0)),
          onVerticalDragEnd: (d) {
            final v = d.primaryVelocity ?? 0;
            setState(() => _lift = v < -300 ? 1 : v > 300 ? 0 : _lift < .12 ? 0 : _lift);
          },
          child: SizedBox(
            height: 14,
            width: double.infinity,
            child: Center(child: Container(width: 40, height: 4, decoration: BoxDecoration(color: Look.black.dim, borderRadius: BorderRadius.circular(3)))),
          ),
        ),
      );

  /// The video comes first: at least half of the height, or as much as its shape can use.
  double _panelHeight(_Panel<dynamic> panel, BoxConstraints box, bool typing) {
    // Many small pictures need some more of it, and as much as the user pulls up.
    final grid = _grids.contains(panel.kind);
    final h = box.maxHeight, needed = math.min(h * (typing ? .5 : grid ? .4 : .46), box.maxWidth / _c!.project.aspect + 8);
    var room = h - needed - (typing ? 0 : _topH + _playH);
    if (grid && !typing) room += (h - _topH - _playH - 110 - room) * _lift;
    if (typing && panel.kind == 'write') return math.min(room, TextPanel.compact);
    return (typing || grid && _lift > 0 ? room : h * panel.share).clamp(math.min(110.0, room), math.max(110.0, room));
  }

  Widget _top(EditorController c) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 0, 12, 0),
        child: Row(children: [
          IconButton(
              tooltip: 'Close project',
              onPressed: () => Navigator.of(context).pop(),
              icon: const Icon(Icons.close_rounded, semanticLabel: 'Close project')),
          const Spacer(),
          FilledButton(
            onPressed: c.project.clips.isEmpty || c.importing || c.working ? null : _export,
            style: FilledButton.styleFrom(
                backgroundColor: kBlue,
                foregroundColor: Colors.black,
                padding: const EdgeInsets.symmetric(horizontal: 20)),
            child: const Text('Export', style: TextStyle(fontWeight: FontWeight.w700)),
          ),
        ]),
      );

  /// A copy goes right after the clip, or after the last of several.
  void _copy() {
    if (_c!.playing) _c!.pause();
    _glide.stop();
    _say(_c!.copy() ?? 'Copied');
  }

  /// A column of its own for what belongs to the whole video, so that it never lies over a clip.
  Widget _side(EditorController c) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => c.select(null),
        child: Container(
          width: 60,
          child: Column(children: [
            const SizedBox(height: 24), // beside the row of the video
            if (c.project.clips.isNotEmpty) _muteButton(c),
            const Spacer(),
            _agentButton(),
            const SizedBox(height: 6),
          ]),
        ),
      );

  /// Silences every video at once, or lets them all sound again.
  Widget _muteButton(EditorController c) {
    final can = c.canMuteAll, off = c.allMuted;
    void tap() => _run(c.toggleMuteAll);
    return Semantics(
      button: true,
      excludeSemantics: true,
      label: off ? 'Unmute all' : 'Mute all',
      onTap: tap,
      child: Material(
        color: Look.black.card,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: tap,
          child: SizedBox(
            width: 52,
            height: 46,
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(off || !can ? Icons.volume_off_rounded : Icons.volume_up_rounded,
                  size: 20, color: !can ? Look.black.dim : off ? const Color(0xFFFF6B7D) : Colors.white),
              const SizedBox(height: 2),
              Text(off ? 'Unmute all' : 'Mute all',
                  textScaler: TextScaler.noScaling, maxLines: 1, style: TextStyle(fontSize: 9, height: 1, color: can ? Colors.white : Look.black.dim)),
            ]),
          ),
        ),
      ),
    );
  }

  /// Where the playhead is and how long the video lasts.
  Widget _time(EditorController c) => Watch<int>(
        on: c.playhead,
        read: () => c.playhead.value ~/ 1000000 * 1000000,
        build: (_, us) => Semantics(
          container: true,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text.rich(
              TextSpan(children: [
                TextSpan(text: p.clock(us)),
                TextSpan(text: ' / ${p.clock(c.project.durationUs)}', style: TextStyle(color: Look.black.dim)),
              ]),
              // Read out as one place while a short piece repeats, not twice a second.
              semanticsLabel: '${p.clock(c.repeatsFrom ?? us)} / ${p.clock(c.project.durationUs)}',
              maxLines: 1,
              style: const TextStyle(fontSize: 12.5, fontFeatures: [FontFeature.tabularFigures()]),
            ),
          ),
        ),
      );

  /// The way to the AI Agent, always in the same place on the left.
  Widget _agentButton() => Semantics(
        button: true,
        label: 'AI Agent',
        excludeSemantics: true,
        onTap: () => _agent(),
        child: Material(
          elevation: 6,
          shape: const CircleBorder(),
          clipBehavior: Clip.antiAlias,
          child: Ink(
            width: 48,
            height: 48,
            decoration: const BoxDecoration(gradient: kBrand),
            child: InkWell(
              onTap: () => _agent(),
              child: const Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(Icons.auto_awesome_rounded, size: 18, color: Colors.white),
                Text('AI', textScaler: TextScaler.noScaling, style: TextStyle(fontSize: 11, height: 1.1, fontWeight: FontWeight.w800, color: Colors.white)),
              ]),
            ),
          ),
        ),
      );

  static const _playH = 40.0;
  Widget _controls(EditorController c) => SizedBox(
        height: _playH,
        child: IconButtonTheme(
        data: IconButtonThemeData(style: IconButton.styleFrom(minimumSize: const Size(44, 36), padding: EdgeInsets.zero, tapTargetSize: MaterialTapTargetSize.shrinkWrap)),
        child: Row(children: [
          SizedBox(
            width: 144,
            child: Row(children: [
              Padding(
                padding: const EdgeInsets.only(left: 4),
                child: IconButton(
                    onPressed: () {
                      _closePanel();
                      setState(() => _full = !_full);
                    },
                    icon: Icon(_full ? Icons.close_fullscreen_rounded : Icons.open_in_full_rounded,
                        size: 21, semanticLabel: _full ? 'Leave full screen' : 'Full screen')),
              ),
              Expanded(child: _time(c)),
            ]),
          ),
          Expanded(
            child: Center(
              child: IconButton(
                tooltip: c.playing ? 'Pause' : 'Play',
                iconSize: 32,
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
                Watch<(bool, bool)>(
                  on: c.playhead,
                  read: () {
                    final t = c.selected, can = t != null && _picture(t);
                    return (can, can && c.keyframeHere(t) != null);
                  },
                  build: (_, now) {
                    final (can, here) = now;
                    final sound = c.selected?.isAudio ?? false; // a sound has nothing to animate
                    return IconButton(
                      onPressed: c.project.clips.isEmpty || sound ? null : () => can ? _keyframe() : _say('Tap a clip in the timeline first'),
                      icon: KeyframeIcon(
                          size: 29, pair: true, mark: here ? '-' : '+', color: can ? Colors.white : Look.black.dim.withAlpha(sound ? 80 : 130),
                          label: here ? 'Remove keyframe' : 'Add keyframe'),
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
        ])),
      );

  /// With nothing selected: what can be added to the video. With a clip selected: what can be done to it.
  Widget _toolbar(EditorController c) {
    final has = c.project.clips.isNotEmpty, k = c.selected, many = c.chosen;
    // What belongs to words and captions alone.
    final own = k == null || !k.isText
        ? const <Widget>[]
        : k.style['caption'] != true
            ? [_button('Edit text', Icons.edit_rounded, _style)]
            : [
                _button('Style', Icons.style_outlined, () => _captions(line: k.id)),
                _button('Edit', Icons.edit_note_rounded, () => _captions(start: 2, line: k.id)),
                _button('Move', Icons.open_with_rounded, () => _say('Drag the caption on the video. Two fingers make it larger or turn it. ${c.captionsTogether ? 'All captions move together.' : 'Only this one moves.'}')),
                _button('All captions', Icons.closed_caption_rounded, _captions),
              ];
    final tools = many != null
        ? [
            _button('Copy', Icons.copy_rounded, many.isEmpty ? null : _copy),
            _button('Delete', Icons.delete_outline_rounded, many.isEmpty ? null : () => _run(c.delete)),
            Center(child: Padding(padding: const EdgeInsets.symmetric(horizontal: 10), child: Text(many.isEmpty ? 'Tap the clips you want' : '${many.length} chosen', style: TextStyle(color: Look.black.dim)))),
          ]
        : k == null
        ? [
            _button('Edit', Icons.content_cut_rounded, has ? () => c.select(c.target!.id) : null),
            _button('Split', Icons.vertical_split_rounded, has ? _split : null),
            _button('Audio', Icons.music_note_rounded, has ? _addAudio : null),
            _button('Text', Icons.title_rounded, has ? _addText : null),
            _button('Effects', Icons.auto_awesome_rounded, has ? () => _styles(effects: true) : null),
            _button('Overlay', Icons.photo_size_select_large_rounded, has ? _overlay : null),
            _button('Captions', Icons.closed_caption_rounded, has ? _captions : null),
            _button('Filters', Icons.filter_vintage_outlined, has ? () => _styles(effects: false) : null),
            _button('Mask', Icons.vignette_rounded, has ? _maskPanel : null, tile: true),
            _button('Keyframe', Icons.diamond_outlined, has ? _keyframes : null, tile: true),
            _button('Remove BG', Icons.person_off_outlined, has ? _removeBg : null, tile: true),
            _button('Templates', Icons.dashboard_customize_rounded, has ? _templates : null),
            if (c.texts.length > 1) _button('Edit texts', Icons.edit_note_rounded, _texts),
            _button('Stickers', Icons.emoji_emotions_outlined, has ? _sticker : null),
            _button('Adjust all', Icons.layers_rounded, has ? _adjustLayer : null),
            _button('Aspect ratio', Icons.aspect_ratio_rounded, has ? () => _show<void>('ratio', () => RatioSheet(controller: c)) : null),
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
            if (k.isText) ...own,
            _button('Split', Icons.vertical_split_rounded, _split),
            if (k.hasAudio) _button('Volume', k.muted ? Icons.volume_off_rounded : Icons.volume_up_rounded, _sound),
            if (_picture(k)) _button('Animations', Icons.motion_photos_on_outlined, _animations),
            if (!k.isAudio && !k.isText) _button('Effects', Icons.auto_awesome_rounded, () => _styles(effects: true)),
            _button('Copy', Icons.copy_rounded, _copy),
            _button('Delete', Icons.delete_outline_rounded, () => _run(c.delete)),
            _button('Delete all', Icons.delete_sweep_outlined, () => _deleteAll(k)),
            if (k.isVideo && k.hasAudio && !k.frozen) _button('Extract audio', Icons.multitrack_audio_rounded, () => _extractAudio(k)),
            if (k.hasAudio)
              _button(k.muted ? 'Unmute' : 'Mute', k.muted ? Icons.volume_off_rounded : Icons.volume_up_rounded, () => _run(() => c.toggleMute(k))),
            if (_isPicture(k)) _button('Overlay', Icons.photo_size_select_large_rounded, _overlay, tile: true),
            if (_isPicture(k)) _button('Mask', Icons.vignette_rounded, _maskPanel, tile: true),
            if (_picture(k)) _button('Keyframe', Icons.diamond_outlined, _keyframes, tile: true),
            if (_isPicture(k)) _button('Remove BG', Icons.person_off_outlined, _removeBg, tile: true),
            if (_picture(k)) _button('Opacity', Icons.opacity_rounded, () => _open('blend', (id) => FrameSheet(controller: c, clipId: id))),
            if (_picture(k)) _button('Blend', Icons.join_inner_rounded, () => _open('blend', (id) => FrameSheet(controller: c, clipId: id))),
            if (_isPicture(k))
              _button('Crop', Icons.crop_rotate_rounded, () => _open('crop', (id) => CropSheet(controller: c, clipId: id), fits: _isPicture, share: .4)),
            if ((k.isVideo || k.isAudio) && !k.frozen)
              _button('Speed', Icons.speed_rounded, () => _open('speed', (id) => SpeedSheet(controller: c, clipId: id), fits: (_) => true)),
            if (_isPicture(k) || k.isSticker || k.isAdjust) _button('Filters', Icons.filter_vintage_outlined, () => _styles(effects: false)),
            if (!k.isAudio && !k.isText)
              _button('Adjust', Icons.tune_rounded, () => _open('adjust', (id) => LookSheet(controller: c, clipId: id), fits: (_) => true)),
            if (_picture(k)) _button('Motion', Icons.animation_rounded, () => _open('motion', (id) => MotionSheet(controller: c, clipId: id))),
            if (!k.isAdjust && !k.isText)
              _button('Smart', Icons.auto_fix_high_rounded, () => _open('smart', (id) => SmartSheet(controller: c, clipId: id), fits: (_) => true)),
            if (k.isVideo) _button('Reverse', Icons.fast_rewind_rounded, () => _run(c.reverse)),
            if (k.onMain) _button('Freeze', Icons.ac_unit_rounded, () => _run(c.freeze)),
            if (!k.onMain && c.project.layers[k.trackIndex].clips.length > 1)
              _button('Close gaps', Icons.compress_rounded, () => _run(() => c.edit('closeGaps', {'trackIndex': k.trackIndex}))),
          ];
    return Container(
      key: const ValueKey('toolbar'),
      height: _toolsH,
      decoration: BoxDecoration(border: Border(top: BorderSide(color: Look.black.line))),
      child: Row(children: [
        if (k != null || many != null)
          Semantics(
            button: true,
            label: 'Back to all tools',
            child: InkWell(
              onTap: () => many != null ? c.stopChoosing() : c.select(null),
              child: Container(
                width: 36,
                margin: const EdgeInsets.fromLTRB(6, 9, 2, 9),
                decoration: BoxDecoration(color: Look.black.line, borderRadius: BorderRadius.circular(10)),
                child: const Center(child: Icon(Icons.chevron_left_rounded)),
              ),
            ),
          ),
        Expanded(
          child: LayoutBuilder(builder: (_, box) {
            // As many buttons as fit whole; the row always comes to rest at the edge of one.
            final each = box.maxWidth / math.max(1, (box.maxWidth / 59).floor());
            return ListView(
                key: ValueKey(many != null ? 'chosen' : k == null ? 'all tools' : 'clip tools ${k.type}'),
                scrollDirection: Axis.horizontal,
                physics: _WholeButtons(each),
                children: [for (final t in tools) t is Center ? t : SizedBox(width: each, child: t)]);
          }),
        ),
      ]),
    );
  }

  /// [tile] lifts a button out of the row.
  Widget _button(String name, IconData icon, VoidCallback? onTap, {bool tile = false}) {
    final id = kButtonFeature[name];
    if (id != null && Feature.of(id).isLocked) onTap = () => _say('${Feature.of(id).name} is locked');
    final color = onTap == null ? Look.black.dim : Colors.white;
    return Padding(
      padding: tile ? const EdgeInsets.symmetric(horizontal: 2, vertical: 4) : EdgeInsets.zero,
      child: Material(
        color: tile ? Look.black.line : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              name == 'Keyframe' ? KeyframeIcon(size: 23, color: color, pair: true, mark: '+') : Icon(icon, size: 23, color: color),
              const SizedBox(height: 4),
              // Long names take two lines, so that no word is cut.
              if (name.contains(' '))
                Text(name, textAlign: TextAlign.center, maxLines: 2, textScaler: TextScaler.noScaling, style: TextStyle(fontSize: 11, height: 1.08, color: color))
              else
                FittedBox(fit: BoxFit.scaleDown, child: Text(name, maxLines: 1, textScaler: TextScaler.noScaling, style: TextStyle(fontSize: 11.5, height: 1.12, color: color))),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Lets the row of tools stop only where whole buttons are on the screen.
class _WholeButtons extends ScrollPhysics {
  final double each;
  const _WholeButtons(this.each, {super.parent});
  @override
  _WholeButtons applyTo(ScrollPhysics? ancestor) => _WholeButtons(each, parent: buildParent(ancestor));
  @override
  Simulation? createBallisticSimulation(ScrollMetrics position, double velocity) {
    if (position.outOfRange) return super.createBallisticSimulation(position, velocity);
    // Where it would come to rest by itself, moved to the nearest edge.
    final natural = super.createBallisticSimulation(position, velocity)?.x(double.infinity) ?? position.pixels;
    final to = ((natural.isFinite ? natural : position.pixels + velocity * .3) / each).round() * each;
    final goal = to.clamp(position.minScrollExtent, position.maxScrollExtent).toDouble();
    if ((goal - position.pixels).abs() < toleranceFor(position).distance) return null;
    return ScrollSpringSimulation(spring, position.pixels, goal, velocity, tolerance: toleranceFor(position));
  }
}

/// One open drawer and the answer it will give.
class _Panel<T> {
  final String kind;
  final String? clip;

  /// How much of the height it would like to have.
  final double share;
  final Widget Function() build;
  final result = Completer<T?>();
  _Panel(this.kind, this.clip, this.share, this.build);
  void done(Object? value) {
    if (!result.isCompleted) result.complete(value is T ? value : null);
  }
}
