/// Something that was said by mistake, in seconds of the timeline.
class BadTake {
  final double start, end;
  final String why, text;
  const BadTake(this.start, this.end, this.why, this.text);
}

const _fillers = {'um', 'uhm', 'umm', 'uh', 'uhh', 'erm', 'er', 'hmm', 'hm', 'mmm', 'mm', 'eh', 'ehm', 'äh', 'ähm', 'öh', 'euh', 'este', 'ahm'};

/// Finds sentences that were started again, and "um" and "ehm". Of a repeated sentence the last one stays.
List<BadTake> findBadTakes(List<({String text, double start, double end})> words) {
  String plain(String s) => s.toLowerCase().replaceAll(RegExp(r"[^\p{L}\p{N}']", unicode: true), '');
  final w = [for (final x in words) if (plain(x.text).isNotEmpty) (word: plain(x.text), start: x.start, end: x.end)];
  final out = <BadTake>[];
  final real = [for (final x in w) if (!_fillers.contains(x.word)) x];
  var i = 0;
  while (i < real.length) {
    BadTake? found;
    var next = i + 1;
    // The nearest place where the same words begin again.
    for (var j = i + 1; j < real.length && real[j].start - real[i].start < 14 && j - i <= 30; j++) {
      var same = 0, wrong = 0;
      while (j + same + wrong < real.length && i + same + wrong < j) {
        if (real[i + same + wrong].word == real[j + same + wrong].word) {
          same++;
        } else if (wrong == 0 && same >= 4) {
          wrong++;
        } else {
          break;
        }
      }
      final all = i + same + wrong >= j; // spoken twice without anything in between
      // A new start follows a pause or comes at once. "We went to the sea and we went to the mountains" is no mistake.
      final stopped = real[j].start - real[j - 1].end > .3;
      if (same >= 3 && (all || stopped) || same == 2 && all && stopped) {
        found = BadTake(real[i].start, real[j].start, 'Said again', [for (var k = i; k < j; k++) real[k].word].join(' '));
        next = j;
        break;
      }
    }
    if (found != null) out.add(found);
    i = next;
  }
  for (final x in w) {
    if (_fillers.contains(x.word) && !out.any((b) => x.start >= b.start && x.end <= b.end)) out.add(BadTake(x.start, x.end, 'Filler', x.word));
  }
  return out..sort((a, b) => a.start.compareTo(b.start));
}
