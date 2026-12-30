import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/agent.dart';
import '../core/app_state.dart';
import '../core/broll.dart';
import '../core/creation.dart';
import '../core/editor_controller.dart';
import '../core/look.dart';
import '../core/media.dart';
import '../core/project.dart' show clock;
import '../core/server.dart';
import '../core/smart.dart';
import 'parts.dart';
import 'server_guide.dart';

/// The AI Agent: a conversation that edits the timeline, videos from an idea, and the server behind both.
class AgentPanel extends StatefulWidget {
  final EditorController controller;
  final AgentChat chat;
  final Creation creation;

  /// 0 conversation, 1 create, 2 server, 3 B-roll.
  final int start;
  const AgentPanel({super.key, required this.controller, required this.chat, required this.creation, this.start = 0});
  @override
  State<AgentPanel> createState() => _AgentPanelState();
}

class _AgentPanelState extends State<AgentPanel> {
  late int _page = widget.start;
  EditorController get c => widget.controller;

  @override
  void initState() {
    super.initState();
    if (c.app.studio.isSet && c.app.models == null) c.app.loadModels();
  }

  void _to(int page) {
    // A field of the page that was left must not go on taking the letters.
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _page = page);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([c.app, widget.chat, widget.creation]),
        builder: (context, _) => SheetFrame(
          tabs: Row(children: [
            if (_page == 0)
              const SizedBox(width: 18)
            else
              IconButton(onPressed: () => _to(0), icon: const Icon(Icons.arrow_back_rounded, semanticLabel: 'Back to the AI')),
            Expanded(
                child: Text(const ['AI', 'Create with AI', 'AI settings', 'B-roll'][_page],
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700))),
            if (_page == 0) IconButton(onPressed: () => _to(2), icon: Icon(Icons.settings_outlined, size: 21, color: Look.black.dim, semanticLabel: 'AI settings')),
          ]),
          child: switch (_page) {
            0 => _Chat(c, widget.chat, () => _to(2), () => _to(1)),
            1 => _Create(c, widget.creation, () => _to(2), () => _to(3)),
            3 => _Films(c, () => _to(2)),
            _ => _Server(c),
          },
        ),
      );
}

/// Shown wherever a tool needs the server and there is none.
class ConnectFirst extends StatelessWidget {
  final String what;
  final VoidCallback onServer;
  const ConnectFirst(this.what, this.onServer, {super.key});
  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.symmetric(vertical: 6),
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        decoration: BoxDecoration(color: Look.black.line, borderRadius: BorderRadius.circular(14)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Connect your server first', style: TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 3),
          Text(what, style: TextStyle(fontSize: 13, color: Look.black.dim)),
          const SizedBox(height: 8),
          OutlinedButton(onPressed: onServer, child: const Text('Show me how')),
        ]),
      );
}

/// Asks once before anything leaves the phone. True when the user agrees.
Future<bool> mayShare(BuildContext context, EditorController c) async {
  if (c.app.shares) return true;
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Before you use the AI'),
      content: const SingleChildScrollView(
        child: Text('What you write here, and a list of your clips with their times and texts, goes to your server and from there to the company of the AI model, for example Google.\n\n'
            'Your videos, photos and sounds stay on this phone. A photo is only sent if you choose a tool that changes that photo.\n\n'
            'Do not write anything private. With free models some companies may read what is sent or learn from it.'),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('No')),
        FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('I agree')),
      ],
    ),
  );
  if (ok == true) c.app.agreeToShare();
  return ok == true;
}

/// Free or paid, clearly told apart, with the price and what each model can do. Locked ones can be looked at, not chosen.
class ModelSwitch extends StatefulWidget {
  final EditorController c;
  final String kind;
  const ModelSwitch(this.c, this.kind, {super.key});
  @override
  State<ModelSwitch> createState() => _ModelSwitchState();
}

class _ModelSwitchState extends State<ModelSwitch> {
  EditorController get c => widget.c;
  late bool _free = c.app.model(widget.kind).free;

