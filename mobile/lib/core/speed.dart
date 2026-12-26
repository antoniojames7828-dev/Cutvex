import 'dart:convert';
import 'dart:developer';
import 'dart:io';
import 'dart:ui' show FramePhase, FrameTiming;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// Measures how smoothly the editor moves, split by what the finger is doing. It costs next to nothing.
class Speed {
  Speed._();
  static final _marks = <(int, String)>[(0, 'still')];
  static final _all = <String, List<(int, int, int)>>{}; // build, raster and whole time of each frame, in microseconds
  static final _edits = <String, List<int>>{};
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

  static void start(File file) {
    _file = file;
    _all.clear();
    _edits.clear();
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
      for (final e in _edits.entries) 'edit ${e.key}': {'times': e.value.length, 'ms': three(e.value)},
    };
  }
}
