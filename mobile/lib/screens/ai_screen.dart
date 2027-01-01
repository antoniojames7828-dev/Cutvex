import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/app_state.dart';
import '../core/creation.dart';
import '../core/editor_controller.dart';
import '../core/look.dart';
import '../core/media.dart';
import '../core/project.dart' show clock;
import '../core/server.dart';
import 'agent_panel.dart' show Notice, kEditSoon, mayShare;
import 'parts.dart';
import 'smart_sheet.dart' show kLanguages;

enum AiPage { home, idea, picture, voice, account }

/// Everything the AI can do, on one full screen: a wish, four cards, and one simple page for each.
class AiScreen extends StatefulWidget {
  final EditorController controller;
  final Creation creation;
  final AiPage start;

  /// To the video with the conversation under it. [wish] is sent at once.
  final Future<void> Function(String wish) onEdit;

  /// To the video with this sound file added.
  final Future<void> Function(String uri) onVoice;

  /// Something was put on the timeline: show it.
  final VoidCallback onVideo;

  /// Leaves the first page.
  final VoidCallback onClose;
  const AiScreen({super.key, required this.controller, required this.creation, required this.onEdit, required this.onVoice, required this.onVideo, required this.onClose, this.start = AiPage.home});
  @override
  State<AiScreen> createState() => _AiScreenState();
}

class _AiScreenState extends State<AiScreen> {
  late AiPage _page = widget.start;

  /// The page somebody wanted before signing in; null with [_editNext] for the video itself.
  AiPage? _next;
  bool _editNext = false;
  final _wish = TextEditingController();

  EditorController get c => widget.controller;
  AppState get app => c.app;
  Creation get k => widget.creation;

  @override
  void initState() {
    super.initState();
    app.lookAround();
    app.addListener(_goOn);
    // A direct way in, too, begins with signing in.
    if (!app.hasAi) {
      _page = AiPage.home;
    } else if (_page == AiPage.idea && k.shots.isEmpty) {
      _page = _via(AiPage.idea);
    }
  }

  @override
  void dispose() {
    app.removeListener(_goOn);
    _wish.dispose();
    super.dispose();
  }

  AiPage _via(AiPage to) {
    if (app.studio.isSet) return to;
    _next = to;
    return AiPage.account;
  }

