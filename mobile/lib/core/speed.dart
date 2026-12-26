import 'dart:convert';
import 'dart:developer';
import 'dart:io';
import 'dart:ui' show FramePhase, FrameTiming;

import 'package:flutter/widgets.dart';

/// Measures how smoothly the editor moves, split by what the finger is doing. It costs next to nothing.
class Speed {
  Speed._();
  static final _marks = <(int, String)>[(0, 'still')];
  static final _all = <String, List<(int, int, int)>>{}; // build, raster and whole time of each frame, in microseconds
  static final _edits = <String, List<int>>{};
  static final _previews = <Map<String, dynamic>>[];
  static File? _file;

  /// Says what goes on from now.
  static void doing(String what) {
    if (_marks.last.$2 == what) return;
    _marks.add((Timeline.now, what));
    if (_marks.length > 400) _marks.removeRange(0, 200);
  }

  /// How long the app stood still for one edit.
  static T edit<T>(String name, T Function() work) {
    final w = Stopwatch()..start();
    try {
      return work();
    } finally {
      (_edits[name] ??= []).add(w.elapsedMicroseconds);
    }
  }

  /// How many pictures of the video were shown while it played, and how many came too late.
  static void preview(Map<String, dynamic> played) {
    _previews.add(played);
    if (_previews.length > 6) _previews.removeAt(0);
  }

  static void start(File file) {
    _file = file;
    _all.clear();
    _edits.clear();
    _previews.clear();
    WidgetsBinding.instance.addTimingsCallback(_timed);
  }

  static void stop() {
    WidgetsBinding.instance.removeTimingsCallback(_timed);
    final f = _file, r = report();
    if (f == null || r.isEmpty) return;
    debugPrint('Cutvex speed ${jsonEncode(r)}');
    f.writeAsString(jsonEncode(r)).ignore();
  }

  static void _timed(List<FrameTiming> all) {
    for (final t in all) {
      final at = t.timestampInMicroseconds(FramePhase.buildStart);
      final what = _marks.lastWhere((m) => m.$1 <= at, orElse: () => _marks.first).$2;
      final list = _all[what] ??= [];
      list.add((t.buildDuration.inMicroseconds, t.rasterDuration.inMicroseconds, t.totalSpan.inMicroseconds));
      if (list.length > 4000) list.removeRange(0, 1000);
    }
  }

  /// For each activity: frames, share that missed 1/60 s, and typical, slow and worst times in milliseconds.
  static Map<String, dynamic> report() {
    double ms(List<int> sorted, double part) => (sorted[((sorted.length - 1) * part).round()] / 100).round() / 10;
    List<double> three(Iterable<int> v) {
      final s = v.toList()..sort();
      return [ms(s, .5), ms(s, .9), ms(s, 1)];
    }

    return {
      for (final e in _all.entries)
        if (e.value.length > 5)
          e.key: {
            'frames': e.value.length,
            'late': (e.value.where((f) => f.$1 > 16700 || f.$2 > 16700).length * 100 / e.value.length).round(),
            'frozen': e.value.where((f) => f.$1 > 100000 || f.$2 > 100000).length,
            'build': three(e.value.map((f) => f.$1)),
            'draw': three(e.value.map((f) => f.$2)),
          },
      if (_previews.isNotEmpty) 'video': _previews.toList(),
      for (final e in _edits.entries) 'edit ${e.key}': {'times': e.value.length, 'ms': three(e.value)},
    };
  }

  /// The last visit to the editor, in words. Null when nothing was measured yet.
  static String? told(File file) {
    try {
      final m = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
      const names = {'play': 'Playing', 'scroll': 'Scrolling', 'zoom': 'Zooming', 'trim': 'Trimming', 'still': 'Tapping'};
      return [
        for (final e in m.entries)
          if (e.key == 'video')
            for (final v in e.value as List)
              'Video ${(v as Map)['size']}: ${v['frames']} pictures shown, ${v['leftOut']} left out, ${(v['msEach'] as num).toStringAsFixed(1)} ms each, ${v['stalls'] ?? 0} stops, longest ${((v['longest'] ?? 0) as num).round()} ms'
          else if (e.value case {'ms': final List<dynamic> ms, 'times': final int n})
            '${e.key}: $n times, longest ${ms.last} ms'
          else if (e.value case {'frames': final int n, 'late': final int late, 'frozen': final int frozen, 'build': final List<dynamic> b, 'draw': final List<dynamic> d})
            '${names[e.key] ?? e.key}: $n frames, $late% late, $frozen frozen. Computing ${b[0]} / ${b[1]} / ${b[2]} ms, drawing ${d[0]} / ${d[1]} / ${d[2]} ms',
      ].join('\n');
    } catch (_) {
      return null;
    }
  }
}
