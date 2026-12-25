import 'template_kit.dart';

/// Cutvex's own templates. Shapes are drawn by the app, the fonts are free ones packed inside it and the songs were made for Cutvex,
/// so videos made with them may be used commercially.
final kTemplates = <VideoTemplate>[
  VideoTemplate('birthday', 'Birthday', 'confetti, balloons and a big wish', 5, ['Happy Birthday', 'Name', 'Best day ever', 'Make a wish!'], 'sunny_walk', _birthday),
  VideoTemplate('wedding', 'Wedding', 'white card, gold line and petals', 5, ['Anna & Luca', 'We said yes', '12 June 2027', 'Forever starts here'], 'soft_morning', _wedding, premium: true),
  VideoTemplate('travel', 'Travel', 'postcards and a route', 6, ['Hello Lisbon', 'Day 1', 'Day 2', 'Day 3', 'Where to next?'], 'sunny_walk', _travel),
  VideoTemplate('dance', 'Dance', 'fast cuts, neon and three screens', 6, ['FEEL', 'THE', 'BEAT', 'Follow for more'], 'big_energy', _dance),
  VideoTemplate('gym', 'Gym', 'hard letters and yellow stripes', 5, ['NO EXCUSES', 'PUSH', 'SWEAT', 'REPEAT', 'STRONGER EVERY DAY'], 'big_energy', _gym),
  VideoTemplate('food', 'Food', 'recipe card with steps', 5, ['Lemon pasta', 'Ready in 20 minutes', '1. Boil', '2. Mix', '3. Serve', 'Enjoy!'], 'lofi_desk', _food),
  VideoTemplate('fashion', 'Fashion', 'magazine cover with thin lines', 5, ['STYLE', 'Issue 01', 'The new look', 'Autumn / Winter', 'Shop the look'], 'night_drive', _fashion, premium: true),
  VideoTemplate('business', 'Business Promo', 'clean blue panels with three reasons', 5, ['Your company', 'We make it simple', 'Fast', 'Reliable', 'Friendly', 'Call us today'], 'lofi_desk', _business),
  VideoTemplate('product', 'Product Showcase', 'turning stage, price badge', 4, ['New arrival', 'Product name', 'Light. Strong. Yours.', r'$49', 'Order now'], 'night_drive', _product, premium: true),
  VideoTemplate('quote', 'Quote', 'one calm picture and a typed sentence', 2, ['The best time to start\nis now.', 'Your name'], 'soft_morning', _quote, ratio: '1:1'),
  VideoTemplate('motivation', 'Motivation', 'black and white, words one by one', 4, ['ONE DAY', 'OR', 'DAY ONE', 'You decide.'], 'tension', _motivation),
  VideoTemplate('gospel', 'Gospel', 'warm light, a cross and a verse', 4, ['Sunday Service', 'His mercy endures for ever', 'Psalm 136', '10:00 - All are welcome'], 'soft_morning', _gospel),
  VideoTemplate('news', 'News Style', 'headline bar and running line', 4, ['TODAY', 'Your headline goes here', 'Reporter name', 'More at eleven   +   Weather: sunny   +   Thanks for watching'], 'tension', _news, ratio: '16:9'),
  VideoTemplate('vlog', 'Vlog Intro', 'viewfinder, then your name in colour', 4, ['REC', 'MY WEEK', 'with Alex', 'New video every Friday'], 'sunny_walk', _vlog, ratio: '16:9'),
  VideoTemplate('lyrics', 'Music Lyrics', 'sound bars and big lines', 4, ['Song title', 'Your first line here', 'and then the second', 'the chorus comes in', 'sing it again'], 'night_drive', _lyrics),
  VideoTemplate('beforeafter', 'Before and After', 'a line slides across', 2, ['BEFORE', 'AFTER', 'What a change!'], 'big_energy', _beforeAfter),
  VideoTemplate('slideshow', 'Photo Slideshow', 'photos pinned on paper', 8, ['Our album', 'Thank you for watching'], 'soft_morning', _slideshow),
  VideoTemplate('gaming', 'Gaming', 'arcade letters, glitch and score', 5, ['PLAYER ONE', 'READY?', '+100', 'COMBO x3', 'GAME OVER', 'Subscribe'], 'big_energy', _gaming, ratio: '16:9', premium: true),
  VideoTemplate('realestate', 'Real Estate', 'rooms with details and a price', 5, ['For sale', 'Sunny flat by the park', '3 rooms', '92 m2', 'Balcony', '320 000', 'Call to visit'], 'lofi_desk', _realEstate, premium: true),
  VideoTemplate('holiday', 'Holiday', 'snow, lights and a red ribbon', 5, ['Season\'s Greetings', 'from our family', 'Warm wishes', 'See you next year'], 'soft_morning', _holiday),
];

const _soft = {'in': 'fade', 'out': 'fade'};
String _f(String name) => 'asset:$name';
Map<String, Object?> _t(String font, double size, String color, [Map<String, Object?> more = const {}]) =>
    {'font': font.isEmpty ? '' : _f(font), 'bold': font.isEmpty, 'size': size, 'color': color, 'in': 'fade', 'out': 'fade', ...more};