  /// Signing in has worked: on to what was wanted.
  void _goOn() {
    if (!mounted || _page != AiPage.account || !app.studio.isSet) return;
    if (_editNext) {
      _editNext = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onEdit(_wish.text.trim());
      });
    } else if (_next != null) {
      final to = _next!;
      _next = null;
      setState(() => _page = to);
    } else if (widget.start == AiPage.account) {
      // Came from the conversation: back to it.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onClose();
      });
    }
  }

  void _to(AiPage page) {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _page = page);
  }

  void _back() {
    _next = null;
    _editNext = false;
    _page == AiPage.home ? widget.onClose() : _to(AiPage.home);
  }

  void _edit() {
    FocusManager.instance.primaryFocus?.unfocus();
    final wish = _wish.text.trim();
    // Own words need the AI. Without any, or while signing in is closed, the video opens at once.
    if (wish.isNotEmpty && !app.studio.isSet && app.signInOpen != false) {
      _editNext = true;
      return _to(AiPage.account);
    }
    widget.onEdit(wish);
  }

  static const _names = {
    AiPage.home: 'AI', AiPage.idea: 'Video from an idea', AiPage.picture: 'Picture', AiPage.voice: 'Voiceover text', AiPage.account: 'Your account',
  };

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: false,
        onPopInvokedWithResult: (popped, _) {
          if (!popped) _back();
        },
        child: Scaffold(
          backgroundColor: Colors.black,
          body: SafeArea(
            child: ListenableBuilder(
              listenable: Listenable.merge([app, k, c]),
              builder: (context, _) => AbsorbPointer(
                absorbing: c.working,
                child: Column(children: [
                  Row(children: [
                    IconButton(
                        onPressed: _back,
                        icon: Icon(_page == AiPage.home ? Icons.close_rounded : Icons.arrow_back_rounded, semanticLabel: _page == AiPage.home ? 'Close AI' : 'Back to all AI tools')),
                    Expanded(child: Text(_names[_page]!, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700))),
                    if (_page != AiPage.account && app.hasAi)
                      IconButton(onPressed: () => _to(AiPage.account), icon: Icon(Icons.account_circle_outlined, color: Look.black.dim, semanticLabel: 'Your account')),
                  ]),
                  Expanded(
                    child: switch (_page) {
                      AiPage.home => app.hasAi ? _home() : _soon(),
                      AiPage.idea => _Idea(c, k, _wish, widget.onVideo),
                      AiPage.picture => _Picture(c, _wish, widget.onVideo),
                      AiPage.voice => _Voice(c, _wish, widget.onVoice),
                      AiPage.account => _Account(app, waiting: _next != null || _editNext, onSkip: _editNext ? () => widget.onEdit('') : null),
                    },
                  ),
                ]),
              ),
            ),
          ),
        ),
      );

  /// For phones where the AI is not open yet: what works now, and the rest in grey.
  Widget _soon() => ListView(key: const ValueKey('ai soon'), padding: const EdgeInsets.fromLTRB(16, 6, 16, 20), children: [
        const Text('AI is coming soon', style: TextStyle(fontSize: 25, height: 1.2, fontWeight: FontWeight.w800)),
        const SizedBox(height: 16),
        _Card('Edit my video', kEditSoon, Icons.auto_fix_high_rounded, const [Color(0xFF3D7BFF), Color(0xFF2752C9)], () => widget.onEdit('')),
        const SizedBox(height: 4),
        for (final (name, icon) in const [
          ('Video from an idea', Icons.movie_creation_rounded), ('Picture', Icons.image_rounded), ('Voiceover text', Icons.mic_rounded), ('Real AI video', Icons.videocam_rounded),
        ])
          Container(
            margin: const EdgeInsets.only(top: 10),
            padding: const EdgeInsets.all(15),
            decoration: BoxDecoration(color: Look.black.card, borderRadius: BorderRadius.circular(18)),
            child: Row(children: [
              Icon(icon, size: 26, color: Look.black.dim),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(name, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: Look.black.dim)),
                  const SizedBox(height: 2),
                  Text('Coming soon', style: TextStyle(fontSize: 13, color: Look.black.dim)),
                ]),
              ),
            ]),
          ),
      ]);

  Widget _home() {
    final cards = [
      _Card('Edit my video', 'Say what to change', Icons.auto_fix_high_rounded, const [Color(0xFF3D7BFF), Color(0xFF2752C9)], _edit),
      if (app.can('idea') != false)
        _Card('Video from an idea', 'With pictures, voice and music', Icons.movie_creation_rounded, const [Color(0xFF8B5CFF), Color(0xFF5B33C4)], () => _to(_via(AiPage.idea))),
      if (app.can('picture') != false)
        _Card('Picture', 'Describe it and get it', Icons.image_rounded, const [Color(0xFFE83E7C), Color(0xFFA3205A)], () => _to(_via(AiPage.picture))),
      if (app.can('voice') != false)
        _Card('Voiceover text', 'Words to speak in your video', Icons.mic_rounded, const [Color(0xFF138A72), Color(0xFF0B5C4C)], () => _to(_via(AiPage.voice))),
    ];
    final soon = [
      if (app.can('idea') == false) 'video from an idea', if (app.can('picture') == false) 'pictures', if (app.can('voice') == false) 'voiceover texts',
      'real AI video', 'moving photos', 'voice cloning', 'AI music',
    ];
    return LayoutBuilder(builder: (context, box) {
      final two = box.maxWidth / MediaQuery.textScalerOf(context).scale(1) >= 300;
      return ListView(key: const ValueKey('ai home'), padding: const EdgeInsets.fromLTRB(16, 6, 16, 20), children: [
        const Text('What do you want to make?', style: TextStyle(fontSize: 25, height: 1.2, fontWeight: FontWeight.w800)),
        const SizedBox(height: 14),
        _Box(_wish, 'For example: a short video about a day at the sea', lines: 4),
        const SizedBox(height: 16),
        Text('Then tap one:', style: TextStyle(color: Look.black.dim)),
        const SizedBox(height: 10),
        for (var i = 0; i < cards.length; i += two ? 2 : 1)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: IntrinsicHeight(
              child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Expanded(child: cards[i]),
                if (two && i + 1 < cards.length) ...[const SizedBox(width: 12), Expanded(child: cards[i + 1])],
              ]),
            ),
          ),
        const SizedBox(height: 4),
        Text('Coming soon: ${soon.join(', ')}', style: TextStyle(fontSize: 12.5, height: 1.35, color: Look.black.dim)),
      ]);
    });
  }
}

