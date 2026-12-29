import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import 'media.dart';

/// Makes timeline thumbnails only for the part on screen and keeps them on disk.
/// Every picture tells its own listener when it is there, so one new thumbnail never redraws the whole timeline.
class ThumbCache {
  ThumbCache(Directory cache) : _dir = '${cache.path}/thumbs' {
    unawaited(_look());
  }
  static const height = 168;

  final String _dir;

  /// How many pictures stay in memory; fewer in light mode.
  int keep = 160;
  final _ready = <String>{}, _asked = <String>{};
  final _spots = <String, _Spot>{};
  final _near = <String, List<int>>{}; // seconds that are ready, for each file
  final _filled = <String>{};
  final _first = <String>{};           // files whose quick first picture was asked for
  final _queue = <(String, int)>[];    // the newest wish is last and is served first
  bool _running = false, _closed = false;

  /// While true nothing new is read: the phone needs its video decoders for the picture itself.
  bool get resting => _resting;
  bool _resting = false;
  set resting(bool v) {
    _resting = v;
    if (!v) _start();
  }

  static int hash(String s) => s.codeUnits.fold(7, (h, c) => (h * 31 + c) & 0x3fffffffffff);
  String _path(String uri, int second) => '$_dir/${hash(uri)}_$second.v2.jpg';

  /// Finds what an earlier visit left on disk, all at once instead of file by file.
  Future<void> _look() async {
    try {
      final d = Directory(_dir);
      if (await d.exists()) {
        await for (final f in d.list()) {
          if (f.path.endsWith('.v2.jpg')) _ready.add(f.path);
        }
      }
    } on FileSystemException {
      // They are simply made again.
    }
    _looked = true;
    if (_closed) return;
    for (final s in _spots.values.toList()) {
      if (_ready.contains(_path(s.uri, s.second))) _there(s.uri, s.second);
    }
    _start();
  }

  bool _looked = false;

  /// The picture at this second of the source. Until it is made, the nearest one that there is stands in.
  ValueNotifier<File?> at(String uri, int second, {bool ask = true}) {
    final path = _path(uri, second);
    final s = _spots.putIfAbsent(path, () => _Spot(uri, second));
    if (_ready.contains(path)) {
      if (s.quiet && s.value?.path != path) {
        _note(uri, second);
        s.value = File(path);
      }
      return s;
    }
    if (s.quiet) s.value ??= _nearest(uri, second);
    if (ask && _asked.add(path)) {
      if (_first.add(uri)) unawaited(_quick(uri));
      _queue.add((uri, second));
      if (_queue.length > 90) {
        // Scrolled past long ago: forget it, it is asked for again when it comes back.
        for (final (u, n) in _queue.take(30)) {
          _asked.remove(_path(u, n));
        }
        _queue.removeRange(0, 30);
      }
      _start();
    }
    return s;
  }

  /// Counts up when a picture for the timeline is there. Several that arrive together are told once.
  final news = ValueNotifier<int>(0);
  Timer? _telling;
  void _tell() => _telling ??= Timer(const Duration(milliseconds: 40), () {
        _telling = null;
        if (!_closed) news.value++;
      });

  // Pictures ready to be drawn; those not used for the longest time go first.
  final _drawn = <String, ui.Image>{}, _last = <String, ui.Image>{};
  final _reading = <String>{};

  /// The picture itself, [tall] dots high, or the nearest one that is ready. Null when there is none yet.
  ui.Image? picture(String uri, int second, int tall, {bool ask = true}) {
    final f = at(uri, second, ask: ask).value;
    if (f == null) return _last[uri];
    final image = _drawn.remove(f.path);
    if (image != null) return _drawn[f.path] = image;
    if (_reading.length < 24 && _reading.add(f.path)) unawaited(_read(uri, f, tall));
    return _last[uri];
  }

