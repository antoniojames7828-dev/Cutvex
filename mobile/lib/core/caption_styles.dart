import 'dart:math' as math;

/// Finished caption looks. Each one sets everything, so nothing of the look before stays behind.
const kCaptionPlain = <String, Object?>{
  'font': 'asset:Poppins', 'bold': false, 'italic': false, 'caps': false, 'size': .075, 'color': '#FFFFFF', 'color2': '', 'stroke': 0.0,
  'strokeColor': '#000000', 'shadow': 0.0, 'shadowColor': '#000000', 'box': '', 'radius': .2, 'spacing': 0.0, 'wordMode': 'colour', 'wordColor': '#FF2D2D',
  'align': 'center', 'fx': 'none', 'glowColor': '', 'boxMode': 'block', 'wordIn': 'none', 'wide': .92, 'in': 'none', 'loop': 'none',
  'perLine': 0, 'line': 0.0, 'anchor': '',
};

/// How new captions look: thick round letters with a solid dark red back, the spoken word red. The words come one by one and build up
/// to four lines; each has its final place from the start.
const kStory = <String, Object?>{
  'font': 'asset:NunitoBlack', 'size': .086, 'color': '#FFFFFF', 'wordColor': '#FF3333', 'stroke': .075, 'strokeColor': '#4A0A0A', 'fx': 'solid',
  'wordMode': 'stack', 'wide': .74, 'perLine': 4, 'line': .105, 'anchor': 'top',
};
final kCaptionStyle = <String, Object?>{...kCaptionPlain, ...kStory};

/// Where the first line of a caption that hangs on it lies at first: 28 percent from the top.
const kStoryY = -.22;

/// Letters in one caption: a whole sentence for words that build up, a short line for all others.
const kSentence = 62;

/// How many words each line gets: lines of about the same length, of [most] words at most and hardly ever one word alone.
/// The same as rows in Lettering.kt, which draws them. [w] are the widths of the words, [gap] is the width of a space.
List<int> wordRows(List<double> w, double gap, double limit, int most) {
  final n = w.length, cost = List.filled(n + 1, 0.0), take = List.filled(n + 1, 0);
  for (var i = n - 1; i >= 0; i--) {
    cost[i] = double.infinity;
    var wide = -gap;
    for (var k = 1; k <= math.min(most, n - i); k++) {
      wide += w[i + k - 1] + gap;
      if (k > 1 && wide > limit) break;
      final rest = math.max(0.0, (limit - wide) / limit);
      final c = cost[i + k] + rest * rest * (i + k == n ? .4 : 1) + (k == 1 && n > 1 ? .6 : 0) + .12;
      if (c < cost[i]) {
        cost[i] = c;
        take[i] = k;
      }
    }
  }
  return [for (var i = 0; i < n; i += take[i]) take[i]];
}

class CaptionLook {
  final String name;
  final Map<String, Object?> style;

  /// Words stack up over several lines, so each caption holds a longer piece of the speech.
  final bool many;
  const CaptionLook(this.name, this.style, {this.many = false});
  Map<String, Object?> get whole => {...kCaptionPlain, ...style};
}