/// The same large field everywhere.
class _Box extends StatelessWidget {
  final TextEditingController text;
  final String hint;
  final int lines, most;
  const _Box(this.text, this.hint, {this.lines = 3, this.most = 2000});
  @override
  Widget build(BuildContext context) => Semantics(
        container: true,
        child: TextField(
          controller: text,
          minLines: lines,
          maxLines: 8,
          textCapitalization: TextCapitalization.sentences,
          inputFormatters: [LengthLimitingTextInputFormatter(most)],
          style: const TextStyle(fontSize: 17, height: 1.35),
          decoration: InputDecoration(
            hintText: hint, hintMaxLines: 5, hintStyle: TextStyle(color: Look.black.dim), filled: true, fillColor: Look.black.card,
            contentPadding: const EdgeInsets.all(16),
            enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(18), borderSide: BorderSide(color: Look.black.line, width: 1.5)),
            focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(18), borderSide: const BorderSide(color: kBlue, width: 2)),
          ),
        ),
      );
}

class _Card extends StatelessWidget {
  final String name, about;
  final IconData icon;
  final List<Color> colors;
  final VoidCallback onTap;
  const _Card(this.name, this.about, this.icon, this.colors, this.onTap);
  @override
  Widget build(BuildContext context) => Material(
        color: Colors.transparent,
        child: Ink(
          decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: colors), borderRadius: BorderRadius.circular(20)),
          child: InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: onTap,
            child: Container(
              constraints: const BoxConstraints(minHeight: 132),
              padding: const EdgeInsets.all(15),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                Icon(icon, size: 32, color: Colors.white),
                Padding(
                  padding: const EdgeInsets.only(top: 14),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(name, style: const TextStyle(fontSize: 17, height: 1.15, fontWeight: FontWeight.w800, color: Colors.white)),
                    const SizedBox(height: 4),
                    Text(about, style: const TextStyle(fontSize: 13, height: 1.25, color: Colors.white)),
                  ]),
                ),
              ]),
            ),
          ),
        ),
      );
}

/// What stands in the way of the AI, or nothing.
Widget? _waiting(AppState app, String tool) {
  if (!app.studio.isSet) return const Notice('Sign in first: tap the round picture at the top.');
  if (app.models == null && app.modelsError == null) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(children: [
        const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2.2)),
        const SizedBox(width: 12),
        Expanded(child: Text('Waking up the AI. This can take a minute.', style: TextStyle(color: Look.black.dim))),
      ]),
    );
  }
  if (app.models == null) return Notice(app.modelsError!, button: 'Try again', onTap: app.loadModels);
  if (app.can(tool) == false) return const Notice('This is coming soon.');
  return null;
}

Widget _problem(String text) => Padding(padding: const EdgeInsets.only(top: 10), child: Text(text, style: const TextStyle(height: 1.35, color: Color(0xFFFF8593))));

/// One large button at the end of a page.
Widget _go(String text, VoidCallback? onTap, {bool busy = false}) => Padding(
      padding: const EdgeInsets.only(top: 14),
      child: FilledButton(
        onPressed: busy ? null : onTap,
        style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(54), padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10)),
        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          if (busy) const Padding(padding: EdgeInsets.only(right: 10), child: SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2.2))),
          Flexible(child: Text(text, textAlign: TextAlign.center, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700))),
        ]),
      ),
    );