void _birthday(TemplateKit k) {
  const party = ['#FF5D8F', '#FFD23F', '#3BCEAC', '#6C63FF', '#FF8C42'];
  k.background({'type': 'gradient', 'from': '#FF7EB3', 'to': '#FFC371'});
  final n = k.count(5);
  for (var i = 0; i < n; i++) {
    i == 0
        ? k.scene(i, 3.4, w: .74, h: .42, y: .06, turn: -3, frame: {'radius': .08, 'border': .035, 'color': '#FFFFFF', 'shadow': .5})
        : k.scene(i, 2.4, w: .84, h: .62, y: i.isOdd ? .05 : -.04, turn: i.isOdd ? 3 : -3, frame: {'radius': .07, 'border': .03, 'color': i.isOdd ? '#FFF3B0' : '#FFFFFF', 'shadow': .5});
    k.cut(i.isOdd ? 'drop' : 'push', .45);
  }
  k.shape(0, 'confetti', {'colors': party, 'count': 90, 'loop': 'float'}, until: k.last, z: 1, opacity: .95);
  k.text(0, k.word(0), _t('TitanOne', .15, '#FFFFFF', {'stroke': .07, 'strokeColor': '#6C2BD9', 'in': 'pop', 'loop': 'wiggle'}), y: -.32);
  k.text(0, k.word(1), _t('Pacifico', .15, '#6C2BD9', {'in': 'zoom'}), at: .7, y: .36);
  for (final (e, x, y, at) in const [('🎈', -.36, -.14, .3), ('🎈', .37, .3, .6), ('🎂', -.33, .36, .9)]) {
    k.emoji(0, e, x: x, y: y, at: at, size: .24, style: const {'in': 'slideUp', 'loop': 'float'});
  }
  k.text(1, k.word(2), _t('TitanOne', .1, '#FFFFFF', {'box': '#6C2BD9', 'radius': .5, 'in': 'slideUp'}), y: .4);
  k.emoji(1, '🎉', x: .36, y: -.32, size: .22, at: .3);
  if (k.last > 2) k.emoji(2, '🎁', x: -.35, y: .34, size: .24, at: .3);
  k.shape(k.last, 'burst', {'color': '#66FFFFFF', 'count': 14, 'loop': 'float'}, z: 0, w: 1.6, h: 1.1);
  k.text(k.last, k.word(3), _t('TitanOne', .13, '#FFD23F', {'stroke': .07, 'strokeColor': '#6C2BD9', 'in': 'pop', 'loop': 'pulse'}), y: .39);
}

void _wedding(TemplateKit k) {
  const gold = '#B8935A', ink = '#5B4A3A';
  k.background({'type': 'solid', 'color': '#FAF6F0'});
  final n = k.count(5);
  for (var i = 0; i < n; i++) {
    i == 0
        ? k.scene(i, 4, w: .7, h: .4, y: -.13, frame: {'radius': .5}, filter: 'fade', much: .5, zoom: .04)
        : k.scene(i, 3.2, w: .8, h: .66, y: -.05, filter: 'fade', much: .5, zoom: .05);
    k.cut('dissolve', 1.0);
  }
  k.shape(0, 'outline', {'color': gold, 'stroke': .004}, until: k.last, w: .93, h: .955, z: 3);
  k.shape(0, 'leaves', {'color': '#C9B79C', ..._soft}, w: .62, h: .3, y: .3, z: 1, opacity: .75);
  k.text(0, k.word(0), _t('AbrilFatface', .125, ink, {'animSec': 1.1}), at: .6, y: .23);
  k.text(0, k.word(1), _t('Pacifico', .06, gold, {'animSec': 1.1}), at: 1.1, y: .32);
  for (var i = 1; i < k.last; i++) {
    k.shape(i, 'rect', {'color': gold, ..._soft}, w: .16, h: .0016, y: .335, at: .5);
    if (i == 1) k.text(i, k.word(2), _t('AbrilFatface', .06, ink, {'spacing': .1, 'animSec': 1}), at: .5, y: .385);
  }
  k.shape(0, 'petals', {'colors': ['#F3C9C9', '#EBD5C0', '#F7E3E3'], 'count': 40, 'loop': 'float', ..._soft}, until: k.last, z: 4);
  k.text(k.last, k.word(3), _t('Pacifico', .085, gold, {'animSec': 1.2}), at: .5, y: .385);
}

void _travel(TemplateKit k) {
  k.background({'type': 'blur'});
  final n = k.count(6);
  for (var i = 0; i < n; i++) {
    i == 0 || i == n - 1
        ? k.scene(i, 3, filter: 'warm', much: .5, zoom: .12)
        : k.scene(i, 2.4, w: .86, h: .5, y: i.isOdd ? -.04 : .03, turn: i.isOdd ? -4 : 4, frame: {'border': .03, 'color': '#FFFFFF', 'shadow': .6}, filter: 'warm', much: .4);
    k.cut(const ['whipPan', 'slide', 'push'][i % 3], .5);
  }
  k.shape(0, 'rect', {'color': '#00000000', 'color2': '#B3000000'}, h: .5, y: .25, z: 1);
  k.text(0, k.word(0), _t('Lobster', .19, '#FFFFFF', {'shadow': .12, 'in': 'slideLeft'}), at: .3, y: .24);
  k.shape(0, 'dots', {'color': '#FFD23F', 'gap': .9, 'dot': .22, 'in': 'slideRight'}, at: .7, w: .5, h: .012, y: .34);
  k.emoji(0, '✈️', at: .8, x: .32, y: .338, size: .15, style: const {'in': 'slideRight', 'loop': 'float'});
  for (var i = 1; i < n - 1; i++) {
    final word = k.word(1 + (i - 1) % 3);
    k.shape(i, 'badge', {'color': const ['#E63946', '#2A9D8F', '#F4A261'][i % 3], 'in': 'spin'}, at: .25, w: .36, h: .36 * k.canvas, x: i.isOdd ? -.27 : .27, y: .3, z: 4);
    if (i <= 3) k.text(i, word, _t('Righteous', .075, '#FFFFFF', {'in': 'pop'}), at: .4, x: i.isOdd ? -.27 : .27, y: .3, turn: i.isOdd ? -10 : 10);
    k.emoji(i, const ['📸', '🗺️', '🌊', '🏔️'][i % 4], at: .5, x: i.isOdd ? .33 : -.33, y: -.33, size: .2);
  }
  k.text(k.last, k.word(4), _t('Lobster', .14, '#FFFFFF', {'shadow': .2, 'in': 'zoom'}), at: .3);
}

