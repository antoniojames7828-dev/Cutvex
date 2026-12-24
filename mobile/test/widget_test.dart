import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kineo_studio/core/app_state.dart';
import 'package:kineo_studio/core/project.dart';
import 'package:kineo_studio/main.dart';
import 'package:kineo_studio/screens/look_sheet.dart';
import 'package:kineo_studio/screens/sticker_sheet.dart';

/// Runs the real screens on the real C++ engine (CUTVEX_LIB). Only Android itself is faked.
void main() {
  late Directory dir;
  late List<String> gallery;
  final exports = <Map<dynamic, dynamic>>[];

  setUp(() {
    dir = Directory.systemTemp.createTempSync('cutvex_test');
    gallery = ['content://a.mp4', 'content://b.jpg'];
    exports.clear();
    final m = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    m.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'), (_) async => dir.path);
    m.setMockMethodCallHandler(const MethodChannel('cutvex/media'), (c) async {
      switch (c.method) {
        case 'pick':
          return gallery;
        case 'capabilities':
          return {'maxShortSide': 1440, 'hevc': true};
        case 'publish':
          return 'content://done';
        case 'probe':
          final uri = (c.arguments as Map)['uri'] as String;
          if (uri.contains('broken')) throw PlatformException(code: 'MEDIA', message: 'cannot be read');
          final video = uri.endsWith('mp4');
          if (uri.endsWith('m4a')) {
            return {'type': 'audio', 'name': uri, 'durationUs': 9000000, 'width': 0, 'height': 0, 'hasAudio': true};
          }
          return {
            'type': video ? 'video' : 'image', 'name': uri, 'durationUs': video ? 4000000 : 0,
            'width': 1080, 'height': 1920, 'hasAudio': video,
          };
      }
      if (c.method == 'colors') return <double>[.4, .4, .4, .2, .2];
      if (c.method == 'faces') return '[{"t":0,"b":[[0.5,0.4,0.1,0.1]]}]';
      if (c.method == 'peaks') return Uint8List(200);
      if (c.method == 'beats') return <double>[1, 1.5, 2, 2.5, 3];
      return true;
    });
    m.setMockMethodCallHandler(
        const MethodChannel('cutvex/player'), (c) async => c.method == 'create' ? 1 : null);
    m.setMockMethodCallHandler(const MethodChannel('cutvex/export'), (c) async {
      if (c.method == 'start') exports.add(c.arguments as Map);
      return null;
    });
    for (final e in ['cutvex/player/events', 'cutvex/export/events']) {
      m.setMockStreamHandler(EventChannel(e), MockStreamHandler.inline(onListen: (_, __) {}));
    }
  });
  tearDown(() => dir.deleteSync(recursive: true));

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 30; i++) {
      await t.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> launch(WidgetTester t) async {
    t.view.physicalSize = const Size(1080, 2340);
    t.view.devicePixelRatio = 2.75;
    addTearDown(t.view.reset);
    await t.pumpWidget(CutvexApp(key: UniqueKey(), state: AppState()));
    await t.pump(const Duration(milliseconds: 2900));
    expect(find.text('New Video'), findsNothing); // the splash lasts three seconds
    await settle(t);
    expect(find.text('New Video'), findsOneWidget);
  }

  Future<void> close(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  }

  Project saved() {
    sleep(const Duration(milliseconds: 400)); // saving happens on its own thread
    final d = Directory('${dir.path}/projects').listSync().single;
    return Project.fromJson(
        jsonDecode(File('${d.path}/draft.json').readAsStringSync()) as Map<String, dynamic>);
  }

  testWidgets('import, split, undo, trim, resume and export', (t) async {
    await launch(t);
    await t.tap(find.text('New Video'));
    await settle(t);
    expect(find.text('00:07'), findsNothing);
    expect(find.textContaining('00:07 / 00:07', findRichText: true), findsOneWidget); // auto-tail
    expect(find.byIcon(Icons.play_arrow_rounded), findsOneWidget);

    await t.tap(find.text('Split')); // the playhead is at the very end
    await t.pump();
    expect(find.textContaining('Move the timeline into a clip'), findsOneWidget);

    // Drag five seconds back (60 px per second), into the video.
    await t.timedDragFrom(const Offset(60, 760), const Offset(300, 0), const Duration(seconds: 2));
    await settle(t);
    await t.tap(find.text('Split'));
    await settle(t);
    expect(find.bySemanticsLabel(RegExp('^Clip ')), findsNWidgets(3));

    await t.tap(find.byTooltip('Undo'));
    await settle(t);
    expect(find.bySemanticsLabel(RegExp('^Clip ')), findsNWidgets(2));
    await t.tap(find.byTooltip('Redo'));
    await settle(t);

    await t.tap(find.bySemanticsLabel(RegExp('^Clip 2')));
    await settle(t);
    final edge = find.byKey(const ValueKey('trim-start'));
    final box = t.getRect(edge);
    await t.timedDragFrom(box.center, const Offset(60, 0), const Duration(milliseconds: 500));
    await settle(t);

    await t.tap(find.text('Export'));
    await settle(t);
    expect(find.textContaining('about'), findsOneWidget);
    await t.tap(find.textContaining('about'));
    await settle(t);
    expect(exports.first['width'], 1080);
    expect(exports.first['height'], 1920);
    expect(((jsonDecode(exports.first['json'] as String) as Map)['tracks'] as List).first['clips'], hasLength(3));
    expect(find.text('0%'), findsOneWidget);
    await t.binding.defaultBinaryMessenger.handlePlatformMessage('cutvex/export/events', const StandardMethodCodec().encodeSuccessEnvelope({'state': 'progress', 'progress': .5}), (_) {});
    await settle(t);
    expect(find.text('50%'), findsOneWidget);
    await t.tap(find.text('Cancel export'));
    await settle(t);
    await t.tap(find.text('2K'));
    await t.tap(find.text('HEVC'));
    await t.tap(find.text('4K')); // not on this phone
    await settle(t);
    await t.tap(find.textContaining('about'));
    await settle(t);
    expect((exports.last['width'], exports.last['height'], exports.last['codec']), (1440, 2560, 'hevc'));
    await t.binding.defaultBinaryMessenger.handlePlatformMessage('cutvex/export/events', const StandardMethodCodec().encodeSuccessEnvelope({'state': 'error', 'message': 'no space'}), (_) {});
    await settle(t);
    expect(find.textContaining('no space'), findsOneWidget);
    await t.tap(find.text('Change settings'));
    await settle(t);
    await t.tap(find.text('GIF'));
    await settle(t);
    await t.tap(find.textContaining('about'));
    await settle(t);
    expect((exports.last['format'], exports.last['width'], exports.last['height']), ('gif', 270, 480));
    await t.tap(find.text('Cancel export'));
    await settle(t);
    await t.tap(find.byTooltip('Back to editor'));
    await settle(t);
    await t.tap(find.byTooltip('Close project'));
    await settle(t);

    final p = saved();
    expect(p.clips.length, 3);
    expect(p.clips[1].startUs, p.clips[0].endUs);
    // Trimmed by about a second, on a whole frame.
    final cut = p.clips[1].inUs - p.clips[0].outUs;
    expect(cut, inInclusiveRange(600000, 1100000));
    expect((cut * 30 / 1e6 - (cut * 30 / 1e6).round()).abs(), lessThan(.001));
    expect(p.playheadUs, greaterThan(0));

    await launch(t); // a fresh start of the app
    expect(find.text('Recent projects'), findsOneWidget);
    await t.tap(find.bySemanticsLabel(RegExp('^Open project')));
    await settle(t);
    expect(find.bySemanticsLabel(RegExp('^Clip ')), findsNWidgets(3));
    expect(find.textContaining('${clock(p.playheadUs)} / ', findRichText: true), findsOneWidget);
    await close(t);
  });

  Future<void> start(WidgetTester t) async {
    await launch(t);
    await t.tap(find.text('New Video'));
    await settle(t);
  }

  Future<void> tool(WidgetTester t, String name) async {
    await t.drag(find.byKey(const ValueKey('toolbar')), const Offset(2000, 0));
    await settle(t);
    await t.scrollUntilVisible(find.text(name), 60,
        scrollable: find.descendant(of: find.byKey(const ValueKey('toolbar')), matching: find.byType(Scrollable)));
    await settle(t);
    await t.tap(find.text(name));
    await settle(t);
  }

  testWidgets('transition drawer: choose, change, apply to all, one undo step', (t) async {
    gallery = ['content://a.mp4', 'content://b.jpg', 'content://c.mp4'];
    await start(t);
    await t.timedDragFrom(const Offset(60, 760), const Offset(200, 0), const Duration(seconds: 2));
    await settle(t);
    await t.tap(find.bySemanticsLabel('Seam 2'));
    await settle(t);
    await t.tap(find.text('Fade black'));
    await settle(t);
    await t.tap(find.text('Glitch').first);
    await settle(t);
    await t.tap(find.text('RGB split'));
    await settle(t);
    expect(saved().clips[1].transition, 'rgbSplit');
    expect(saved().clips[2].startUs, saved().clips[1].endUs - 500000);
    await t.tap(find.text('Apply to all'));
    await settle(t);
    expect(saved().clips[0].transition, 'rgbSplit');
    await t.tap(find.bySemanticsLabel('Done'));
    await settle(t);
    await t.tap(find.byTooltip('Undo'));
    await settle(t);
    expect(saved().clips.every((c) => c.transition == null), isTrue);
    await close(t);
  });

  testWidgets('layers, duplicate, reverse, freeze, delete and reorder', (t) async {
    await start(t);
    gallery = ['content://o.jpg'];
    await tool(t, 'Overlay');
    await tool(t, 'Overlay'); // no room at the same time: a second layer
    expect(saved().layers, hasLength(3));
    final o = saved().layers[1].clips.single;
    expect(o.prop('scale'), .5);
    expect(o.aspect, closeTo(1080 / 1920, .001)); // its own shape
    expect(saved().durationUs, 7000000);

    await t.timedDrag(find.byType(Texture), const Offset(40, 0), const Duration(milliseconds: 400));
    await settle(t);
    expect(saved().layers[2].clips.single.prop('x'), greaterThan(.05));

    await tool(t, 'Delete');
    expect(saved().layers, hasLength(2));
    await t.tapAt(const Offset(30, 570)); // the ruler: nothing selected
    await settle(t);
    await tool(t, 'Duplicate');
    expect(saved().clips, hasLength(3));
    await tool(t, 'Freeze');
    expect(saved().clips.where((c) => c.frozen), hasLength(1));

    // Hold the last clip and drop it at the front.
    final before = saved().clips.map((c) => c.id).toList();
    final last = find.bySemanticsLabel(RegExp('^Clip ${before.length},'));
    for (var i = 0; i < 3; i++) {
      await t.timedDragFrom(const Offset(350, 760), const Offset(-340, 0), const Duration(seconds: 1));
      await settle(t);
    }
    final g = await t.startGesture(Offset(170, t.getRect(last).center.dy));
    await t.pump(const Duration(milliseconds: 700));
    expect(find.textContaining('Drag to a new place'), findsOneWidget);
    await g.moveTo(const Offset(5, 620));
    await t.pump(const Duration(milliseconds: 200));
    await g.up();
    await settle(t);
    expect(saved().clips.first.id, before.last);
    await close(t);
  });

  testWidgets('text, stickers, drawing and sound', (t) async {
    await start(t);
    await tool(t, 'Text');
    await t.tap(find.text('Lower third'));
    await settle(t);
    await t.enterText(find.byType(TextField), 'Ada\nEngineer');
    await settle(t);
    await t.tap(find.text('Animation'));
    await settle(t);
    await t.tap(find.text('Pop').first);
    await settle(t);
    await t.tap(find.bySemanticsLabel('Done'));
    await settle(t);
    var c = saved().layers[1].clips.single;
    expect((c.text, c.style['in'], c.style['align']), ('Ada\nEngineer', 'pop', 'left'));
    await t.tap(find.byTooltip('Undo')); // the whole drawer is one step
    await settle(t);
    expect(saved().layers[1].clips.single.text, contains('Name Surname'));

    await tool(t, 'Stickers');
    await t.tap(find.text('😂'));
    await settle(t);
    expect(saved().all.where((x) => x.source == 'emoji:😂'), hasLength(1));

    await tool(t, 'Draw');
    await t.timedDrag(find.byType(Texture), const Offset(60, 60), const Duration(milliseconds: 300));
    await settle(t);
    await t.scrollUntilVisible(find.text('Add drawing'), 60,
        scrollable: find.descendant(of: find.byType(PenBar), matching: find.byType(Scrollable)).first);
    await t.tap(find.text('Add drawing'));
    await settle(t);
    expect(saved().all.where((x) => x.isDoodle), hasLength(1));

    await tool(t, 'Audio');
    await t.tap(find.text('Sunny walk'));
    await settle(t);
    c = saved().all.singleWhere((x) => x.isAudio);
    expect(c.endUs, 7000000); // ends with the video
    await tool(t, 'Sound');
    await t.scrollUntilVisible(find.text('Quieter while others speak'), 60, scrollable: find.ancestor(of: find.text('Mute'), matching: find.byType(Scrollable)).first);
    await t.ensureVisible(find.text('Quieter while others speak'));
    await settle(t);
    await t.tap(find.text('Quieter while others speak'));
    await settle(t);
    await t.scrollUntilVisible(find.text('Find the beat'), 60, scrollable: find.ancestor(of: find.text('Mute'), matching: find.byType(Scrollable)).first);
    await t.ensureVisible(find.text('Find the beat'));
    await settle(t);
    await t.tap(find.text('Find the beat'));
    await settle(t);
    await t.tap(find.text('Voice'));
    await settle(t);
    await t.tap(find.text('Robot'));
    await settle(t);
    c = saved().all.singleWhere((x) => x.isAudio);
    expect((c.markers.length, c.sound['duck'], c.sound['voice']), (5, true, 'robot'));
    await close(t);
  });

  testWidgets('speed, colour, motion, mask, crop and canvas', (t) async {
    await start(t);
    await t.timedDragFrom(const Offset(60, 760), const Offset(320, 0), const Duration(seconds: 2));
    await settle(t);
    await tool(t, 'Speed');
    await t.tap(find.text('2x'));
    await settle(t);
    expect(saved().clips.first.durationUs, 2000000);
    await t.tap(find.text('Curve'));
    await settle(t);
    await t.tap(find.text('Ramp up'));
    await settle(t);
    expect(saved().clips.first.curved, isTrue);
    await t.tap(find.bySemanticsLabel('Done'));
    await settle(t);

    await tool(t, 'Colour');
    await t.tap(find.text('Cinema'));
    await settle(t);
    await t.ensureVisible(find.text('Wheels'));
    await settle(t);
    await t.tap(find.text('Wheels'));
    await settle(t);
    await t.timedDrag(find.byType(ColorWheel), const Offset(50, 0), const Duration(milliseconds: 300));
    await settle(t);
    await t.tap(find.bySemanticsLabel('Done'));
    await settle(t);
    var c = saved().clips.first;
    expect(c.json['filter'], 'cinema');
    expect((c.look['wheels'] as List).first, greaterThan(.2));

    await tool(t, 'Motion');
    await t.tap(find.text('Add point at playhead'));
    await settle(t);
    await t.tap(find.bySemanticsLabel('Done'));
    await settle(t);
    expect(saved().clips.first.animated, isTrue);
    await t.timedDrag(find.byType(Texture), const Offset(40, 0), const Duration(milliseconds: 400));
    await settle(t);
    expect(saved().clips.first.valueAt('x', 0), greaterThan(.04)); // moved, still animated
    expect(saved().clips.first.animated, isTrue);

    await tool(t, 'Cutout');
    await t.tap(find.text('Mask'));
    await settle(t);
    await t.tap(find.text('Lasso'));
    await settle(t);
    await t.timedDrag(find.byType(Texture), const Offset(60, 80), const Duration(milliseconds: 400));
    await settle(t);
    await t.tap(find.text('Use mask'));
    await settle(t);
    c = saved().clips.first;
    expect((c.look['mask'] as Map)['type'], 'paint');

    await tool(t, 'Crop');
    await t.tap(find.text('1:1'));
    await settle(t);
    await t.tap(find.text('Turn 90°'));
    await settle(t);
    await t.tap(find.bySemanticsLabel('Done'));
    await settle(t);
    expect(saved().clips.first.shownAspect, closeTo(1, .001));

    await tool(t, 'Canvas');
    await t.tap(find.text('4:5'));
    await settle(t);
    await t.tap(find.text('Blurred video'));
    await settle(t);
    expect((saved().ratio, (saved().json['background'] as Map)['type']), ('4:5', 'blur'));
    await close(t);
  });

  testWidgets('cancelled or unreadable imports leave no project behind', (t) async {
    await launch(t);
    gallery = [];
    await t.tap(find.text('New Video'));
    await settle(t);
    expect(find.text('Quick tools'), findsOneWidget);
    gallery = ['content://broken'];
    await t.tap(find.text('New Video'));
    await settle(t);
    await settle(t);
    expect(find.text('Quick tools'), findsOneWidget);
    expect(find.textContaining('Projects you start'), findsOneWidget);
    await close(t);
  });

  testWidgets('the agent says what is missing, polish works, and the theme is remembered', (t) async {
    await launch(t);
    await t.tap(find.text('AI Agent'));
    await settle(t);
    await settle(t);
    await t.scrollUntilVisible(find.text('Ask the AI Agent'), 60,
        scrollable: find.ancestor(of: find.text('Ask for a change'), matching: find.byType(Scrollable)).first);
    expect(find.text('Connect your server first'), findsWidgets);
    await t.scrollUntilVisible(find.text('Polish the whole video'), -60,
        scrollable: find.ancestor(of: find.text('Ask for a change'), matching: find.byType(Scrollable)).first);
    await t.ensureVisible(find.text('Polish the whole video'));
    await settle(t);
    await t.tap(find.text('Polish the whole video'));
    await settle(t);
    expect(saved().clips.first.transition, isNotNull);
    expect(saved().all.where((c) => c.isAudio), hasLength(1));
    await t.tap(find.bySemanticsLabel('Done'));
    await settle(t);
    await t.tap(find.byTooltip('Close project'));
    await settle(t);
    await t.tap(find.text('White'));
    await settle(t);
    await t.tap(find.text('Projects').last);
    await settle(t);
    expect(jsonDecode(File('${dir.path}/settings.json').readAsStringSync()), {'white': true});
    await close(t);
  });
}