  @override
  Widget build(BuildContext context) {
    final now = c.app.model(widget.kind), all = [for (final m in c.app.models ?? kModels) if (m.kind == widget.kind) m];
    Widget half(bool free) {
      final on = _free == free, has = all.where((m) => m.free == free), shut = has.every((m) => m.locked);
      final ink = on ? Colors.black : has.isEmpty ? Look.black.dim : Colors.white;
      return Expanded(
        child: Semantics(
          button: true,
          selected: on,
          child: InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: has.isEmpty || on ? null : () => setState(() => _free = free),
            child: Container(
              height: 40,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: on ? (free ? const Color(0xFF7BE0C3) : const Color(0xFFFFD60A)) : null, borderRadius: BorderRadius.circular(10)),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                if (shut && has.isNotEmpty) Padding(padding: const EdgeInsets.only(right: 6), child: Icon(Icons.lock_rounded, size: 15, color: ink)),
                Text(free ? 'Free' : 'Paid', style: TextStyle(fontWeight: FontWeight.w700, color: ink)),
              ]),
            ),
          ),
        ),
      );
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Container(
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(color: Look.black.line, borderRadius: BorderRadius.circular(13)),
        child: Row(children: [half(true), half(false)]),
      ),
      const SizedBox(height: 6),
      for (final m in all.where((m) => m.free == _free))
        Semantics(
          button: !m.locked,
          selected: m.id == now.id,
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: m.locked ? () => toast(context, '${m.name} is coming soon', above: 340) : () => c.app.chooseModel(m),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Icon(m.locked ? Icons.lock_rounded : m.id == now.id ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded,
                    size: 20, color: m.id == now.id && !m.locked ? kBlue : Look.black.dim),
                const SizedBox(width: 9),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${m.name}  ·  ${m.price}', style: TextStyle(fontWeight: FontWeight.w600, color: m.locked ? Look.black.dim : Colors.white)),
                    if (m.locked) const Text('Coming soon', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFFFFD60A))),
                    Text(m.note, style: TextStyle(fontSize: 12, color: Look.black.dim)),
                    if (m.resting != null) Text('Taking a rest: ${m.resting}', style: const TextStyle(fontSize: 12, color: Color(0xFFFFB86B))),
                    if (c.app.models != null && !m.ready && !m.locked)
                      Text('Your server still needs ${m.missing.join(' and ')}', style: const TextStyle(fontSize: 12, color: Color(0xFFFFB86B))),
                  ]),
                ),
              ]),
            ),
          ),
        ),
      if (_free && widget.kind == 'text') Text('The chosen one is asked first. When it is busy or its free limit is used up, the next one answers.', style: TextStyle(fontSize: 12, color: Look.black.dim)),
    ]);
  }
}

// ------------------------------------------------------------------ conversation

class _Chat extends StatefulWidget {
  final EditorController c;
  final AgentChat chat;
  final VoidCallback onServer, onCreate;
  const _Chat(this.c, this.chat, this.onServer, this.onCreate);
  @override
  State<_Chat> createState() => _ChatState();
}

class _ChatState extends State<_Chat> {
  final _wish = TextEditingController(), _scroll = ScrollController();
  String? _polishing;
  List<String>? _polished;
  (int, bool) _seen = (0, false);
  Timer? _later;

  EditorController get c => widget.c;
  AgentChat get chat => widget.chat;