void _dance(TemplateKit k) {
  k.background({'type': 'solid', 'color': '#08040F'});
  final n = k.count(8);
  for (var i = 0; i < n; i++) {
    k.scene(i, i == n - 1 ? 2.6 : i % 4 == 3 ? 1.6 : .95, filter: 'cyber', much: .7, zoom: i.isEven ? .12 : -.12, effect: i % 4 == 3 ? 'threeStrips' : i % 4 == 1 ? 'colourSplit' : null, mix: .7);
    k.cut(const ['flash', 'zoom', 'shake', 'spin'][i % 4], .22);
  }
  const look = {'in': 'zoom', 'animSec': .18, 'shadow': .35};
  k.text(0, k.word(0), _t('ArchivoBlack', .24, '#FF2E93', {...look, 'shadowColor': '#FF2E93'}));
  k.text(1, k.word(1), _t('ArchivoBlack', .24, '#00F0FF', {...look, 'shadowColor': '#00F0FF'}));
  k.text(2, k.word(2), _t('ArchivoBlack', .3, '#F9FF21', {...look, 'shadowColor': '#F9FF21', 'loop': 'shake'}));
  k.shape(3, 'ring', {'color': '#FF2E93', 'color2': '#00F0FF', 'stroke': .025, 'in': 'zoom', 'loop': 'pulse'}, w: .86, h: .86 * k.canvas);
  k.shape(0, 'corners', {'color': '#00F0FF', 'stroke': .008, 'length': .12}, until: k.last, w: .92, h: .95, z: 4);
  k.shape(k.last, 'bars', {'color': '#FF2E93', 'color2': '#7A2BFF', 'count': 22, 'in': 'slideUp', 'loop': 'bounce'}, w: .9, h: .12, y: .4);
  k.text(k.last, k.word(3), _t('Righteous', .09, '#FFFFFF', {'in': 'slideUp', 'shadow': .3, 'shadowColor': '#FF2E93', 'loop': 'pulse'}), y: .28);
}

void _gym(TemplateKit k) {
  const yellow = '#FFE600';
  k.background({'type': 'solid', 'color': '#101010'});
  final n = k.count(5);
  for (var i = 0; i < n; i++) {
    k.scene(i, i == 0 ? 2.4 : i == n - 1 ? 3 : 1.7, filter: 'bleach', much: .85, zoom: .16);
    k.cut(i.isEven ? 'whipPan' : 'shake', .3);
  }
  k.shape(0, 'stripes', {'color': yellow, 'gap': 1.1}, until: k.last, h: .035, y: -.4825, z: 3);
  k.shape(0, 'stripes', {'color': yellow, 'gap': 1.1}, until: k.last, h: .035, y: .4825, z: 3);
  k.shape(0, 'slant', {'color': yellow, 'in': 'slideRight', 'animSec': .3}, at: .2, w: .94, h: .12, y: .3);
  k.text(0, k.word(0), _t('Anton', .16, '#101010', {'caps': true, 'in': 'slideRight', 'animSec': .35}), at: .25, y: .3);
  for (var i = 1; i < n - 1; i++) {
    k.text(i, k.word(1 + (i - 1) % 3), _t('Anton', .34, '#FFFFFF', {'caps': true, 'in': 'zoom', 'animSec': .2, 'stroke': .03, 'strokeColor': '#101010', 'out': 'none'}), y: i.isOdd ? -.27 : .27, turn: -6);
    k.shape(i, 'brush', {'color': yellow, 'in': 'slideLeft', 'animSec': .3}, at: .15, w: .7, h: .06, y: i.isOdd ? -.14 : .4, turn: -6, z: 2);
  }
  k.shape(k.last, 'rect', {'color': '#CC101010', ..._soft}, z: 2, h: .34);
  k.text(k.last, k.word(4), _t('Anton', .15, yellow, {'caps': true, 'in': 'type', 'animSec': .9, 'out': 'none'}), at: .2);
}

void _food(TemplateKit k) {
  const red = '#C8553D', cream = '#FFF8EC';
  k.background({'type': 'solid', 'color': cream});
  final n = k.count(5);
  for (var i = 0; i < n; i++) {
    i == 0
        ? k.scene(i, 3, w: 1, h: .64, y: -.18, filter: 'vivid', much: .5, zoom: .08)
        : i == n - 1
            ? k.scene(i, 3, filter: 'vivid', much: .5, zoom: -.1)
            : k.scene(i, 2.6, w: .8, h: .8 * k.canvas, y: -.1, frame: {'radius': .5, 'border': .03, 'color': red}, filter: 'vivid', much: .5);
    k.cut(i == n - 2 ? 'iris' : 'slide', .5);
  }
  k.shape(0, 'wave', {'color': cream, 'waves': 1.5}, h: .1, y: .11, z: 2);
  k.text(0, k.word(0), _t('Lobster', .16, red, {'in': 'slideUp'}), at: .3, y: .25);
  k.text(0, k.word(1), _t('CaveatBrush', .065, '#4A3B2A', {'in': 'slideUp'}), at: .6, y: .345);
  k.emoji(0, '🍋', at: .8, x: .36, y: .38, size: .2, style: const {'in': 'pop', 'loop': 'wiggle'});
  for (var i = 1; i < n - 1; i++) {
    k.shape(i, 'dots', {'color': '#33C8553D', 'gap': .07, 'dot': .13}, z: 1, h: .24, y: .38);
    if (i <= 3) k.text(i, k.word(1 + i), _t('CaveatBrush', .13, '#4A3B2A', {'in': 'slideLeft'}), at: .25, y: .27);
    k.shape(i, 'rect', {'color': '#E8D9C0', 'radius': .5}, w: .6, h: .008, y: .36, z: 2);
    k.shape(i, 'rect', {'color': red, 'radius': .5, 'in': 'slideRight'}, w: .6 * i / (n - 2), h: .008, x: -.3 + .3 * i / (n - 2), y: .36, z: 3, at: .2);
  }
  k.shape(k.last, 'badge', {'color': red, 'in': 'spin'}, at: .3, w: .5, h: .5 * k.canvas, y: .3);
  k.text(k.last, k.word(5), _t('Lobster', .12, cream, {'in': 'pop'}), at: .5, y: .3, turn: -8);
}

