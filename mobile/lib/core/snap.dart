import 'dart:math' as math;
import 'dart:typed_data';

/// Pulls a line drawn around something onto the nearest clear edge of the picture.
/// [points] is a flat list of x and y from 0 to 1; [rgba] holds [w] x [h] pixels, top row first.
List<double> snapToEdges(List<double> points, Uint8List rgba, int w, int h, {double reach = .03}) {
  if (points.length < 12) return points;
  final light = Float32List(w * h);
  for (var i = 0; i < w * h; i++) {
    light[i] = rgba[i * 4] * .3 + rgba[i * 4 + 1] * .59 + rgba[i * 4 + 2] * .11;
  }
  // Colour counts too: a red shirt before a green wall can be equally bright.
  double edge(double fx, double fy) {
    final x = fx.round().clamp(2, w - 3), y = fy.round().clamp(2, h - 3), at = y * w + x;
    double d(int a, int b) {
      var c = 0.0;
      for (var k = 0; k < 3; k++) {
        c = math.max(c, (rgba[a * 4 + k] - rgba[b * 4 + k]).abs().toDouble());
      }
      return math.max(c, (light[a] - light[b]).abs() * 1.2);
    }

    final gx = d(at + 1, at - 1) + d(at + 2, at - 2), gy = d(at + w, at - w) + d(at + 2 * w, at - 2 * w);
    return math.sqrt(gx * gx + gy * gy);
  }

  // Even steps along the closed line.
  final p = [for (var i = 0; i + 1 < points.length; i += 2) math.Point(points[i] * w, points[i + 1] * h)];
  var length = 0.0;
  for (var i = 0; i < p.length; i++) {
    length += p[i].distanceTo(p[(i + 1) % p.length]);
  }
  final n = (length / (math.min(w, h) * .014)).round().clamp(24, 400), step = length / n;
  final even = <math.Point<double>>[];
  var walked = 0.0;
  for (var i = 0; i < p.length && even.length < n; i++) {
    final a = p[i], b = p[(i + 1) % p.length], l = a.distanceTo(b);
    while (l > 0 && even.length < n && even.length * step <= walked + l) {
      final f = (even.length * step - walked) / l;
      even.add(math.Point(a.x + (b.x - a.x) * f, a.y + (b.y - a.y) * f));
    }
    walked += l;
  }
  final m = even.length, far = reach * math.min(w, h), offsets = List<double>.filled(m, 0), sure = List<double>.filled(m, 0);
  final normals = <math.Point<double>>[];
  for (var i = 0; i < m; i++) {
    final a = even[(i - 2 + m) % m], b = even[(i + 2) % m], l = math.max(1e-6, a.distanceTo(b));
    normals.add(math.Point(-(b.y - a.y) / l, (b.x - a.x) / l));
    var best = 34.0; // weaker edges are only noise
    for (var o = -far; o <= far; o += 1) {
      final e = edge(even[i].x + normals[i].x * o, even[i].y + normals[i].y * o);
      final score = e * math.exp(-o * o / (far * far * 1.1));
      if (score > best) {
        best = score;
        offsets[i] = o;
        sure[i] = e;
      }
    }
  }
  final out = <double>[];
  for (var i = 0; i < m; i++) {
    // One point that jumped to another edge follows its neighbours, and gaps are filled from both sides.
    final near = [for (var k = -4; k <= 4; k++) if (sure[(i + k + m) % m] > 0) offsets[(i + k + m) % m]]..sort();
    final typical = near.isEmpty ? 0.0 : near[near.length ~/ 2];
    final o = sure[i] > 0 && (offsets[i] - typical).abs() < far * .3 ? offsets[i] : typical;
    out
      ..add(((even[i].x + normals[i].x * o) / w).clamp(0.0, 1.0).toDouble())
      ..add(((even[i].y + normals[i].y * o) / h).clamp(0.0, 1.0).toDouble());
  }
  return out;
}
