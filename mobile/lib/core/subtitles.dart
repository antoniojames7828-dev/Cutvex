class Cue {
  final int startUs, endUs;
  final String text;
  const Cue(this.startUs, this.endUs, this.text);
}

final _time = RegExp(r'(?:(\d+):)?(\d{1,2}):(\d{1,2})[.,](\d{1,3})\s*-->\s*(?:(\d+):)?(\d{1,2}):(\d{1,2})[.,](\d{1,3})');

int _us(String? h, String m, String s, String ms) =>
    ((int.parse(h ?? '0') * 3600 + int.parse(m) * 60 + int.parse(s)) * 1000 + int.parse(ms.padRight(3, '0'))) * 1000;

/// Reads .srt and .vtt. Overlapping lines are shortened, because one row shows one line at a time.
List<Cue> parseSubtitles(String file) {
  final out = <Cue>[];
  final lines = file.replaceFirst('\uFEFF', '').replaceAll('\r\n', '\n').replaceAll('\r', '\n').split('\n');
  for (var i = 0; i < lines.length; i++) {
    final m = _time.firstMatch(lines[i]);
    if (m == null) continue;
    final text = <String>[];
    while (i + 1 < lines.length && lines[i + 1].trim().isNotEmpty && !_time.hasMatch(lines[i + 1])) {
      text.add(lines[++i].replaceAll(RegExp(r'<[^>]*>|\{\\[^}]*\}'), '').trim());
    }
    final clean = text.join('\n').replaceAll('&amp;', '&').replaceAll('&lt;', '<').replaceAll('&gt;', '>').trim();
    final a = _us(m[1], m[2]!, m[3]!, m[4]!), b = _us(m[5], m[6]!, m[7]!, m[8]!);
    if (clean.isNotEmpty && b > a) out.add(Cue(a, b, clean));
  }
  out.sort((a, b) => a.startUs.compareTo(b.startUs));
  return [
    for (final (i, c) in out.indexed)
      if (i + 1 == out.length || out[i + 1].startUs - c.startUs >= 100000)
        Cue(c.startUs, i + 1 < out.length && out[i + 1].startUs < c.endUs ? out[i + 1].startUs : c.endUs, c.text)
  ];
}

String writeSubtitles(List<Cue> cues, {required bool vtt}) {
  String t(int us) {
    final ms = us ~/ 1000;
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(ms ~/ 3600000)}:${two(ms ~/ 60000 % 60)}:${two(ms ~/ 1000 % 60)}${vtt ? '.' : ','}${(ms % 1000).toString().padLeft(3, '0')}';
  }

  final b = StringBuffer(vtt ? 'WEBVTT\n\n' : '');
  for (final (i, c) in cues.indexed) {
    b.write('${i + 1}\n${t(c.startUs)} --> ${t(c.endUs)}\n${c.text}\n\n');
  }
  return b.toString();
}