void _fashion(TemplateKit k) {
  k.background({'type': 'solid', 'color': '#F2F0EC'});
  final n = k.count(5);
  for (var i = 0; i < n; i++) {
    i == 0
        ? k.scene(i, 3.2, filter: 'mono', zoom: .06)
        : i.isOdd
            ? k.scene(i, 2.4, w: .66, h: .74, x: .13, y: -.05, zoom: .04)
            : k.scene(i, 2.4, w: .66, h: .74, x: -.13, y: .05, filter: i % 4 == 2 ? 'mono' : 'fade', much: .8);
    k.cut(i == 0 ? 'doors' : 'wipeUp', .7);
  }
  k.text(0, k.word(0), _t('AbrilFatface', .3, '#F2F0EC', {'in': 'slideDown', 'animSec': .9, 'spacing': .04}), y: -.37);
  k.shape(0, 'rect', {'color': '#F2F0EC', ..._soft}, w: .84, h: .0015, y: .36, at: .5);
  k.text(0, k.word(1), _t('', .035, '#F2F0EC', {'spacing': .35, 'bold': false, 'caps': true}), at: .5, y: .39, x: -.25);
  for (var i = 1; i <= k.last; i++) {
    final odd = i.isOdd;
    k.text(i, i == k.last ? k.word(4) : k.word(2 + (i - 1) % 2), _t('AbrilFatface', .1, '#161616', {'in': odd ? 'slideRight' : 'slideLeft', 'animSec': .8}),
        at: .3, x: odd ? -.12 : .12, y: odd ? .4 : -.4);
    k.shape(i, 'outline', {'color': '#161616', 'stroke': .004, 'in': 'fade', 'animSec': .8}, w: .66, h: .74, x: odd ? .09 : -.09, y: odd ? -.03 : .03, z: 3, at: .2);
    k.text(i, i.toString().padLeft(2, '0'), _t('AbrilFatface', .2, '#1F161616', {'animSec': .8}), x: odd ? -.36 : .36, y: odd ? -.38 : .38, z: 1);
  }
}

void _business(TemplateKit k) {
  const blue = '#1D4ED8', navy = '#0B1F4B';
  k.background({'type': 'gradient', 'from': '#EAF1FF', 'to': '#FFFFFF'});
  final n = k.count(5);
  for (var i = 0; i < n; i++) {
    i == 0 || i == n - 1 ? k.scene(i, 3.2, y: i == 0 ? -.2 : .2, h: .6, zoom: .06) : k.scene(i, 2.6, w: .86, h: .42, y: -.17, frame: {'radius': .06, 'shadow': .4}, zoom: .03);
    k.cut('wipe', .6);
  }
  k.shape(0, 'rect', {'color': blue, 'color2': navy, 'in': 'slideUp'}, h: .4, y: .3, z: 1);
  k.shape(0, 'rect', {'color': '#38BDF8', 'in': 'slideRight'}, w: .014, h: .16, x: -.42, y: .27, at: .4);
  k.text(0, k.word(0), _t('Poppins', .1, '#FFFFFF', {'bold': true, 'align': 'left', 'in': 'slideLeft'}), at: .4, y: .23);
  k.text(0, k.word(1), _t('Poppins', .055, '#BFDBFE', {'align': 'left', 'in': 'slideLeft'}), at: .6, y: .32);
  for (var i = 1; i < n - 1; i++) {
    k.shape(i, 'circle', {'color': blue, 'in': 'pop'}, w: .2, h: .2 * k.canvas, y: .16, at: .2);
    k.text(i, '$i', _t('Poppins', .1, '#FFFFFF', {'bold': true, 'in': 'pop'}), y: .16, at: .3);
    if (i <= 3) k.text(i, k.word(1 + i), _t('Poppins', .12, navy, {'bold': true, 'in': 'slideUp'}), at: .4, y: .29);
    k.shape(i, 'dots', {'color': '#331D4ED8', 'gap': .3, 'dot': .12}, w: .9, h: .06, y: .42, z: 1);
  }
  k.shape(k.last, 'rect', {'color': navy, 'color2': blue, 'in': 'slideDown'}, h: .4, y: -.3, z: 1);
  k.text(k.last, k.word(5), _t('Poppins', .11, '#FFFFFF', {'bold': true, 'in': 'zoom'}), at: .3, y: -.32);
  k.shape(k.last, 'rect', {'color': '#38BDF8', 'radius': .5, 'in': 'zoom'}, w: .3, h: .012, y: -.23, at: .5);
}

