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
import 'package:kineo_studio/screens/style_panels.dart';
import 'package:kineo_studio/screens/text_sheet.dart';

/// Runs the real screens on the real C++ engine (CUTVEX_LIB). Only Android itself is faked.
void main() {
  late Directory dir;
  late List<String> gallery;
  var access = 'full';
  final exports = <Map<dynamic, dynamic>>[];
  Map<String, dynamic>? heard; // what the speech recognition was given

  setUp(() {
    dir = Directory.systemTemp.createTempSync('cutvex_test');
    gallery = ['content://a.mp4', 'content://b.jpg'];
    exports.clear();
    access = 'full';
    final m = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    m.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'), (_) async => dir.path);
    m.setMockMethodCallHandler(const MethodChannel('cutvex/media'), (c) async {
      switch (c.method) {
        case 'galleryAccess':
          return access;
        case 'gallery':
          final a = c.arguments as Map, video = a['kind'] == 'video';
          return [
            for (final u in gallery.where((u) => u.endsWith('mp4') == video).skip(a['offset'] as int))
              {'uri': u, 'name': u, 'durationMs': video ? 4000 : 0}
          ];
        case 'galleryThumb':
          return null;
        case 'thumbnails':
        case 'transitionPreviews':
          return true;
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
      if (c.method == 'captions') {
        heard = jsonDecode((c.arguments as Map)['json'] as String) as Map<String, dynamic>;
        return '{"language":"it","error":"","words":[["Ciao",0.4,0.7],["a",0.7,0.8],["tutti,",0.8,1.2],["oggi",2.0,2.4],["andiamo",2.4,2.9],["al",2.9,3.0],["mare.",3.0,3.5]]}';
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

  /// Ticks every file of [gallery] in its order and adds them.
  Future<void> choose(WidgetTester t) async {
    for (final u in gallery) {
      await t.tap(find.text(u.endsWith('mp4') ? 'Videos' : 'Photos'));
      await settle(t);
      await t.tap(find.bySemanticsLabel(RegExp('^(Video|Photo) .*${RegExp.escape(u)}')));
      await settle(t);
    }
    await t.tap(find.text('Add (${gallery.length})'));
    await settle(t);
  }

  testWidgets('import, split, undo, trim, resume and export', (t) async {
    await launch(t);
    await t.tap(find.text('New Video'));
    await settle(t);
    await choose(t);
    expect(find.text('00:07'), findsNothing);
    expect(find.textContaining('00:07 / 00:07', findRichText: true), findsOneWidget); // auto-tail
    expect(find.byIcon(Icons.play_arrow_rounded), findsOneWidget);

    await t.tap(find.text('Split')); // the playhead is at the very end
    await t.pump();
    expect(find.textContaining('Move the timeline into a clip'), findsOneWidget);

    // Drag five seconds back (60 px per second), into the video.
    await t.timedDragFrom(const Offset(80, 760), const Offset(300, 0), const Duration(seconds: 2));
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
    await choose(t);
  }

  const general = {'Edit', 'Audio', 'Text', 'Captions', 'Stickers', 'Adjust all', 'Aspect ratio', 'Draw', 'Add media'};
  const both = {'Overlay', 'Mask', 'Keyframe', 'Remove BG', 'Effects', 'Filters', 'Split'};

  Future<void> tool(WidgetTester t, String name) async {
    final back = find.bySemanticsLabel('Back to all tools');
    if (general.contains(name) && back.evaluate().isNotEmpty) await t.tap(back);
    if (!general.contains(name) && !both.contains(name) && back.evaluate().isEmpty) await t.tap(find.text('Edit'));
    await settle(t);
    await t.drag(find.byKey(const ValueKey('toolbar')), const Offset(2000, 0));
    await settle(t);
    final button = find.descendant(of: find.byKey(const ValueKey('toolbar')), matching: find.text(name));
    await t.scrollUntilVisible(button, 60,
        scrollable: find.descendant(of: find.byKey(const ValueKey('toolbar')), matching: find.byType(Scrollable)));
    await settle(t);
    await t.tap(button);
    await settle(t);
  }

  /// A button of the row that is shown now.
  Future<void> tool2(WidgetTester t, String name) async {
    await t.tap(find.descendant(of: find.byKey(const ValueKey('toolbar')), matching: find.text(name)));
    await settle(t);
  }

  testWidgets('transition drawer: choose, change, apply to all, one undo step', (t) async {
    gallery = ['content://a.mp4', 'content://b.jpg', 'content://c.mp4'];
    await start(t);
    await t.timedDragFrom(const Offset(80, 760), const Offset(200, 0), const Duration(seconds: 2));
    await settle(t);
    await t.tap(find.bySemanticsLabel('Seam 2'));
    await settle(t);
    // The video stays visible above the panel.
    final screen = t.getRect(find.byType(Texture)), panel = t.getRect(find.byType(TransitionPanel));
    expect(screen.bottom, lessThanOrEqualTo(panel.top));
    expect(screen.height, greaterThan(200));
    await t.tap(find.text('Mix'));
    await settle(t);
    expect(saved().clips[1].transition, 'dissolve');
    await t.ensureVisible(find.widgetWithText(Tab, 'Glitch'));
    await settle(t);
    await t.tap(find.widgetWithText(Tab, 'Glitch'));
    await settle(t);
    await t.tap(find.text('RGB split'));
    await settle(t);
    expect(saved().clips[1].transition, 'rgbSplit');
    expect(saved().clips[2].startUs, saved().clips[1].endUs - 500000);
    await t.tap(find.text('Apply to all'));
    await settle(t);
    expect(saved().clips[0].transition, 'rgbSplit');
    await t.tap(find.text('None'));
    await settle(t);
    expect(saved().clips.every((c) => c.transition == null), isTrue);
    await t.tap(find.text('Pixels'));
    await settle(t);
    expect(saved().clips[0].transition, 'pixelate');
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
    await choose(t);
    await tool(t, 'Overlay');
    await choose(t); // no room at the same time: a second layer
    expect(saved().layers, hasLength(3));
    final o = saved().layers[1].clips.single;
    expect(o.prop('scale'), .5);
    expect(o.aspect, closeTo(1080 / 1920, .001)); // its own shape
    expect(saved().all.every((c) => c.endUs <= saved().clips.last.endUs), isTrue); // never longer than the video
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

    await t.tapAt(const Offset(30, 570));
    await settle(t);
    // Hold the last clip and drop it at the front.
    final before = saved().clips.map((c) => c.id).toList();
    final last = find.bySemanticsLabel(RegExp('^Clip ${before.length},')).first;
    for (var i = 0; i < 3; i++) {
      await t.timedDragFrom(const Offset(350, 760), const Offset(-340, 0), const Duration(seconds: 1));
      await settle(t);
    }
    final g = await t.startGesture(Offset(170, t.getRect(last).center.dy));
    await t.pump(const Duration(milliseconds: 700));
    await g.moveBy(const Offset(-30, 0));
    await t.pump(const Duration(milliseconds: 100));
    expect(find.textContaining('Drag to a new place'), findsOneWidget);
    await g.moveTo(const Offset(68, 620));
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
    await t.timedDragFrom(const Offset(80, 760), const Offset(320, 0), const Duration(seconds: 2));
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

    await tool(t, 'Filters');
    await t.tap(find.text('Cinema'));
    await settle(t);
    await t.tap(find.bySemanticsLabel('Done'));
    await settle(t);
    await tool(t, 'Adjust');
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

    await tool(t, 'Mask');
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

    await tool(t, 'Aspect ratio');
    expect(find.text('Aspect ratio'), findsOneWidget); // the panel's title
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
    expect(find.text('There are no videos on this phone'), findsOneWidget);
    await t.tap(find.bySemanticsLabel('Close gallery'));
    await settle(t);
    expect(find.text('Quick tools'), findsOneWidget);
    gallery = ['content://broken'];
    await t.tap(find.text('New Video'));
    await settle(t);
    await choose(t);
    await settle(t);
    expect(find.text('Quick tools'), findsOneWidget);
    expect(find.textContaining('Projects you start'), findsOneWidget);
    await close(t);
  });

  testWidgets('the agent says what is missing, polish works, and the theme is remembered', (t) async {
    await launch(t);
    await t.tap(find.text('AI Agent'));
    await settle(t);
    await choose(t);
    await settle(t);
    await t.scrollUntilVisible(find.text('Ask the AI Agent'), 60,
        scrollable: find.ancestor(of: find.text('Ask for a change'), matching: find.byType(Scrollable)).first);
    expect(find.textContaining('Connect your server first'), findsWidgets);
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

  testWidgets('gallery: starts on videos, numbers the choice in order, asks for access', (t) async {
    gallery = ['content://a.mp4', 'content://b.jpg', 'content://c.mp4', 'content://d.mp4'];
    await launch(t);
    await t.tap(find.text('New Video'));
    await settle(t);
    Finder item(String name) => find.bySemanticsLabel(RegExp('^(Video|Photo) .*$name'));
    expect(item('a.mp4'), findsOneWidget);
    expect(item('b.jpg'), findsNothing); // photos have their own tab
    await t.tap(item('d.mp4'));
    await t.tap(item('a.mp4'));
    await t.tap(item('c.mp4'));
    await settle(t);
    expect(find.bySemanticsLabel(RegExp('a.mp4.*chosen as number 2')), findsOneWidget);
    await t.tap(item('a.mp4')); // taken out: the rest moves up
    await settle(t);
    expect(find.bySemanticsLabel(RegExp('c.mp4.*chosen as number 2')), findsOneWidget);
    await t.tap(find.text('Photos'));
    await settle(t);
    await t.tap(item('b.jpg'));
    await settle(t);
    await t.tap(find.text('Add (3)'));
    await settle(t);
    expect([for (final c in saved().clips) c.source], ['content://d.mp4', 'content://c.mp4', 'content://b.jpg']);
    await close(t);

    access = 'none';
    await launch(t);
    await t.tap(find.text('New Video'));
    await settle(t);
    expect(find.text("Use Android's picker instead"), findsOneWidget);
    access = 'full';
    await t.tap(find.text('Allow access'));
    await settle(t);
    expect(item('a.mp4'), findsOneWidget);
    await close(t);
  });

  testWidgets('mute, seam buttons, AI button and full screen', (t) async {
    gallery = ['content://a.mp4', 'content://b.mp4', 'content://c.mp4'];
    await start(t);
    await t.timedDragFrom(const Offset(80, 760), const Offset(180, 0), const Duration(seconds: 2));
    await settle(t);
    expect(find.bySemanticsLabel('Seam 2'), findsOneWidget);
    await t.tap(find.bySemanticsLabel('Mute all'));
    await settle(t);
    expect([for (final c in saved().clips) c.muted], [true, true, true]);
    await t.tap(find.bySemanticsLabel('Unmute all'));
    await settle(t);
    expect(saved().clips.any((c) => c.muted), isFalse);
    await tool(t, 'Mute'); // only the clip under the playhead
    expect([for (final c in saved().clips) c.muted], [false, false, true]);
    expect(find.bySemanticsLabel('Mute all'), findsOneWidget); // two still sound
    await t.tap(find.bySemanticsLabel('Mute all'));
    await settle(t);
    expect(saved().clips.every((c) => c.muted), isTrue);
    await t.tap(find.byTooltip('Undo')); // one step
    await settle(t);
    expect([for (final c in saved().clips) c.muted], [false, false, true]);
    await tool(t, 'Unmute');
    expect(saved().clips.any((c) => c.muted), isFalse);
    final ai = t.getRect(find.bySemanticsLabel('AI Agent'));
    expect((ai.left < 40, ai.width >= 48), (true, true));
    await t.tap(find.bySemanticsLabel('AI Agent'));
    await settle(t);
    expect(find.text('Polish the whole video'), findsOneWidget);
    await t.tap(find.bySemanticsLabel('Done'));
    await settle(t);
    await t.tap(find.bySemanticsLabel('Full screen'));
    await settle(t);
    expect(find.text('Export'), findsNothing);
    await t.tap(find.bySemanticsLabel('Leave full screen'));
    await settle(t);
    expect(find.text('Export'), findsOneWidget);
    await close(t);
  });

  testWidgets('overlay on the screen: resize, turn, crop, blend and keyframes', (t) async {
    await start(t);
    await t.timedDragFrom(const Offset(80, 760), const Offset(300, 0), const Duration(seconds: 2));
    await settle(t);
    gallery = ['content://o.mp4'];
    await tool(t, 'Overlay');
    await choose(t);
    Clip o() => saved().layers[1].clips.single;
    expect(o().endUs, lessThanOrEqualTo(saved().clips.last.endUs));
    expect(saved().durationUs, saved().clips.last.endUs);
    final screen = t.getRect(find.byType(Texture));
    final knob = find.bySemanticsLabel('Resize and rotate');
    // Twice as far from the middle, in the same direction: twice the size.
    var from = t.getCenter(knob);
    await t.timedDragFrom(from, (from - screen.center) * .5, const Duration(milliseconds: 600));
    await settle(t);
    expect(o().prop('scale'), inInclusiveRange(.6, .76));
    expect(o().prop('rotation').abs(), lessThan(3));
    from = t.getCenter(knob);
    final v = from - screen.center;
    await t.timedDragFrom(from, Offset(-v.dy, v.dx) - v, const Duration(milliseconds: 600)); // a quarter turn
    await settle(t);
    expect(o().prop('rotation'), closeTo(90, 12));
    await t.tap(find.byTooltip('Undo'));
    await settle(t);

    // Cropping keeps the rest of the picture in its place and size.
    await tool(t, 'Crop');
    final before = o();
    final view = t.getRect(find.byType(Texture));
    final height = before.prop('scale') * view.height, bottom = view.center.dy + height / 2;
    await t.timedDragFrom(t.getCenter(find.bySemanticsLabel('Crop top edge')), Offset(0, height * .4), const Duration(milliseconds: 600));
    await settle(t);
    final cut = ((o().look['crop'] as List)[1] as num).toDouble();
    expect(cut, inInclusiveRange(.2, .42));
    final k = o().prop('scale'), a = o().shownAspect, canvas = saved().aspect;
    final h = (a >= canvas ? canvas / a : 1) * k * view.height;
    expect(h, closeTo(height * (1 - cut), 1));
    expect(view.center.dy + o().prop('y') * view.height + h / 2, closeTo(bottom, 1));
    await t.tap(find.bySemanticsLabel('Done'));
    await settle(t);

    await tool(t, 'Blend');
    await t.tap(find.text('Screen'));
    await settle(t);
    expect(o().json['blendMode'], 'screen');
    await t.tap(find.bySemanticsLabel('Done'));
    await settle(t);

    await t.tap(find.bySemanticsLabel('Add keyframe'));
    await settle(t);
    expect(o().keyframeTimes, hasLength(1));
    ScaffoldMessenger.of(t.element(find.byType(Texture))).clearSnackBars();
    await settle(t);
    await t.timedDragFrom(const Offset(380, 760), const Offset(-80, 0), const Duration(seconds: 1));
    await settle(t);
    await t.timedDragFrom(t.getRect(find.byType(Texture)).center, const Offset(50, 0), const Duration(milliseconds: 500));
    await settle(t);
    expect(o().keyframeTimes, hasLength(2)); // moving the picture made the second one
    expect(o().valueAt('x', o().keyframeTimes.last), greaterThan(o().valueAt('x', o().keyframeTimes.first) + .02));
    for (final p in const ['x', 'y', 'scale', 'rotation', 'opacity']) {
      expect(o().keyframes(p), hasLength(2));
    }
    await t.tap(find.bySemanticsLabel('Remove keyframe'));
    await settle(t);
    expect(o().keyframeTimes, hasLength(1));
    await close(t);
  });

  testWidgets('copy, paste, duplicate and several clips at once', (t) async {
    await start(t);
    await t.timedDragFrom(const Offset(90, 760), const Offset(280, 0), const Duration(seconds: 2));
    await settle(t);
    final menu = find.byKey(const ValueKey('clip menu'));
    Finder item(String n) => find.descendant(of: menu, matching: find.text(n));
    expect(menu, findsNothing);
    // Held without moving shows the menu, just like a tap.
    await t.longPress(find.bySemanticsLabel(RegExp('^Clip 1')));
    await settle(t);
    expect(item('Paste'), findsOneWidget);
    // The menu, the AI button and Mute all cover no clip.
    final clips = [for (final e in find.bySemanticsLabel(RegExp('^(Clip|Layer) ')).evaluate()) t.getRect(find.byWidget(e.widget))];
    for (final n in ['AI Agent', 'Mute all']) {
      final r = t.getRect(find.bySemanticsLabel(n));
      expect(r.right, lessThanOrEqualTo(64));
      expect(r.bottom, lessThanOrEqualTo(t.getRect(find.byKey(const ValueKey('toolbar'))).top));
    }
    expect(clips.every((r) => r.top >= t.getRect(menu).bottom), isTrue);
    await t.tap(item('Copy'));
    await settle(t);
    final before = saved();
    await t.tap(item('Paste'));
    await settle(t);
    var p = saved();
    // Pasted in the middle of a clip: that one is cut there, nothing is lost.
    expect(p.durationUs, before.durationUs + before.clips.first.durationUs);
    expect(p.clips.length, before.clips.length + 2);
    await t.tap(find.byTooltip('Undo')); // one step
    await settle(t);
    expect(saved().clips.length, before.clips.length);

    await tool(t, 'Stickers');
    await t.tap(find.text('😂'));
    await settle(t);
    await tool(t, 'Audio');
    await t.tap(find.text('Sunny walk'));
    await settle(t);
    await t.tap(item('Select more'));
    await settle(t);
    await t.tap(find.bySemanticsLabel(RegExp('^Layer 1 clip 1')));
    await settle(t);
    expect(find.text('2 chosen'), findsOneWidget);
    await tool2(t, 'Copy');
    await tool2(t, 'Paste');
    p = saved();
    final emoji = [for (final c in p.all) if (c.isSticker) c.startUs]..sort(), music = [for (final c in p.all) if (c.isAudio) c.startUs]..sort();
    expect((emoji.length, music.length), (2, 2));
    expect(emoji.last - music.last, emoji.first - music.first); // the same distance
    await tool2(t, 'Delete');
    expect(saved().all.where((c) => c.isSticker || c.isAudio), hasLength(2));
    await close(t);
  });

  testWidgets('typing: the video stays large and nothing lies over it', (t) async {
    gallery = ['content://a.mp4'];
    await start(t);
    t.view.physicalSize = const Size(720, 1600); // the first tester's phone
    t.view.devicePixelRatio = 2;
    await settle(t);
    await tool(t, 'Text');
    await t.tap(find.text('Add text'));
    t.view.viewInsets = const FakeViewPadding(bottom: 650);
    await settle(t);
    final screen = t.getRect(find.byType(Texture)), panel = t.getRect(find.byType(TextPanel));
    expect(screen.height, greaterThan(280)); // of the 475 above the keyboard
    expect(screen.bottom, lessThanOrEqualTo(panel.top));
    expect(panel.bottom, lessThanOrEqualTo(475));
    expect(find.bySemanticsLabel('Resize and rotate'), findsNothing);
    expect(find.text('Font').hitTestable(), findsOneWidget);
    await t.enterText(find.byType(TextField), 'Mare');
    await settle(t);
    await t.tap(find.text('Font'));
    t.view.resetViewInsets();
    await settle(t);
    await t.tap(find.text('Headline'));
    await settle(t);
    await t.tap(find.bySemanticsLabel('Done'));
    await settle(t);
    final c = saved().layers[1].clips.single;
    expect((c.text, c.style['font'], c.style['bold']), ('Mare', 'asset:Anton', false));
    await close(t);
  });

  testWidgets('automatic captions: create, correct, split, join, style, place', (t) async {
    gallery = ['content://a.mp4', 'content://b.mp4'];
    await start(t);
    await t.tap(find.bySemanticsLabel('Mute all')); // speech is found in muted videos too
    await settle(t);
    await tool(t, 'Captions');
    await t.tap(find.text('Create captions'));
    await settle(t);
    expect([for (final c in ((heard!['tracks'] as List).first as Map)['clips'] as List) (c as Map)['muted']], [false, false]);
    expect(saved().clips.every((c) => c.muted), isTrue); // the project itself is as it was
    List<Clip> lines() => [for (final c in saved().all) if (c.isText) c]..sort((a, b) => a.startUs.compareTo(b.startUs));
    expect([for (final c in lines()) c.text], ['Ciao a tutti,', 'oggi andiamo al mare.']);
    expect(lines().first.startUs, closeTo(400000, 20000));
    expect((lines()[1].style['wordsUs'] as List)[1], closeTo(400000, 1000));
    await settle(t);
    await t.pump(const Duration(seconds: 5));
    await t.tap(find.text('oggi andiamo al mare.'));
    await settle(t);
    await t.enterText(find.byType(TextField), 'domani andiamo al mare');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await settle(t);
    expect(lines()[1].text, 'domani andiamo al mare');
    expect((lines()[1].style['wordsUs'] as List)[1], closeTo(400000, 1000)); // same number of words: same times

    await t.tap(find.text('domani andiamo al mare'));
    await settle(t);
    t.widget<TextField>(find.byType(TextField)).controller!.selection = const TextSelection.collapsed(offset: 14);
    await t.tap(find.text('Split here'));
    await settle(t);
    expect([for (final c in lines()) c.text], ['Ciao a tutti,', 'domani andiamo', 'al mare']);
    expect(lines()[2].startUs, greaterThanOrEqualTo(lines()[1].endUs));
    await t.tap(find.text('domani andiamo'));
    await settle(t);
    await t.ensureVisible(find.text('Join with next'));
    await settle(t);
    await t.tap(find.text('Join with next'));
    await settle(t);
    expect([for (final c in lines()) c.text], ['Ciao a tutti,', 'domani andiamo al mare']);
    expect((lines()[1].style['wordsUs'] as List), hasLength(4));

    await t.tap(find.text('Style'));
    await settle(t);
    await t.tap(find.bySemanticsLabel('Word box'));
    await settle(t);
    expect([for (final c in lines()) c.style['wordMode']], ['box', 'box']);
    await t.tap(find.text('Position'));
    await settle(t);
    await t.tap(find.text('Top'));
    await settle(t);
    expect([for (final c in lines()) c.prop('y')], [-.36, -.36]);
    await t.tap(find.bySemanticsLabel('Done'));
    await settle(t);
    await close(t);
  });

  testWidgets('effects and filters: search, strength, apply to all, none', (t) async {
    gallery = ['content://a.mp4', 'content://b.jpg', 'content://c.mp4'];
    await start(t);
    await tool(t, 'Effects');
    await t.enterText(find.byType(TextField), 'tape');
    await settle(t);
    await t.tap(find.text('Tape'));
    await settle(t);
    Object? fx(Clip c) => (c.look['effect'] as Map?)?['id'];
    expect([for (final c in saved().clips) fx(c)], [null, null, 'vhs']);
    await t.tap(find.text('Apply to all'));
    await settle(t);
    expect([for (final c in saved().clips) fx(c)], ['vhs', 'vhs', 'vhs']);
    // Test letters are very wide and leave no room to drag, so the slider is told directly.
    t.widget<Slider>(find.byType(Slider)).onChangeEnd!(.4);
    await settle(t);
    expect([for (final c in saved().clips) (c.look['effect'] as Map)['mix']], [.4, .4, .4]);
    await t.tap(find.bySemanticsLabel('Done'));
    await settle(t);
    await t.tap(find.byTooltip('Undo')); // the whole panel is one step
    await settle(t);
    expect([for (final c in saved().clips) fx(c)], [null, null, null]);
    await tool(t, 'Filters');
    await t.tap(find.text('Cinema'));
    await settle(t);
    await t.tap(find.text('Apply to all'));
    await settle(t);
    expect(saved().clips.every((c) => c.json['filter'] == 'cinema'), isTrue);
    await t.tap(find.text('None'));
    await settle(t);
    expect(saved().clips.every((c) => c.json['filter'] == ''), isTrue);
    await close(t);
  });

  testWidgets('mask, keyframe and remove background panels', (t) async {
    gallery = ['content://a.mp4'];
    await start(t);
    await t.timedDragFrom(const Offset(80, 760), const Offset(200, 0), const Duration(seconds: 1));
    await settle(t);
    await tool(t, 'Mask');
    await t.tap(find.text('Circle'));
    await settle(t);
    final view = t.getRect(find.byType(Texture));
    await t.timedDragFrom(view.center, Offset(view.width * .2, 0), const Duration(milliseconds: 600)); // drag it on the video
    await settle(t);
    Clip c() => saved().clips.single;
    expect((c().look['mask'] as Map)['type'], 'circle');
    expect(c().prop('maskX'), closeTo(.2, .06));
    expect(c().prop('maskSize'), 1);
    expect(c().prop('x'), 0); // the picture itself stays
    await t.tap(find.text('Invert'));
    await settle(t);
    expect((c().look['mask'] as Map)['invert'], isTrue);
    await t.tap(find.text('Linear'));
    await settle(t);
    expect((c().look['mask'] as Map)['type'], 'line');
    await t.tap(find.bySemanticsLabel('Done'));
    await settle(t);

    await tool(t, 'Keyframe');
    await t.tap(find.text('Add keyframe'));
    await settle(t);
    expect(c().keyframeTimes, hasLength(1));
    await t.tap(find.bySemanticsLabel('Done'));
    await settle(t);
    await t.timedDragFrom(const Offset(300, 760), const Offset(-100, 0), const Duration(seconds: 1));
    await settle(t);
    await tool(t, 'Keyframe');
    await t.tap(find.text('Add keyframe'));
    await settle(t);
    await t.tap(find.bySemanticsLabel('Previous keyframe'));
    await settle(t);
    await t.tap(find.text('Bounce'));
    await settle(t);
    expect((c().keyframes('x').first as Map)['ease'], 'bounce');
    await t.tap(find.text('Delete keyframe'));
    await settle(t);
    expect(c().keyframeTimes, hasLength(1));
    await t.tap(find.bySemanticsLabel('Done'));
    await settle(t);

    await tool(t, 'Remove BG');
    await t.tap(find.text('Remove background'));
    await settle(t);
    expect(c().look['cutout'], isNotNull);
    await t.tap(find.text('Bring the background back'));
    await settle(t);
    expect(c().look['cutout'], isNull);
    await close(t);
  });

  testWidgets('the server guide tells the cost first and refuses secret keys', (t) async {
    await start(t);
    await t.tap(find.bySemanticsLabel('AI Agent'));
    await settle(t);
    await t.tap(find.text('Server'));
    await settle(t);
    expect(find.textContaining('What it costs'), findsOneWidget);
    await t.tap(find.text('Start'));
    await settle(t);
    await t.tap(find.text('Make a password'));
    await settle(t);
    for (var i = 0; i < 4; i++) {
      await t.tap(find.textContaining('Next'));
      await settle(t);
    }
    final boxes = find.byType(TextField);
    expect(t.widget<TextField>(boxes.last).controller!.text, hasLength(24));
    await t.enterText(boxes.first, 'https://x.onrender.com');
    await t.enterText(boxes.last, 'sk-abc123');
    await settle(t);
    await t.ensureVisible(find.text('Connect').last);
    await settle(t);
    await t.tap(find.text('Connect').last);
    await settle(t);
    expect(find.textContaining('secret key of an AI company'), findsOneWidget);
    expect(File('${dir.path}/settings.json').existsSync() && File('${dir.path}/settings.json').readAsStringSync().contains('sk-'), isFalse);
    await close(t);
  });
}
