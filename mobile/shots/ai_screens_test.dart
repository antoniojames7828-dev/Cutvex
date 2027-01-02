import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kineo_studio/core/app_state.dart';
import 'package:kineo_studio/core/look.dart' show CutvexLogo;
import 'package:kineo_studio/core/server.dart';
import 'package:kineo_studio/main.dart';

/// Pictures of the real AI screens in the size of a real phone, without building an app:
///   CUTVEX_LIB=... SHOTS=/tmp/shots flutter test shots/ai_screens_test.dart
/// Any text that is cut off, on any page, fails the test.
void main() {
  late Directory dir;
  Completer<void>? cleaning; // holds the work back for a picture of it
  final out = Directory(Platform.environment['SHOTS'] ?? '/tmp/shots')..createSync(recursive: true);
  final photos = Directory('assets/photos').listSync().whereType<File>().where((f) => f.path.endsWith('.jpg') || f.path.endsWith('.webp')).toList()
    ..sort((a, b) => a.path.compareTo(b.path));

  setUpAll(() async {
    final cache = '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts';
    Future<void> font(String family, List<String> files) async {
      final l = FontLoader(family);
      for (final f in files) {
        l.addFont(File('$cache/$f').readAsBytes().then((b) => ByteData.sublistView(b)));
      }
      await l.load();
    }

    await font('Roboto', ['Roboto-Regular.ttf', 'Roboto-Medium.ttf', 'Roboto-Bold.ttf', 'Roboto-Black.ttf']);
    await font('MaterialIcons', ['MaterialIcons-Regular.otf']);
  });

  setUp(() {
    dir = Directory.systemTemp.createTempSync('cutvex_shots');
    final m = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    m.setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), (_) async => dir.path);
    m.setMockMethodCallHandler(const MethodChannel('cutvex/media'), (c) async => switch (c.method) {
          'galleryAccess' => 'full',
          'gallery' => [if ((c.arguments as Map)['kind'] == 'video' && (c.arguments as Map)['offset'] == 0) {'uri': 'content://a.mp4', 'name': 'a.mp4', 'durationMs': 9000}],
          'galleryThumb' || 'takeLink' => null,
          'capabilities' => {'maxShortSide': 1440, 'hevc': true},
          'probe' => {'type': 'video', 'name': 'a', 'durationUs': 9000000, 'width': 1080, 'height': 1920, 'hasAudio': true},
          'peaks' => Uint8List(200),
          'clean' => await (cleaning?.future ?? Future<void>.value()).then((_) => (c.arguments as Map)['path']),
          _ => true,
        });
    m.setMockMethodCallHandler(const MethodChannel('cutvex/player'), (c) async => c.method == 'create' ? 1 : null);
    m.setMockMethodCallHandler(const MethodChannel('cutvex/export'), (c) async => null);
    for (final e in ['cutvex/player/events', 'cutvex/export/events']) {
      m.setMockStreamHandler(EventChannel(e), MockStreamHandler.inline(onListen: (_, __) {}));
    }
    StudioServer.pause = const Duration(milliseconds: 10);
  });
  tearDown(() {
    StudioServer.stand = null;
    dir.deleteSync(recursive: true);
  });

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 30; i++) {
      await t.pump(const Duration(milliseconds: 50));
    }
  }

  final cut = <String>[];
  Future<void> shot(WidgetTester t, String name, {bool keep = true}) async {
    for (var i = 0; i < 8; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60))); // pictures are read in real time
      await t.pump(const Duration(milliseconds: 50));
    }
    await settle(t);
    void look(RenderObject o) {
      if (o is RenderParagraph && o.attached && o.didExceedMaxLines) cut.add('$name: ${o.text.toPlainText()}');
      o.visitChildren(look);
    }

    look(t.binding.renderViews.first);
    if (!keep) return;
    final box = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('shot')));
    await t.runAsync(() async {
      final image = await box.toImage(pixelRatio: 2);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      File('${out.path}/$name.png').writeAsBytesSync(data!.buffer.asUint8List());
    });
  }

  /// [open]: people can sign in. [owner]: somebody is signed in.
  Future<void> launch(WidgetTester t, Size size, double text, {required bool open, bool signedIn = false}) async {
    t.view.devicePixelRatio = 2;
    t.view.physicalSize = size * 2;
    t.platformDispatcher.textScaleFactorTestValue = text;
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    File('${dir.path}/settings.json').writeAsStringSync(jsonEncode({'white': false, 'server': 'https://x.example', if (signedIn) ...{'password': 's.x', 'account': 'antonio@example.com', 'shares': true}}));
    StudioServer.stand = (method, path, json) async {
      if (path == 'signin') return {'google': open, 'works': ['idea', 'picture', 'voice']};
      if (path == 'status') {
        return {
          'footage': true, 'cloud': false,
          'models': [
            for (final m in kModels)
              {'id': m.id, 'kind': m.kind, 'tier': m.free ? 'free' : 'paid', 'name': m.name, 'company': m.company, 'unit': m.unit, 'usd': m.usd, 'note': m.note, 'still': m.still, 'character': m.character, 'locked': m.locked, 'ready': true, 'missing': const <String>[]}
          ]
        };
      }
      if (path == 'storyboard') {
        return {
          'title': 'Leo loves to dance', 'character': 'a boy', 'style': '', 'music': 'big_energy', 'language': 'en',
          'scenes': [
            {'seconds': 8, 'title': 'Morning', 'picture': 'Sunlight falls into a small room with dancing shoes on the floor', 'voice': 'Every day begins with music.'},
            {'seconds': 7, 'title': 'The stage', 'picture': 'An empty stage with one warm light', 'voice': 'Tonight is his big night.'},
          ]
        };
      }
      if (path == 'image') {
        final f = photos.firstWhere((f) => f.path.contains('sea') || f.path.contains('beach') || f.path.contains('lake'), orElse: () => photos.first);
        return {'url': 'data:image/jpeg;base64,${base64Encode(f.readAsBytesSync())}'};
      }
      if (path == 'script') return {'text': 'Three small things can change your night.\n\nFirst: put your phone away one hour before bed.\n\nSecond: keep your room cool and dark.\n\nThird: go to bed at the same time every day.'};
      return {'message': 'Done. Your video is faster now and has music.', 'commands': [{'command': 'setSpeed', 'params': {'clipId': 'c1', 'speed': 1.5}}]};
    };
    await t.pumpWidget(RepaintBoundary(key: const ValueKey('shot'), child: CutvexApp(key: UniqueKey(), state: AppState())));
    await t.pump(const Duration(milliseconds: 2900));
    await settle(t);
  }

  Future<void> tap(WidgetTester t, Finder f) async {
    if (f.evaluate().isEmpty) await t.scrollUntilVisible(f, 120, scrollable: find.descendant(of: find.byType(ListView).last, matching: find.byType(Scrollable)).first);
    await t.ensureVisible(f);
    await settle(t);
    await t.tap(f);
    await settle(t);
  }

  Future<void> down(WidgetTester t) async {
    await t.drag(find.byType(ListView).last, const Offset(0, -3000));
    await settle(t);
  }

  for (final (tag, size, text) in [('zte', const Size(360, 780), 1.0), ('small', const Size(320, 568), 1.0), ('large-text', const Size(320, 568), 1.3)]) {
    testWidgets('$tag: clean sound', (t) async {
      await launch(t, size, text, open: false);
      await tap(t, find.text('New Video'));
      await t.tap(find.bySemanticsLabel(RegExp('^Video .*a.mp4')));
      await settle(t);
      await t.tap(find.text('Add (1)'));
      await settle(t);
      await settle(t);
      final tools = find.byKey(const ValueKey('toolbar'));
      await t.tap(find.descendant(of: tools, matching: find.text('Edit')));
      await settle(t);
      final volume = find.descendant(of: tools, matching: find.text('Volume'));
      await t.scrollUntilVisible(volume, 60, scrollable: find.descendant(of: tools, matching: find.byType(Scrollable)).first);
      await t.ensureVisible(volume);
      await settle(t);
      await t.tap(volume);
      await settle(t);
      await shot(t, '$tag-D-1-off');
      cleaning = Completer<void>();
      await t.tap(find.text('Reduce noise')); // without scrolling, like a thumb
      await shot(t, '$tag-D-2-working');
      cleaning!.complete();
      cleaning = null;
      await settle(t);
      await shot(t, '$tag-D-3-done');
      final panel = find.descendant(of: find.byType(TabBarView), matching: find.byType(Scrollable)).at(1);
      await t.scrollUntilVisible(find.text('More'), 40, scrollable: panel);
      await t.ensureVisible(find.text('More'));
      await settle(t);
      await t.tap(find.text('More'));
      await settle(t);
      await shot(t, '$tag-D-4-more');
      expect(cut.where((c) => c.startsWith('$tag-D')), isEmpty);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 5));
    });
  }

  for (final (tag, size, text) in [('zte', const Size(360, 780), 1.0), ('small', const Size(320, 568), 1.0), ('large-text', const Size(320, 568), 1.3)]) {
    final keep = tag != 'large-text';
    testWidgets('$tag: signed in', (t) async {
      Future<void> pic(String name, {bool? show}) => shot(t, '$tag-$name', keep: show ?? keep);
      await launch(t, size, text, open: true, signedIn: true);
      await pic('1-front');
      await tap(t, find.text('Make with AI'));
      await pic('2-ai', show: true);
      await down(t);
      await pic('2-ai-end');
      await t.drag(find.byType(ListView).last, const Offset(0, 3000));
      await settle(t);
      await tap(t, find.text('Video from an idea'));
      await t.enterText(find.byType(TextField), 'A boy who loves to dance');
      await pic('3-idea');
      await tap(t, find.text('Show me the scenes'));
      await pic('4-scenes');
      await tap(t, find.bySemanticsLabel('Back to all AI tools'));
      await t.enterText(find.byType(TextField), 'A quiet lake in the mountains');
      await tap(t, find.text('Picture'));
      await pic('5-picture');
      await tap(t, find.text('Make my picture'));
      await pic('6-picture-made');
      await tap(t, find.bySemanticsLabel('Back to all AI tools'));
      await t.enterText(find.byType(TextField), 'Three tips for better sleep');
      await tap(t, find.text('Voiceover text'));
      await pic('7-voice');
      await tap(t, find.text('Write my text'));
      await pic('8-voice-made');
      await tap(t, find.bySemanticsLabel('Your account'));
      await pic('9-account');
      await tap(t, find.bySemanticsLabel('Back to all AI tools'));
      await t.enterText(find.byType(TextField), 'Make it faster and add music');
      await tap(t, find.text('Edit my video'));
      await t.tap(find.bySemanticsLabel(RegExp('^Video .*a.mp4')));
      await settle(t);
      await t.tap(find.text('Add (1)'));
      await settle(t);
      await settle(t);
      await pic('A-edit');
      expect(cut.where((c) => c.startsWith(tag)), isEmpty);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 5));
    });
    testWidgets('$tag: without the owner setup', (t) async {
      await launch(t, size, text, open: false);
      await shot(t, '$tag-C-1-front', keep: keep);
      await tap(t, find.text('Make with AI'));
      await shot(t, '$tag-C-2-ai');
      await tap(t, find.bySemanticsLabel('Close AI'));
      await t.drag(find.byType(ListView).first, const Offset(0, 3000)); // the logo scrolls away on a small phone
      await settle(t);
      for (var i = 0; i < 7; i++) {
        await t.tap(find.byType(CutvexLogo));
        await t.pump(const Duration(milliseconds: 20));
      }
      await settle(t);
      await shot(t, '$tag-C-3-owner');
      expect(cut.where((c) => c.startsWith(tag)), isEmpty);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 5));
    });
    testWidgets('$tag: templates', (t) async {
      await launch(t, size, text, open: false);
      await tap(t, find.text('Templates').first);
      await shot(t, '$tag-C-4-templates', keep: keep);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 5));
    });
  }
}