const _shapes = {'9:16': 'Tall', '16:9': 'Wide', '1:1': 'Square'};

// ------------------------------------------------------------ a video from an idea

class _Idea extends StatefulWidget {
  final EditorController c;
  final Creation creation;
  final TextEditingController wish;
  final VoidCallback onVideo;
  const _Idea(this.c, this.creation, this.wish, this.onVideo);
  @override
  State<_Idea> createState() => _IdeaState();
}

class _IdeaState extends State<_Idea> {
  final _page = ScrollController();
  int _seconds = 30;
  late String _ratio = c.project.clips.isEmpty ? '9:16' : c.project.ratio;
  bool _voice = true, _captions = true, _song = true;
  String? _said;

  EditorController get c => widget.c;
  Creation get k => widget.creation;

  @override
  void dispose() {
    _page.dispose();
    super.dispose();
  }

  Future<void> _write() async {
    final idea = widget.wish.text.trim();
    if (idea.length < 3) return setState(() => _said = 'Write your idea first.');
    if (!await mayShare(context, c.app) || !mounted) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _said = null);
    await k.write(idea, _seconds, c.project.clips.isEmpty ? _ratio : c.project.ratio);
    if (mounted && _page.hasClients) _page.jumpTo(0);
  }

  Future<void> _place() async {
    final error = await k.place(voice: _voice, captions: _captions && _voice, song: _song);
    // Something is missing, such as the voice of the phone: say so here first.
    if (mounted && error == null && k.error == null && k.note == null) widget.onVideo();
  }

  Future<void> _change(Shot s) async {
    final picture = TextEditingController(text: s.picture), voice = TextEditingController(text: s.voice);
    var length = s.seconds;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, set) => AlertDialog(
          title: Text(s.title.isEmpty ? 'Scene' : s.title),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextField(controller: picture, minLines: 2, maxLines: 6, decoration: const InputDecoration(labelText: 'What is seen')),
              TextField(controller: voice, minLines: 1, maxLines: 4, decoration: const InputDecoration(labelText: 'What the voice says')),
              Row(children: [
                Text('$length s'),
                Expanded(child: Slider(value: length.toDouble().clamp(5, 10), min: 5, max: 10, divisions: 5, onChanged: (v) => set(() => length = v.round()))),
              ]),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Save')),
          ],
        ),
      ),
    );
    if (ok == true && picture.text.trim().isNotEmpty) k.change(s, picture: picture.text.trim(), voice: voice.text.trim(), length: length);
  }

  Widget _scene(int i, Shot s) {
    final icon = switch (s.state) {
      ShotState.waiting => Icon(Icons.schedule_rounded, size: 22, color: Look.black.dim),
      ShotState.making => const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2.2)),
      ShotState.done => const Icon(Icons.check_circle_rounded, size: 22, color: Color(0xFF7BE0C3)),
      ShotState.failed => const Icon(Icons.error_rounded, size: 22, color: Color(0xFFFF6B7D)),
    };
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
      decoration: BoxDecoration(color: Look.black.card, borderRadius: BorderRadius.circular(16)),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(width: 30, child: k.approved ? Align(alignment: Alignment.topLeft, child: icon) : Text('${i + 1}', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: kBlue))),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(s.title.isEmpty ? 'Scene ${i + 1}' : s.title, style: const TextStyle(fontWeight: FontWeight.w700)),
            if (!k.approved) ...[
              const SizedBox(height: 3),
              Text(s.picture, style: TextStyle(fontSize: 13.5, height: 1.3, color: Look.black.dim)),
              if (s.voice.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 5), child: Text('Voice: ${s.voice}', style: const TextStyle(fontSize: 13.5, height: 1.3))),
            ],
            if (s.error != null) Text(s.error!, style: const TextStyle(fontSize: 13.5, color: Color(0xFFFF8593))),
            if (s.state == ShotState.failed) TextButton(onPressed: () => k.retry(s), child: const Text('Try again')),
          ]),
        ),
        if (!k.approved)
          Column(children: [
            IconButton(onPressed: () => _change(s), icon: Icon(Icons.edit_rounded, size: 20, semanticLabel: 'Change scene ${i + 1}')),
            if (k.shots.length > 1) IconButton(onPressed: () => k.remove(s), icon: Icon(Icons.close_rounded, size: 20, semanticLabel: 'Remove scene ${i + 1}')),
          ])
        else
          const SizedBox(width: 8),
      ]),
    );
  }

  List<Widget> _ask() {
    final wait = _waiting(c.app, 'idea');
    return [
      if (wait != null) wait,
      _Box(widget.wish, 'What should the video be about? For example: a boy who loves to dance', most: 3000),
      const Label('How long?'),
      Choices(options: const {'15': '15 s', '30': '30 s', '60': '1 min', '120': '2 min'}, value: '$_seconds', onChanged: (v) => setState(() => _seconds = int.parse(v))),
      if (c.project.clips.isEmpty) ...[
        const Label('Which shape?'),
        Choices(options: _shapes, value: _ratio, onChanged: (v) => setState(() => _ratio = v)),
      ],
      _go(k.busy ?? 'Show me the scenes', wait == null ? _write : null, busy: k.busy != null),
      const SizedBox(height: 8),
      Text('You see every scene first and can change it.', textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: Look.black.dim)),
      if (_said ?? k.error case final said?) _problem(said),
    ];
  }

  List<Widget> _story() {
    final m = k.model, n = k.shots.length;
    return [
      Text(k.title, style: const TextStyle(fontSize: 20, height: 1.2, fontWeight: FontWeight.w800)),
      Text('$n ${n == 1 ? 'scene' : 'scenes'}, ${clock(k.seconds * 1000000)}', style: TextStyle(color: Look.black.dim)),
      if (k.approved) ...[
        const SizedBox(height: 12),
        LinearProgressIndicator(value: k.done / n, minHeight: 8, backgroundColor: Look.black.line, borderRadius: BorderRadius.circular(4)),
        const SizedBox(height: 8),
        Text(k.busy ?? (k.running ? '${k.done} of $n ready. Please keep Cutvex open.' : k.done == n ? 'All scenes are ready.' : '${k.done} of $n scenes are ready.'), style: TextStyle(color: Look.black.dim)),
      ],
      for (final (i, s) in k.shots.indexed) _scene(i, s),
      if (k.error != null) _problem(k.error!),
      if (!k.approved) ...[
        // Money is never spent without its price on the screen.
        if (!m.free) Notice('${m.name}: estimated cost ${dollars(k.cost(m))}, paid from the credit at ${m.company}. Taxes can be added.'),
        _go(m.free ? 'Looks good, make it' : 'Yes, make it for ${dollars(k.cost(m))}', m.ready && !m.locked && k.busy == null ? () {
          k.approve(m);
          _page.jumpTo(0);
        } : null),
      ] else ...[
        if (!k.running && k.done < n && !k.failed) _go('Go on', k.run),
        if (!k.running && k.done > 0) ...[
          const SizedBox(height: 8),
          for (final (name, on, set) in [
            ('Voice', _voice, (bool v) => _voice = v), ('Captions', _captions && _voice, (bool v) => _captions = v), ('Music', _song, (bool v) => _song = v),
          ])
            SwitchListTile(contentPadding: EdgeInsets.zero, title: Text(name), value: on, onChanged: name == 'Captions' && !_voice ? null : (v) => setState(() => set(v))),
          if (k.note != null) Notice(k.note!, button: 'Open my video', onTap: widget.onVideo),
          _go(k.placed ? 'Add it to my video again' : k.done < n ? 'Use the ${k.done} finished scenes' : 'Open my video', _place, busy: k.busy != null),
        ],
      ],
      Center(child: Padding(padding: const EdgeInsets.only(top: 6), child: TextButton(onPressed: k.running || k.busy != null ? null : k.startOver, child: const Text('Start again with another idea')))),
    ];
  }

  @override
  Widget build(BuildContext context) =>
      ListView(key: const ValueKey('idea'), controller: _page, padding: const EdgeInsets.fromLTRB(16, 8, 16, 24), children: k.shots.isEmpty ? _ask() : _story());
}

