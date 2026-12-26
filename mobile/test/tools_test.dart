import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kineo_studio/core/snap.dart';
import 'package:kineo_studio/core/smart.dart';
import 'package:kineo_studio/core/agent.dart';
import 'package:kineo_studio/core/engine.dart';
import 'package:kineo_studio/core/project.dart';
import 'package:kineo_studio/core/server.dart';
import 'package:kineo_studio/core/speed.dart';
import 'package:kineo_studio/core/takes.dart';
import 'package:kineo_studio/core/template_kit.dart';
import 'package:kineo_studio/core/templates.dart';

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

  test('all 45 templates build on the real engine, for one file and for many', () {
    expect(kTemplates, hasLength(45));
    expect([...kTemplateGroups.values.expand((g) => g)]..sort(), [for (final t in kTemplates) t.id]..sort());
    expect({for (final t in kTemplates) t.id}, hasLength(45));
    expect(kTemplates.where((t) => t.premium), hasLength(9));
    final dir = Directory.systemTemp.createTempSync('cutvex_templates');
    const kinds = [
      Footage('video', 'a.mp4', 1920, 1080, seconds: 9, hasAudio: true), Footage('image', 'b.jpg', 3000, 4000),
      Footage('video', 'c.mp4', 1080, 1920, seconds: 1.2, hasAudio: true), Footage('image', 'd.jpg', 1000, 1000),
      Footage('video', 'e.mp4', 720, 1280, seconds: 30, from: 4, to: 12),
    ];
    final designs = <String>{};
    for (final t in kTemplates) {
      for (final n in [1, 2, 5, 13]) {
        final media = [for (var i = 0; i < n; i++) Footage(kinds[i % 5].type, '$i${kinds[i % 5].source}', kinds[i % 5].width, kinds[i % 5].height, seconds: kinds[i % 5].seconds, from: kinds[i % 5].from, to: kinds[i % 5].to, hasAudio: kinds[i % 5].hasAudio)];
        final e = CutvexEngine()..open('${dir.path}/${t.id}$n.json');
        // On top of a project that is already there.
        e.run('addClip', {'type': 'video', 'source': 'old', 'width': 9, 'height': 16, 'sourceDurationSec': 5});
        final old = e.run('addClip', {'type': 'text', 'text': 'old', 'startSec': 0, 'durationSec': 2})['clipId'];
        final Map<String, dynamic> result;
        try {
          result = e.run('batch', {
            'commands': [...t.commands(media, texts: ['First'], layers: 2), for (final id in ['c1', old]) {'command': 'deleteClip', 'params': {'clipId': id}}]
          });
        } on EngineException catch (x) {
          fail('${t.id} with $n files: ${x.message}');
        }
        expect(result['results'], isNotEmpty);
        final p = Project.fromJson(e.run('getProject'));
        expect(p.ratio, t.ratio, reason: t.id);
        for (final m in media) {
          expect(p.all.any((c) => c.source == m.source), isTrue, reason: '${t.id}: ${m.source} is not seen');
        }
        expect(p.all.any((c) => c.source == 'old' || c.text == 'old'), isFalse);
        // Nothing lasts longer than the pictures, which would leave black at the end.
        expect(p.durationUs, lessThanOrEqualTo(p.clips.last.endUs + 34000), reason: '${t.id} with $n');
        expect(p.durationUs, greaterThan(3000000), reason: '${t.id} with $n');
        expect(p.all.where((c) => c.isText).any((c) => c.text == 'First'), isTrue, reason: t.id);
        if (n == 5) {
          final texts = {for (final c in p.all) if (c.isText) c.text};
          expect(t.words.skip(1).where((w) => !texts.contains(w)), isEmpty, reason: '${t.id}: a text is missing');
          final fonts = {for (final c in p.all) if (c.isText) c.style['font']}, seams = {for (final c in p.clips) c.transition}, song = t.song;
          designs.add('${p.json['background']}$fonts$seams$song');
        }
        e.close();
      }
    }
    expect(designs, hasLength(45)); // no two share the same colours, fonts and transitions
    dir.deleteSync(recursive: true);
  });

  test('the models of the app and of the server are the same', () {
    final server = (jsonDecode(File('../backend/models.json').readAsStringSync()) as Map)['models'] as List;
    expect([for (final m in kModels) (m.id, m.kind, m.free, m.locked, m.usd, m.note)],
        [for (final m in server.cast<Map<dynamic, dynamic>>()) (m['id'], m['kind'], m['tier'] == 'free', m['locked'] == true, (m['usd'] as num?)?.toDouble(), m['note'])]);
    expect(kModels.where((m) => !m.free && !m.locked), isEmpty); // paid ones stay locked until the owner opens them
  });

  test('the speed report is told in words', () {
    final f = File('${Directory.systemTemp.createTempSync().path}/speed.json')
      ..writeAsStringSync('{"scroll":{"frames":200,"late":3,"frozen":0,"build":[1.0,5.1,9.0],"draw":[4.0,7.5,20.1]},"video":[{"frames":300,"leftOut":2,"msEach":8.25,"size":"720x1280"}],"edit splitClip":{"times":2,"ms":[1.0,1.0,4.5]}}');
    final said = Speed.told(f)!;
    expect(said, contains('Scrolling: 200 frames, 3% late, 0 frozen. Computing 1.0 / 5.1 / 9.0 ms'));
    expect(said, contains('Video 720x1280: 300 pictures shown, 2 left out, 8.3 ms each'));
    expect(said, contains('edit splitClip: 2 times, longest 4.5 ms'));
    expect(Speed.told(File('/nothing')), isNull);
  });

  test('every tool of the agent has a schema the AI services accept', () {
    final names = <String>{};
    for (final t in agentTools().cast<Map<dynamic, dynamic>>()) {
      expect(names.add(t['name'] as String), isTrue);
      final schema = jsonDecode(jsonEncode(t['input_schema'])) as Map;
      expect(schema['type'], 'object');
      for (final n in schema['required'] as List) {
        expect((schema['properties'] as Map).containsKey(n), isTrue, reason: '${t['name']} $n');
      }
    }
    expect(names, containsAll(['splitClip', 'trimClip', 'copyClips', 'setSpeed', 'setKeyframe', 'setTransition', 'setCanvas', 'appAddMusic', 'appVoiceOver', 'appMakeCaptions', 'appSetExport', 'appUseTemplate']));
    expect(names.contains('pasteClips') || names.contains('undo'), isFalse);
  });
}