const kCaptionLooks = <CaptionLook>[
  CaptionLook('Story', kStory, many: true),
  CaptionLook('Classic', {'font': 'asset:ArchivoBlack', 'size': .08, 'stroke': .11}),
  CaptionLook('Word box', {'wordMode': 'box', 'wordColor': '#8B5CFF', 'shadow': .1, 'font': 'asset:ArchivoBlack', 'size': .07}),
  CaptionLook('Big pop', {'wordMode': 'grow', 'wordColor': '#FFD60A', 'stroke': .1, 'font': 'asset:TitanOne', 'size': .085, 'wordIn': 'pop'}),
  CaptionLook('One word', {'wordMode': 'only', 'stroke': .09, 'font': 'asset:Anton', 'caps': true, 'size': .15, 'wordIn': 'pop', 'wordColor': '#FFFFFF'}),
  CaptionLook('Headline', {'font': 'asset:Anton', 'caps': true, 'size': .1, 'stroke': .06, 'wordColor': '#34C759'}),
  CaptionLook('Neon sign', {'color': '#FF3DDC', 'fx': 'neon', 'glowColor': '#FF3DDC', 'wordColor': '#19F0FF', 'font': 'asset:Righteous', 'size': .085}),
  CaptionLook('Dark bar', {'box': '#CC101418', 'radius': .25, 'size': .06, 'wordColor': '#FFD60A'}),
  CaptionLook('Paper', {'color': '#1A1A1A', 'box': '#FFFFFF', 'boxMode': 'line', 'radius': .12, 'size': .06, 'wordColor': '#E02424', 'font': 'asset:DMSerif'}),
  CaptionLook('Comic', {'font': 'asset:Bangers', 'size': .1, 'stroke': .08, 'color': '#FFE29A', 'wordColor': '#FF5F6D', 'wordIn': 'spin', 'wordMode': 'grow'}),
  CaptionLook('Calm', {'wordMode': 'off', 'shadow': .12, 'size': .06, 'in': 'fade'}),
  CaptionLook('Cut out', {'box': '#FFFFFF', 'boxMode': 'reverse', 'font': 'asset:Anton', 'caps': true, 'size': .105, 'radius': .1, 'wordColor': '#FF2D2D'}),
  CaptionLook('Frame', {'box': '#FFFFFF', 'boxMode': 'outline', 'font': 'asset:Barlow', 'size': .07, 'radius': .12, 'wordColor': '#FFD60A', 'shadow': .08}),
  CaptionLook('Marker line', {'box': '#E6FFD60A', 'boxMode': 'underline', 'font': 'asset:PermanentMarker', 'size': .085, 'stroke': .05, 'wordColor': '#FFFFFF'}),
  CaptionLook('Soft glow', {'fx': 'glow', 'glowColor': '#FFB45E', 'font': 'asset:Prompt', 'size': .075, 'wordColor': '#FFE9B0'}),
  CaptionLook('Halo', {'fx': 'halo', 'glowColor': '#FFFFFF', 'color': '#2A2140', 'font': 'asset:Sniglet', 'size': .08, 'wordColor': '#E0327A'}),
  CaptionLook('Shimmer gold', {'fx': 'shimmer', 'color': '#E8B64C', 'font': 'asset:AbrilFatface', 'size': .09, 'stroke': .05, 'strokeColor': '#3A2408', 'wordColor': '#FFF0C0'}),
  CaptionLook('Glitch', {'fx': 'glitch', 'font': 'asset:RussoOne', 'caps': true, 'size': .085, 'wordColor': '#FFFFFF', 'wordMode': 'grow'}),
  CaptionLook('Rainbow', {'fx': 'rainbow', 'font': 'asset:LuckiestGuy', 'size': .09, 'stroke': .09, 'wordColor': '#FFFFFF'}),
  CaptionLook('Sunset 70s', {'fx': 'retro', 'font': 'asset:Shrikhand', 'color': '#FFF3D6', 'size': .095, 'wordColor': '#FFD54A'}),
  CaptionLook('Arcade', {'font': 'asset:PressStart2P', 'color': '#7CFF6B', 'size': .05, 'stroke': .1, 'wordColor': '#FFE600', 'wordIn': 'type', 'wordMode': 'colour'}),
  CaptionLook('Terminal', {'font': 'asset:VT323', 'color': '#4DFF88', 'box': '#D9050B08', 'boxMode': 'line', 'radius': .05, 'size': .09, 'wordColor': '#FFFFFF', 'fx': 'glow', 'glowColor': '#1F9F4A'}),
  CaptionLook('Wedding', {'font': 'asset:GreatVibes', 'size': .12, 'wordMode': 'off', 'shadow': .1, 'in': 'fade', 'fx': 'glow', 'glowColor': '#D9A7A0'}),
  // Words come one at a time and stack up.
  CaptionLook('Stack up', {'wordMode': 'stack', 'wide': .62, 'font': 'asset:ArchivoBlack', 'size': .095, 'stroke': .1, 'wordIn': 'pop'}, many: true),
  CaptionLook('Tall tower', {'wordMode': 'stack', 'wide': .44, 'font': 'asset:BebasNeue', 'caps': true, 'size': .15, 'stroke': .05, 'wordIn': 'zoom', 'wordColor': '#FFD60A'}, many: true),
  CaptionLook('Block cards', {'wordMode': 'stack', 'wide': .7, 'font': 'asset:Anton', 'caps': true, 'size': .095, 'box': '#101018', 'boxMode': 'word', 'radius': .12, 'wordIn': 'slide', 'wordColor': '#FFE14A'}, many: true),
  CaptionLook('Story lines', {'wordMode': 'stack', 'wide': .8, 'color': '#141414', 'box': '#FFFFFF', 'boxMode': 'line', 'radius': .18, 'size': .066, 'font': 'asset:Kanit', 'wordIn': 'fade', 'wordColor': '#4F6BFF', 'align': 'left'}, many: true),
  CaptionLook('Typewriter', {'wordMode': 'stack', 'wide': .8, 'font': 'asset:SpecialElite', 'size': .07, 'color': '#2A241C', 'box': '#F2F4E9CF', 'boxMode': 'block', 'radius': .08, 'wordIn': 'type', 'wordColor': '#8A2A1C', 'align': 'left'}, many: true),
  CaptionLook('Bouncy', {'wordMode': 'stack', 'wide': .66, 'font': 'asset:Chewy', 'size': .11, 'color': '#FFFFFF', 'stroke': .1, 'strokeColor': '#3A1B8A', 'wordColor': '#7CFFCB', 'wordIn': 'bounce'}, many: true),
  CaptionLook('Neon stack', {'wordMode': 'stack', 'wide': .62, 'font': 'asset:Monoton', 'size': .085, 'color': '#35F0FF', 'fx': 'neon', 'glowColor': '#1788FF', 'wordColor': '#FF4FD8', 'wordIn': 'fade'}, many: true),
  CaptionLook('Poster cut', {'wordMode': 'stack', 'wide': .72, 'font': 'asset:PassionOne', 'caps': true, 'size': .12, 'box': '#FF3B30', 'boxMode': 'reverse', 'radius': .06, 'wordIn': 'side', 'wordColor': '#FFFFFF'}, many: true),
  CaptionLook('Quote', {'wordMode': 'stack', 'wide': .74, 'font': 'asset:DMSerif', 'size': .085, 'shadow': .16, 'wordIn': 'fade', 'wordColor': '#FFFFFF', 'in': 'none'}, many: true),
  CaptionLook('Rainbow stack', {'wordMode': 'stack', 'wide': .6, 'font': 'asset:Bungee', 'size': .085, 'fx': 'rainbow', 'stroke': .08, 'wordIn': 'spin', 'wordColor': '#FFFFFF'}, many: true),
  CaptionLook('Retro stack', {'wordMode': 'stack', 'wide': .7, 'font': 'asset:BowlbyOne', 'size': .085, 'fx': 'retro', 'color': '#FFF6DF', 'wordIn': 'slide', 'wordColor': '#7CFFE0'}, many: true),
  CaptionLook('School', {'wordMode': 'stack', 'wide': .74, 'font': 'asset:GochiHand', 'size': .1, 'color': '#FFFFFF', 'box': '#FFFFFF', 'boxMode': 'underline', 'radius': .1, 'wordIn': 'type', 'wordColor': '#FFE14A'}, many: true),
  CaptionLook('Glitch stack', {'wordMode': 'stack', 'wide': .6, 'font': 'asset:Audiowide', 'size': .08, 'fx': 'glitch', 'wordIn': 'zoom', 'wordColor': '#FFFFFF'}, many: true),
  CaptionLook('Golden hymn', {'wordMode': 'stack', 'wide': .76, 'font': 'asset:Limelight', 'size': .085, 'fx': 'shimmer', 'color': '#F0C766', 'stroke': .04, 'strokeColor': '#2A1804', 'wordIn': 'fade', 'wordColor': '#FFFFFF'}, many: true),
];