// ------------------------------------------------------------ a picture

class _Picture extends StatefulWidget {
  final EditorController c;
  final TextEditingController wish;
  final VoidCallback onVideo;
  const _Picture(this.c, this.wish, this.onVideo);
  @override
  State<_Picture> createState() => _PictureState();
}

class _PictureState extends State<_Picture> {
  late String _ratio = c.project.clips.isEmpty ? '9:16' : c.project.ratio;
  bool _sticker = false, _busy = false;
  String? _said;
  File? _made;
  bool _isSticker = false;

  EditorController get c => widget.c;

  Future<void> _work(Future<void> Function() job) async {
    setState(() {
      _busy = true;
      _said = null;
    });
    try {
      await job();
    } on ServerException catch (e) {
      _said = e.message;
    } on PlatformException catch (e) {
      _said = 'This did not work: ${e.message ?? 'the phone refused it'}.';
    } on FileSystemException {
      _said = 'The picture could not be saved. Is there room on your phone?';
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _make() async {
    final text = widget.wish.text.trim();
    if (text.length < 3) return setState(() => _said = 'Describe the picture first.');
    if (!await mayShare(context, c.app) || !mounted) return;
    FocusManager.instance.primaryFocus?.unfocus();
    await _work(() async {
      final sticker = _sticker && c.project.clips.isNotEmpty;
      final url = await c.app.studio.image(
          sticker ? 'Die-cut sticker with a thick white border: $text. One object in the middle, on a completely plain, evenly lit, pure green background' : text,
          sticker ? '1:1' : _ratio, c.app.model('image').id);
      final to = File(c.app.projectFile(c.draftId, 'ai_${DateTime.now().millisecondsSinceEpoch}.jpg'));
      await StudioServer.download(url, to);
      _made = to;
      _isSticker = sticker;
    });
  }

  void _tell(String text) => _said = text;

  Future<void> _use() => _work(() async {
        final uri = Uri.file(_made!.path).toString();
        if (!_isSticker) {
          final failed = await c.addMedia([uri]);
          if (failed.isNotEmpty) return _tell(failed.first);
        } else {
          final failed = await c.addOverlay([uri]);
          if (failed.isNotEmpty) return _tell(failed.first);
          final k = c.selected;
          if (k == null) return _tell('The sticker could not be added.');
          // Drawn on green, which the green screen tool then removes.
          final error = c.edit('setLook', {'clipId': k.id, 'look': {'key': {'color': '#28C840', 'reach': .2, 'soft': .06, 'spill': 1.0}}});
          if (error != null) return _tell(error);
        }
        if (mounted) widget.onVideo();
      });

  @override
  Widget build(BuildContext context) {
    final wait = _waiting(c.app, 'picture'), made = _made;
    return ListView(key: const ValueKey('picture'), padding: const EdgeInsets.fromLTRB(16, 8, 16, 24), children: [
      if (wait != null) wait,
      if (made == null) ...[
        _Box(widget.wish, 'What should be in the picture? For example: a red boat at sunset', most: 1500),
        if (!_sticker) ...[
          const Label('Which shape?'),
          Choices(options: _shapes, value: _shapes.containsKey(_ratio) ? _ratio : '9:16', onChanged: (v) => setState(() => _ratio = v)),
        ],
        if (c.project.clips.isNotEmpty)
          SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Make it a sticker'), subtitle: const Text('It lies on top of your video'), value: _sticker, onChanged: (v) => setState(() => _sticker = v)),
        _go(_busy ? 'Making your picture...' : 'Make my picture', wait == null ? _make : null, busy: _busy),
      ] else ...[
        ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .5),
          child: Center(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: Image.file(made, fit: BoxFit.contain, semanticLabel: 'Your new picture', errorBuilder: (_, __, ___) => const SizedBox.square(dimension: 200, child: Icon(Icons.image_outlined, size: 60))),
            ),
          ),
        ),
        _go(c.project.clips.isEmpty ? 'Start a video with it' : _isSticker ? 'Put it on my video' : 'Add it to my video', _use, busy: _busy),
        const SizedBox(height: 8),
        OutlinedButton(
            onPressed: _busy ? null : () => _work(() async {
                  await Media.publish(made.path, 'image/jpeg');
                  _said = 'Saved to your photos.';
                }),
            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(50)),
            child: const Text('Save to my photos')),
        TextButton(onPressed: _busy ? null : () => setState(() => _made = _said = null), child: const Text('Make another one')),
      ],
      if (_said != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(_said!, style: const TextStyle(height: 1.35))),
    ]);
  }
}