  @override
  void dispose() {
    _later?.cancel();
    _wish.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _send([String? text]) async {
    final wish = text ?? _wish.text;
    if (wish.trim().isEmpty || !await mayShare(context, c) || !mounted) return;
    _wish.clear();
    FocusManager.instance.primaryFocus?.unfocus();
    chat.send(wish);
  }

  Future<void> _polish() async {
    setState(() => _polishing = 'Starting');
    final done = <String>[];
    final error = await c.asOne(() async {
      done.addAll(await c.polish((s) {
        if (mounted) setState(() => _polishing = s);
      }));
      return null;
    });
    if (!mounted) return;
    setState(() {
      _polishing = null;
      _polished = error != null ? [error] : done.isEmpty ? ['Nothing needed changing.'] : done;
    });
  }

  Widget _bubble(String text, {bool mine = false}) => Container(
        margin: const EdgeInsets.only(top: 8),
        constraints: const BoxConstraints(maxWidth: 300),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(color: mine ? const Color(0xFF27407A) : Look.black.line, borderRadius: BorderRadius.circular(16)),
        child: Text(text, style: const TextStyle(height: 1.3)),
      );

  Widget _line(ChatLine l) => Column(crossAxisAlignment: l.mine ? CrossAxisAlignment.end : CrossAxisAlignment.start, children: [
        if (l.text.isNotEmpty) _bubble(l.text, mine: l.mine),
        if (l.words.isNotEmpty && l.state != 'failed')
          Container(
            margin: const EdgeInsets.only(top: 8),
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
            decoration: BoxDecoration(border: Border.all(color: Look.black.line, width: 1.5), borderRadius: BorderRadius.circular(16)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(l.state == 'undone' ? Icons.undo_rounded : Icons.check_circle_rounded, size: 18, color: l.state == 'undone' ? Look.black.dim : const Color(0xFF7BE0C3)),
                const SizedBox(width: 7),
                Text(l.state == 'undone' ? 'Undone' : 'Changed', style: const TextStyle(fontWeight: FontWeight.w700)),
              ]),
              for (final w in l.words.take(9))
                Padding(padding: const EdgeInsets.only(top: 4), child: Text(w, style: TextStyle(fontSize: 13.5, height: 1.25, color: l.state == 'undone' ? Look.black.dim : null))),
              if (l.words.length > 9) Text('and ${l.words.length - 9} more', style: TextStyle(fontSize: 13, color: Look.black.dim)),
              if (chat.busy == null && chat.canUndo(l))
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: OutlinedButton.icon(onPressed: () => chat.undo(l), icon: const Icon(Icons.undo_rounded, size: 18), label: const Text('Undo this')),
                ),
            ]),
          ),
      ]);

  /// A large button with an example.
  Widget _example(IconData icon, String text, VoidCallback? tap) => Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Material(
          color: Look.black.line,
          borderRadius: BorderRadius.circular(14),
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: tap,
            child: Container(
              constraints: const BoxConstraints(minHeight: 50),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: Row(children: [
                Icon(icon, size: 21, color: tap == null ? Look.black.dim : kBlue),
                const SizedBox(width: 12),
                Expanded(child: Text(text, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: tap == null ? Look.black.dim : Colors.white))),
              ]),
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final set = c.app.studio.isSet, model = c.app.model('text'), ready = set && c.app.models != null && model.ready;
    final has = c.project.clips.isNotEmpty, count = (chat.lines.length, chat.busy == null);
    if (_seen != count) {
      _seen = count;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients) _scroll.animateTo(_scroll.position.maxScrollExtent, duration: const Duration(milliseconds: 200), curve: Curves.easeOut);
      });
    }
    return Column(children: [
      Expanded(
        child: ListView(controller: _scroll, padding: const EdgeInsets.fromLTRB(14, 2, 14, 10), children: [
          if (!set) ConnectFirst('Then tell me what to change, in your own words.', widget.onServer),
          if (set && !ready)
            c.app.models == null && c.app.modelsError == null
                ? Padding(padding: const EdgeInsets.only(top: 8), child: Text('Waking up the AI...', style: TextStyle(color: Look.black.dim)))
                : ConnectFirst(c.app.modelsError ?? 'Your server still needs ${model.missing.join(' and ')} for ${model.name}.', widget.onServer),
          if (chat.lines.isEmpty && chat.busy == null) ...[
            if (ready && has) ...[
              _example(Icons.auto_awesome_rounded, 'Add effects that fit my video', () => _send('Add effects that fit my video')),
              _example(Icons.bolt_rounded, 'Make it faster and add music', () => _send('Make it faster and add music')),
              _example(Icons.title_rounded, 'Add a title and captions', () => _send('Add a title and captions')),
            ],
            _example(Icons.auto_fix_high_rounded, _polishing ?? 'Polish the whole video, without internet', _polishing != null || !has ? null : _polish),
            _example(Icons.movie_creation_outlined, 'Make a new video or picture', widget.onCreate),
            if (_polished != null) _bubble(_polished!.join('\n')),
          ],
          for (final l in chat.lines) _line(l),
          if (chat.busy != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
              child: Row(children: [
                const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                const SizedBox(width: 10),
                Expanded(child: Text(chat.busy!, style: TextStyle(color: Look.black.dim))),
              ]),
            ),
        ]),
      ),
      if (ready)
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 8, 8),
          child: Row(children: [
            Expanded(
              // Its own place for screen readers; without this it takes the size of the whole page.
              child: Semantics(
                container: true,
                child: TextField(
                  controller: _wish,
                  enabled: chat.busy == null,
                  minLines: 1,
                  maxLines: 3,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => _send(),
                  // The keyboard takes room: the newest line stays in sight.
                  onTap: () {
                    _later?.cancel();
                    _later = Timer(const Duration(milliseconds: 450), () {
                    if (mounted && chat.lines.isNotEmpty && _scroll.hasClients) _scroll.jumpTo(_scroll.position.maxScrollExtent);
                    });
                  },
                  inputFormatters: [LengthLimitingTextInputFormatter(2000)],
                  decoration: InputDecoration(
                      isDense: true, hintText: 'What should I change?', filled: true, fillColor: Look.black.line,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(22), borderSide: BorderSide.none)),
                ),
              ),
            ),
            const SizedBox(width: 4),
            IconButton.filled(onPressed: chat.busy == null ? _send : null, icon: const Icon(Icons.arrow_upward_rounded, semanticLabel: 'Send')),
          ]),
        ),
    ]);
  }
}

// ------------------------------------------------------------------------ create

class _Create extends StatefulWidget {
  final EditorController c;
  final Creation creation;
  final VoidCallback onServer, onFilms;
  const _Create(this.c, this.creation, this.onServer, this.onFilms);
  @override
  State<_Create> createState() => _CreateState();
}

class _CreateState extends State<_Create> {
  late final _idea = TextEditingController(text: widget.creation.idea);
  final _prompt = TextEditingController();
  final _page = ScrollController();
  int _seconds = 30;
  late String _ratio = c.project.clips.isEmpty ? '9:16' : c.project.ratio;
  bool _voice = true, _captions = true, _song = true;
  String? _busy, _said;

