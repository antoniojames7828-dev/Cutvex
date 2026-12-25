import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/look.dart';
import '../core/media.dart';

/// Leads step by step through setting up the server for the AI tools. What it costs comes first.
class ServerGuide extends StatefulWidget {
  /// The last step: address, password and the Connect button.
  final Widget connect;

  /// Puts a password made here into the form of the last step.
  final ValueChanged<String> onPassword;
  final int start;
  const ServerGuide({super.key, required this.connect, required this.onPassword, this.start = 0});
  @override
  State<ServerGuide> createState() => _ServerGuideState();
}

/// A password nobody can guess, without letters that look alike.
String makePassword() {
  const letters = 'abcdefghjkmnpqrstuvwxyzABCDEFGHJKMNPQRSTUVWXYZ23456789';
  final r = math.Random.secure();
  return List.generate(24, (_) => letters[r.nextInt(letters.length)]).join();
}

class _ServerGuideState extends State<ServerGuide> {
  late int _step = widget.start;
  String? _password;

  static const _names = ['What it costs', 'A password', 'Google, free', 'Cloudflare, free', 'Paid models (you can skip this)', 'The server', 'Connect'];

  Widget _p(String text) => Padding(padding: const EdgeInsets.only(bottom: 9), child: Text(text, style: const TextStyle(height: 1.35)));