// ------------------------------------------------------------ words for the voice

class _Voice extends StatefulWidget {
  final EditorController c;
  final TextEditingController wish;
  final Future<void> Function(String uri) onVoice;
  const _Voice(this.c, this.wish, this.onVoice);
  @override
  State<_Voice> createState() => _VoiceState();
}

class _VoiceState extends State<_Voice> {
  int _seconds = 30;
  bool _busy = false;
  String? _text, _said;
  String _language = 'en';

  /// Spoken already, so that choosing no video costs nothing.
  (String, String)? _spoken;
  EditorController get c => widget.c;

  Future<void> _write() async {
    final topic = widget.wish.text.trim();
    if (topic.length < 3) return setState(() => _said = 'Write what it should be about first.');
    if (!await mayShare(context, c.app) || !mounted) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _busy = true;
      _said = null;
    });
    try {
      _text = await c.app.studio.script(topic, _seconds, c.app.model('text').id);
      _language = guessLanguage(_text!);
      _spoken = null;
    } on ServerException catch (e) {
      _said = e.message;
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _add() async {
    setState(() {
      _busy = true;
      _said = null;
    });
    try {
      if (_spoken?.$1 != _language) {
        final path = c.app.projectFile(c.draftId, 'speech${DateTime.now().millisecondsSinceEpoch}.wav');
        await Media.speak(_text!, path, _language, 1, 1);
        _spoken = (_language, Uri.file(path).toString());
      }
      if (mounted) await widget.onVoice(_spoken!.$2);
    } on PlatformException catch (e) {
      _said = 'The voice could not be made: ${e.message ?? 'the phone refused it'}. Look for "Text-to-speech" in the settings of your phone and install a voice there.';
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final wait = _waiting(c.app, 'voice');
    return ListView(key: const ValueKey('voice'), padding: const EdgeInsets.fromLTRB(16, 8, 16, 24), children: [
      if (wait != null) wait,
      if (_text == null) ...[
        _Box(widget.wish, 'What should the voice talk about? For example: three tips for better sleep', most: 1500),
        const Label('How long should it be spoken?'),
        Choices(options: const {'15': '15 s', '30': '30 s', '60': '1 min', '120': '2 min'}, value: '$_seconds', onChanged: (v) => setState(() => _seconds = int.parse(v))),
        _go(_busy ? 'Writing...' : 'Write my text', wait == null ? _write : null, busy: _busy),
      ] else ...[
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(color: Look.black.card, borderRadius: BorderRadius.circular(18)),
          child: SelectableText(_text!, style: const TextStyle(fontSize: 16.5, height: 1.45)),
        ),
        const Label('Language of the voice'),
        DropdownButton<String>(
            value: _language,
            isExpanded: true,
            items: [for (final e in kLanguages.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
            onChanged: _busy ? null : (v) => setState(() => _language = v!)),
        _go(_busy ? 'Making the voice...' : 'Add to my video', _add, busy: _busy),
        const SizedBox(height: 10),
        OutlinedButton(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: _text!));
              if (context.mounted) toast(context, 'Copied');
            },
            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(50)),
            child: const Text('Copy the text')),
        TextButton(onPressed: () => setState(() => _text = null), child: const Text('Write another one')),
      ],
      if (_said != null) _problem(_said!),
    ]);
  }
}

