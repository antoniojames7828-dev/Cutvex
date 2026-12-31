import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/app_state.dart';
import '../core/look.dart';
import '../core/server.dart';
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
            ]),
            Expanded(child: ListenableBuilder(listenable: app, builder: (context, _) => _page())),
          ]),
        ),
      );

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
        Text('Prices and free limits were checked on $kModelsChecked. Companies can change them.', style: TextStyle(fontSize: 12, color: Look.black.dim)),
      ],
      const SizedBox(height: 8),
      TextButton(onPressed: () => setState(() => _guide = true), child: const Text('Show the setup steps')),
    ]);
  }
}

/// Free or paid, clearly told apart, with the price and what each model can do. Locked ones can be looked at, not chosen.
class ModelSwitch extends StatefulWidget {
  final AppState app;
  final String kind;
  const ModelSwitch(this.app, this.kind, {super.key});
  @override
  State<ModelSwitch> createState() => _ModelSwitchState();
}

class _ModelSwitchState extends State<ModelSwitch> {
  AppState get app => widget.app;
  late bool _free = app.model(widget.kind).free;

  @override
  Widget build(BuildContext context) {
    final now = app.model(widget.kind), all = [for (final m in app.models ?? kModels) if (m.kind == widget.kind) m];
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
            onTap: m.locked ? () => toast(context, '${m.name} is coming soon', above: 340) : () => app.chooseModel(m),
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
                    if (app.models != null && !m.ready && !m.locked)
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
