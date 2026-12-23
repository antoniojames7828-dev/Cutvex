import 'package:flutter_test/flutter_test.dart';
import 'package:kineo_studio/core/subtitles.dart';

void main() {
  test('reads srt and vtt, trims overlaps and strips tags', () {
    final c = parseSubtitles('\uFEFF1\r\n00:00:01,000 --> 00:00:03,500\r\n<i>Hello</i>\r\nworld\r\n\r\n2\r\n00:00:03,000 --> 00:00:04,000\r\nTwo\r\n');
    expect(c.map((x) => (x.startUs, x.endUs, x.text)), [(1000000, 3000000, 'Hello\nworld'), (3000000, 4000000, 'Two')]);
    final v = parseSubtitles('WEBVTT\n\n01:02.500 --> 01:04.000 align:start\nHi &amp; bye\n');
    expect((v.single.startUs, v.single.text), (62500000, 'Hi & bye'));
  });
  test('writes what it reads', () {
    const cues = [Cue(1500000, 2750000, 'A\nB'), Cue(3600000000, 3601000000, 'C')];
    for (final vtt in [true, false]) {
      final back = parseSubtitles(writeSubtitles(cues, vtt: vtt));
      expect(back.map((x) => (x.startUs, x.endUs, x.text)), cues.map((x) => (x.startUs, x.endUs, x.text)));
    }
  });
}