// ------------------------------------------------------------ account

class _Account extends StatefulWidget {
  final AppState app;

  /// Something was tapped that needs an account.
  final bool waiting;

  /// Editing goes on without an account, too.
  final VoidCallback? onSkip;
  const _Account(this.app, {this.waiting = false, this.onSkip});
  @override
  State<_Account> createState() => _AccountState();
}

class _AccountState extends State<_Account> {
  AppState get app => widget.app;
  bool _busy = false;
  String? _said;

  Future<void> _signIn() async {
    setState(() {
      _busy = true;
      _said = null;
    });
    try {
      await app.beginSignIn(app.server);
      _said = 'Sign in on the page of Google. It brings you back here.';
    } on ServerException catch (e) {
      _said = e.message;
    } on PlatformException {
      _said = 'No browser was found on this phone.';
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _forget() async {
    if (!await confirm(context, 'Delete your account?',
        'Your cloud backups and everything Cutvex keeps about you are deleted, and you are signed out. Projects on this phone stay. This cannot be undone.', 'Delete')) return;
    try {
      await app.studio.deleteMe();
      app.signOut();
      if (mounted) toast(context, 'Your account data is deleted');
    } on ServerException catch (e) {
      _said = e.message;
    }
    if (mounted) setState(() {});
  }

  Future<void> _report() async {
    final words = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Report a bad AI result'),
        content: SingleChildScrollView(
          child: TextField(controller: words, minLines: 3, maxLines: 6, inputFormatters: [LengthLimitingTextInputFormatter(2000)], decoration: const InputDecoration(border: OutlineInputBorder(), hintMaxLines: 4, hintText: 'What did you ask, and what was wrong?')),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Send')),
        ],
      ),
    );
    if (ok != true || words.text.trim().length < 3) return;
    try {
      await app.studio.report(words.text.trim());
      _said = 'Thank you, your report was sent.';
    } on ServerException catch (e) {
      _said = e.message;
    }
    if (mounted) setState(() {});
  }

