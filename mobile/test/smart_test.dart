import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kineo_studio/core/caption_styles.dart';
import 'package:kineo_studio/core/media.dart';
import 'package:kineo_studio/core/server.dart';
import 'package:kineo_studio/core/smart.dart';

void main() {
  test('finds pauses, not the gaps between words', () {
    final peaks = [for (var i = 0; i < 250; i++) (i >= 50 && i < 100) || (i % 25 < 4) ? 4 : 120];
    final q = findSilence(peaks);
    expect(q, hasLength(1));
    expect(q.single.start, closeTo(2.12, .05));
    expect(q.single.end, closeTo(4.06, .15));
    expect(findSilence(List.filled(200, 3)), isEmpty); // silent files are left alone
    expect(findSilence(List.filled(200, 100)), isEmpty); // steady music too
  });

  test('colour matching moves towards the goal', () {
    final m = matchColors([.2, .2, .3, .1, .1], [.5, .45, .35, .2, .2]);
    expect(m['brightness'], greaterThan(.3));
    expect(m['temperature'], greaterThan(.2));
    expect(m['contrast'], greaterThan(0));
    expect(matchColors([.4, .4, .4, .2, .2], [.4, .4, .4, .2, .2]).values.every((v) => v.abs() < 1e-9), isTrue);
  });

  test('flicker is evened out, cuts are left alone', () {
    // A pulsing lamp for two seconds, then a much darker scene.
    final v = [for (var i = 0; i < 120; i++) ...[i * 33333.0, i < 60 ? 120 * (1 + .12 * (i % 3 - 1)) : 30.0]];
    final g = calmLight(v);
    final after = [for (var i = 0; i < 120; i++) v[i * 2 + 1] * g[i * 2 + 1]];
    for (var i = 3; i < 57; i++) {
      expect(after[i], closeTo(120, 3));
    }
    for (var i = 60; i < 120; i++) {
      expect(after[i], closeTo(30, .1));
    }
  });

  test('caption lines break at sentences, pauses and length', () {
    final l = captionLines([
      (text: 'Hello', start: 0, end: .4), (text: 'there.', start: .4, end: .8), (text: 'Next', start: 1, end: 1.2), (text: 'one', start: 2.5, end: 2.8),
    ]);
    expect(l.map((x) => x.text), ['Hello there.', 'Next', 'one']);
    expect(l.first.wordsUs, [0, 400000]);
  });

  test('captions that build up hold whole sentences, and their lines are even', () {
    final words = 'Let us take a moment. Before we think about our plans for this day, let us sit down and pray together for a while.'.split(' ');
    final l = captionLines([for (final (i, w) in words.indexed) (text: w, start: i * .4, end: i * .4 + .3)], maxLetters: 62, sentences: true);
    expect(l.map((x) => x.text), ['Let us take a moment.', 'Before we think about our plans for this day,', 'let us sit down and pray together for a while.']);
    expect(wordRows([50, 30, 60, 60, 40, 60], 10, 190, 4), [3, 3]);
    expect(wordRows([500, 30], 10, 170, 4), [1, 1]);
    expect(wordRows([10, 10, 10, 10, 10, 10, 10, 10], 5, 1000, 4), [4, 4]);
    expect(wordRows([], 5, 100, 4), isEmpty);
  });

  test('server: password is sent, problems are readable, http is refused', () async {
    final s = await HttpServer.bind('127.0.0.1', 0);
    s.listen((q) async {
      final ok = q.headers.value('authorization') == 'Bearer pw';
      q.response.statusCode = ok ? 200 : 401;
      q.response.write(jsonEncode(ok ? {'models': [{'id': 'openai', 'kind': 'text', 'tier': 'paid', 'name': 'x', 'company': 'y', 'unit': 'request', 'usd': 0.01, 'note': '', 'ready': false, 'missing': ['OPENAI_API_KEY']}]} : {'detail': 'The server password in the app is wrong.'}));
      await q.response.close();
    });
    final at = 'http://127.0.0.1:${s.port}';
    final m = (await StudioServer(at, 'pw').status()).single;
    expect((m.free, m.ready, m.missing.single), (false, false, 'OPENAI_API_KEY'));
    await expectLater(StudioServer(at, 'no').status(), throwsA(predicate((e) => (e as ServerException).detail.contains('password') && !'$e'.contains('password'))));
    await expectLater(const StudioServer('http://example.com', 'pw').status(), throwsA(predicate((e) => (e as ServerException).detail.contains('https'))));
    await s.close();
  });

  test('the words of the phone voice get their times, whatever the voice reports', () {
    final good = spokenWords('Leo wakes up', [0, 3, 0, 4, 9, 300000, 10, 12, 700000], 1000000);
    expect([for (final w in good) w.text], ['Leo', 'wakes', 'up']);
    expect(good.last.endUs, 1000000);
    // Places outside the text, backwards, or nothing at all.
    for (final bad in [[0, 3, 0, 4, 99, 300000], [5, 2, 0], [-1, 3, 0], [0, 3, 5000000], <int>[]]) {
      final w = spokenWords('Leo wakes up', bad, 900000);
      expect([for (final x in w) x.text], ['Leo', 'wakes', 'up']);
      expect(w.last.endUs, 900000);
    }
    expect(spokenWords('  ', [], 900000), isEmpty);
  });
}
