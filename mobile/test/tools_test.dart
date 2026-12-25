import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kineo_studio/core/snap.dart';
import 'package:kineo_studio/core/smart.dart';
import 'package:kineo_studio/core/takes.dart';

/// Tools that only calculate.
void main() {
  test('the lasso finds the edge of what it was drawn around', () {
    const w = 320, h = 480, r = 90.0;
    final px = Uint8List(w * h * 4), chance = math.Random(1);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final inside = math.sqrt(math.pow(x - 160, 2) + math.pow(y - 220, 2)) < r, n = chance.nextInt(14);
        final c = inside ? [190 + n, 70 + n, 60 + n] : [70 + n, 110 + n, 90 + n];
        px.setAll((y * w + x) * 4, [...c, 255]);
      }
    }
    // A shaky hand, up to 8 pixels off.
    final drawn = [
      for (var i = 0; i < 90; i++) ...() {
        final a = i / 90 * 2 * math.pi, d = r + 6 * math.sin(a * 5) + chance.nextDouble() * 2;
        return [(160 + d * math.cos(a)) / w, (220 + d * math.sin(a)) / h];
      }()
    ];
    double off(List<double> p) {
      var s = 0.0;
      for (var i = 0; i + 1 < p.length; i += 2) {
        s += (math.sqrt(math.pow(p[i] * w - 160, 2) + math.pow(p[i + 1] * h - 220, 2)) - r).abs();
      }
      return s / (p.length / 2);
    }

    final snapped = snapToEdges(drawn, px, w, h);
    expect(off(drawn), greaterThan(3));
    expect(off(snapped), lessThan(1.3));
    // Without any edge the line stays where it is.
    final flat = snapToEdges(drawn, Uint8List(w * h * 4), w, h);
    expect(off(flat), closeTo(off(drawn), .6));
  });

  test('bad takes: sentences started again and fillers', () {
    var t = 0.0;
    List<({String text, double start, double end})> say(String s) => [
          for (final w in s.split(' '))
            if (w == '|')
              () {
                t += .8;
                return (text: '', start: t, end: t);
              }()
            else
              () {
                t += .3;
                return (text: w, start: t - .3, end: t - .02);
              }()
        ];
    final words = say('Today I want to show you | Today I want to show you how to um bake bread. It is very very easy. You need flour, water | You need flour, water and salt.');
    final found = findBadTakes(words);
    expect([for (final f in found) f.why], ['Said again', 'Filler', 'Said again']);
    expect(found.first.text, 'today i want to show you');
    expect(found.first.start, 0);
    expect(found.first.end, closeTo(6 * .3 + .8, .01));
    expect(found.last.text, 'you need flour water');
    expect(findBadTakes(say('We went to the sea and we went to the mountains last year.')), isEmpty);
  });

  test('transitions and looks follow the pictures', () {
    const night = [.08, .09, .14, .1, .06], day = [.6, .62, .58, .2, .12], party = [.5, .3, .5, .25, .4];
    expect(transitionFor(day, night, 0), 'fadeBlack');
    expect(transitionFor(night, day, 0), 'lightLeak');
    expect(transitionFor(day, day, 0), 'dissolve');
    expect(transitionFor(party, [.35, .4, .5, .2, .3], 1), 'zoom');
    expect(lookFor(.08, .09, .14, .1, .06).$1, 'cinema');
    expect(lookFor(.6, .45, .3, .2, .3).$1, 'sunset');
  });
}