  Widget _row(IconData icon, String name, VoidCallback onTap) => ListTile(contentPadding: EdgeInsets.zero, leading: Icon(icon), title: Text(name), onTap: onTap);

  @override
  Widget build(BuildContext context) => ListView(key: const ValueKey('account'), padding: const EdgeInsets.fromLTRB(16, 8, 16, 24), children: [
        if (app.studio.isSet) ...[
          Text(app.account.isEmpty ? 'You are signed in.' : 'Signed in as ${app.account}', style: const TextStyle(fontSize: 18, height: 1.3, fontWeight: FontWeight.w700)),
          const SizedBox(height: 14),
          _row(Icons.flag_outlined, 'Report a bad AI result', _report),
          _row(Icons.logout_rounded, 'Sign out', () {
            app.signOut();
            app.lookAround();
          }),
          if (app.account.isNotEmpty) _row(Icons.delete_outline_rounded, 'Delete my account', _forget),
        ] else if (app.signInOpen == false) ...[
          const Text('Signing in opens soon', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
          const SizedBox(height: 10),
          Text('You can already edit your videos without an account.', style: TextStyle(fontSize: 16, height: 1.4, color: Look.black.dim)),
        ] else ...[
          Text(widget.waiting ? 'Sign in once to use this' : 'Sign in to use the AI', style: const TextStyle(fontSize: 22, height: 1.2, fontWeight: FontWeight.w800)),
          const SizedBox(height: 10),
          Text('It is free, and there is a free share for every day. Cutvex only learns your email address.', style: TextStyle(fontSize: 16, height: 1.4, color: Look.black.dim)),
          const SizedBox(height: 6),
          _go(_busy ? 'One moment. This can take a minute.' : 'Sign in with Google', _signIn, busy: _busy),
        ],
        if (!app.studio.isSet && widget.onSkip != null) TextButton(onPressed: widget.onSkip, child: const Text('Edit my video without signing in')),
        if (_said != null) Padding(padding: const EdgeInsets.only(top: 14), child: Text(_said!, style: const TextStyle(height: 1.4))),
      ]);
}