  Widget _do(int n, String text) => Padding(
        padding: const EdgeInsets.only(bottom: 9),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
              width: 22,
              height: 22,
              margin: const EdgeInsets.only(right: 10),
              alignment: Alignment.center,
              decoration: const BoxDecoration(color: kBlue, shape: BoxShape.circle),
              child: Text('$n', style: const TextStyle(fontSize: 12, color: Colors.black, fontWeight: FontWeight.w700))),
          Expanded(child: Text(text, style: const TextStyle(height: 1.35))),
        ]),
      );

  Widget _cost(String what, String price, String about) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(what, style: const TextStyle(fontWeight: FontWeight.w600)),
              Text(about, style: TextStyle(fontSize: 12.5, color: Look.black.dim)),
            ]),
          ),
          const SizedBox(width: 10),
          Text(price, style: const TextStyle(fontWeight: FontWeight.w700, color: Color(0xFF7BE0C3))),
        ]),
      );

  Widget _copy(String name, String value) => Padding(
        padding: const EdgeInsets.only(left: 32, bottom: 8),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: () async {
            await Clipboard.setData(ClipboardData(text: value));
            if (mounted) toast(context, 'Copied: $value', above: 340);
          },
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: BoxDecoration(color: Look.black.line, borderRadius: BorderRadius.circular(8)),
            child: Row(children: [
              Expanded(
                child: Text.rich(TextSpan(children: [
                  TextSpan(text: '$name  ', style: TextStyle(color: Look.black.dim, fontSize: 12.5)),
                  TextSpan(text: value, style: const TextStyle(fontFamily: 'monospace', fontSize: 13)),
                ])),
              ),
              const Icon(Icons.copy_rounded, size: 15),
            ]),
          ),
        ),
      );

  Widget _open(String name, String url) => Align(
        alignment: Alignment.centerLeft,
        child: Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: OutlinedButton.icon(
              onPressed: () async {
                try {
                  await Media.openLink(url);
                } on PlatformException {
                  if (mounted) toast(context, 'Open $url in your browser', above: 340);
                }
              },
              icon: const Icon(Icons.open_in_new_rounded, size: 17),
              label: Text(name)),
        ),
      );

  List<Widget> _body() => switch (_step) {
        0 => [
            _p('You do not need this for captions, templates, cutting out people, effects or editing. Those are free and work on your phone.'),
            _p('The AI Agent and AI pictures and videos use other companies. You can start without paying:'),
            _cost('The server (Render)', r'$0', r'The free plan is enough. It falls asleep, so the first request takes about a minute. Always awake: from $7 a month.'),
            _cost('AI Agent, scripts, scene lists (Google)', r'$0', 'Gemini has a free daily allowance. No card is needed.'),
            _cost('AI pictures (Cloudflare)', r'$0', 'About 170 pictures a day.'),
            _p('Only if you want more:'),
            _cost('AI videos (fal.ai)', r'$0.04 a second', r'A clip of 5 seconds is about $0.20, a video of 1 minute about $2.40. With the same character in every clip: twice as much.'),
            _cost('Another model for the Agent (OpenAI)', r'$5 once', 'The smallest amount you can load. One request costs about 1 cent or less. What is left ends after a year.'),
            _p('Prices in US dollars before tax, checked in December 2026. They can change: look at the price before you pay.'),
          ],
        1 => [
            _p('The server needs a password, so that nobody else can spend your credit.'),
            Align(
              alignment: Alignment.centerLeft,
              child: FilledButton.icon(
                  onPressed: () {
                    setState(() => _password = makePassword());
                    widget.onPassword(_password!);
                    Clipboard.setData(ClipboardData(text: _password!));
                  },
                  icon: const Icon(Icons.key_rounded, size: 18),
                  label: Text(_password == null ? 'Make a password' : 'Make another one')),
            ),
            const SizedBox(height: 10),
            if (_password != null) ...[
              _copy('Copied', _password!),
              _p('Paste it into a note now. You need it again on the server page. In this app it is already filled in.'),
            ],
          ],
        2 => [
            _p('For the AI Agent, scripts and scene lists. Free, without a card.'),
            _open('Open Google AI Studio', 'https://aistudio.google.com/apikey'),
            _do(1, 'Sign in with your Google account and accept the terms.'),
            _do(2, 'Choose "Create API key".'),
            _do(3, 'Copy the key into your note. Do not turn on billing, then it stays free.'),
            _p('This is for your own use. If you later give the app to other people in Europe, Google asks for its paid tier.'),
            _p('Treat every key like money. Never type it into this app or send it to anyone, also not to a helper.'),
          ],
        3 => [
            _p('For AI pictures and stickers, and for free videos made of moving pictures. No card is needed.'),
            _open('Open Cloudflare', 'https://dash.cloudflare.com'),
            _do(1, 'Make an account, or sign in.'),
            _do(2, 'In the menu open Workers AI, then "Use REST API".'),
            _do(3, 'Choose "Create a Workers AI API Token" and confirm.'),
            _do(4, 'Copy two things into your note: the API token and the Account ID.'),
          ],
        4 => [
            _p('Skip this step if free is enough. You can add these later.'),
            _open('fal.ai, for real AI videos', 'https://fal.ai'),
            _do(1, 'Make an account, go to Billing and load a small amount.'),
            _do(2, 'Go to API keys, make a key, and copy it into your note.'),
            const SizedBox(height: 6),
            _open('OpenAI, another model for the Agent', 'https://platform.openai.com'),
            _do(1, r'Go to Billing and add $5. Turn "auto reload" off, so that never more is taken.'),
            _do(2, 'Go to API keys, choose "Create new secret key" and copy it into your note.'),
          ],
        5 => [
            _p('Now you give Cutvex its own small server. This is easier on a computer, but a phone works too.'),
            _open('Open Render', 'https://dashboard.render.com'),
            _do(1, 'Choose "Sign in with GitHub" and use the account that holds Cutvex.'),
            _do(2, 'Choose New, then Web Service, and pick the project Cutvex.'),
            _do(3, 'Fill in these fields. Tap one to copy it:'),
            _copy('Branch', 'phase-6'),
            _copy('Root Directory', 'backend'),
            _do(4, 'Under Instance Type choose Free.'),
            _do(5, 'Under Environment Variables add these names. The value of each one comes from your note:'),
            _copy('Your password', 'APP_TOKEN'),
            _copy('The key from Google', 'GEMINI_API_KEY'),
            _copy('The Account ID from Cloudflare', 'CLOUDFLARE_ACCOUNT_ID'),
            _copy('The API token from Cloudflare', 'CLOUDFLARE_API_TOKEN'),
            _copy('The key from fal.ai, if you have one', 'FAL_KEY'),
            _copy('The key from OpenAI, if you have one', 'OPENAI_API_KEY'),
            _do(6, 'Choose "Deploy Web Service" and wait until it says Live. That takes a few minutes.'),
            _do(7, 'Copy the address at the top. It ends with onrender.com.'),
          ],
        _ => [widget.connect],
      };

  @override
  Widget build(BuildContext context) => Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
          child: Row(children: [
            Expanded(
                child: Text('Step ${_step + 1} of ${_names.length}: ${_names[_step]}', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700))),
          ]),
        ),
        Expanded(
          child: ListView(key: ValueKey(_step), padding: const EdgeInsets.fromLTRB(16, 4, 16, 8), children: _body()),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 2, 16, 8),
          child: Row(children: [
            if (_step > 0) TextButton(onPressed: () => setState(() => _step--), child: const Text('Back')),
            const Spacer(),
            if (_step < _names.length - 1)
              FilledButton(
                  onPressed: () => setState(() => _step++), child: Text(_step == 0 ? 'Start' : _step == 4 ? 'Next or skip' : 'Next')),
          ]),
        ),
      ]);
}