void _product(TemplateKit k) {
  k.background({'type': 'gradient', 'from': '#2B2D42', 'to': '#0A0A12'});
  final n = k.count(4);
  for (var i = 0; i < n; i++) {
    k.scene(i, i == 0 ? 3.2 : 2.8, w: .82, h: .82 * k.canvas, y: i == 0 ? -.05 : -.1, frame: {'radius': i.isEven ? .5 : .08, 'shadow': .6}, zoom: i.isEven ? .06 : -.06);
    k.cut(const ['spin', 'swirl', 'zoom'][i % 3], .6);
  }
  k.shape(0, 'burst', {'color': '#22FFB703', 'count': 16, 'loop': 'float'}, until: k.last, w: 1.8, h: 1.1, y: -.08, z: 0);
  k.shape(0, 'ring', {'color': '#FFB703', 'color2': '#FB8500', 'stroke': .008, 'in': 'zoom', 'loop': 'pulse'}, w: .92, h: .92 * k.canvas, y: -.05);
  k.text(0, k.word(0), _t('Poppins', .05, '#FFB703', {'caps': true, 'spacing': .3, 'in': 'slideDown'}), at: .2, y: -.38);
  k.text(0, k.word(1), _t('ArchivoBlack', .115, '#FFFFFF', {'in': 'slideUp'}), at: .4, y: .31);
  if (k.last > 1) k.text(1, k.word(2), _t('Poppins', .07, '#FFFFFF', {'in': 'type', 'animSec': 1.1}), at: .3, y: .27);
  final price = k.last > 1 ? k.last - 1 : k.last;
  k.shape(price, 'badge', {'color': '#FFB703', 'in': 'spin', 'loop': 'wiggle'}, at: .3, w: .42, h: .42 * k.canvas, x: .25, y: .17);
  k.text(price, k.word(3), _t('ArchivoBlack', .1, '#0A0A12', {'in': 'pop'}), at: .5, x: .25, y: .17, turn: -8, z: 6);
  k.text(k.last, k.word(4), _t('ArchivoBlack', .085, '#0A0A12', {'box': '#FFB703', 'radius': .9, 'in': 'pop', 'loop': 'pulse'}), at: .4, y: .36);
}

void _quote(TemplateKit k) {
  k.background({'type': 'blur'});
  final n = k.count(2);
  for (var i = 0; i < n; i++) {
    k.scene(i, n > 3 ? 3 : 4.5, filter: 'fade', much: .7, zoom: .1);
    k.cut('dissolve', 1.2);
  }
  k.shape(0, 'rect', {'color': '#8C14110F', ..._soft}, until: k.last, z: 1);
  k.text(0, '"', _t('AbrilFatface', .42, '#E9C46A', {'animSec': 1}), until: k.last, x: -.33, y: -.25, z: 4);
  k.text(0, k.word(0), _t('SpecialElite', .085, '#FFFFFF', {'in': 'type', 'animSec': 2.6}), at: .5, until: k.last);
  k.shape(0, 'rect', {'color': '#E9C46A', 'in': 'fade'}, at: 2.4, until: k.last, w: .14, h: .004, y: .27);
  k.text(0, k.word(1), _t('CaveatBrush', .07, '#E9C46A', {'in': 'slideUp'}), at: 2.6, until: k.last, y: .34);
}

void _motivation(TemplateKit k) {
  k.background({'type': 'solid', 'color': '#000000'});
  final n = k.count(4);
  for (var i = 0; i < n; i++) {
    k.scene(i, 2.6, filter: 'noir', zoom: .14, h: .7);
    k.cut('fadeBlack', .6);
  }
  k.grade(0, k.last, effect: 'oldFilm', mix: .35);
  for (var i = 0; i < n; i++) {
    final end = i == k.last;
    k.text(i, k.word(end ? 3 : i % 3), end ? _t('CaveatBrush', .13, '#E63946', {'in': 'type', 'animSec': .8}) : _t('BebasNeue', i % 3 == 1 ? .2 : .32, '#FFFFFF', {'in': 'zoom', 'animSec': .9, 'spacing': .05}),
        at: .3, y: end ? .41 : 0);
    k.shape(i, 'rect', {'color': '#E63946', 'in': 'slideRight', 'animSec': 1.2}, at: .4, w: .2 + .6 * (i + 1) / n, h: .004, y: -.41, z: 3);
  }
}

void _gospel(TemplateKit k) {
  const gold = '#F6D58A';
  k.background({'type': 'gradient', 'from': '#6B3E1D', 'to': '#1C0F08'});
  final n = k.count(4);
  for (var i = 0; i < n; i++) {
    k.scene(i, 3.8, filter: 'sunset', much: .55, zoom: .08, mask: const {'type': 'band', 'w': 1, 'h': .82, 'feather': .35});
    k.cut('lightLeak', 1.0);
  }
  k.grade(0, k.last, effect: 'sunRays', mix: .55);
  k.shape(0, 'cross', {'color': '#FFF4D6', 'color2': gold, ..._soft, 'animSec': 1.4}, w: .34, h: .3, y: -.16);
  k.text(0, k.word(0), _t('AbrilFatface', .125, '#FFF4D6', {'shadow': .2, 'animSec': 1.2}), at: .5, y: .13);
  for (var i = 1; i < k.last; i++) {
    k.shape(i, 'rect', {'color': '#80140A05', 'radius': .06, ..._soft}, w: .88, h: .3, y: .24, z: 2);
    k.text(i, k.word(1), _t('AbrilFatface', .08, '#FFF4D6', {'in': 'slideUp', 'animSec': 1}), at: .4, y: .21);
    k.text(i, k.word(2), _t('Poppins', .045, gold, {'spacing': .15}), at: .9, y: .34);
  }
  k.shape(k.last, 'outline', {'color': gold, 'stroke': .006, 'radius': .05, ..._soft}, w: .86, h: .2, y: .28);
  k.text(k.last, k.word(3), _t('AbrilFatface', .075, '#FFF4D6', {'animSec': 1}), at: .4, y: .28);
}

