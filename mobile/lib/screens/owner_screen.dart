import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/app_state.dart';
import '../core/look.dart';
import '../core/server.dart';
import '../core/speed.dart';
import 'parts.dart';
import 'server_guide.dart';

/// Address, password, keys and models: only for the person who runs the server. Seven taps on the logo of the first screen lead here,
/// and versions for app shops are built without it (CUTVEX_OWNER=no).
class OwnerScreen extends StatefulWidget {
  final AppState app;
  const OwnerScreen(this.app, {super.key});
  @override
  State<OwnerScreen> createState() => _OwnerScreenState();
}

class _OwnerScreenState extends State<OwnerScreen> {
  AppState get app => widget.app;
  late final _address = TextEditingController(text: app.server), _password = TextEditingController(text: app.studio.account ? '' : app.password);
  bool _busy = false, _guide = false;
  final _open = Stopwatch()..start();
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
    app.setServer(_address.text, _password.text);
    await app.loadModels();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _said = app.modelsError == null ? 'Connected.' : app.modelsDetail;
      if (app.modelsError == null) _guide = false;
    });
  }

  Future<void> _test() async {
    setState(() {
      _busy = true;
      _checks = null;
      _said = 'Asking every model for one word. A sleeping server needs about a minute first.';
    });
    try {
      _checks = await app.studio.test();
      final n = _checks!.where((k) => k.works).length;
      _said = n == 0 ? 'Your server answers, but no AI model works yet.' : '$n ${n == 1 ? 'model works' : 'models work'}. Go back and try it.';
      await app.loadModels();
    } on ServerException catch (e) {
      _said = e.detail;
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

  Widget _form() => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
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
        if (app.models != null) ...[
          const SizedBox(height: 6),
          OutlinedButton.icon(onPressed: _busy ? null : _test, icon: const Icon(Icons.wifi_tethering_rounded, size: 18), label: const Text('Test connection')),
        ],
        if (_said != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_said!)),
        for (final k in _checks ?? const <ModelCheck>[]) _check(k),
      ]);

  @override
  void initState() {
    super.initState();
    if (app.studio.isSet && app.models == null) app.loadModels();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.black,
        body: SafeArea(
          child: Column(children: [
            Row(children: [
              IconButton(onPressed: () {
                    // An eighth tap on the logo lands here and must not close the page again.
                    if (_open.elapsedMilliseconds > 1500) Navigator.pop(context);
                  }, icon: const Icon(Icons.close_rounded, semanticLabel: 'Close owner setup')),
              const Expanded(child: Text('Owner setup', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700))),
              TextButton(onPressed: _speed, child: const Text('Speed report')),
              const SizedBox(width: 6),
            ]),
            Expanded(child: ListenableBuilder(listenable: app, builder: (context, _) => _page())),
          ]),
        ),
      );

  /// What the last visit to the editor measured.
  void _speed() {
    final text = Speed.told(File('${app.root.path}/speed.json'));
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Speed on this phone'),
        content: SingleChildScrollView(
          child: Text(text ?? 'Nothing was measured yet. Open a project, play it, scroll the timeline, trim a clip, then close the project and come back here.',
              style: const TextStyle(fontSize: 12.5, height: 1.4)),
        ),
        actions: [
          if (text != null)
            FilledButton(
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: text));
                  Navigator.pop(context);
                },
                child: const Text('Copy')),
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close')),
        ],
      ),
    );
  }

  Widget _page() {
    if (_guide) return ServerGuide(onPassword: (v) => _password.text = v, connect: _form(), start: 0);
    return ListView(key: const ValueKey('server'), padding: const EdgeInsets.fromLTRB(16, 10, 16, 18), children: [
      if (app.account.isNotEmpty) Padding(padding: const EdgeInsets.only(bottom: 10), child: Text('Signed in as ${app.account}. Connecting here signs that account out on this phone.')),
      _form(),
      if (app.models != null) ...[
        const Divider(height: 30),
        for (final (kind, name) in const [('text', 'For editing, texts and scene lists'), ('image', 'For pictures'), ('video', 'For videos')]) ...[
          Label(name),
          ModelSwitch(app, kind),
        ],
        Text('Free limits were checked on $kModelsChecked. Companies can change them.', style: TextStyle(fontSize: 12, color: Look.black.dim)),
      ],
      const SizedBox(height: 8),
      TextButton(onPressed: () => setState(() => _guide = true), child: const Text('Show the setup steps')),
    ]);
  }
}

/// The free models and what each can do. Paid ones are locked on the server and not even shown.
class ModelSwitch extends StatelessWidget {
  final AppState app;
  final String kind;
  const ModelSwitch(this.app, this.kind, {super.key});

  @override
  Widget build(BuildContext context) {
    final now = app.model(kind);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (final m in app.models ?? kModels)
        if (m.kind == kind && m.free && !m.locked)
          Semantics(
            button: true,
            selected: m.id == now.id,
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => app.chooseModel(m),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Icon(m.id == now.id ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded, size: 20, color: m.id == now.id ? kBlue : Look.black.dim),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('${m.name}  ·  ${m.price}', style: const TextStyle(fontWeight: FontWeight.w600, color: Colors.white)),
                      Text(m.note, style: TextStyle(fontSize: 12, color: Look.black.dim)),
                      if (m.resting != null) Text('Taking a rest: ${m.resting}', style: const TextStyle(fontSize: 12, color: Color(0xFFFFB86B))),
                      if (app.models != null && !m.ready) Text('Your server still needs ${m.missing.join(' and ')}', style: const TextStyle(fontSize: 12, color: Color(0xFFFFB86B))),
                    ]),
                  ),
                ]),
              ),
            ),
          ),
      if (kind == 'text') Text('The chosen one is asked first. When it is busy or its free limit is used up, the next one answers.', style: TextStyle(fontSize: 12, color: Look.black.dim)),
      if (kind == 'video') Text('Real AI video is coming soon.', style: TextStyle(fontSize: 12, color: Look.black.dim)),
    ]);
  }
}