  Future<void> _read(String uri, File f, int tall) async {
    try {
      final codec = await ui.instantiateImageCodec(await f.readAsBytes(), targetHeight: tall.clamp(40, height));
      final image = (await codec.getNextFrame()).image;
      codec.dispose();
      if (_closed) return image.dispose();
      _drawn[f.path] = image;
      _last[uri] = image;
      while (_drawn.length > keep) {
        final old = _drawn.remove(_drawn.keys.first)!;
        if (!_last.containsValue(old)) old.dispose();
      }
      _tell();
    } catch (_) {
      // The one that stands in stays.
    } finally {
      _reading.remove(f.path);
    }
  }

  File? _nearest(String uri, int second) {
    final all = _near[uri] ??= _known(uri);
    if (all.isEmpty) return null;
    final n = all.reduce((a, b) => (a - second).abs() <= (b - second).abs() ? a : b);
    return File(_path(uri, n));
  }

  /// Seconds of a file that an earlier visit left on disk.
  List<int> _known(String uri) {
    final start = '$_dir/${hash(uri)}_';
    return [
      for (final p in _ready)
        if (p.startsWith(start)) int.parse(p.substring(start.length, p.length - 7))
    ];
  }

  void _note(String uri, int second) {
    final all = _near[uri] ??= _known(uri);
    if (!all.contains(second)) all.add(second);
  }

  void _there(String uri, int second) {
    final path = _path(uri, second);
    _ready.add(path);
    _note(uri, second);
    _spots[path]?.value = File(path);
    _tell();
    // The first picture of a file at once fills all of its empty places.
    if (!_filled.add(uri)) return;
    for (final s in _spots.values) {
      if (s.uri == uri && s.value == null) s.value = File(path);
    }
  }

  /// Android keeps a small picture of every gallery file. It is there within a blink.
  Future<void> _quick(String uri) async {
    try {
      final b = await Media.galleryThumb(uri, height);
      if (b == null || b.isEmpty || _closed) return;
      final f = File(_path(uri, -1));
      await f.parent.create(recursive: true);
      await f.writeAsBytes(b);
      if (!_closed) _there(uri, -1);
    } catch (_) {
      // Files from elsewhere wait for their own thumbnails.
    }
  }

  /// Loudness values, 25 for every second; null while they are being worked out.
  ValueNotifier<Uint8List?> wave(String uri) => _waves.putIfAbsent(uri, () {
        final w = ValueNotifier<Uint8List?>(null);
        Media.peaks(uri, 25).then((p) {
          if (!_closed) w.value = p;
        }, onError: (_) {});
        return w;
      });

  final _waves = <String, ValueNotifier<Uint8List?>>{};

  void _start() {
    if (_running || _resting || !_looked || _closed || _queue.isEmpty) return;
    _running = true;
    Timer(const Duration(milliseconds: 60), () => unawaited(_run()));
  }

  Future<void> _run() async {
    while (_queue.isNotEmpty && !_closed && !_resting) {
      // Up to four pictures of the file that was asked for last.
      final uri = _queue.last.$1, seconds = <int>[];
      for (var i = _queue.length - 1; i >= 0 && seconds.length < 4; i--) {
        if (_queue[i].$1 == uri) seconds.add(_queue.removeAt(i).$2);
      }
      seconds.sort();
      seconds.removeWhere((s) => _ready.contains(_path(uri, s)));
      if (seconds.isEmpty) continue;
      try {
        await Media.thumbnails(uri, [for (final s in seconds) s * 1000000], [for (final s in seconds) _path(uri, s)], height);
        for (final s in seconds) {
          if (!_closed && await File(_path(uri, s)).exists()) _there(uri, s);
        }
      } catch (_) {
        // The strip keeps the picture that stands in; the clip itself is still usable.
      }
    }
    _running = false;
    _start();
  }

  void dispose() {
    _closed = true;
    _queue.clear();
    _telling?.cancel();
    for (final i in {..._drawn.values, ..._last.values}) {
      i.dispose();
    }
    _drawn.clear();
    _last.clear();
    news.dispose();
  }
}

class _Spot extends ValueNotifier<File?> {
  final String uri;
  final int second;
  _Spot(this.uri, this.second) : super(null);
  bool get quiet => !hasListeners;
}