void _news(TemplateKit k) {
  const red = '#C1121F', navy = '#0A1931';
  k.background({'type': 'solid', 'color': navy});
  final n = k.count(4);
  for (var i = 0; i < n; i++) {
    i.isEven ? k.scene(i, 3.6, zoom: .05) : k.scene(i, 3.6, w: .6, h: .72, x: -.17, y: -.08, frame: {'border': .012, 'color': '#FFFFFF'});
    k.cut('slide', .4);
  }
  for (var i = 1; i < n; i += 2) {
    k.over(i, i + 1, w: .29, h: .34, x: .32, y: -.27, frame: {'border': .02, 'color': '#FFFFFF'}, style: const {'in': 'slideLeft'});
    k.text(i, k.word(2), _t('Poppins', .06, '#FFFFFF', {'bold': true}), x: .32, y: -.03);
  }
  k.shape(0, 'rect', {'color': '#F2FFFFFF', 'in': 'slideUp'}, until: k.last, w: .9, h: .15, y: .29, z: 3, at: .3);
  k.shape(0, 'rect', {'color': red, 'in': 'slideRight'}, until: k.last, w: .2, h: .075, x: -.35, y: .18, z: 4, at: .3);
  k.text(0, k.word(0), _t('Anton', .06, '#FFFFFF', {'caps': true}), until: k.last, at: .5, x: -.35, y: .18);
  k.text(0, k.word(1), _t('Poppins', .075, navy, {'bold': true, 'in': 'slideUp'}), until: k.last, at: .5, y: .29);
  k.shape(0, 'rect', {'color': red}, until: k.last, h: .08, y: .44, z: 3);
  k.text(0, k.word(3), _t('Poppins', .038, '#FFFFFF', {'in': 'slideLeft', 'animSec': 1.5}), until: k.last, y: .44);
  k.shape(0, 'circle', {'color': '#FFFFFF', 'loop': 'flash'}, until: k.last, w: .014, h: .014 * k.canvas, x: -.43, y: .18, z: 6);
}

void _vlog(TemplateKit k) {
  k.background({'type': 'solid', 'color': '#FFE66D'});
  final n = k.count(4);
  for (var i = 0; i < n; i++) {
    i == n - 1 ? k.scene(i, 3, w: .52, h: .74, x: -.2, frame: {'radius': .06, 'border': .02, 'color': '#1A1A2E'}, turn: -3) : k.scene(i, i == 0 ? 2.4 : 1.3, zoom: .1, filter: 'vivid', much: .4);
    k.cut(i == n - 2 ? 'iris' : 'push', .35);
  }
  final cam = k.last > 1 ? 0 : 0;
  k.shape(cam, 'corners', {'color': '#FFFFFF', 'stroke': .012, 'length': .14}, w: .9, h: .86);
  k.shape(cam, 'circle', {'color': '#FF3B30', 'loop': 'flash'}, w: .022, h: .022 * k.canvas, x: -.4, y: -.37);
  k.text(cam, k.word(0), _t('', .05, '#FFFFFF', {'shadow': .2, 'in': 'none'}), x: -.35, y: -.37);
  k.shape(cam, 'ring', {'color': '#CCFFFFFF', 'stroke': .02, 'loop': 'pulse'}, w: .1, h: .1 * k.canvas);
  for (var i = 1; i < k.last; i++) {
    k.shape(i, 'slant', {'color': const ['#4ECDC4', '#FF6B6B', '#6C5CE7'][i % 3], 'lean': .25, 'in': 'slideRight', 'animSec': .3}, w: .5, h: .2, x: -.2, y: .33);
    if (i == 1) k.text(i, k.word(1), _t('Bangers', .15, '#FFFFFF', {'in': 'slideRight', 'animSec': .35}), x: -.2, y: .33, z: 6);
  }
  k.shape(k.last, 'dots', {'color': '#331A1A2E', 'gap': .09, 'dot': .16}, z: 0);
  k.text(k.last, k.word(1), _t('Bangers', .2, '#FF6B6B', {'stroke': .05, 'strokeColor': '#1A1A2E', 'in': 'pop'}), x: .28, y: -.17, turn: -4, at: .2);
  k.text(k.last, k.word(2), _t('PermanentMarker', .1, '#1A1A2E', {'in': 'slideLeft'}), x: .28, y: .04, at: .5);
  k.text(k.last, k.word(3), _t('Poppins', .045, '#FFFFFF', {'bold': true, 'box': '#4ECDC4', 'radius': .8, 'in': 'pop'}), x: .28, y: .24, at: .8);
}

void _lyrics(TemplateKit k) {
  k.background({'type': 'gradient', 'from': '#240046', 'to': '#03045E'});
  final n = k.count(5);
  for (var i = 0; i < n; i++) {
    i == 0
        ? k.scene(i, 2.8, w: .66, h: .66 * k.canvas, y: -.12, frame: {'radius': .5, 'border': .02, 'color': '#E0AAFF'}, filter: 'dusk', much: .6)
        : k.scene(i, 2.8, filter: 'dusk', much: .85, effect: 'softBlur', mix: .5, zoom: .1);
    k.cut('ripple', .7);
  }
  k.shape(0, 'ring', {'color': '#55E0AAFF', 'stroke': .004, 'loop': 'pulse'}, w: .84, h: .84 * k.canvas, y: -.12);
  k.shape(0, 'circle', {'color': '#240046'}, w: .13, h: .13 * k.canvas, y: -.12);
  k.text(0, k.word(0), _t('Righteous', .11, '#FFFFFF', {'in': 'zoom', 'shadow': .3, 'shadowColor': '#C77DFF'}), at: .3, y: .2);
  k.shape(0, 'bars', {'color': '#E0AAFF', 'color2': '#7B2CBF', 'count': 26, 'loop': 'bounce'}, until: k.last, w: .84, h: .09, y: .4);
  for (var i = 1; i < n; i++) {
    k.text(i, k.word(1 + (i - 1) % 4), _t('Righteous', .115, '#FFFFFF', {'in': i.isOdd ? 'slideUp' : 'zoom', 'color2': '#E0AAFF', 'shadow': .3, 'shadowColor': '#7B2CBF', 'animSec': .6}), at: .2, y: i.isOdd ? -.06 : .06);
  }
}

