import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/agent.dart';
import '../core/app_state.dart';
import '../core/broll.dart';
import '../core/editor_controller.dart';
import '../core/look.dart';
import '../core/project.dart' show clock;
import '../core/smart.dart';
import 'parts.dart';

/// What phones without the AI read wherever own words would be typed.
const kEditSoon = 'AI editing is coming soon. You can use Polish the whole video now.';

/// The conversation that edits the video above it, and free clips for what is said.
class AgentPanel extends StatefulWidget {
  final EditorController controller;
  final AgentChat chat;

  /// Written on the AI screen: sent at once.
  final String wish;

  /// To the AI screen, or straight to signing in.
  final VoidCallback onAll, onSignIn;
  const AgentPanel({super.key, required this.controller, required this.chat, required this.onAll, required this.onSignIn, this.wish = ''});
  @override
  State<AgentPanel> createState() => _AgentPanelState();
}

class _AgentPanelState extends State<AgentPanel> {
  bool _films = false;
  EditorController get c => widget.controller;

  @override
  void initState() {
    super.initState();
    c.app.lookAround();
  }

  void _to(bool films) {
    // A field of the page that was left must not go on taking the letters.
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _films = films);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([c.app, widget.chat]),
        builder: (context, _) => SheetFrame(
          tabs: Row(children: [
            IconButton(
                onPressed: _films ? () => _to(false) : widget.onAll,
                icon: Icon(Icons.arrow_back_rounded, semanticLabel: _films ? 'Back to the AI' : 'All AI tools')),
            Expanded(child: Text(_films ? 'Free clips' : 'Edit my video', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700))),
          ]),
          child: _films ? _Films(c) : _Chat(c, widget.chat, widget.wish, widget.onSignIn, () => _to(true)),
        ),
      );
}

/// A quiet line for what is missing, with one button.
class Notice extends StatelessWidget {
  final String text;
  final String? button;
  final VoidCallback? onTap;
  const Notice(this.text, {super.key, this.button, this.onTap});
  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.symmetric(vertical: 6),
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        decoration: BoxDecoration(color: Look.black.line, borderRadius: BorderRadius.circular(14)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(text, style: const TextStyle(height: 1.35)),
          if (button != null) ...[const SizedBox(height: 8), FilledButton(onPressed: onTap, child: Text(button!))],
        ]),
      );
}

/// Asks once before anything leaves the phone. True when the user agrees.
Future<bool> mayShare(BuildContext context, AppState app) async {
  if (app.shares) return true;
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Before you use the AI'),
      content: const SingleChildScrollView(
        child: Text('What you write to the AI, and a list of your clips with their times and texts, goes over the internet to Cutvex and from there to an AI company, for example Google.\n\n'
            'Your videos, photos and sounds stay on this phone. A photo is only sent if you choose a tool that changes that photo.\n\n'
            'Do not write anything private. Some AI companies may read what is sent or learn from it.'),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('No')),
        FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('I agree')),
      ],
    ),
  );
  if (ok == true) app.agreeToShare();
  return ok == true;
}

// ------------------------------------------------------------------ conversation

class _Chat extends StatefulWidget {
  final EditorController c;
  final AgentChat chat;
  final String wish;
  final VoidCallback onSignIn, onFilms;
  const _Chat(this.c, this.chat, this.wish, this.onSignIn, this.onFilms);
  @override
  State<_Chat> createState() => _ChatState();
}

class _ChatState extends State<_Chat> {
  late final _wish = TextEditingController(text: widget.wish);
  late bool _first = widget.wish.trim().isNotEmpty;
  final _scroll = ScrollController();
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
    if (wish.trim().isEmpty || !await mayShare(context, c.app) || !mounted) return;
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
    if (ready && _first && chat.busy == null) {
      _first = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _send();
      });
    }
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
          if (!set)
            c.app.signInOpen == false || !c.app.hasAi
                ? const Notice(kEditSoon)
                : Notice('Sign in, then tell the AI in your own words what to change.', button: 'Sign in', onTap: widget.onSignIn)
          else if (c.app.models == null && c.app.modelsError == null)
            Padding(padding: const EdgeInsets.only(top: 8), child: Text('Waking up the AI. This can take a minute.', style: TextStyle(color: Look.black.dim)))
          else if (c.app.models == null)
            Notice(c.app.modelsError!, button: 'Try again', onTap: c.app.loadModels)
          else if (!ready)
            const Notice('Your own words do not work right now. Please try again later.'),
          if (chat.lines.isEmpty && chat.busy == null) ...[
            if (ready && has) ...[
              _example(Icons.auto_awesome_rounded, 'Add effects that fit my video', () => _send('Add effects that fit my video')),
              _example(Icons.bolt_rounded, 'Make it faster and add music', () => _send('Make it faster and add music')),
              _example(Icons.title_rounded, 'Add a title and captions', () => _send('Add a title and captions')),
            ],
            _example(Icons.auto_fix_high_rounded, _polishing ?? 'Polish the whole video', _polishing != null || !has ? null : _polish),
            if (ready && has && c.app.footage) _example(Icons.movie_filter_rounded, 'Add free clips that fit what I say', widget.onFilms),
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

// ------------------------------------------------------------------------ B-roll

class _Films extends StatefulWidget {
  final EditorController c;
  const _Films(this.c);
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
            Text('The AI reads your captions and looks for free clips that show what you talk about. You choose, nothing is added before that.', style: TextStyle(color: Look.black.dim)),
            const SizedBox(height: 10),
            if (_work.moments.isEmpty)
              FilledButton(
                onPressed: _work.busy != null || !c.app.footage ? null : () async {
                  if (await mayShare(context, c.app) && mounted) await _work.find();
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
