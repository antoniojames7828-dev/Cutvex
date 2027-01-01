import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kineo_studio/core/agent.dart';
import 'package:kineo_studio/core/app_state.dart';
import 'package:kineo_studio/core/features.dart';
import 'package:kineo_studio/core/look.dart' show CutvexLogo;
import 'package:kineo_studio/core/media.dart' show guessLanguage;
import 'package:kineo_studio/core/project.dart';
import 'package:kineo_studio/core/server.dart';
import 'package:kineo_studio/core/speed.dart';
import 'package:kineo_studio/main.dart';
import 'package:kineo_studio/screens/look_sheet.dart';
import 'package:kineo_studio/screens/sticker_sheet.dart';
import 'package:kineo_studio/screens/style_panels.dart';
import 'package:kineo_studio/screens/text_sheet.dart';

/// Runs the real screens on the real C++ engine (CUTVEX_LIB). Only Android itself is faked.
void main() {
  late Directory dir;
  late List<String> gallery;
  var noVoice = false;
  var access = 'full';
  final exports = <Map<dynamic, dynamic>>[];
  String? link; // the browser came back with this
  final opened = <String>[];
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
          if (uri.endsWith('m4a') || uri.endsWith('wav')) {
            return {'type': 'audio', 'name': uri, 'durationUs': 9000000, 'width': 0, 'height': 0, 'hasAudio': true};
          }
          return {
            'type': video ? 'video' : 'image', 'name': uri, 'durationUs': video ? 4000000 : 0,
            'width': 1080, 'height': 1920, 'hasAudio': video,
          };
      }
      if (c.method == 'captions') {
        heard = jsonDecode((((c.arguments as Map)['choices'] as List).first as Map)['json'] as String) as Map<String, dynamic>;
        return '{"language":"it","error":"","words":[["Ciao",0.4,0.7],["a",0.7,0.8],["tutti,",0.8,1.2],["oggi",2.0,2.4],["andiamo",2.4,2.9],["al",2.9,3.0],["mare.",3.0,3.5]]}';
      }
      if (c.method == 'takeLink') {
        final l = link;
        link = null;
        return l;
      }
      if (c.method == 'openLink') opened.add((c.arguments as Map)['url'] as String);
      if (c.method == 'fingerprint') return 'print-of-${((c.arguments as Map)['text'] as String).length}';
      if (c.method == 'describe') {
        final u = (c.arguments as Map)['uri'] as String;
        return {'bytes': 5, 'name': '${u.hashCode.toRadixString(16).padLeft(40, '0')}.${u.split('.').last}'};
      }
      if (c.method == 'readPart') return Uint8List.fromList([1, 2, 3, 4, 5]);
      if (c.method == 'colors') return <double>[.4, .4, .4, .2, .2];
      if (c.method == 'faces') return '[{"t":0,"b":[[0.5,0.4,0.1,0.1]]}]';
      if (c.method == 'peaks') return Uint8List(200);
      if (c.method == 'clean') return (c.arguments as Map)['path'];
      if (c.method == 'speak' && noVoice) throw PlatformException(code: 'VOICE', message: 'the voice of this phone does not answer');
      if (c.method == 'speak') return <int>[0, 3, 100000, 4, 8, 500000];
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
  tearDown(() {
    StudioServer.stand = null;
    StudioServer.standUpload = null;
    link = null;
    opened.clear();
    dir.deleteSync(recursive: true);
  });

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

  /// Nobody but the owner reads about the server, passwords, keys or models.
  void plain(WidgetTester t) {
    final words = [for (final w in t.widgetList<Text>(find.byType(Text))) w.data ?? w.textSpan?.toPlainText() ?? ''].join(' | ');
    expect(RegExp(r'server|password|\bkeys?\b|API|_TOKEN|onrender|\bmodels?\b', caseSensitive: false).firstMatch(words)?.group(0), isNull, reason: words);
  }

  /// Seven taps on the logo.
  Future<void> owner(WidgetTester t) async {
    for (var i = 0; i < 7; i++) {
      await t.tap(find.byType(CutvexLogo));
      await t.pump(const Duration(milliseconds: 20));
    }
    await settle(t);
    expect(find.text('Owner setup'), findsOneWidget);
  }

  Future<void> close(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  }

  Project saved() {
    sleep(const Duration(milliseconds: 400)); // saving happens on its own thread
    final d = Directory('${dir.path}/projects').listSync().single;
    // A busy machine can need longer: the new file lies beside the old one until it is safely on disk.
    for (var i = 0; i < 100 && File('${d.path}/draft.json.tmp').existsSync(); i++) {
      sleep(const Duration(milliseconds: 100));
    }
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

  const general = {'Edit', 'Audio', 'Text', 'Captions', 'Stickers', 'Adjust all', 'Aspect ratio', 'Draw', 'Add media', 'Templates', 'Edit texts'};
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

  testWidgets('layers, copy, reverse, freeze, delete and reorder', (t) async {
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
    if (find.bySemanticsLabel('Back to all tools').evaluate().isNotEmpty) await t.tap(find.bySemanticsLabel('Back to all tools'));
    await settle(t);
    await tool(t, 'Copy');
    expect(saved().clips, hasLength(3));
    await tool(t, 'Freeze');
    expect(saved().clips.where((c) => c.frozen), hasLength(1));

    await t.tap(find.bySemanticsLabel('Back to all tools'));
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
    await t.ensureVisible(find.text('Lower third'));
    await settle(t);
    await t.tap(find.text('Lower third'));
    await settle(t);
    await t.enterText(find.byType(TextField), 'Ada\nEngineer');
    await settle(t);
    await t.tap(find.text('Animation'));
    await settle(t);
    await t.ensureVisible(find.text('Pop').first);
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
    expect(c.endUs, 9000000); // its whole length, also past the end of the video
    await tool(t, 'Volume');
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
    // Cleaning: one at a time, and the original comes back.
    String file() => (saved().all.singleWhere((x) => x.isAudio).sound['file'] as String? ?? '').split('/').last;
    expect(find.text('Clean'), findsNothing);
    await t.tap(find.text('Volume').last);
    await settle(t);
    Finder noise() => find.widgetWithText(SwitchListTile, 'Reduce noise');
    Future<void> press(Finder f) async {
      if (f.evaluate().isEmpty) await t.scrollUntilVisible(f, -60, scrollable: find.descendant(of: find.byType(TabBarView), matching: find.byType(Scrollable)).at(1));
      await t.ensureVisible(f);
      await settle(t);
      await t.tap(f);
      await settle(t);
    }

    expect(find.text('Keep only the voice'), findsNothing);
    await press(noise());
    expect(file(), startsWith('noise'));
    expect(t.widget<SwitchListTile>(noise()).value, true);
    expect(find.text('Done'), findsOneWidget);
    final first = file();
    await press(noise());
    expect((file(), t.widget<SwitchListTile>(noise()).value), ('', false)); // the old sound is back
    expect(find.text('Done'), findsNothing);
    await press(noise());
    expect(file(), first); // on again without waiting
    await press(find.text('More'));
    for (final (name, mode) in const [('Keep only the voice', 'vocals'), ('Keep only the music', 'music')]) {
      await press(find.text(name));
      expect(file(), startsWith(mode));
    }
    await press(find.text('Turn off'));
    expect(file(), '');

    // The music is longer than the pictures: the whole of it by default, or an end with the last picture.
    int length() => (jsonDecode(exports.last['json'] as String) as Map)['durationUs'] as int;
    await t.tap(find.bySemanticsLabel('Done'));
    await settle(t);
    await t.tap(find.text('Export'));
    await settle(t);
    await t.tap(find.textContaining('about'));
    await settle(t);
    expect(length(), 9000000);
    await t.tap(find.text('Cancel export'));
    await settle(t);
    await t.ensureVisible(find.text('End with the last picture'));
    await t.tap(find.text('End with the last picture'));
    await settle(t);
    await t.ensureVisible(find.textContaining('about'));
    await t.tap(find.textContaining('about'));
    await settle(t);
    expect(length(), saved().all.where((x) => !x.isAudio).map((x) => x.endUs).reduce((a, b) => a > b ? a : b));
    expect(length(), lessThan(9000000));
    await t.tap(find.text('Cancel export'));
    await settle(t);
    await t.tap(find.byTooltip('Back to editor'));
    await settle(t);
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
    await t.tap(find.byKey(const ValueKey('style cinema')));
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

  testWidgets('the AI screen comes without an editor, shows only what works, and the theme is remembered', (t) async {
    await launch(t);
    plain(t);
    await t.tap(find.text('Make with AI'));
    await settle(t);
    expect(find.text('AI is coming soon'), findsOneWidget);
    expect(find.text('Export'), findsNothing);
    expect(find.byType(Texture), findsNothing);
    expect(find.byType(TextField), findsNothing); // nothing to type where nobody answers
    expect(find.text('Coming soon'), findsNWidgets(4)); // idea, picture, voiceover text, real AI video
    expect(find.text('AI editing is coming soon. You can use Polish the whole video now.'), findsOneWidget);
    expect(find.bySemanticsLabel('Your account'), findsNothing);
    await t.tap(find.text('Picture')); // grey: nothing happens
    await settle(t);
    expect(find.text('AI is coming soon'), findsOneWidget);
    plain(t);
    await t.tap(find.text('Edit my video'));
    await settle(t);
    await choose(t);
    await settle(t);
    expect(find.text('AI editing is coming soon. You can use Polish the whole video now.'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    plain(t);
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

  testWidgets('a phone without the owner setup never asks the server, whatever it remembers, and shows no error', (t) async {
    final asked = <String>[];
    File('${dir.path}/settings.json').writeAsStringSync('{"white":false,"server":"https://x.example","signInOpen":true,"works":["idea","picture","voice"],"signingIn":"abc"}');
    StudioServer.stand = (method, path, json) async {
      asked.add(path);
      throw const ServerException('Your server cannot be reached.');
    };
    link = 'cutvex://signin?code=abc.def';
    await launch(t);
    expect(find.text('AI video'), findsNothing);
    await start(t);
    await t.tap(find.bySemanticsLabel('AI Agent'));
    await settle(t);
    expect(find.text('Coming soon'), findsNWidgets(4));
    await t.tap(find.text('Edit my video'));
    await settle(t);
    expect(find.text('AI editing is coming soon. You can use Polish the whole video now.'), findsOneWidget);
    expect(find.text('Sign in'), findsNothing);
    expect(find.textContaining('Polish the whole video'), findsWidgets);
    expect(asked, isEmpty);
    plain(t);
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
    await t.tap(find.text('Edit my video'));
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

  testWidgets('one copy button, for one clip and several clips at once', (t) async {
    await start(t);
    await t.timedDragFrom(const Offset(90, 760), const Offset(280, 0), const Duration(seconds: 2));
    await settle(t);
    final menu = find.byKey(const ValueKey('clip menu'));
    Finder item(String n) => find.descendant(of: menu, matching: find.text(n));
    expect(menu, findsNothing);
    // Held without moving shows the menu, just like a tap.
    await t.longPress(find.bySemanticsLabel(RegExp('^Clip 1')));
    await settle(t);
    expect(item('Copy'), findsOneWidget);
    for (final gone in ['Paste', 'Duplicate', 'Volume keys']) {
      expect(find.text(gone), findsNothing);
    }
    // The menu, the AI button and Mute all cover no clip.
    final clips = [for (final e in find.bySemanticsLabel(RegExp('^(Clip|Layer) ')).evaluate()) t.getRect(find.byWidget(e.widget))];
    for (final n in ['AI Agent', 'Mute all']) {
      final r = t.getRect(find.bySemanticsLabel(n));
      expect(r.right, lessThanOrEqualTo(64));
      expect(r.bottom, lessThanOrEqualTo(t.getRect(find.byKey(const ValueKey('toolbar'))).top));
    }
    expect(clips.every((r) => r.bottom <= t.getRect(menu).top), isTrue);
    final before = saved();
    await t.tap(item('Copy'));
    await settle(t);
    var p = saved();
    // Right after the clip, and chosen.
    expect(p.durationUs, before.durationUs + before.clips.first.durationUs);
    expect(p.clips.length, before.clips.length + 1);
    expect(p.clips[1].source, p.clips[0].source);
    expect(find.text('Copied'), findsOneWidget);
    // The button for more clips stands at the right end of the video row.
    final add = t.getRect(find.bySemanticsLabel('Add clip')), row = t.getRect(find.bySemanticsLabel(RegExp('^Clip 1')));
    expect((add.top >= row.top, add.bottom <= row.bottom), (true, true));
    await t.tap(find.byTooltip('Undo')); // one step
    await settle(t);
    expect(saved().clips.length, before.clips.length);

    await tool(t, 'Stickers');
    await t.tap(find.text('😂'));
    await settle(t);
    await tool(t, 'Audio');
    await t.tap(find.text('Sunny walk'));
    await settle(t);
    await t.tap(item('Select clips'));
    await settle(t);
    await t.tap(find.bySemanticsLabel(RegExp('^Layer 1 clip 1')));
    await settle(t);
    expect(find.text('2 chosen'), findsOneWidget);
    await tool2(t, 'Copy');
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
    // A whole sentence in one caption, in the look with the red word, hanging 28 percent from the top.
    expect([for (final c in lines()) c.text], ['Ciao a tutti, oggi andiamo al mare.']);
    expect(lines().first.startUs, closeTo(400000, 20000));
    expect((lines().first.style['wordsUs'] as List)[4], closeTo(2000000, 1000));
    expect((lines().first.style['font'], lines().first.style['wordColor'], lines().first.prop('y')), ('asset:NunitoBlack', '#FF3333', -.22));
    await settle(t);
    await t.pump(const Duration(seconds: 5));
    await t.tap(find.text('Edit words'));
    await settle(t);
    await t.tap(find.text('Ciao a tutti, oggi andiamo al mare.'));
    await settle(t);
    await t.enterText(find.byType(TextField), 'Ciao a tutti, domani andiamo al mare');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await settle(t);
    expect(lines().single.text, 'Ciao a tutti, domani andiamo al mare');
    expect((lines().single.style['wordsUs'] as List)[4], closeTo(2000000, 1000)); // same number of words: same times

    await t.tap(find.text('Ciao a tutti, domani andiamo al mare'));
    await settle(t);
    t.widget<TextField>(find.byType(TextField)).controller!.selection = const TextSelection.collapsed(offset: 13);
    await t.tap(find.text('Split here'));
    await settle(t);
    expect([for (final c in lines()) c.text], ['Ciao a tutti,', 'domani andiamo al mare']);
    expect(lines()[1].startUs, greaterThanOrEqualTo(lines()[0].endUs));
    await t.tap(find.text('Ciao a tutti,'));
    await settle(t);
    await t.ensureVisible(find.text('Join with next'));
    await settle(t);
    await t.tap(find.text('Join with next'));
    await settle(t);
    expect([for (final c in lines()) c.text], ['Ciao a tutti, domani andiamo al mare']);
    expect((lines().single.style['wordsUs'] as List), hasLength(7));

    await t.tap(find.text('Style'));
    await settle(t);
    await t.tap(find.bySemanticsLabel('Word box'));
    await settle(t);
    // Short lines for a look that does not build up.
    expect(lines().length, greaterThan(1));
    expect({for (final c in lines()) c.style['wordMode']}, {'box'});
    await t.tap(find.text('Position'));
    await settle(t);
    await t.tap(find.text('Top'));
    await settle(t);
    expect({for (final c in lines()) c.prop('y')}, {-.36});

    // Dragging one on the video moves all of them.
    Future<void> drag(double dy) async {
      final r = t.getRect(find.byType(Texture)), y = lines().first.prop('y');
      final g = await t.startGesture(Offset(r.center.dx, r.top + r.height * (y + .5)));
      for (var i = 0; i < 6; i++) {
        await g.moveBy(Offset(0, dy / 6));
        await t.pump(const Duration(milliseconds: 40));
      }
      await g.up();
      await settle(t);
    }

    await t.pump(const Duration(seconds: 5));
    await drag(60);
    expect({for (final c in lines()) c.prop('y')}, hasLength(1));
    expect(lines().first.prop('y'), greaterThan(-.33));
    // With "Apply to all" off only the one under the finger moves.
    await t.tap(find.text('Apply to all'));
    await settle(t);
    await t.pump(const Duration(seconds: 5));
    await drag(60);
    expect({for (final c in lines()) c.prop('y')}, hasLength(2));
    await t.tap(find.text('Apply to all'));
    await settle(t);
    await t.pump(const Duration(seconds: 5));
    await t.tap(find.text('Top'));
    await settle(t);
    expect({for (final c in lines()) c.prop('y')}, {-.36});

    // Two fingers: all become larger and turn together.
    await t.pump(const Duration(seconds: 5));
    final spot = t.getRect(find.byType(Texture)), mid = Offset(spot.center.dx, spot.top + spot.height * .14);
    final one = await t.startGesture(mid - const Offset(30, 0), pointer: 21), two = await t.startGesture(mid + const Offset(30, 0), pointer: 22);
    for (var i = 0; i < 8; i++) {
      await one.moveBy(const Offset(-5, -4));
      await two.moveBy(const Offset(5, 4));
      await t.pump(const Duration(milliseconds: 40));
    }
    await one.up();
    await two.up();
    await settle(t);
    expect({for (final c in lines()) c.prop('scale')}, hasLength(1));
    expect({for (final c in lines()) c.prop('rotation')}, hasLength(1));
    expect(lines().first.prop('scale'), greaterThan(1.3));
    expect(lines().first.prop('rotation'), greaterThan(5));
    await t.tap(find.byTooltip('Undo'));
    await settle(t);
    expect({for (final c in lines()) (c.prop('scale'), c.prop('rotation'), c.prop('y'))}, {(1.0, 0.0, -.36)});

    // A look that stacks takes the same words in whole sentences, in the same place.
    await t.tap(find.text('Style'));
    await settle(t);
    await t.tap(find.text('Multi-line'));
    await settle(t);
    await t.tap(find.bySemanticsLabel('Stack up'));
    await settle(t);
    expect({for (final c in lines()) (c.style['wordMode'], c.style['caption'], c.prop('y'))}, {('stack', true, -.36)});
    expect([for (final c in lines()) c.text].join(' '), 'Ciao a tutti, domani andiamo al mare');
    await t.tap(find.text('Save my style'));
    await settle(t);
    expect(find.text('My style 1'), findsOneWidget);
    await t.tap(find.bySemanticsLabel('Done'));
    await settle(t);
    await close(t);
  });

  Future<void> seekStyle(WidgetTester t, String word) async {
    if (find.byType(TextField).evaluate().isEmpty) {
      await t.tap(find.bySemanticsLabel(RegExp('^Search ')));
      await settle(t);
    }
    await t.enterText(find.byType(TextField), word);
  }

  testWidgets('effects and filters: search, strength, apply to all, none', (t) async {
    gallery = ['content://a.mp4', 'content://b.jpg', 'content://c.mp4'];
    await start(t);
Object? fx(Clip c) => (c.look['effect'] as Map?)?['id'];
    List<Clip> blocks() => [for (final c in saved().all) if (c.isAdjust) c];
    // Nothing is chosen: the effect becomes a block of its own, and a second one lies on top.
    await tool(t, 'Effects');
    final cards = find.byWidgetPredicate((w) => w.key is ValueKey<String> && (w.key! as ValueKey<String>).value.startsWith('style '));
    List<Rect> seen() => [for (final e in cards.evaluate()) t.getRect(find.byWidget(e.widget))];
    final top = seen().map((r) => r.top).reduce((a, b) => a < b ? a : b);
    expect(seen().where((r) => r.top == top), hasLength(4));
    final few = seen().length;
    await t.timedDrag(find.bySemanticsLabel('Panel size'), const Offset(0, -300), const Duration(milliseconds: 500));
    await settle(t);
    expect(seen().length, greaterThan(few));
    await t.tap(find.bySemanticsLabel('Panel size'));
    await settle(t);
    await seekStyle(t, 'tape');
    await settle(t);
    await t.tap(find.byKey(const ValueKey('style vhs')));
    await settle(t);
    expect([for (final c in blocks()) (fx(c), c.durationUs)], [('vhs', 3000000)]);
    await t.tap(find.bySemanticsLabel('Clear search'));
    await settle(t);
    await seekStyle(t, 'snow globe');
    await settle(t);
    await t.tap(find.byKey(const ValueKey('style snowGlobe')));
    await settle(t);
    expect([for (final c in blocks()) fx(c)], ['snowGlobe']);
    await t.tap(find.bySemanticsLabel('Add another effect'));
    await settle(t);
    await seekStyle(t, 'lens flare');
    await settle(t);
    await t.tap(find.byKey(const ValueKey('style lensFlare')));
    await settle(t);
    expect([for (final c in blocks()) (fx(c), c.trackIndex)], [('snowGlobe', 1), ('lensFlare', 2)]);
    await t.tap(find.text('Whole video'));
    await settle(t);
    expect([for (final c in blocks()) (c.startUs, c.durationUs == saved().durationUs)].last, (0, true));
    // Test letters are very wide and leave no room to drag, so the slider is told directly.
    t.widget<Slider>(find.byType(Slider)).onChangeEnd!(.4);
    await settle(t);
    expect((blocks().last.look['effect'] as Map)['mix'], .4);
    await t.tap(find.bySemanticsLabel('Save this one'));
    await settle(t);
    expect(jsonDecode(File('${dir.path}/settings.json').readAsStringSync())['kept'], {'effects': ['lensFlare']});
    await t.tap(find.bySemanticsLabel('Done'));
    await settle(t);
    await tool(t, 'Delete all');
    await t.tap(find.text('Delete all').last);
    await settle(t);
    expect(blocks(), isEmpty);
    await t.tap(find.byTooltip('Undo'));
    await settle(t);
    expect(blocks(), hasLength(2));
    // On a chosen clip it changes that clip, or every picture.
    await tool(t, 'Edit');
    await tool(t, 'Effects');
    await seekStyle(t, 'tape');
    await settle(t);
    await t.tap(find.byKey(const ValueKey('style vhs')));
    await settle(t);
    await t.tap(find.text('Apply to all'));
    await settle(t);
    expect([for (final c in saved().clips) fx(c)], ['vhs', 'vhs', 'vhs']);
    await t.tap(find.bySemanticsLabel('Done'));
    await settle(t);
    await t.tap(find.bySemanticsLabel('Back to all tools'));
    await settle(t);
    await tool(t, 'Filters');
    await t.tap(find.byKey(const ValueKey('style cinema')));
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

  testWidgets('the hidden owner page: the guide tells the cost first and refuses secret keys', (t) async {
    await launch(t);
    await owner(t);
    await t.ensureVisible(find.text('Show the setup steps'));
    await t.tap(find.text('Show the setup steps'));
    await settle(t);
    expect(find.textContaining('What it costs'), findsOneWidget);
    await t.tap(find.text('Start'));
    await settle(t);
    await t.tap(find.text('Make a password'));
    await settle(t);
    for (var i = 0; i < 3; i++) {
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

  /// A server that is set up, without any network.
  void connected(Future<Map<String, dynamic>> Function(String path, Map<String, dynamic> body) answer, {bool paidOpen = false, bool agreed = true}) {
    File('${dir.path}/settings.json').writeAsStringSync('{"white":false,"server":"https://x.example","password":"p"${agreed ? ',"shares":true' : ''}}');
    StudioServer.pause = const Duration(milliseconds: 10);
    StudioServer.stand = (method, path, json) async => path == 'status'
        ? {
            'models': [
              for (final m in kModels)
                {
                  'id': m.id, 'kind': m.kind, 'tier': m.free ? 'free' : 'paid', 'name': m.name, 'company': m.company, 'unit': m.unit, 'usd': m.usd, 'note': m.note,
                  'still': m.still, 'character': m.character, 'locked': m.locked && !paidOpen, 'ready': m.id != 'groq', 'missing': m.id == 'groq' ? ['GROQ_API_KEY'] : const <String>[],
                }
            ],
            'cloud': true,
          }
        : await answer(path, (jsonDecode(jsonEncode(json ?? const <String, dynamic>{})) as Map).cast<String, dynamic>());
  }

  testWidgets('AI: changes at once, tells what was done, one undo, never code, honest failures', (t) async {
    final heardByAi = <Map<String, dynamic>>[];
    final answers = <Map<String, dynamic>>[
      {
        'message': 'I will reorder the clips and add a title.',
        'commands': [
          {'command': 'moveClip', 'params': {'clipId': 'c2', 'index': 0.0, 'trackIndex': null}},
          {'command': 'setSpeed', 'params': {'clipId': 'c1', 'speed': 2}},
          {'command': 'duplicateClip', 'params': {'clipId': 'c2'}},
          {'command': 'setClipProperties', 'params': {'clipId': r'$2.clipId', 'rotation': 10}},
          {'command': 'appAddText', 'params': {'text': 'Hello', 'atSec': 1, 'seconds': 2, 'look': 'headline'}},
          {'command': 'appAddMusic', 'params': {'song': 'big_energy'}},
          {'command': 'appSetExport', 'params': {'resolution': '720p', 'fps': 60}},
        ]
      },
      // A model that writes its commands down as text instead of calling the tools.
      {'message': 'Sure!\n```json\n[{"command":"appSetEffect","params":{"effect":"glitch","strength":0.8}}]\n```', 'commands': <Map<String, dynamic>>[]},
      {'message': 'Which clip do you mean?', 'commands': <Map<String, dynamic>>[]},
      // Two plans that cannot work: the second one is the corrected first one.
      {'message': 'Sure.', 'commands': [{'command': 'splitClip', 'params': {'timeSec': 900}}]},
      {'message': 'Sure.', 'commands': [{'command': 'deleteClip', 'params': {'clipId': 'nope'}}]},
      // Passes the check, but fails on the phone: everything is put back.
      {'message': 'I will do it.', 'commands': [{'command': 'setSpeed', 'params': {'clipId': 'c1', 'speed': 4}}, {'command': 'appMatchColours', 'params': <String, dynamic>{}}, {'command': 'appCutSilence', 'params': <String, dynamic>{}}]},
    ];
    connected((path, body) async {
      expect(path, 'agent');
      heardByAi.add(body);
      return answers.removeAt(0);
    });
    await start(t);
    await t.tap(find.bySemanticsLabel('AI Agent'));
    await settle(t);
    await t.tap(find.text('Edit my video'));
    await settle(t);
    Future<void> say(String s) async {
      await t.enterText(find.byType(TextField), s);
      await t.tap(find.bySemanticsLabel('Send'));
      await settle(t);
    }

    final before = saved();
    await say('Put the last clip first, faster, with music');
    await settle(t);
    expect(find.text('Changed'), findsOneWidget);
    expect(find.text('Move clip 2 to place 1'), findsOneWidget);
    expect(find.text('Add the song "Big energy"'), findsOneWidget);
    var p = saved();
    expect([for (final c in p.clips) c.id].take(2), ['c2', isNot('c1')]);
    expect(p.clips.last.speed, 2);
    expect(p.clips[1].prop('rotation'), 10); // "$2.clipId" was filled in
    expect(p.all.where((c) => c.isText).single.text, 'Hello');
    expect(p.all.where((c) => c.isAudio).single.source, contains('music_big_energy'));
    await t.ensureVisible(find.text('Undo this'));
    await settle(t);
    await t.tap(find.text('Undo this')); // one step for all of it
    await settle(t);
    expect(find.text('Undone'), findsOneWidget);
    expect(find.text('Undo this'), findsNothing);
    expect(jsonEncode(saved().json['tracks']), jsonEncode(before.json['tracks']));

    await say('add effects to the timeline');
    await settle(t);
    expect(find.textContaining('command'), findsNothing);
    expect(find.text('Sure!'), findsOneWidget);
    expect(find.textContaining('Effect "Glitch" on all clips'), findsOneWidget);
    expect(saved().clips.every((c) => (c.look['effect'] as Map)['id'] == 'glitch'), isTrue);
    await t.tap(find.byTooltip('Undo'));
    await settle(t);
    expect(find.text('Undo this'), findsNothing); // already taken back

    await say('Make it nicer');
    expect(find.text('Which clip do you mean?'), findsOneWidget);
    expect([for (final m in heardByAi.last['messages'] as List) (m as Map)['role']], ['user', 'assistant', 'user', 'assistant', 'user']);
    expect(((heardByAi.last['messages'] as List)[1] as Map)['text'], contains('The user took this back'));

    await say('Split it at fifteen minutes');
    expect(((heardByAi.last['messages'] as List).last as Map)['text'], contains('Automatic check'));
    expect(find.text('I could not make that change, so nothing was changed.'), findsOneWidget);

    await say('Do three things');
    await settle(t);
    expect(find.textContaining('That did not work, so nothing was changed'), findsOneWidget);
    expect(jsonEncode(saved().json['tracks']), jsonEncode(before.json['tracks']));
    await t.tap(find.bySemanticsLabel('Done'));
    await settle(t);
    await t.tap(find.text('Export'));
    await settle(t);
    await t.tap(find.textContaining('about'));
    await settle(t);
    expect((exports.last['width'], exports.last['fps']), (720, 60)); // chosen by the agent
    await t.tap(find.text('Cancel export'));
    await settle(t);
    await close(t);
  });

  testWidgets('AI: asks before sending, tests the connection, names the model, keeps paid ones locked', (t) async {
    final asked = <String>[];
    connected((path, body) async {
      asked.add(path);
      if (path == 'test') {
        return {
          'results': [
            {'id': 'gemini', 'kind': 'text', 'name': 'Gemini 3.8 Flash', 'company': 'Google', 'missing': <String>[], 'works': true, 'problem': '', 'ms': 1200},
            {'id': 'groq', 'kind': 'text', 'name': 'GPT-OSS 120B', 'company': 'Groq', 'missing': ['GROQ_API_KEY'], 'works': false, 'problem': '', 'ms': 0},
            {'id': 'openrouter', 'kind': 'text', 'name': 'Free', 'company': 'OpenRouter', 'missing': <String>[], 'works': false, 'problem': 'it does not accept the key', 'ms': 90},
          ]
        };
      }
      return {
        'message': 'Which clip?', 'commands': <Map<String, dynamic>>[],
        'used': {'name': 'GPT-OSS 120B', 'company': 'Groq', 'instead': 'Gemini 3.8 Flash (Google): its free limit is used up'},
      };
    }, agreed: false);
    await start(t);
    await t.tap(find.bySemanticsLabel('AI Agent'));
    await settle(t);
    await t.tap(find.text('Edit my video'));
    await settle(t);
    // Nothing is sent before the user agrees.
    await t.enterText(find.byType(TextField), 'Cut it');
    await t.tap(find.bySemanticsLabel('Send'));
    await settle(t);
    expect(find.textContaining('Your videos, photos and sounds stay on this phone'), findsOneWidget);
    await t.tap(find.text('No'));
    await settle(t);
    expect(asked, isEmpty);
    await t.tap(find.bySemanticsLabel('Send'));
    await settle(t);
    await t.tap(find.text('I agree'));
    await settle(t);
    expect(asked, ['agent']);
    expect(find.text('Which clip?'), findsOneWidget);
    expect(find.textContaining('GPT-OSS'), findsNothing); // switching to another model is not worth a word
    plain(t);
    await close(t);
    // Everything about models is on the owner's page.
    await launch(t);
    await owner(t);
    final page = find.descendant(of: find.byKey(const ValueKey('server')), matching: find.byType(Scrollable)).first;
    await t.scrollUntilVisible(find.text('Test connection'), 60, scrollable: page);
    await settle(t);
    await t.tap(find.text('Test connection'));
    await settle(t);
    expect(asked.last, 'test');
    await t.scrollUntilVisible(find.textContaining('it does not accept the key'), 60, scrollable: page);
    expect(find.textContaining('Gemini 3.8 Flash (Google): works, 1.2 s'), findsOneWidget);
    // Nothing that costs money is offered anywhere.
    await t.scrollUntilVisible(find.text('Real AI video is coming soon.'), 200, scrollable: page, maxScrolls: 80);
    await settle(t);
    expect(find.text('Paid'), findsNothing);
    expect(find.textContaining('Seedance'), findsNothing);
    expect(File('${dir.path}/settings.json').readAsStringSync(), contains('"shares":true'));
    await close(t);
  });

  test('the speed report names every stop with its cause', () {
    final f = File('${Directory.systemTemp.createTempSync().path}/speed.json')
      ..writeAsStringSync('{"stalls":[{"kind":"play","ms":2500,"posUs":210000000,"why":[["decoding the video",1900],["drawing a text or sticker",300]],"videos":["light copy, 5 frames ready"],"doing":"play","panel":"transition"},{"kind":"screen","ms":310,"why":[["drawing the screen",300]],"doing":"scroll"}]}');
    final told = Speed.told(f)!;
    expect(told, contains('Stops over 0.2 s: 2'));
    expect(told, contains('at 3:30 video stopped while playing, 2500 ms, panel transition, video from light copy, 5 frames ready (decoding the video 1900 ms, drawing a text or sticker 300 ms)'));
    expect(told, contains('app stood still, 310 ms, while: Scrolling'));
  });

  test('answers of the AI are shown without code', () {
    for (final said in [
      '[{"command":"appSetEffect","params":{"effect":"glitch"}}]',
      'Here you go: {"commands": [{"name": "appSetEffect", "arguments": "{\\"effect\\": \\"glitch\\"}"}]}',
      '```json\n{"tool_calls":[{"function":{"name":"appSetEffect","arguments":{"effect":"glitch"}}}]}\n```',
    ]) {
      final r = plainly(said);
      expect(r.steps.single, {'command': 'appSetEffect', 'params': {'effect': 'glitch'}}, reason: said);
      expect(r.text, isNot(contains('{')));
      expect(r.text, isNot(contains('appSetEffect')));
    }
    expect(plainly('I will do it [{"command":"appSetEf').text, 'I will do it');
    expect(plainly('Clip 2 [the last one] is now first.').text, 'Clip 2 [the last one] is now first.');
  });

  testWidgets('Typing to the agent after typing on the AI screen', (t) async {
    connected((path, body) async => {'message': 'Which clip?', 'commands': <Map<String, dynamic>>[]});
    await start(t);
    await t.tap(find.bySemanticsLabel('AI Agent'));
    await settle(t);
    await t.tap(find.byType(TextField));
    await t.pump();
    t.view.viewInsets = const FakeViewPadding(bottom: 800);
    await settle(t);
    t.view.viewInsets = FakeViewPadding.zero;
    await settle(t);
    await t.ensureVisible(find.text('Edit my video'));
    await t.tap(find.text('Edit my video'));
    await settle(t);
    final field = find.byType(TextField);
    expect(field, findsOneWidget);
    expect(t.getSemantics(field).rect.height, lessThan(90)); // or screen readers and tests tap beside it
    await t.tap(field); // a real tap, and the panel moves up with the keyboard
    await t.pump();
    t.view.viewInsets = const FakeViewPadding(bottom: 800);
    addTearDown(t.view.resetViewInsets);
    await settle(t);
    final box = t.state<EditableTextState>(find.byType(EditableText));
    expect(box.widget.focusNode.hasFocus, isTrue);
    t.testTextInput.enterText('Put the last clip first');
    await settle(t);
    expect(box.textEditingValue.text, 'Put the last clip first');
    await t.tap(find.bySemanticsLabel('Send'));
    await settle(t);
    expect(find.text('Put the last clip first'), findsOneWidget);
    expect(find.text('Which clip?'), findsOneWidget);
    await t.tap(field);
    await t.pump();
    expect(box.widget.focusNode.hasFocus, isTrue);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('voiceover text: chooses a video when none is open and adds the voice from its start', (t) async {
    connected((path, body) async => {'text': 'Oggi vi do tre consigli per una notte più serena. Il primo è di spegnere il telefono.'});
    await launch(t);
    await t.tap(find.text('Make with AI'));
    await settle(t);
    await t.enterText(find.byType(TextField), 'tre consigli per dormire');
    await t.ensureVisible(find.text('Voiceover text'));
    await t.tap(find.text('Voiceover text'));
    await settle(t);
    await t.tap(find.text('Write my text'));
    await settle(t);
    expect(find.text('Copy the text'), findsOneWidget);
    expect(find.text('Italiano'), findsOneWidget); // heard by itself
    noVoice = true;
    await t.ensureVisible(find.text('Add to my video'));
    await t.tap(find.text('Add to my video'));
    await settle(t);
    expect(find.textContaining('Text-to-speech'), findsOneWidget); // told before a video is chosen for nothing
    noVoice = false;
    await t.ensureVisible(find.text('Add to my video'));
    await t.tap(find.text('Add to my video'));
    await settle(t);
    expect(find.text('Choose the video for the voice'), findsOneWidget);
    await t.tap(find.bySemanticsLabel('Close gallery'));
    await settle(t);
    expect(find.text('Copy the text'), findsOneWidget); // nothing is lost
    await t.ensureVisible(find.text('Add to my video'));
    await t.tap(find.text('Add to my video'));
    await settle(t);
    await choose(t);
    await settle(t);
    expect(find.text('Export'), findsOneWidget);
    expect(find.textContaining('The voice is added'), findsOneWidget);
    final k = saved().all.where((c) => c.isAudio).single;
    expect((k.startUs, k.source.contains('speech')), (0, true));
    // With a video open it goes straight in.
    await t.pump(const Duration(seconds: 5));
    await t.tap(find.bySemanticsLabel('AI Agent'));
    await settle(t);
    await t.enterText(find.byType(TextField), 'tre consigli per dormire');
    await t.ensureVisible(find.text('Voiceover text'));
    await t.tap(find.text('Voiceover text'));
    await settle(t);
    await t.tap(find.text('Write my text'));
    await settle(t);
    await t.ensureVisible(find.text('Add to my video'));
    await t.tap(find.text('Add to my video'));
    await settle(t);
    expect(find.text('Export'), findsOneWidget);
    expect(saved().all.where((c) => c.isAudio), hasLength(2));
    await close(t);
  });

  test('the language of a text is found', () {
    for (final (code, text) in const [
      ('en', 'Three things can change your night.'), ('it', 'Tre cose che ti aiutano a dormire'), ('de', 'Drei Dinge, die dir helfen und nicht viel kosten'),
      ('es', 'Tres cosas que te ayudan en la noche'), ('fr', 'Trois choses pour vous aider dans la nuit'), ('ru', 'Три совета'), ('ja', '三つのこと'), ('en', ''),
    ]) {
      expect(guessLanguage(text), code, reason: text);
    }
  });

  testWidgets('video from an idea: scenes, cost first, one failed clip, editable timeline', (t) async {
    var starts = 0, storyboards = 0;
    connected((path, body) async {
      if (path == 'storyboard') {
        storyboards++;
        expect((body['seconds'], body['ratio']), (15, '9:16'));
        return {
          'title': 'Leo dances', 'character': 'a boy of eight in a red shirt', 'style': 'warm light', 'music': 'big_energy', 'language': 'en',
          'scenes': [
            {'seconds': 8, 'title': 'Morning', 'picture': 'The main character wakes up', 'voice': 'Leo wakes'},
            {'seconds': 7, 'title': 'Stage', 'picture': 'An empty stage', 'voice': 'Big night'},
          ]
        };
      }
      if (path == 'image') return {'url': 'https://x/boy.jpg'};
      if (path == 'video') {
        starts++;
        expect(body['character'], (body['prompt'] as String).contains('main character') ? 'https://x/boy.jpg' : isNull);
        if (starts == 2) throw const ServerException('The AI service did not answer: it refused this description.');
        return {'id': 't1234567$starts'};
      }
      return {'ready': true, 'url': 'https://x/$path.mp4'};
    }, paidOpen: true);
    final settings = File('${dir.path}/settings.json');
    settings.writeAsStringSync(settings.readAsStringSync().replaceFirst('{', '{"models":{"video":"fal-h3-character"},'));
    await launch(t);
    await t.tap(find.text('AI video'));
    await settle(t);
    await t.enterText(find.byType(TextField).first, 'a boy who loves to dance');
    await t.tap(find.text('15 s'));
    await settle(t);
    expect(find.text('Export'), findsNothing);
    await t.ensureVisible(find.text('Show me the scenes'));
    await t.tap(find.text('Show me the scenes'));
    await settle(t);
    expect((storyboards, starts), (1, 0));
    final list = find.descendant(of: find.byKey(const ValueKey('idea')), matching: find.byType(Scrollable)).first;
    await t.scrollUntilVisible(find.textContaining('Yes, make it for'), 80, scrollable: list);
    // 8 s with the character, 7 s without, and one picture.
    expect(find.text(r'Yes, make it for $0.92'), findsOneWidget);
    expect(starts, 0); // still nothing made
    await settle(t);
    await t.tap(find.textContaining('Yes, make it for'));
    await settle(t);
    await t.scrollUntilVisible(find.text('Try again'), 80, scrollable: list);
    expect(find.textContaining('refused this description'), findsOneWidget);
    await settle(t);
    await t.tap(find.text('Try again'));
    await settle(t);
    expect(starts, 3); // the good clip was not made twice
    await t.scrollUntilVisible(find.text('Open my video'), 80, scrollable: list);
    await settle(t);
    await t.tap(find.text('Open my video'));
    await settle(t);
    await settle(t);
    final p = saved();
    expect(p.clips, hasLength(2));
    expect(p.clips.first.transition, 'dissolve');
    expect(p.clips.first.prop('volume'), .3);
    expect(p.all.where((c) => c.isText && c.style['caption'] == true).map((c) => c.text).join(' '), 'Leo wake Big nigh');
    expect(p.all.where((c) => c.isAudio && c.source.contains('voice_')), hasLength(2));
    expect(p.all.where((c) => c.isAudio && c.source.contains('music_big_energy')), hasLength(1));
    // A phone without a voice: everything else is still placed, and the app says what is missing.
    noVoice = true;
    addTearDown(() => noVoice = false);
    expect(find.text('Export'), findsOneWidget); // the editor, with the video
    await t.tap(find.bySemanticsLabel('AI Agent'));
    await settle(t);
    await t.tap(find.text('Video from an idea'));
    await settle(t);
    await t.scrollUntilVisible(find.text('Add it to my video again'), 80, scrollable: list);
    await settle(t);
    await t.tap(find.text('Add it to my video again'));
    await settle(t);
    await settle(t);
    final q = saved();
    expect(q.clips, hasLength(4));
    expect(q.clips.last.prop('volume'), 1);
    expect(q.all.where((c) => c.isAudio && c.source.contains('voice_')), hasLength(2));
    expect(q.all.where((c) => c.isText && c.style['caption'] == true).length, greaterThan(1));
    await t.scrollUntilVisible(find.textContaining('There is no voice over'), 80, scrollable: list);
    await close(t);
  });

  testWidgets('templates: choose, fill, edit the texts, change to another one', (t) async {
    gallery = ['content://a.mp4', 'content://b.jpg'];
    await launch(t);
    await t.tap(find.text('Templates'));
    await settle(t);
    expect(find.bySemanticsLabel('Birthday'), findsOneWidget);
    expect(find.bySemanticsLabel('Wedding'), findsOneWidget);
    await t.tap(find.bySemanticsLabel('Birthday'));
    await settle(t);
    await t.tap(find.text('Choose photos and videos'));
    await settle(t);
    await choose(t);
    await settle(t);
    var p = saved();
    expect(p.name, 'Birthday');
    expect(p.clips.length, greaterThanOrEqualTo(5));
    expect({for (final c in p.clips) c.source}, {'content://a.mp4', 'content://b.jpg'});
    expect(find.text('Edit texts'), findsOneWidget);
    await t.enterText(find.widgetWithText(TextField, 'Name'), 'Sofia');
    await settle(t);
    expect(saved().all.any((c) => c.text == 'Sofia'), isTrue);
    await t.tap(find.bySemanticsLabel('Done'));
    await settle(t);
    final birthday = saved();
    await tool(t, 'Templates');
    await t.scrollUntilVisible(find.bySemanticsLabel('News Style'), 200, scrollable: find.byType(Scrollable).last);
    await settle(t);
    await t.tap(find.bySemanticsLabel('News Style'));
    await settle(t);
    await t.tap(find.text('Use it for this video'));
    await settle(t);
    await settle(t);
    p = saved();
    expect((p.name, p.ratio), ('News Style', '16:9'));
    expect(p.all.any((c) => c.text == 'Sofia'), isFalse);
    expect(p.all.where((c) => c.isAudio), hasLength(1));
    await t.tap(find.bySemanticsLabel('Done'));
    await settle(t);
    await t.tap(find.byTooltip('Undo')); // one step
    await settle(t);
    expect(jsonEncode(saved().json['tracks']), jsonEncode(birthday.json['tracks']));
    await close(t);
  });

  testWidgets('B-roll: finds clips for what is said, adds only the chosen ones, under the captions, one undo', (t) async {
    final asked = <Map<String, dynamic>>[];
    Map<String, dynamic> film(int n) => {'id': 'pixabay-$n', 'url': 'https://x/$n.mp4', 'width': 720, 'height': 1280, 'bytes': 9, 'seconds': 9, 'thumb': '', 'by': 'Mia', 'page': 'https://p/$n', 'from': 'Pixabay'};
    connected((path, body) async {
      asked.add(body);
      return {
        'moments': [
          {'start': 1.0, 'seconds': 2.0, 'search': 'sea waves', 'clips': [film(1), film(2)]},
          {'start': 4.0, 'seconds': 2.0, 'search': 'old city', 'clips': [film(3)]},
        ]
      };
    });
    final stand = StudioServer.stand!;
    StudioServer.stand = (m, p, j) async => {...await stand(m, p, j), if (p == 'status') 'footage': true};
    await start(t);
    await tool(t, 'Captions');
    await t.tap(find.text('Create captions'));
    await settle(t);
    await t.tap(find.bySemanticsLabel('Done').first);
    await settle(t);
    final before = saved();
    await t.tap(find.bySemanticsLabel('AI Agent'));
    await settle(t);
    await t.tap(find.text('Edit my video'));
    await settle(t);
    await t.dragUntilVisible(find.text('Add free clips that fit what I say'), find.text('Make it faster and add music'), const Offset(0, -60));
    await settle(t);
    await t.tap(find.text('Add free clips that fit what I say'));
    await settle(t);
    await t.tap(find.text('Find clips'));
    await settle(t);
    expect(((asked.single['lines'] as List).first as Map)['text'], contains('Ciao'));
    expect(find.textContaining('sea waves'), findsOneWidget);
    expect(jsonEncode(saved().json['tracks']), jsonEncode(before.json['tracks'])); // nothing yet
    await t.tap(find.bySemanticsLabel('Another clip'));
    await t.tap(find.byType(Checkbox).last);
    await settle(t);
    await t.runAsync(() async {
      await t.tap(find.text('Add 1 clip'));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await settle(t);
    final p = saved(), k = p.layers[1].clips.single;
    expect((p.layers[1].kind, k.source.split('/').last, k.muted, k.startUs, k.durationUs), ('overlay', 'broll_pixabay-2.mp4', true, 1000000, 2000000));
    expect(p.layers.skip(2).any((l) => l.kind == 'text'), isTrue); // the captions stay on top
    await t.dragUntilVisible(find.textContaining('Mia on Pixabay'), find.byKey(const ValueKey('films')), const Offset(0, -60));
    await t.tap(find.byTooltip('Undo'));
    await settle(t);
    expect(jsonEncode(saved().json['tracks']), jsonEncode(before.json['tracks']));
    await close(t);
  });

  testWidgets('cloud backup: sends every file, restores as a new project, never overwrites', (t) async {
    final there = <String, dynamic>{}, sent = <String>[];
    connected((path, body) async => const {});
    final stand = StudioServer.stand!;
    StudioServer.standUpload = (url, data) async => sent.add('$url ${data.length}');
    StudioServer.stand = (m, p, j) async {
      if (p == 'status') return stand(m, p, j);
      final id = p.split('/').elementAtOrNull(1), b = (jsonDecode(jsonEncode(j ?? const <String, dynamic>{})) as Map).cast<String, dynamic>();
      if (p == 'cloud') {
        return {'ready': true, 'missing': const <String>[], 'bytes': 10, 'room': 1000, 'projects': [for (final e in there.entries) {'id': e.key, 'title': (e.value as Map)['title'], 'edited': (e.value as Map)['edited'], 'bytes': 10}]};
      }
      if (p.endsWith('/start')) return {'send': [for (final f in b['files'] as List) {'name': (f as Map)['name'], 'url': 'https://put/${f['name']}'}]};
      if (p.endsWith('/finish')) there[id!] = b;
      if (m == 'GET') return {'draft': (there[id] as Map)['draft'], 'files': [for (final f in (there[id] as Map)['files'] as List) {'name': (f as Map)['name'], 'url': 'https://get/x'}]};
      if (m == 'DELETE') there.remove(id);
      return const {};
    };
    await start(t);
    final first = saved();
    await t.tap(find.byTooltip('Close project'));
    await settle(t);
    await t.tap(find.text('Projects'));
    await settle(t);
    await t.tap(find.text('Cloud backup'));
    await settle(t);
    expect(find.text('Not in the cloud'), findsOneWidget);
    Future<void> slowly(Finder f) async {
      await t.runAsync(() async {
        await t.tap(f);
        await Future<void>.delayed(const Duration(milliseconds: 300));
      });
      await settle(t);
    }

    await t.tap(find.text('Back up'));
    await settle(t);
    expect(sent, isEmpty); // asks first
    await slowly(find.text('Send it'));
    expect(sent.length, greaterThanOrEqualTo(2));
    expect(sent.first, endsWith(' 5'));
    expect(jsonEncode(there.values.single), isNot(contains('content://')));
    expect(find.text('Saved in the cloud'), findsWidgets);
    await slowly(find.text('Restore'));
    final all = Directory('${dir.path}/projects').listSync().whereType<Directory>().toList()..sort((a, b) => a.path.compareTo(b.path));
    expect(all, hasLength(2));
    final back = Project.fromJson(jsonDecode(File('${all.last.path}/draft.json').readAsStringSync()) as Map<String, dynamic>);
    expect([for (final c in back.clips) (c.startUs, c.durationUs)], [for (final c in first.clips) (c.startUs, c.durationUs)]);
    expect(back.clips.every((c) => c.source.startsWith('file://${all.last.path}/') && File(Uri.parse(c.source).toFilePath()).existsSync()), isTrue);
    await t.pump(const Duration(seconds: 4));
    await t.tap(find.bySemanticsLabel('Delete backup'));
    await settle(t);
    await t.tap(find.text('Delete'));
    await settle(t);
    expect(there, isEmpty);
    await close(t);
  });

  testWidgets('signing in, once it is switched on, happens in the browser; only the phone that began can finish it', (t) async {
    AppState.signIn = true;
    addTearDown(() => AppState.signIn = false);
    var asked = const <String, dynamic>{};
    connected((path, body) async {
      if (path == 'signin') return {'google': true};
      if (path == 'signin/token') {
        asked = body;
        return {'session': 's.xyz', 'email': 'ann@example.com'};
      }
      return const {};
    });
    link = 'cutvex://signin?code=stranger'; // nobody was signing in: ignored
    await start(t);
    Map<String, dynamic> settings() => jsonDecode(File('${dir.path}/settings.json').readAsStringSync()) as Map<String, dynamic>;
    expect(settings()['password'], 'p');
    await t.tap(find.bySemanticsLabel('AI Agent'));
    await settle(t);
    await t.tap(find.bySemanticsLabel('Your account'));
    await settle(t);
    await t.tap(find.text('Sign out'));
    await settle(t);
    await t.tap(find.bySemanticsLabel('Back to all AI tools'));
    await settle(t);
    await t.enterText(find.byType(TextField), 'a red boat');
    await t.ensureVisible(find.text('Picture'));
    await t.tap(find.text('Picture'));
    await settle(t);
    expect(find.text('Sign in once to use this'), findsOneWidget);
    await t.tap(find.text('Sign in with Google'));
    await settle(t);
    expect(opened.single, startsWith('https://x.example/v1/signin/start?challenge=print-of-'));
    link = 'cutvex://signin?code=abc.def';
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await settle(t);
    expect(asked['code'], 'abc.def');
    expect((asked['verifier'] as String).length, greaterThanOrEqualTo(43));
    expect((settings()['password'], settings()['account'], settings()['signingIn']), ('s.xyz', 'ann@example.com', null));
    expect(find.text('Make my picture'), findsOneWidget); // on to what was wanted, with the words
    expect(find.text('a red boat'), findsOneWidget);
    plain(t);
    await t.pump(const Duration(seconds: 4));
    await t.tap(find.bySemanticsLabel('Your account'));
    await settle(t);
    expect(find.text('Signed in as ann@example.com'), findsWidgets);
    await t.tap(find.text('Sign out'));
    await settle(t);
    expect(settings().containsKey('password'), isFalse);
    await close(t);
  });

  testWidgets('the list of all tools is complete and nothing is locked', (t) async {
    expect(kFeatures, hasLength(100));
    expect([for (final f in kFeatures) f.id], [for (var i = 1; i <= 100; i++) i]);
    expect(kFeatures.any((f) => f.isLocked), isFalse);
    await launch(t);
    await t.tap(find.text('All 100 tools'));
    await settle(t);
    expect(find.text('Ready'), findsWidgets);
    await t.tap(find.text('Speed report'));
    await settle(t);
    expect(find.text('Speed on this phone'), findsOneWidget);
    await t.tap(find.text('Close'));
    await settle(t);
    await close(t);
  });
}