const kWordIn = {'none': 'None', 'type': 'Typewriter', 'pop': 'Pop', 'fade': 'Fade', 'slide': 'Slide', 'bounce': 'Bounce', 'zoom': 'Zoom', 'side': 'From the side', 'spin': 'Spin'};
const kTextFx = {'none': 'None', 'solid': '3D', 'neon': 'Neon', 'glow': 'Glow', 'halo': 'Halo', 'shimmer': 'Shimmer', 'glitch': 'Glitch', 'rainbow': 'Rainbow', 'retro': 'Retro'};
const kBoxModes = {'none': 'None', 'outline': 'Outline', 'block': 'Box', 'line': 'Line by line', 'word': 'Every word', 'underline': 'Marker', 'reverse': 'Reverse', 'board': 'Giant cut-out'};

/// Colours that go well together: letters, a second colour, their edge and the spoken word.
const kColourStyles = <String, Map<String, Object?>>{
  'Clean white': {'color': '#FFFFFF', 'color2': '', 'stroke': .09, 'strokeColor': '#000000', 'wordColor': '#FFD60A'},
  'Night': {'color': '#111318', 'color2': '', 'stroke': .1, 'strokeColor': '#FFFFFF', 'wordColor': '#4F6BFF'},
  'Sunset': {'color': '#FFE29A', 'color2': '#FF5F6D', 'stroke': .07, 'strokeColor': '#3A1024', 'wordColor': '#FFFFFF'},
  'Ocean': {'color': '#9FF3FF', 'color2': '#1788FF', 'stroke': .07, 'strokeColor': '#06203F', 'wordColor': '#FFFFFF'},
  'Lime': {'color': '#D8FF3E', 'color2': '', 'stroke': .1, 'strokeColor': '#14200A', 'wordColor': '#FFFFFF'},
  'Candy': {'color': '#FFC2E8', 'color2': '#FF4FA0', 'stroke': .08, 'strokeColor': '#5A0F3C', 'wordColor': '#FFF36B'},
  'Gold': {'color': '#FFF0C0', 'color2': '#D99A2B', 'stroke': .06, 'strokeColor': '#2A1804', 'wordColor': '#FFFFFF'},
  'Fire': {'color': '#FFD54A', 'color2': '#FF3B1F', 'stroke': .09, 'strokeColor': '#200400', 'wordColor': '#FFFFFF'},
  'Mint': {'color': '#EFFFF8', 'color2': '#4CE0B3', 'stroke': .07, 'strokeColor': '#0B3B31', 'wordColor': '#FFE14A'},
};

/// The colour a background shape has at first.
String boxColour(String mode) => mode == 'outline' || mode == 'reverse' || mode == 'board' ? '#FFFFFF' : mode == 'underline' ? '#FFD60A' : '#CC101418';

/// How the cards for text effects and background shapes are drawn.
Map<String, Object?> fxLook(String fx) => {
      'fx': fx,
      if (const {'neon': '#FF3DDC', 'glow': '#FFB45E', 'halo': '#FFFFFF'}[fx] case final String light) 'glowColor': light,
      if (fx == 'halo') 'color': '#2A2140',
      if (fx == 'neon') 'color': '#FFD9F7',
      if (fx == 'shimmer') 'color': '#E8B64C',
      if (fx == 'retro') 'color': '#FFF3D6',
      if (fx == 'solid') ...{'stroke': .075, 'strokeColor': '#4A0A0A'},
    };
Map<String, Object?> boxLook(String mode) => {
      'size': mode == 'board' ? .3 : .115,
      if (mode != 'none') 'boxMode': mode,
      if (mode != 'none') 'box': boxColour(mode) == '#CC101418' ? '#F0101418' : boxColour(mode),
      'radius': .2,
    };
