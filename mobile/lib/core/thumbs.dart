import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';

import 'media.dart';

/// Makes timeline thumbnails only for the part on screen and keeps them on disk.
class ThumbCache extends ChangeNotifier {
  ThumbCache(Directory cache) : _dir = '${cache.path}/thumbs';
  final String _dir;
  final _ready = <String>{}, _asked = <String>{};
  final _queue = <String, List<int>>{};
  Timer? _timer;
  bool _closed = false;

  static int hash(String s) => s.codeUnits.fold(7, (h, c) => (h * 31 + c) & 0x3fffffffffff);
  String _path(String uri, int second) => '$_dir/${hash(uri)}_$second.jpg';

  /// The picture at this second of the source, or null while it is being made.
  File? get(String uri, int second) {
    final path = _path(uri, second);
    if (_ready.contains(path)) return File(path);
    if (_asked.add(path)) {
      if (File(path).existsSync()) {
        _ready.add(path);
        return File(path);
      }
      _queue.putIfAbsent(uri, () => []).add(second);
      _timer ??= Timer(const Duration(milliseconds: 60), _run);
    }
    return null;
  }

  /// Loudness values, 25 for every second, or null while they are being worked out.
  Uint8List? wave(String uri) {
    final w = _waves[uri];
    if (w == null && _asked.add('wave $uri')) {
      Media.peaks(uri, 25).then((p) {
        _waves[uri] = p;
        if (!_closed) notifyListeners();
      }, onError: (_) {});
    }
    return w;
  }

  final _waves = <String, Uint8List>{};

  Future<void> _run() async {
    while (_queue.isNotEmpty && !_closed) {
      final uri = _queue.keys.first;
      final all = _queue.remove(uri)!;
      for (var i = 0; i < all.length && !_closed; i += 6) {
        final part = all.skip(i).take(6).toList();
        final paths = [for (final s in part) _path(uri, s)];
        try {
          await Media.thumbnails(uri, [for (final s in part) s * 1000000], paths, 120);
          _ready.addAll(paths.where((p) => File(p).existsSync()));
          if (!_closed) notifyListeners();
        } catch (_) {
          // The strip stays plain; the clip itself is still usable.
        }
      }
    }
    _timer = null;
  }

  @override
  void dispose() {
    _closed = true;
    _timer?.cancel();
    super.dispose();
  }
}