void _beforeAfter(TemplateKit k) {
  k.background({'type': 'solid', 'color': '#111111'});
  final pairs = (k.media.length / 2).ceil();
  for (var i = 0; i < pairs; i++) {
    final s = i * 3;
    k.scene(i * 2, 2.2, filter: 'fade', much: .4);
    k.cut('wipe', 1.2);
    k.scene(i * 2 + 1, 2.4, filter: 'vivid', much: .35);
    k.cut('dissolve', .4);
    // Both at once, one above the other.
    k.scene(i * 2, 2.8, h: .497, y: -.2515, filter: 'fade', much: .4);
    k.cut('fadeBlack', .5);
    k.over(s + 2, i * 2 + 1, h: .497, y: .2515, filter: 'vivid', much: .35, style: const {'in': 'slideUp', 'animSec': .4});
    for (final (n, word, y) in [(s, 0, .37), (s + 1, 1, .37), (s + 2, 0, -.05), (s + 2, 1, .06)]) {
      k.text(n, k.word(word), _t('Anton', n == s + 2 ? .07 : .13, word == 0 ? '#FFFFFF' : '#111111', {'box': word == 0 ? '#D9111111' : '#F20BE881', 'radius': .15, 'in': 'pop'}),
          y: y, at: n == s + 1 ? .5 : .15, z: word + 5);
    }
    k.shape(s + 2, 'rect', {'color': '#0BE881', 'in': 'slideRight'}, h: .006, z: 4, at: .2);
  }
  k.text(k.last, k.word(2), _t('PermanentMarker', .1, '#0BE881', {'in': 'zoom', 'stroke': .06, 'strokeColor': '#111111', 'loop': 'wiggle'}), at: .9, y: .4, z: 8);
}

void _slideshow(TemplateKit k) {
  k.background({'type': 'gradient', 'from': '#E9DFCF', 'to': '#D3C1A5'});
  final n = k.count(6);
  const turns = [-5.0, 4.0, -2.0, 6.0, -4.0, 2.0];
  for (var i = 0; i < n; i++) {
    k.scene(i, 2.6, w: .78, h: .5, y: i == 0 ? .04 : -.02, turn: turns[i % 6], frame: {'border': .045, 'color': '#FFFFFF', 'shadow': .7}, filter: i % 3 == 1 ? 'sepia' : 'film', much: i % 3 == 1 ? .6 : .4);
    k.cut(const ['drop', 'slide', 'dissolve'][i % 3], .6);
    k.shape(i, 'tape', {'color': '#F0E2A0', 'in': 'fade'}, w: .26, h: .035, x: i.isEven ? .02 : -.04, y: (i == 0 ? .04 : -.02) - .262, turn: turns[i % 6] + (i.isEven ? 3 : -4), z: 4, at: .3);
  }
  k.shape(0, 'grid', {'color': '#22705A3A', 'gap': .06, 'stroke': .003}, until: k.last, z: 0);
  k.text(0, k.word(0), _t('CaveatBrush', .16, '#5A4632', {'in': 'type', 'animSec': 1}), at: .3, y: -.36);
  for (var i = 1; i < k.last; i++) {
    if (i % 2 == 1) k.emoji(i, const ['🌼', '📎', '💛', '🍂'][i ~/ 2 % 4], x: .34, y: .34, size: .17, at: .4, turn: 12);
  }
  k.text(k.last, k.word(1), _t('CaveatBrush', .1, '#5A4632', {'in': 'slideUp'}), at: .4, y: .36);
}

void _gaming(TemplateKit k) {
  const green = '#39FF14', pink = '#FF00C8';
  k.background({'type': 'solid', 'color': '#0D0221'});
  final n = k.count(5);
  for (var i = 0; i < n; i++) {
    k.scene(i, i == 0 ? 2.6 : i == n - 1 ? 3 : 2, filter: 'candy', much: .4, effect: i == n - 1 ? 'oldTv' : null, mix: .8, zoom: .08);
    k.cut(const ['glitch', 'pixelate', 'rgbSplit'][i % 3], .4);
  }
  k.shape(0, 'grid', {'color': '#55FF00C8', 'gap': .1, 'stroke': .008}, z: 1, h: .4, y: .3);
  k.text(0, k.word(0), _t('PressStart2P', .085, green, {'shadow': .3, 'shadowColor': green, 'in': 'type', 'animSec': .8}), y: -.12);
  k.text(0, k.word(1), _t('PressStart2P', .06, '#FFFFFF', {'loop': 'flash', 'in': 'none'}), at: .9, y: .12);
  k.shape(1, 'outline', {'color': green, 'stroke': .01}, until: k.last > 1 ? k.last - 1 : 1, w: .3, h: .06, x: -.32, y: -.41);
  for (var i = 1; i < k.last; i++) {
    k.shape(i, 'rect', {'color': green, 'color2': '#B6FF00', 'across': true, 'in': 'slideRight'}, w: .28 * (1 - i / (n + 1)), h: .036, x: -.46 + .14 * (1 - i / (n + 1)), y: -.41, z: 4);
    k.text(i, k.word(i.isOdd ? 2 : 3), _t('PressStart2P', .09, i.isOdd ? '#FFD60A' : pink, {'stroke': .08, 'strokeColor': '#0D0221', 'in': 'pop', 'out': 'slideDown', 'animSec': .3}), at: .4, x: i.isOdd ? .25 : -.2, y: i.isOdd ? -.2 : .2, turn: i.isOdd ? 6 : -6);
    k.emoji(i, const ['🎮', '👾', '🔥'][i % 3], at: .5, x: .4, y: .34, size: .24, style: const {'in': 'pop', 'loop': 'shake'});
  }
  k.text(k.last, k.word(4), _t('PressStart2P', .11, pink, {'shadow': .3, 'shadowColor': pink, 'loop': 'flash', 'in': 'none'}), at: .3, y: -.08);
  k.text(k.last, k.word(5), _t('PressStart2P', .05, '#0D0221', {'box': green, 'radius': .1, 'in': 'pop', 'loop': 'pulse'}), at: .9, y: .2);
}