  EditorController get c => widget.c;
  Creation get k => widget.creation;

  @override
  void dispose() {
    _idea.dispose();
    _prompt.dispose();
    _page.dispose();
    super.dispose();
  }

  Future<void> _work(String name, Future<String?> Function() job) async {
    if (_busy != null || !await mayShare(context, c) || !mounted) return;
    setState(() {
      _busy = name;
      _said = null;
    });
    String? said;
    try {
      said = await job();
    } on ServerException catch (e) {
      said = e.message;
    } on PlatformException catch (e) {
      said = e.message;
    }
    if (mounted) {
      setState(() {
        _busy = null;
        _said = said;
      });
    }
  }

  // ---------------------------------------------------- one thing at a time

  Future<String?> _one({bool video = false, bool animate = false, bool sticker = false}) async {
    final text = _prompt.text.trim();
    if (text.isEmpty) return 'Describe it first.';
    final t = c.target, studio = c.app.studio;
    if (animate && (t == null || !t.isImage)) return 'Choose a photo in the timeline first.';
    if (sticker && c.project.clips.isEmpty) return 'Add a video first.';
    File? photo;
    if (animate) {
      photo = File('${c.app.cache.path}/animate.jpg');
      await Media.thumbnails(t!.source, [0], [photo.path], 1024);
    }
    final m = c.app.model(animate ? 'animate' : video ? 'video' : 'image');
    final url = video || animate
        ? await studio.finished(await studio.startVideo(text, c.project.ratio, model: m.character ? 'fal-h3-turbo' : m.id, photo: photo), stopped: () => !mounted)
        : await studio.image(
            sticker ? 'Die-cut sticker with a thick white border: $text. One object in the middle, on a completely plain, evenly lit, pure green background' : text,
            sticker ? '1:1' : c.project.ratio, m.id);
    final to = File(c.app.projectFile(c.draftId, 'ai_${DateTime.now().millisecondsSinceEpoch}.${video || animate ? 'mp4' : 'jpg'}'));
    await StudioServer.download(url, to);
    final uri = Uri.file(to.path).toString();
    if (!sticker) {
      final failed = await c.addMedia([uri]);
      return failed.isEmpty ? 'Added at the end of your video' : failed.first;
    }
    // Drawn on green, which the green screen tool then removes.
    final failed = await c.addOverlay([uri]);
    if (failed.isNotEmpty) return failed.first;
    final made = c.selected;
    if (made == null) return 'The sticker could not be added';
    return c.edit('setLook', {'clipId': made.id, 'look': {'key': {'color': '#28C840', 'reach': .2, 'soft': .06, 'spill': 1.0}}}) ?? 'Sticker added';
  }

  Future<String?> _script() async {
    final text = _prompt.text.trim();
    if (text.isEmpty) return 'Write what the video is about.';
    final s = await c.app.studio.script(text, (c.project.durationUs / 1e6).round().clamp(5, 600), c.app.model('text').id);
    await Clipboard.setData(ClipboardData(text: s));
    return '$s\n\nCopied. Paste it in Audio > Speech to hear it.';
  }

  Widget _tool(String name, String kind, IconData icon, Future<String?> Function() job) {
    // The free way to make a video needs scenes; a single clip of real video belongs to the locked models.
    final m = c.app.model(kind), shut = m.locked || name == 'Make a video' && m.still;
    if (shut) {
      return ListTile(
        contentPadding: EdgeInsets.zero,
        dense: true,
        leading: Icon(Icons.lock_rounded, color: Look.black.dim),
        title: Text(name, style: TextStyle(fontSize: 14.5, color: Look.black.dim)),
        subtitle: Text(kind == 'video' ? 'Coming soon. Free: a video from an idea, above.' : 'Coming soon'),
      );
    }
    return ListTile(
      contentPadding: EdgeInsets.zero,
      dense: true,
      leading: _busy == name ? const SizedBox.square(dimension: 22, child: CircularProgressIndicator(strokeWidth: 2.5)) : Icon(icon, color: m.ready ? kBlue : Look.black.dim),
      title: Text(name, style: const TextStyle(fontSize: 14.5)),
      subtitle: Text(m.ready ? '${m.name}, ${m.free ? 'free' : m.unit == 'second' ? 'about ${dollars((m.usd ?? 0) * 5)}' : m.price}' : 'Your server needs ${m.missing.isEmpty ? 'to be connected' : m.missing.join(' and ')}'),
      enabled: m.ready && _busy == null,
      onTap: () => _work(name, job),
    );
  }

  // -------------------------------------------------------- a whole video