void _realEstate(TemplateKit k) {
  const deep = '#14342B', sand = '#E8DCC4';
  k.background({'type': 'solid', 'color': deep});
  final n = k.count(5);
  for (var i = 0; i < n; i++) {
    k.scene(i, i == 0 ? 3.4 : 2.8, h: i == 0 ? .7 : .76, y: i == 0 ? -.15 : -.12, slide: i.isEven ? .05 : -.05, filter: 'warm', much: .25);
    k.cut(i.isEven ? 'push' : 'wipe', .7);
  }
  k.shape(0, 'rect', {'color': sand, 'in': 'slideUp'}, h: .3, y: .35, z: 1);
  k.shape(0, 'house', {'color': deep, 'in': 'pop'}, w: .14, h: .14 * k.canvas, x: -.36, y: .28, at: .4);
  k.text(0, k.word(0), _t('Poppins', .05, '#B5651D', {'caps': true, 'spacing': .25, 'bold': true, 'in': 'slideLeft'}), at: .4, y: .25, x: .02);
  k.text(0, k.word(1), _t('AbrilFatface', .085, deep, {'in': 'slideUp'}), at: .6, y: .38);
  for (var i = 1; i < k.last; i++) {
    k.shape(i, 'rect', {'color': sand, 'radius': .5, 'in': 'slideLeft'}, w: .74, h: .09, y: .35, at: .3);
    k.shape(i, 'circle', {'color': '#B5651D', 'in': 'pop'}, w: .15, h: .15 * k.canvas, x: -.3, y: .35, at: .5, z: 4);
    k.shape(i, 'house', {'color': '#FFFFFF', 'in': 'pop'}, w: .08, h: .08 * k.canvas, x: -.3, y: .35, at: .6, z: 5);
    k.text(i, k.word(2 + (i - 1) % 3), _t('Poppins', .075, deep, {'bold': true, 'in': 'slideLeft'}), at: .5, x: .06, y: .35, z: 6);
  }
  k.shape(k.last, 'rect', {'color': '#B5651D', 'in': 'slideUp'}, h: .25, y: .375, z: 1);
  k.text(k.last, k.word(5), _t('AbrilFatface', .16, '#FFFFFF', {'in': 'zoom'}), at: .3, y: .33);
  k.text(k.last, k.word(6), _t('Poppins', .055, sand, {'in': 'slideUp'}), at: .6, y: .43);
}

void _holiday(TemplateKit k) {
  const red = '#A4161A', green = '#1B4332', gold = '#F9C74F';
  k.background({'type': 'gradient', 'from': green, 'to': '#081C15'});
  final n = k.count(5);
  for (var i = 0; i < n; i++) {
    i == 0
        ? k.scene(i, 3.6, w: .8, h: .5, y: .1, frame: {'radius': .05, 'border': .025, 'color': gold, 'shadow': .5}, filter: 'warm', much: .5)
        : k.scene(i, 2.7, w: .9, h: .78, y: .02, frame: {'radius': .04, 'border': .015, 'color': '#FFFFFF'}, filter: 'warm', much: .4, zoom: .04);
    k.cut(i.isEven ? 'dissolve' : 'iris', .8);
  }
  k.shape(0, 'snow', {'color': '#FFFFFF', 'count': 46, 'loop': 'float'}, until: k.last, z: 6);
  k.shape(0, 'snow', {'color': '#FFFFFF', 'count': 60, 'seed': 3}, until: k.last, z: 0, opacity: .5);
  k.text(0, k.word(0), _t('Pacifico', .125, '#FFFFFF', {'shadow': .2, 'in': 'zoom', 'animSec': .9}), at: .3, y: -.32);
  k.text(0, k.word(1), _t('CaveatBrush', .07, gold), at: .8, y: -.22);
  k.emoji(0, '🎄', x: -.35, y: .37, size: .28, at: .6);
  k.emoji(0, '🎁', x: .34, y: .39, size: .2, at: .8);
  for (var i = 1; i <= k.last; i++) {
    k.shape(i, 'rect', {'color': red, 'color2': '#7F0E12', 'in': 'slideRight'}, h: .085, y: .385, z: 3, at: .2);
    k.shape(i, 'stars', {'colors': [gold, '#FFFFFF'], 'count': 26, 'seed': i, 'loop': 'flash'}, h: .14, y: -.43, z: 4);
  }
  k.text(k.last > 1 ? 1 : 0, k.word(2), _t('Pacifico', .085, '#FFFFFF', {'in': 'slideLeft'}), at: .4, y: .385);
  k.text(k.last, k.word(3), _t('Pacifico', .08, gold, {'in': 'pop'}), at: .4, y: .385);
}