  Future<void> _edit(Shot s) async {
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
                Expanded(child: Slider(value: length.toDouble(), min: 5, max: 10, divisions: 5, onChanged: (v) => set(() => length = v.round()))),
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

  Widget _shot(int i, Shot s) {
    final icon = switch (s.state) {
      ShotState.waiting => Icon(Icons.schedule_rounded, size: 20, color: Look.black.dim),
      ShotState.making => const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2.2)),
      ShotState.done => const Icon(Icons.check_circle_rounded, size: 20, color: Color(0xFF7BE0C3)),
      ShotState.failed => const Icon(Icons.error_rounded, size: 20, color: Color(0xFFFF6B7D)),
    };
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(width: 30, child: k.approved ? icon : Text('${i + 1}.', style: const TextStyle(fontWeight: FontWeight.w700))),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${s.title.isEmpty ? 'Scene ${i + 1}' : s.title}  ·  ${s.seconds} s', style: const TextStyle(fontWeight: FontWeight.w600)),
            Text(s.picture, maxLines: k.approved ? 1 : 3, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: Look.black.dim)),
            if (s.voice.isNotEmpty && !k.approved) Text('Voice: ${s.voice}', maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5)),
            if (s.error != null) Text(s.error!, style: const TextStyle(fontSize: 12.5, color: Color(0xFFFF6B7D))),
          ]),
        ),
        if (!k.approved) ...[
          IconButton(onPressed: () => _edit(s), icon: Icon(Icons.edit_rounded, size: 18, semanticLabel: 'Change scene ${i + 1}')),
          IconButton(onPressed: k.shots.length < 2 ? null : () => k.remove(s), icon: Icon(Icons.close_rounded, size: 18, semanticLabel: 'Remove scene ${i + 1}')),
        ],
        if (s.state == ShotState.failed) TextButton(onPressed: () => k.retry(s), child: const Text('Try again')),
      ]),
    );
  }

  List<Widget> _story() {
    final m = k.model, cost = k.cost(m);
    return [
      Row(children: [
        Expanded(child: Text(k.title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700))),
        TextButton(onPressed: k.running ? null : k.startOver, child: const Text('Start over')),
      ]),
      if (k.character.isNotEmpty) Text('Main character: ${k.character}', style: TextStyle(fontSize: 12.5, color: Look.black.dim)),
      for (final (i, s) in k.shots.indexed) _shot(i, s),
      if (!k.approved) ...[
        const Label('Model'),
        ModelSwitch(c, 'video'),
        Container(
          margin: const EdgeInsets.symmetric(vertical: 8),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(border: Border.all(color: kBlue, width: 1.5), borderRadius: BorderRadius.circular(15)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Text('Before anything is made', style: TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            Text('Model: ${m.name} (${m.free ? 'Free' : 'Paid'})\nClips: ${k.shots.length}, together ${clock(k.seconds * 1000000)}\nEstimated cost: ${m.free ? r'$0, it uses your free daily pictures' : dollars(cost)}'),
            if (!m.free) Text('Paid from your credit at ${m.company}. Taxes can be added.', style: TextStyle(fontSize: 12, color: Look.black.dim)),
            const SizedBox(height: 10),
            FilledButton(onPressed: m.ready && k.busy == null ? () {
              k.approve(m);
              _page.jumpTo(0); // to the progress of each clip
            } : null, child: Text(m.free ? 'Yes, make ${k.shots.length} pictures' : 'Yes, make it for ${dollars(cost)}')),
            if (!m.ready) Text('Your server still needs ${m.missing.join(' and ')}', style: const TextStyle(fontSize: 12.5, color: Color(0xFFFFB86B))),
          ]),
        ),
      ] else ...[
        const SizedBox(height: 6),
        LinearProgressIndicator(value: k.shots.isEmpty ? 0 : k.done / k.shots.length, minHeight: 6, backgroundColor: Look.black.line, borderRadius: BorderRadius.circular(3)),
        const SizedBox(height: 6),
        Text(k.busy ?? '${k.done} of ${k.shots.length} clips are ready${k.running ? '. You can edit meanwhile, but keep this project open.' : ''}', style: TextStyle(color: Look.black.dim)),
        if (!k.running && k.done < k.shots.length && !k.failed) OutlinedButton(onPressed: k.run, child: const Text('Go on')),
        if (k.done > 0) ...[
          for (final (name, on, set) in [
            ('Voice over', _voice, (bool v) => _voice = v), ('Captions', _captions && _voice, (bool v) => _captions = v), ('Music', _song, (bool v) => _song = v),
          ])
            SwitchListTile(contentPadding: EdgeInsets.zero, dense: true, title: Text(name), value: on, onChanged: name == 'Captions' && !_voice ? null : (v) => setState(() => set(v))),
          FilledButton(
            onPressed: k.running || k.busy != null ? null : () => k.place(voice: _voice, captions: _captions && _voice, song: _song),
            child: Text(k.placed ? 'Put it on the timeline again' : k.done < k.shots.length ? 'Use the ${k.done} finished clips' : 'Put it on the timeline'),
          ),
          if (k.placed && k.error == null) const Text('It is on your timeline. Every part can be edited, and Undo takes it all back.', textAlign: TextAlign.center),
          if (k.placed && k.note != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text(k.note!, style: const TextStyle(color: Color(0xFFFFB86B)))),
        ],
      ],
      if (k.error != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text(k.error!, style: const TextStyle(color: Color(0xFFFF6B7D)))),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final set = c.app.studio.isSet && c.app.models != null, text = c.app.model('text');
    return ListView(key: const ValueKey('create'), controller: _page, padding: const EdgeInsets.fromLTRB(16, 10, 16, 18), children: [
      if (!set) ConnectFirst(c.app.modelsError ?? 'It makes the videos, pictures and texts below. The keys of the AI companies stay there, never in this app.', widget.onServer),
      if (k.shots.isNotEmpty)
        ..._story()
      else ...[
        const Text('A video from an idea', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        TextField(
            controller: _idea,
            minLines: 2,
            maxLines: 5,
            inputFormatters: [LengthLimitingTextInputFormatter(3000)],
            decoration: const InputDecoration(border: OutlineInputBorder(), hintText: 'For example: a boy who loves to dance')),
        const SizedBox(height: 8),
        Choices(options: const {'15': '15 s', '30': '30 s', '60': '1 min', '120': '2 min'}, value: '$_seconds', onChanged: (v) => setState(() => _seconds = int.parse(v))),
        if (c.project.clips.isEmpty) Choices(options: const {'9:16': '9:16', '16:9': '16:9', '1:1': '1:1'}, value: _ratio, onChanged: (v) => setState(() => _ratio = v)),
        const SizedBox(height: 4),
        FilledButton(
          onPressed: !set || !text.ready || k.busy != null ? null : () async {
            if (_idea.text.trim().length < 3 || !await mayShare(context, c) || !mounted) return;
            FocusManager.instance.primaryFocus?.unfocus();
            k.write(_idea.text.trim(), _seconds, c.project.clips.isEmpty ? _ratio : c.project.ratio);
          },
          child: Text(k.busy ?? 'Write the scene list'),
        ),
        Text('You see every scene, the model and the cost first. Nothing is made before you say yes.', style: TextStyle(fontSize: 12, color: Look.black.dim)),
        if (k.error != null) Text(k.error!, style: const TextStyle(color: Color(0xFFFF6B7D))),
      ],
      const Divider(height: 34),
      const Text('One thing at a time', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
      const SizedBox(height: 8),
      TextField(controller: _prompt, minLines: 1, maxLines: 4, inputFormatters: [LengthLimitingTextInputFormatter(1500)], decoration: const InputDecoration(border: OutlineInputBorder(), labelText: 'Describe it')),
      if (_said != null) Padding(padding: const EdgeInsets.only(top: 8), child: SelectableText(_said!)),
      _tool('Make a picture', 'image', Icons.image_rounded, _one),
      _tool('Make a sticker', 'image', Icons.emoji_emotions_rounded, () => _one(sticker: true)),
      _tool('Make a video', 'video', Icons.movie_creation_rounded, () => _one(video: true)),
      _tool('Bring the selected photo to life', 'animate', Icons.animation_rounded, () => _one(animate: true)),
      _tool('Write a voiceover text', 'text', Icons.notes_rounded, _script),
      const Divider(height: 30),
      ListTile(
        contentPadding: EdgeInsets.zero,
        leading: Icon(Icons.movie_filter_rounded, color: c.app.footage ? kBlue : Look.black.dim),
        title: const Text('Add B-roll', style: TextStyle(fontSize: 14.5)),
        subtitle: Text(c.app.footage ? 'Free clips over the moments you talk about them' : 'Your server needs PIXABAY_API_KEY'),
        trailing: const Icon(Icons.chevron_right_rounded),
        enabled: c.app.footage,
        onTap: widget.onFilms,
      ),
    ]);
  }
}

// ------------------------------------------------------------------------ B-roll

class _Films extends StatefulWidget {
  final EditorController c;
  final VoidCallback onServer;
  const _Films(this.c, this.onServer);
  @override
  State<_Films> createState() => _FilmsState();
}

class _FilmsState extends State<_Films> {
  late final _work = Broll(widget.c);

  @override
  void dispose() {
    _work.dispose();
    super.dispose();
  }

  Widget _moment(Moment m) => Opacity(
        opacity: m.on ? 1 : .45,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(children: [
            Container(
              width: 84,
              height: 64,
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(color: Look.black.line, borderRadius: BorderRadius.circular(10)),
              child: m.film.thumb.isEmpty ? const Icon(Icons.movie_outlined) : Image.network(m.film.thumb, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const Icon(Icons.movie_outlined)),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${clock((m.start * 1e6).round())}  ${m.search}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
                Text('${m.seconds.toStringAsFixed(1)} s, by ${m.film.by.isEmpty ? 'an unnamed maker' : m.film.by} on ${m.film.from}', maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: Look.black.dim)),
              ]),
            ),
            if (m.films.length > 1) IconButton(onPressed: _work.busy == null ? () => _work.change(m, step: 1) : null, icon: const Icon(Icons.refresh_rounded, size: 20, semanticLabel: 'Another clip')),
            Checkbox(value: m.on, onChanged: _work.busy == null ? (v) => _work.change(m, on: v) : null),
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: _work,
        builder: (context, _) {
          final c = widget.c, on = _work.moments.where((m) => m.on).length, made = _work.credits;
          return ListView(key: const ValueKey('films'), padding: const EdgeInsets.fromLTRB(16, 6, 16, 18), children: [
            if (!c.app.studio.isSet) ConnectFirst('Then free clips can be found for what you say.', widget.onServer),
            Text('The AI reads your captions and looks for free clips that show what you talk about. You choose, nothing is added before that.', style: TextStyle(color: Look.black.dim)),
            const SizedBox(height: 10),
            if (_work.moments.isEmpty)
              FilledButton(
                onPressed: _work.busy != null || !c.app.footage ? null : () async {
                  if (await mayShare(context, c) && mounted) await _work.find();
                },
                child: Text(_work.busy ?? 'Find clips'),
              )
            else ...[
              for (final m in _work.moments) _moment(m),
              const SizedBox(height: 6),
              FilledButton(onPressed: _work.busy != null || on == 0 ? null : _work.place, child: Text(_work.busy ?? 'Add $on ${on == 1 ? 'clip' : 'clips'}')),
            ],
            if (_work.said != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(_work.said!)),
            if (made.isNotEmpty) ...[
              const Label('Who made the clips in this project'),
              for (final l in made) Text(l, style: TextStyle(fontSize: 12, color: Look.black.dim)),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                    onPressed: () async {
                      await Clipboard.setData(ClipboardData(text: made.join('\n')));
                      if (context.mounted) toast(context, 'Copied', above: 340);
                    },
                    child: const Text('Copy the names')),
              ),
            ],
          ]);
        },
      );
}

// ------------------------------------------------------------------------ server

class _Server extends StatefulWidget {
  final EditorController c;
  const _Server(this.c);
  @override
  State<_Server> createState() => _ServerState();
}

class _ServerState extends State<_Server> {
  EditorController get c => widget.c;
  late final _address = TextEditingController(text: c.app.server), _password = TextEditingController(text: c.app.password);
  bool _busy = false, _guide = false;
  String? _said;
  List<ModelCheck>? _checks;

  @override
  void dispose() {
    _address.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _connect() async {
    FocusManager.instance.primaryFocus?.unfocus(); // this form is about to be replaced
    // A key of an AI company is never stored on the phone.
    if (RegExp(r'sk-|AIza|AQ\.|[0-9a-f-]{30,}:[0-9a-f]{20,}').hasMatch('${_address.text} ${_password.text}')) {
      setState(() => _said = 'That is the secret key of an AI company. It belongs only on your server, never in the app. Type the password you made yourself.');
      return;
    }
    setState(() {
      _busy = true;
      _said = 'Asking your server. A sleeping one needs about a minute.';
    });
    c.app.setServer(_address.text, _password.text);
    await c.app.loadModels();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _said = c.app.modelsError ?? 'Connected.';
      if (c.app.modelsError == null) _guide = false;
    });
  }

  Future<void> _test() async {
    setState(() {
      _busy = true;
      _checks = null;
      _said = 'Asking every model for one word. A sleeping server needs about a minute first.';
    });
    try {
      _checks = await c.app.studio.test();
      final n = _checks!.where((k) => k.works).length;
      _said = n == 0 ? 'Your server answers, but no AI model works yet.' : '$n ${n == 1 ? 'model works' : 'models work'}. Go back and try it.';
      await c.app.loadModels();
    } on ServerException catch (e) {
      _said = e.message;
    }
    if (mounted) setState(() => _busy = false);
  }

  Widget _check(ModelCheck k) => Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(k.works ? Icons.check_circle_rounded : k.missing.isNotEmpty ? Icons.remove_circle_outline_rounded : Icons.error_rounded,
              size: 18, color: k.works ? const Color(0xFF7BE0C3) : k.missing.isNotEmpty ? Look.black.dim : const Color(0xFFFF6B7D)),
          const SizedBox(width: 8),
          Expanded(
              child: Text('${k.name} (${k.company}): ${k.works ? 'works, ${(k.ms / 1000).toStringAsFixed(1)} s' : k.missing.isNotEmpty ? 'no key yet (${k.missing.join(', ')}), optional' : k.problem}',
                  style: const TextStyle(fontSize: 13))),
        ]),
      );

  Future<void> _signIn() async {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _busy = true;
      _said = 'Asking the server. A sleeping one needs about a minute.';
    });
    try {
      await c.app.beginSignIn(_address.text);
      _said = 'Sign in in your browser. It brings you back here.';
    } on ServerException catch (e) {
      _said = e.message;
    } on PlatformException catch (e) {
      _said = e.message ?? 'No browser was found on this phone.';
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _forget() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete your account?'),
        content: const Text('Your cloud backups and everything the server keeps about you are deleted, and you are signed out. Projects on this phone stay. This cannot be undone.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Keep')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Delete')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await c.app.studio.deleteMe();
      c.app.signOut();
      _password.clear();
      _said = null;
      if (mounted) toast(context, 'Your account data is deleted', above: 340);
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
          child: TextField(controller: words, minLines: 2, maxLines: 6, inputFormatters: [LengthLimitingTextInputFormatter(2000)], decoration: const InputDecoration(border: OutlineInputBorder(), hintText: 'What did you ask, and what was wrong with the answer?')),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Send')),
        ],
      ),
    );
    if (ok != true || words.text.trim().length < 3) return;
    try {
      await c.app.studio.report(words.text.trim());
      _said = 'Thank you, your report was sent.';
    } on ServerException catch (e) {
      _said = e.message;
    }
    if (mounted) setState(() {});
  }

  Widget _account() => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('Signed in as ${c.app.account}', style: const TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: 6),
        Wrap(spacing: 8, children: [
          OutlinedButton(
              onPressed: () {
                c.app.signOut();
                _password.clear();
                setState(() => _said = null);
              },
              child: const Text('Sign out')),
          TextButton(onPressed: _forget, child: const Text('Delete my account')),
        ]),
        if (_said != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_said!)),
      ]);

  Widget _form() => c.app.account.isNotEmpty ? _account() : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('Enter the address of your server and the password you made. No other key belongs here.', style: TextStyle(color: Look.black.dim)),
        const SizedBox(height: 10),
        TextField(
            controller: _address, keyboardType: TextInputType.url, autocorrect: false,
            decoration: const InputDecoration(border: OutlineInputBorder(), labelText: 'Server address (https://...)')),
        const SizedBox(height: 10),
        TextField(
            controller: _password, obscureText: true, autocorrect: false, enableSuggestions: false,
            decoration: const InputDecoration(border: OutlineInputBorder(), labelText: 'Server password (APP_TOKEN)')),
        const SizedBox(height: 10),
        FilledButton(onPressed: _busy ? null : _connect, child: Text(_busy ? 'Connecting...' : 'Connect')),
        TextButton(onPressed: _busy ? null : _signIn, child: const Text('Or sign in with Google, without a password')),
        if (c.app.models != null) ...[
          const SizedBox(height: 6),
          OutlinedButton.icon(onPressed: _busy ? null : _test, icon: const Icon(Icons.wifi_tethering_rounded, size: 18), label: const Text('Test connection')),
        ],
        if (_said != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_said!)),
        for (final k in _checks ?? const <ModelCheck>[]) _check(k),
      ]);

  @override
  Widget build(BuildContext context) {
    // A version from the app store knows its server: there is nothing to set up, only to sign in.
    if (AppState.homeServer.isNotEmpty && !c.app.studio.isSet) {
      return ListView(key: const ValueKey('sign in'), padding: const EdgeInsets.all(18), children: [
        Text('Sign in to use the AI. Everybody gets a free share each day. Editing works without it.', style: TextStyle(color: Look.black.dim)),
        const SizedBox(height: 14),
        FilledButton(onPressed: _busy ? null : _signIn, child: const Text('Sign in with Google')),
        if (_said != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(_said!)),
      ]);
    }
    if (c.app.models == null && !c.app.studio.isSet || _guide) {
      return ServerGuide(onPassword: (v) => _password.text = v, connect: _form(), start: 0);
    }
    return ListView(key: const ValueKey('server'), padding: const EdgeInsets.fromLTRB(16, 10, 16, 18), children: [
      _form(),
      if (c.app.models != null) ...[
        const Divider(height: 30),
        for (final (kind, name) in const [('text', 'For the Agent, scripts and scene lists'), ('image', 'For pictures'), ('video', 'For videos')]) ...[
          Label(name),
          ModelSwitch(c, kind),
        ],
        Text('Prices and free limits were checked on $kModelsChecked. Companies can change them.', style: TextStyle(fontSize: 12, color: Look.black.dim)),
      ],
      const SizedBox(height: 8),
      TextButton(onPressed: () => setState(() => _guide = true), child: const Text('Show the setup steps')),
      if (c.app.models != null) TextButton(onPressed: _report, child: const Text('Report a bad AI result')),
    ]);
  }
}
