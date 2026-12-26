import 'dart:math' as math;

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
  VideoTemplate('holiday', 'Holiday', 'snow, lights and a red ribbon', 5, ['Season\'s\nGreetings', 'from our family', 'Warm wishes', 'See you next year'], 'soft_morning', _holiday),
  VideoTemplate('bibleverse', 'Bible Verse', 'opening sky, golden card, a verse word by word', 3, ['The Lord is my shepherd; I shall not want.', 'Psalm 23:1'], 'soft_morning', _bibleVerse),
  VideoTemplate('morningprayer', 'Morning Prayer', 'sunrise, an arch and three short lines', 3, ['Good morning, Lord', 'Thank you for this new day.', 'Guide my steps and my words.', 'Fill my home with your peace.'], 'soft_morning', _morningPrayer),
  VideoTemplate('thankyougod', 'Thank You, God', 'three reasons to be thankful, doves at the end', 4, ['Thank You, God', 'for my family', 'for every open door', 'for your peace', 'Amen'], 'sunny_walk', _thankYouGod),
  VideoTemplate('newyear', 'New Year Countdown', 'three, two, one, and the year in fireworks', 5, ['3', '2', '1', 'The last seconds of 2026', 'HAPPY NEW YEAR', '2027', 'All the best to you'], 'big_energy', _newYear),
  VideoTemplate('memories', 'Memories Collage', 'one photo becomes a whole wall', 6, ['Memories', 'Summer 2026'], 'soft_morning', _memories),
  VideoTemplate('calendar', 'Photo Calendar', 'pages with a day, a photo and a note', 5, ['JANUARY 2027', '1', '7', '14', '21', '28', 'A fresh start', 'First snow', 'Our trip', 'Movie night', 'See you soon'], 'lofi_desk', _calendar),
  VideoTemplate('christmas', 'Christmas', 'string of lights, snow and a red ribbon', 4, ['Merry Christmas', 'Joy', 'Love', 'Peace'], 'soft_morning', _christmas),
  VideoTemplate('filmstrip', 'Film Strip', 'photos run past on a reel', 5, ['The film of us', 'Scene one', 'Take two', 'Our favourite part'], 'lofi_desk', _filmStrip),
  VideoTemplate('giantword', 'Giant Word', 'your video inside huge letters', 4, ['WOW', 'LOOK', 'HERE', 'NOW', 'Follow for the next one'], 'big_energy', _giantWord, premium: true),
  VideoTemplate('logointro', 'Logo Intro', 'your logo in light, then your work', 4, ['YOUR NAME', 'We make good things', 'See more on our page'], 'night_drive', _logoIntro, premium: true),
  VideoTemplate('baby', 'Hello Baby', 'clouds, stars and a name', 4, ['Hello, little one', 'Emma', '3 March 2027', '3.4 kg of joy', 'Welcome home'], 'soft_morning', _baby),
  VideoTemplate('love', 'Love Letter', 'two halves that become one heart', 4, ['You and me', 'since the first day', 'I love you'], 'soft_morning', _love),
  VideoTemplate('graduation', 'Graduation', 'gold letters, a badge and confetti', 4, ['We made it', 'Class of 2027', 'So proud', 'Thank you, family', 'What a journey'], 'big_energy', _graduation),
  VideoTemplate('sale', 'Big Sale', 'price stickers and loud colours', 4, ['Big sale', '-50%', r'$9', r'$19', r'$29', 'Only this weekend'], 'big_energy', _sale),
  VideoTemplate('invitation', 'Invitation', 'ticket with the date in a circle', 3, ['Party at ours', 'SAT\n14', 'Garden Street 5, 8 pm', 'Bring good shoes and a friend'], 'night_drive', _invitation),
  VideoTemplate('cafe', 'Coffee House', 'chalk board with today\'s menu', 4, ['Fresh today', 'Cappuccino', 'Croissant', 'Apple cake', 'Hot chocolate', 'Open from 7 to 7'], 'lofi_desk', _cafe),
  VideoTemplate('matchday', 'Match Day', 'score board in two colours', 5, ['Match day', 'HOME', 'AWAY', '2 : 1', 'VICTORY'], 'big_energy', _matchDay),
  VideoTemplate('pets', 'My Pet', 'paw prints and speech bubbles', 4, ['Meet Bruno', 'Did you say food?', 'I was here first', 'Boop!', 'Best friend for ever'], 'sunny_walk', _pets),
  VideoTemplate('throwback', 'Nineties Tape', 'camera signs and bad tracking', 5, ['SUMMER 1998', 'SP 0:12:45', 'remember this?', 'good times', 'to be continued'], 'lofi_desk', _throwback),
  VideoTemplate('nightout', 'Night Out', 'neon letters and lasers', 6, ['TONIGHT', 'DANCE', 'See you there'], 'night_drive', _nightOut, premium: true),
  VideoTemplate('podcast', 'Podcast', 'round portrait and sound waves', 2, ['EPISODE 12', 'with Alex and Sam', 'The best ideas come when you stop looking for them.', 'So go for a walk and leave the phone at home.'], 'lofi_desk', _podcast, ratio: '1:1'),
  VideoTemplate('topfive', 'Top Five', 'a list that counts down', 5, ['My top five', 'Number five', 'Number four', 'Number three', 'Number two', 'The winner'], 'sunny_walk', _topFive),
  VideoTemplate('chatstory', 'Chat Story', 'a story told in messages', 3, ['Today', 'You will not believe this', 'Tell me!', 'I got the job', 'Really?!', 'Yes! Come over', 'On my way'], 'lofi_desk', _chatStory),
  VideoTemplate('formum', 'For Mum', 'flowers all around and handwriting', 4, ['Dear Mum', 'Thank you for everything', 'for every hug', 'and every good word', 'I love you'], 'soft_morning', _forMum),
  VideoTemplate('carshow', 'Car Show', 'fast cuts and three facts', 5, ['NIGHT RIDE', 'Built to move', '450 hp', '0-100 in 3.9 s', '290 km/h', 'Book a test drive'], 'night_drive', _carShow, premium: true),
];

/// The groups on the templates page. Every template is in one of them.
const kTemplateGroups = <String, List<String>>{
  'Faith': ['bibleverse', 'morningprayer', 'thankyougod', 'gospel'],
  'Celebrate': ['newyear', 'christmas', 'birthday', 'wedding', 'holiday', 'baby', 'graduation', 'invitation', 'formum', 'love'],
  'Memories': ['memories', 'calendar', 'filmstrip', 'slideshow', 'throwback', 'beforeafter'],
  'Everyday': ['vlog', 'travel', 'food', 'cafe', 'pets', 'chatstory', 'topfive'],
  'Business': ['logointro', 'business', 'product', 'sale', 'realestate', 'carshow', 'news', 'podcast'],
  'Style': ['giantword', 'motivation', 'quote', 'fashion', 'gym', 'matchday', 'dance', 'nightout', 'lyrics', 'gaming'],
};

const _soft = {'in': 'fade', 'out': 'fade'};
String _f(String name) => 'asset:$name';
Map<String, Object?> _t(String font, double size, String color, [Map<String, Object?> more = const {}]) =>
    {'font': font.isEmpty ? '' : _f(font), 'bold': font.isEmpty, 'size': size, 'color': color, 'in': 'fade', 'out': 'fade', ...more};

void _birthday(TemplateKit k) {
  const party = ['#FF5D8F', '#FFD23F', '#3BCEAC', '#6C63FF', '#FF8C42'];
  k.background({'type': 'gradient', 'from': '#FF7EB3', 'to': '#FFC371'}, pattern: 'burst', style: {'color': '#33FFFFFF', 'count': 14});
  final n = k.count(5);
  for (var i = 0; i < n; i++) {
    i == 0
        ? k.scene(i, 3.4, w: .74, h: .42, y: .06, turn: -3, frame: {'radius': .08, 'border': .035, 'color': '#FFFFFF', 'shadow': .5})
        : k.scene(i, 2.4, w: .84, h: .62, y: i.isOdd ? .05 : -.04, turn: i.isOdd ? 3 : -3, frame: {'radius': .07, 'border': .03, 'color': i.isOdd ? '#FFF3B0' : '#FFFFFF', 'shadow': .5});
    k.cut(i.isOdd ? 'drop' : 'push', .45);
  }
  k.shape(0, 'confetti', {'colors': party, 'count': 60, 'loop': 'float'}, until: k.last, z: 1, opacity: .95);
  k.text(0, k.word(0), _t('TitanOne', .15, '#FFFFFF', {'stroke': .07, 'strokeColor': '#6C2BD9', 'in': 'pop', 'loop': 'wiggle'}), y: -.32);
  k.text(0, k.word(1), _t('Pacifico', .15, '#6C2BD9', {'in': 'zoom'}), at: .7, y: .36);
  for (final (e, x, y, at) in const [('🎈', -.36, -.14, .3), ('🎈', .37, .3, .6), ('🎂', -.33, .36, .9)]) {
    k.emoji(0, e, x: x, y: y, at: at, size: .24, style: const {'in': 'slideUp', 'loop': 'float'});
  }
  k.text(1, k.word(2), _t('TitanOne', .1, '#FFFFFF', {'box': '#6C2BD9', 'radius': .5, 'in': 'slideUp'}), y: .4);
  k.emoji(1, '🎉', x: .36, y: -.32, size: .22, at: .3);
  if (k.last > 2) k.emoji(2, '🎁', x: -.35, y: .34, size: .24, at: .3);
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
    if (i <= 3) k.shape(i, 'badge', {'color': const ['#E63946', '#2A9D8F', '#F4A261'][i % 3], 'in': 'spin'}, at: .25, w: .36, h: .36 * k.canvas, x: i.isOdd ? -.27 : .27, y: .3, z: 4);
    if (i <= 3) k.text(i, word, _t('Righteous', .075, '#FFFFFF', {'in': 'pop'}), at: .4, x: i.isOdd ? -.27 : .27, y: .3, turn: i.isOdd ? -10 : 10);
    k.emoji(i, const ['📸', '🗺️', '🌊', '🏔️'][i % 4], at: .5, x: i.isOdd ? .33 : -.33, y: -.33, size: .2);
  }
  k.text(k.last, k.word(4), _t('Lobster', .14, '#FFFFFF', {'shadow': .2, 'in': 'zoom'}), at: .3, y: .32);
  k.shape(k.last, 'rect', {'color': '#00000000', 'color2': '#99000000'}, h: .4, y: .3, z: 1);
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
  k.shape(k.last, 'rect', {'color': '#CC101010', ..._soft}, z: 2, h: .28, y: .28);
  k.text(k.last, k.word(4), _t('Anton', .15, yellow, {'caps': true, 'in': 'type', 'animSec': .9, 'out': 'none'}), at: .2, y: .28);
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
  k.text(0, k.word(0), _t('AbrilFatface', .23, '#F2F0EC', {'in': 'slideDown', 'animSec': .9, 'spacing': .02}), y: -.36);
  k.shape(0, 'rect', {'color': '#F2F0EC', ..._soft}, w: .84, h: .0015, y: .36, at: .5);
  k.text(0, k.word(1), _t('', .035, '#F2F0EC', {'spacing': .35, 'bold': false, 'caps': true}), at: .5, y: .39, x: -.25);
  for (var i = 1; i <= k.last; i++) {
    final odd = i.isOdd;
    k.text(i, i == k.last ? k.word(4) : k.word(2 + (i - 1) % 2), _t('AbrilFatface', .08, '#161616', {'in': odd ? 'slideRight' : 'slideLeft', 'animSec': .8}),
        at: .3, x: odd ? -.08 : .08, y: odd ? .4 : -.4);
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
  k.background({'type': 'gradient', 'from': '#2B2D42', 'to': '#0A0A12'}, pattern: 'burst', style: {'color': '#22FFB703', 'count': 16});
  final n = k.count(4);
  for (var i = 0; i < n; i++) {
    k.scene(i, i == 0 ? 3.2 : 2.8, w: .82, h: .82 * k.canvas, y: i == 0 ? -.05 : -.1, frame: {'radius': i.isEven ? .5 : .08, 'shadow': .6}, zoom: i.isEven ? .06 : -.06);
    k.cut(const ['spin', 'swirl', 'zoom'][i % 3], .6);
  }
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
    k.cut('dissolve', 1.4);
  }
  k.grade(0, k.last, effect: 'sunRays', mix: .4);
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
  k.background({'type': 'solid', 'color': '#FFE66D'}, pattern: 'dots', style: {'color': '#331A1A2E', 'gap': .09, 'dot': .16});
  final n = k.count(4);
  for (var i = 0; i < n; i++) {
    i == n - 1 ? k.scene(i, 3, w: .52, h: .74, x: -.2, frame: {'radius': .06, 'border': .02, 'color': '#1A1A2E'}, turn: -3) : k.scene(i, i == 0 ? 2.4 : 1.3, zoom: .1, filter: 'vivid', much: .4);
    k.cut(i == n - 2 ? 'iris' : 'push', .35);
  }
  const cam = 0;
  k.shape(cam, 'corners', {'color': '#FFFFFF', 'stroke': .012, 'length': .14}, w: .9, h: .86);
  k.shape(cam, 'circle', {'color': '#FF3B30', 'loop': 'flash'}, w: .022, h: .022 * k.canvas, x: -.4, y: -.37);
  k.text(cam, k.word(0), _t('', .05, '#FFFFFF', {'shadow': .2, 'in': 'none'}), x: -.35, y: -.37);
  k.shape(cam, 'ring', {'color': '#CCFFFFFF', 'stroke': .02, 'loop': 'pulse'}, w: .1, h: .1 * k.canvas);
  for (var i = 1; i < k.last; i++) {
    if (i > 1) break;
    k.shape(i, 'slant', {'color': '#FF6B6B', 'lean': .25, 'in': 'slideRight', 'animSec': .3}, w: .5, h: .2, x: -.2, y: .33);
    k.text(i, k.word(1), _t('Bangers', .15, '#FFFFFF', {'in': 'slideRight', 'animSec': .35}), x: -.2, y: .33, z: 6);
  }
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
    k.over(s + 2, i * 2 + 1, w: 1, h: .497, y: .2515, filter: 'vivid', much: .35, style: const {'in': 'slideUp', 'animSec': .4});
    for (final (n, word, y) in [(s, 0, .37), (s + 1, 1, .37), (s + 2, 0, -.05), (s + 2, 1, .06)]) {
      k.text(n, k.word(word), _t('Anton', n == s + 2 ? .07 : .13, word == 0 ? '#FFFFFF' : '#111111', {'box': word == 0 ? '#D9111111' : '#F20BE881', 'radius': .15, 'in': 'pop'}),
          y: y, at: n == s + 1 ? .5 : .15, z: word + 5);
    }
    k.shape(s + 2, 'rect', {'color': '#0BE881', 'in': 'slideRight'}, h: .006, z: 4, at: .2);
  }
  k.text(k.last, k.word(2), _t('PermanentMarker', .1, '#0BE881', {'in': 'zoom', 'stroke': .06, 'strokeColor': '#111111', 'loop': 'wiggle'}), at: .9, y: .4, z: 8);
}

void _slideshow(TemplateKit k) {
  k.background({'type': 'gradient', 'from': '#E9DFCF', 'to': '#D3C1A5'}, pattern: 'grid', style: {'color': '#22705A3A', 'gap': .06, 'stroke': .004});
  final n = k.count(6);
  const turns = [-5.0, 4.0, -2.0, 6.0, -4.0, 2.0];
  for (var i = 0; i < n; i++) {
    k.scene(i, 2.6, w: .78, h: .5, y: i == 0 ? .04 : -.02, turn: turns[i % 6], frame: {'border': .045, 'color': '#FFFFFF', 'shadow': .7}, filter: i % 3 == 1 ? 'sepia' : 'film', much: i % 3 == 1 ? .6 : .4);
    k.cut(const ['drop', 'slide', 'dissolve'][i % 3], .6);
    k.shape(i, 'tape', {'color': '#F0E2A0', 'in': 'fade'}, w: .26, h: .035, x: i.isEven ? .02 : -.04, y: (i == 0 ? .04 : -.02) - .262, turn: turns[i % 6] + (i.isEven ? 3 : -4), z: 4, at: .3);
  }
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
  k.background({'type': 'gradient', 'from': green, 'to': '#081C15'}, pattern: 'snow', style: {'color': '#88FFFFFF', 'count': 70, 'seed': 3});
  final n = k.count(5);
  for (var i = 0; i < n; i++) {
    i == 0
        ? k.scene(i, 3.6, w: .8, h: .48, y: .13, frame: {'radius': .05, 'border': .025, 'color': gold, 'shadow': .5}, filter: 'warm', much: .5)
        : k.scene(i, 2.7, w: .9, h: .78, y: .02, frame: {'radius': .04, 'border': .015, 'color': '#FFFFFF'}, filter: 'warm', much: .4, zoom: .04);
    k.cut(i.isEven ? 'dissolve' : 'iris', .8);
  }
  k.shape(0, 'snow', {'color': '#FFFFFF', 'count': 30, 'loop': 'float'}, until: k.last, z: 6);
  k.text(0, k.word(0), _t('Pacifico', .125, '#FFFFFF', {'shadow': .2, 'in': 'zoom', 'animSec': .9}), at: .3, y: -.35);
  k.text(0, k.word(1), _t('CaveatBrush', .07, gold), at: .8, y: -.17);
  k.emoji(0, '🎄', x: -.35, y: .37, size: .28, at: .6);
  k.emoji(0, '🎁', x: .34, y: .39, size: .2, at: .8);
  for (var i = 1; i <= k.last; i++) {
    k.shape(i, 'rect', {'color': red, 'color2': '#7F0E12', 'in': 'slideRight'}, h: .085, y: .385, z: 3, at: .2);
    k.shape(i, 'stars', {'colors': [gold, '#FFFFFF'], 'count': 26, 'seed': i, 'loop': 'flash'}, h: .14, y: -.43, z: 4);
  }
  k.text(k.last > 1 ? 1 : 0, k.word(2), _t('Pacifico', .085, '#FFFFFF', {'in': 'slideLeft'}), at: .4, y: .385);
  k.text(k.last, k.word(3), _t('Pacifico', .08, gold, {'in': 'pop'}), at: .4, y: .385);
}

// ------------------------------------------------------------------ added on 27 December 2026

/// A Bible verse that writes itself under opening clouds, on a dark card with a golden edge.
void _bibleVerse(TemplateKit k) {
  const gold = '#E8C473';
  final n = k.count(3);
  for (var i = 0; i < n; i++) {
    k.scene(i, i == 0 ? 4.2 : 4, filter: 'lastLight', much: .8, zoom: i.isEven ? .1 : -.1);
    k.cut('breathe', 1);
  }
  k.grade(0, 0, effect: 'openSky', mix: .8);
  if (k.last > 0) k.grade(1, k.last, effect: 'goldDust', mix: .7);
  k.shape(0, 'rect', {'color': '#A0070A14', 'radius': .06, ..._soft}, until: k.last, w: .86, h: .46, y: .08, z: 3);
  k.shape(0, 'outline', {'color': gold, 'stroke': .006, 'radius': .06, ..._soft}, until: k.last, w: .82, h: .435, y: .08, z: 4);
  k.shape(0, 'cross', {'color': gold, 'in': 'fade', 'animSec': 1}, until: k.last, w: .15, h: .11, y: -.085, z: 5);
  k.text(0, k.word(0), _t('DMSerif', .068, '#FFFFFF', {'wordIn': 'fade', 'wide': .74, 'in': 'none'}), at: .4, y: .07, until: k.last);
  k.text(0, k.word(1), _t('Limelight', .05, gold, {'in': 'fade', 'animSec': 1.2}), at: 2.2, y: .245, until: k.last);
}

/// Sunrise: the picture stands in an arch, the sun climbs behind the words.
void _morningPrayer(TemplateKit k) {
  k.background({'type': 'gradient', 'from': '#FFD9A0', 'to': '#F7A072'}, pattern: 'burst', style: {'color': '#30FFFFFF', 'count': 18});
  final n = k.count(3);
  for (var i = 0; i < n; i++) {
    k.scene(i, 3.8, w: .78, h: .52, y: -.12, frame: {'radius': .5, 'border': .02, 'color': '#FFFFFF', 'shadow': .4}, filter: 'goldenHour', much: .5, zoom: .06);
    k.cut('sunFlare', .9);
  }
  k.grade(0, 0, effect: 'sunriseSky', mix: .75);
  k.shape(0, 'wave', {'color': '#FFF3DC', 'waves': 1.5}, until: k.last, h: .36, y: .33, z: 1);
  k.text(0, k.word(0), _t('Pacifico', .12, '#B4532A', {'in': 'slideUp', 'animSec': 1}), y: .235, until: k.last);
  for (var i = 0; i < n; i++) {
    k.text(i, k.word(1 + i % 3), _t('Kanit', .056, '#6B3A22', {'wordIn': 'slide', 'in': 'none'}), at: .5, y: .36);
  }
  k.shape(0, 'petals', {'colors': ['#FFFFFF', '#FFE3C2'], 'count': 26, 'loop': 'float'}, until: k.last, z: 6, opacity: .8);
}

/// Three thanks, each with its own picture that falls onto the page, then a big Amen.
void _thankYouGod(TemplateKit k) {
  const ink = '#2B3A55';
  k.background({'type': 'solid', 'color': '#EEF3FA'}, pattern: 'dots', style: {'color': '#D5E0F0', 'gap': .06, 'dot': .16});
  final n = k.count(4);
  for (var i = 0; i < n; i++) {
    final end = i == n - 1;
    end
        ? k.scene(i, 3.6, filter: 'airy', much: .7, zoom: .08)
        : k.scene(i, 2.8, w: .7, h: .5, x: i.isEven ? -.08 : .08, y: .1, turn: i.isEven ? -5 : 5, frame: {'border': .05, 'color': '#FFFFFF', 'shadow': .6}, filter: 'silk', much: .6);
    k.cut(end ? 'dissolve' : 'stackCards', .6);
  }
  if (n > 1) k.text(0, k.word(0), _t('Satisfy', .15, ink, {'in': 'fade', 'animSec': .9}), y: -.36, until: n - 2);
  for (var i = 0; i < n - 1; i++) {
    k.text(i, k.word(1 + i % 3), _t('Barlow', .062, '#FFFFFF', {'box': '#4C7BD9', 'boxMode': 'line', 'radius': .4, 'in': 'slideUp'}), at: .5, y: -.23);
    k.emoji(i, const ['🙏', '🕊️', '☀️'][i % 3], x: i.isEven ? .33 : -.33, y: .37, at: .7, size: .2, style: const {'in': 'pop', 'loop': 'float'});
  }
  k.grade(k.last, k.last, effect: 'whiteDoves');
  k.text(k.last, k.word(4), _t('Satisfy', .24, '#FFFFFF', {'fx': 'glow', 'glowColor': '#FFD98A', 'in': 'zoom', 'animSec': 1}), at: .3);
}

/// 3, 2, 1 over the best moments, then the year in fireworks.
void _newYear(TemplateKit k) {
  const gold = '#FFD67A';
  final n = k.count(5);
  for (var i = 0; i < n; i++) {
    i < n - 1 ? k.scene(i, 1.15, filter: 'midnightToast', zoom: .18) : k.scene(i, 5, filter: 'champagne', zoom: .06);
    k.cut(i == n - 2 ? 'flash' : 'snapSteps', .3);
  }
  // The numbers count down to the last scene, however many pictures there are.
  final numbers = [k.word(0), k.word(1), k.word(2)];
  for (var i = 0; i < 3 && i < n - 1; i++) {
    final scene = n - 1 - math.min<int>(3, n - 1) + i;
    k.shape(scene, 'ring', {'color': gold, 'stroke': .02, 'in': 'zoom', 'animSec': .3}, w: .74, h: .74 * k.canvas, z: 4);
    k.text(scene, numbers[i], _t('Anton', .52, '#FFFFFF', {'in': 'zoom', 'animSec': .22, 'out': 'none', 'shadow': .1}));
  }
  k.text(0, k.word(3), _t('Barlow', .055, gold, {'spacing': .3, 'caps': true}), y: -.38, until: math.max<int>(0, n - 2));
  k.grade(k.last, k.last, effect: 'fireworks');
  k.text(k.last, k.word(4), _t('Limelight', .105, gold, {'fx': 'shimmer', 'in': 'slideDown', 'animSec': .8}), at: .2, y: -.15);
  k.text(k.last, k.word(5), _t('Monoton', .27, '#FFFFFF', {'fx': 'neon', 'glowColor': '#FF9D2E', 'in': 'pop'}), at: .7, y: .03);
  k.text(k.last, k.word(6), _t('Satisfy', .09, '#FFFFFF', {'shadow': .2, 'in': 'fade'}), at: 1.5, y: .24);
  k.shape(k.last, 'confetti', {'colors': [gold, '#FFFFFF', '#FF6B6B', '#7CC6FF'], 'count': 70, 'in': 'slideDown', 'loop': 'float'}, at: .4, z: 7);
}

/// Pictures grow into a full page: first one, then four, then a wall with a name plate.
void _memories(TemplateKit k) {
  k.background({'type': 'solid', 'color': '#22252B'});
  final n = k.count(3);
  k.scene(0, 2.6, w: .96, h: .97, frame: {'radius': .04}, filter: 'romance', much: .5, zoom: .08);
  k.cut('zoomOutBack', .6);
  for (var i = 1; i < n; i++) {
    final a = i.isOdd;
    k.scene(i, 3.4, w: .465, h: a ? .62 : .335, x: -.2425, y: a ? -.17 : -.315, frame: {'radius': .05}, filter: 'romance', much: .4);
    final boxes = a
        ? const [(.2425, -.315, .465, .335), (.2425, .02, .465, .305), (0.0, .33, .95, .305)]
        : const [(.2425, -.17, .465, .62), (-.2425, .02, .465, .305), (0.0, .33, .95, .305)];
    for (final (j, b) in boxes.indexed) {
      k.over(i, i + j + 1, x: b.$1, y: b.$2, w: b.$3, h: b.$4, at: .25 + .22 * j, frame: {'radius': .05}, filter: 'romance', much: .4, style: {'in': const ['slideDown', 'slideLeft', 'slideUp'][j], 'animSec': .45});
    }
    k.cut('slidePanels', .7);
  }
  k.text(0, k.word(0), _t('Shrikhand', .17, '#FFFFFF', {'shadow': .16, 'in': 'pop'}), y: .3);
  k.text(k.last, k.word(1), _t('Kanit', .07, '#22252B', {'box': '#FFFFFF', 'radius': .3, 'in': 'zoom'}), at: 1.2);
}

/// A tear-off calendar: every picture is a day with its number on red.
void _calendar(TemplateKit k) {
  k.background({'type': 'solid', 'color': '#E9E2D6'});
  final n = k.count(5);
  for (var i = 0; i < n; i++) {
    k.scene(i, 2.4, w: .84, h: .5, y: -.055, frame: {'shadow': .3}, filter: 'postcard', much: .35, zoom: .05);
    k.cut('pageFold', .55);
    k.text(i, k.word(1 + i % 5), _t('PassionOne', .23, '#2B2B2B', {'in': 'slideDown', 'animSec': .3, 'out': 'none'}), at: .25, x: -.24, y: .315);
    k.text(i, k.word(6 + i % 5), _t('GochiHand', .085, '#C8322B', {'wordIn': 'type', 'in': 'none', 'wide': .5, 'align': 'left'}), at: .6, x: .17, y: .315);
  }
  k.shape(0, 'rect', {'color': '#FFFFFF', 'radius': .03}, until: k.last, w: .92, h: .88, y: .0, z: 0);
  k.shape(0, 'rect', {'color': '#C8322B'}, until: k.last, w: .92, h: .13, y: -.385, z: 3);
  k.text(0, k.word(0), _t('Staatliches', .15, '#FFFFFF', {'spacing': .08}), until: k.last, y: -.385);
  for (final x in const [-.3, -.1, .1, .3]) {
    k.shape(0, 'ring', {'color': '#6B6B6B', 'stroke': .16}, until: k.last, w: .05, h: .055, x: x, y: -.45, z: 4);
  }
  k.shape(0, 'grid', {'color': '#D8CFC0', 'gap': .16, 'stroke': .01}, until: k.last, w: .84, h: .19, y: .32, z: 1);
}

/// Christmas: a window with snow, a string of lights and a gift that opens.
void _christmas(TemplateKit k) {
  const red = '#B3202A';
  k.background({'type': 'solid', 'color': '#0F3D2E'}, pattern: 'snow', style: {'color': '#33FFFFFF', 'count': 60});
  final n = k.count(4);
  for (var i = 0; i < n; i++) {
    k.scene(i, i == 0 ? 3.2 : 2.7, w: .8, h: .6, y: .02, frame: {'radius': .04, 'border': .035, 'color': i.isEven ? '#FFFFFF' : '#E9C46A', 'shadow': .5}, filter: 'hollyRed', much: .6, zoom: .06);
    k.cut('snowBurst', .8);
  }
  k.grade(0, k.last, effect: 'christmasLights');
  k.text(0, k.word(0), _t('GreatVibes', .2, '#FFFFFF', {'fx': 'glow', 'glowColor': '#E9C46A', 'in': 'fade', 'animSec': 1}), y: -.355, until: k.last);
  k.shape(0, 'rect', {'color': red}, until: k.last, h: .13, y: .435, z: 3);
  k.shape(0, 'rect', {'color': '#E9C46A'}, until: k.last, h: .008, y: .368, z: 4);
  for (var i = 0; i < n; i++) {
    k.text(i, k.word(1 + i % 3), _t('Boogaloo', .09, '#FFFFFF', {'in': 'pop'}), at: .4, y: .43);
    k.emoji(i, const ['🎄', '🎁', '⭐', '🦌'][i % 4], x: i.isEven ? -.36 : .36, y: .3, at: .5, size: .22, style: const {'in': 'pop', 'loop': 'wiggle'});
  }
}

/// A strip of film runs through a projector, with small notes between the pictures.
void _filmStrip(TemplateKit k) {
  final n = k.count(5);
  for (var i = 0; i < n; i++) {
    k.scene(i, 2.5, w: .78, h: .44, filter: 'kodak64', frame: {'radius': .03});
    k.cut('filmRoll', .8);
  }
  k.background({'type': 'solid', 'color': '#14110F'});
  for (final x in const [-.445, .445]) {
    k.shape(0, 'film', {'color': '#241E1A'}, until: k.last, w: .095, x: x, z: 3);
  }
  k.over(0, 1, w: .78, h: .24, y: -.37, until: 0, frame: {'radius': .03}, filter: 'silver');
  k.over(0, 2, w: .78, h: .24, y: .37, until: 0, frame: {'radius': .03}, filter: 'silver');
  for (var i = 1; i < n; i++) {
    k.over(i, i - 1, w: .78, h: .24, y: -.37, frame: {'radius': .03}, filter: 'silver');
    k.over(i, i + 1, w: .78, h: .24, y: .37, frame: {'radius': .03}, filter: 'silver');
  }
  k.grade(0, k.last, effect: 'dustScratches', mix: .8);
  k.text(0, k.word(0), _t('Limelight', .13, '#F4E3C1', {'in': 'fade', 'shadow': .2}), at: .2);
  for (var i = 1; i < n; i++) {
    k.text(i, k.word(1 + (i - 1) % 3), _t('SpecialElite', .056, '#14110F', {'box': '#F4E3C1', 'boxMode': 'line', 'radius': .05, 'in': 'type', 'animSec': .8}), at: .5, y: .19);
  }
}

/// The video shows only through one giant word; then the word opens.
void _giantWord(TemplateKit k) {
  final n = k.count(4);
  for (var i = 0; i < n; i++) {
    k.scene(i, i == n - 1 ? 3 : 2.2, filter: 'punchy', much: .6, zoom: .14);
    k.cut(i.isEven ? 'punchHole' : 'neonSweep', .5);
  }
  for (var i = 0; i < n; i++) {
    final letters = k.word(i % 4);
    if (i == n - 1) {
      k.text(i, k.word(4), _t('Barlow', .06, '#FFFFFF', {'spacing': .2, 'caps': true, 'shadow': .2, 'in': 'slideUp'}), at: .5, y: .4);
      k.text(i, letters, _t('Anton', .3, '#FFFFFF', {'box': '#111111', 'boxMode': 'outline', 'radius': .04, 'caps': true, 'in': 'pop'}), at: .1);
      continue;
    }
    // The letters are cut out of a board that covers everything.
    k.text(i, letters, _t('Anton', letters.length > 5 ? .42 : .52, '#FFFFFF', {'box': const ['#FFFFFF', '#FF4B2B', '#101010'][i % 3], 'boxMode': 'reverse', 'radius': 0, 'caps': true, 'in': 'none', 'out': 'none'}), z: 6);
    for (final s in const [-1, 1]) {
      k.shape(i, 'rect', {'color': const ['#FFFFFF', '#FF4B2B', '#101010'][i % 3]}, h: .345, y: s * .3275, z: 5);
    }
  }
}

/// A logo or name lands in light, a line draws itself, and the work follows in three windows.
void _logoIntro(TemplateKit k) {
  k.background({'type': 'gradient', 'from': '#0B1020', 'to': '#1B2A55'}, pattern: 'grid', style: {'color': '#18FFFFFF', 'gap': .08, 'stroke': .004});
  final n = k.count(3);
  k.scene(0, 3.2, w: .36, h: .36 * k.canvas, y: -.1, frame: {'radius': .5, 'border': .03, 'color': '#FFFFFF', 'shadow': .6}, style: {'in': 'zoom', 'animSec': .6});
  k.cut('neonSweep', .6);
  for (var i = 1; i < n; i++) {
    k.scene(i, 2.6, w: .3, h: .7, x: -.32, frame: {'radius': .04}, filter: 'tealOrange', much: .5);
    k.over(i, i + 1, w: .3, h: .7, at: .15, frame: {'radius': .04}, filter: 'tealOrange', much: .5, style: {'in': 'slideUp'});
    k.over(i, i + 2, w: .3, h: .7, x: .32, at: .3, frame: {'radius': .04}, filter: 'tealOrange', much: .5, style: {'in': 'slideUp'});
    k.cut('colourBars', .6);
  }
  k.grade(0, 0, effect: 'lensFlare', mix: .8);
  k.shape(0, 'ring', {'color': '#4F8CFF', 'color2': '#FF4D8D', 'stroke': .03, 'in': 'spin', 'loop': 'pulse'}, w: .44, h: .44 * k.canvas, y: -.1, z: 2);
  k.text(0, k.word(0), _t('RussoOne', .125, '#FFFFFF', {'fx': 'shimmer', 'color': '#BFD4FF', 'in': 'slideUp', 'animSec': .6}), at: .5, y: .24);
  k.shape(0, 'rect', {'color': '#4F8CFF', 'color2': '#FF4D8D', 'across': true, 'in': 'slideRight'}, at: .8, w: .42, h: .008, y: .335);
  k.text(0, k.word(1), _t('Barlow', .05, '#B9C6E6', {'in': 'fade'}), at: 1.1, y: .39);
  k.text(k.last, k.word(2), _t('RussoOne', .075, '#FFFFFF', {'in': 'slideUp'}), at: .5, y: .42);
}

/// Baby: soft clouds, a moon and a little name card.
void _baby(TemplateKit k) {
  k.background({'type': 'gradient', 'from': '#CFE8FF', 'to': '#FCE3EF'}, pattern: 'stars', style: {'color': '#FFFFFF', 'count': 46});
  final n = k.count(4);
  for (var i = 0; i < n; i++) {
    k.scene(i, 3, w: .72, h: .72 * k.canvas, y: -.09, frame: {'radius': .5, 'border': .035, 'color': '#FFFFFF', 'shadow': .3}, filter: 'porcelain', much: .5, zoom: .05);
    k.cut('bokehDots', .8);
  }
  k.shape(0, 'wave', {'color': '#FFFFFF', 'waves': 3.0}, until: k.last, h: .3, y: .38, z: 1);
  k.text(0, k.word(0), _t('Sniglet', .11, '#6F9BD8', {'fx': 'halo', 'glowColor': '#FFFFFF', 'in': 'pop'}), until: k.last, y: -.385);
  k.text(0, k.word(1), _t('GreatVibes', .19, '#E07A9F', {'in': 'zoom', 'animSec': .8}), at: .5, until: k.last, y: .2);
  for (var i = 0; i < n; i++) {
    k.text(i, k.word(2 + i % 3), _t('Boogaloo', .07, '#5B6B8C', {'in': 'slideUp'}), at: .6, y: .35);
    k.emoji(i, const ['🧸', '🍼', '👣', '🌙'][i % 4], x: i.isEven ? .36 : -.36, y: .1, at: .4, size: .2, style: const {'in': 'pop', 'loop': 'float'});
  }
}

/// Love: two halves of the screen that meet, hearts and a handwritten letter.
void _love(TemplateKit k) {
  k.background({'type': 'solid', 'color': '#3A0B1E'}, pattern: 'hearts', style: {'color': '#50FF7A9C', 'count': 40});
  final n = k.count(4);
  for (var i = 0; i < n; i++) {
    if (i == n - 1) {
      k.scene(i, 3.8, filter: 'rose', zoom: .08, mask: {'type': 'heart', 'w': .92, 'h': .92, 'feather': .02});
    } else {
      k.scene(i, 2.8, w: .47, h: .74, x: -.245, frame: {'radius': .06}, filter: 'rose', much: .6);
      k.over(i, i + 1, w: .47, h: .74, x: .245, y: 0, frame: {'radius': .06}, filter: 'rose', much: .6, style: {'in': 'slideLeft', 'animSec': .6});
    }
    k.cut('heartZoom', .8);
  }
  k.text(0, k.word(0), _t('Courgette', .11, '#FFFFFF', {'box': '#D92B57', 'radius': .9, 'in': 'pop'}), at: .5, until: math.max<int>(0, k.last - 1));
  k.text(0, k.word(1), _t('Satisfy', .08, '#FFC9D6', {'in': 'fade'}), at: .9, y: .43, until: math.max<int>(0, k.last - 1));
  k.text(k.last, k.word(2), _t('GreatVibes', .19, '#FFFFFF', {'fx': 'glow', 'glowColor': '#FF6B93', 'in': 'fade', 'animSec': 1.2}), at: .4, y: .38);
  k.grade(k.last, k.last, effect: 'floatingHearts');
}

/// Graduation: a diploma with ribbon, the year in the middle, hats in the air.
void _graduation(TemplateKit k) {
  const navy = '#14213D', gold = '#FCA311';
  k.background({'type': 'solid', 'color': navy}, pattern: 'stripes', style: {'color': '#0CFFFFFF', 'gap': .08});
  final n = k.count(4);
  for (var i = 0; i < n; i++) {
    k.scene(i, 2.8, w: .76, h: .5, y: i.isEven ? -.14 : .14, turn: i.isEven ? -2 : 2, frame: {'border': .03, 'color': '#FFFFFF', 'shadow': .5}, filter: 'magazine', much: .4, zoom: .06);
    k.cut('bookOpen', .7);
    final y = i.isEven ? .27 : -.27;
    k.text(i, k.word(1 + i % 4), _t('AbrilFatface', i == 0 ? .17 : .1, i == 0 ? gold : '#FFFFFF', {'in': 'slideUp', if (i == 0) 'fx': 'shimmer'}), at: .3, y: y);
  }
  k.text(0, k.word(0), _t('Barlow', .055, '#FFFFFF', {'spacing': .24, 'caps': true, 'in': 'fade'}), at: .6, y: .39);
  k.shape(0, 'badge', {'color': gold, 'in': 'spin'}, at: .5, w: .2, h: .2 * k.canvas, x: .33, y: .1, z: 4);
  k.emoji(0, '🎓', at: .7, x: .33, y: .1, size: .14);
  k.shape(k.last, 'confetti', {'colors': [gold, '#FFFFFF', '#E63946'], 'count': 70, 'in': 'slideDown', 'loop': 'float'}, z: 7);
}

/// Sale: price stickers and slanted colours for a shop.
void _sale(TemplateKit k) {
  k.background({'type': 'gradient', 'from': '#FF2E63', 'to': '#FF7A18'}, pattern: 'dots', style: {'color': '#30FFFFFF', 'gap': .07, 'dot': .24});
  final n = k.count(4);
  for (var i = 0; i < n; i++) {
    k.scene(i, 2.1, w: .86, h: .56, y: .05, frame: {'radius': .06, 'shadow': .5}, filter: 'clearDay', much: .6, zoom: .1);
    k.cut(i.isEven ? 'triangles' : 'checker', .45);
    if (i > 0) {
      k.shape(i, 'badge', {'color': '#FFE600', 'in': 'spin', 'loop': 'wiggle'}, at: .2, w: .38, h: .38 * k.canvas, x: i.isOdd ? .28 : -.28, y: -.2, z: 4);
      k.text(i, k.word(2 + (i - 1) % 3), _t('BowlbyOne', .085, '#D3003F', {'in': 'pop'}), at: .3, x: i.isOdd ? .28 : -.28, y: -.2, turn: i.isOdd ? 8 : -8);
    }
  }
  k.shape(0, 'slant', {'color': '#FFFFFF', 'in': 'slideRight'}, until: k.last, w: .96, h: .13, y: -.37, z: 3);
  k.text(0, k.word(0), _t('BowlbyOne', .13, '#D3003F', {'caps': true, 'in': 'slideRight', 'loop': 'pulse'}), until: k.last, y: -.37);
  k.text(0, k.word(1), _t('AlfaSlab', .26, '#FFE600', {'stroke': .05, 'strokeColor': '#D3003F', 'in': 'zoom', 'animSec': .3}), at: .3, y: .05, turn: -7);
  k.shape(0, 'rect', {'color': '#111111'}, until: k.last, h: .1, y: .45, z: 3);
  k.text(0, k.word(5), _t('Kanit', .058, '#FFFFFF', {'loop': 'pulse'}), until: k.last, y: .45);
}

/// An invitation: ticket edge, date in a circle, where and when.
void _invitation(TemplateKit k) {
  const deep = '#2D1B4E', mint = '#7FFFD4';
  k.background({'type': 'gradient', 'from': deep, 'to': '#5B2A86'});
  final n = k.count(3);
  for (var i = 0; i < n; i++) {
    k.scene(i, 3.4, h: .56, y: -.22, filter: 'clubLight', much: .45, zoom: .1);
    k.cut('zigzag', .6);
  }
  k.shape(0, 'torn', {'color': deep}, until: k.last, h: .1, y: .07, z: 2);
  k.shape(0, 'outline', {'color': mint, 'stroke': .006, 'radius': .08}, until: k.last, w: .9, h: .4, y: .27, z: 3);
  k.shape(0, 'circle', {'color': '#FF4D8D', 'in': 'pop'}, until: k.last, at: .4, w: .3, h: .3 * k.canvas, x: .3, y: .03, z: 4);
  k.text(0, k.word(1), _t('PassionOne', .1, '#FFFFFF', {'in': 'pop'}), until: k.last, at: .5, x: .3, y: .03, turn: 8);
  k.text(0, k.word(0), _t('Bungee', .1, '#FFFFFF', {'fx': 'retro', 'in': 'slideUp', 'wide': .8}), until: k.last, y: .2, x: -.02);
  k.text(0, k.word(2), _t('Prompt', .052, mint, {'in': 'fade'}), until: k.last, at: .8, y: .33);
  k.text(0, k.word(3), _t('Prompt', .046, '#E8DDF5', {'in': 'fade'}), until: k.last, at: 1.1, y: .4);
  k.grade(0, 0, effect: 'balloonsUp');
}

/// Coffee and bakery: chalk board with a menu that writes itself.
void _cafe(TemplateKit k) {
  k.background({'type': 'solid', 'color': '#23302B'}, pattern: 'grid', style: {'color': '#0CFFFFFF', 'gap': .2, 'stroke': .004});
  final n = k.count(4);
  for (var i = 0; i < n; i++) {
    k.scene(i, 2.7, w: .62, h: .4, x: i.isEven ? .13 : -.13, y: -.15, turn: i.isEven ? 3 : -3, frame: {'radius': .5, 'border': .015, 'color': '#F3E9D8'}, filter: 'cocoa', much: .5, zoom: .08);
    k.cut('brushStroke', .7);
    k.text(i, k.word(1 + i % 4), _t('GochiHand', .1, '#F3E9D8', {'in': 'type', 'animSec': .8}), at: .3, y: .17);
    k.shape(i, 'brush', {'color': '#C98B4E', 'in': 'slideRight', 'seed': 5 + i}, at: .5, w: .46, h: .035, y: .24, opacity: .8);
  }
  k.text(0, k.word(0), _t('Lobster', .13, '#C98B4E', {'in': 'fade'}), until: k.last, y: -.41);
  k.text(0, k.word(5), _t('CaveatBrush', .07, '#F3E9D8', {'in': 'fade'}), until: k.last, at: 1, y: .4);
  k.emoji(0, '☕', until: k.last, x: -.36, y: .31, size: .19, style: const {'loop': 'wiggle'});
  k.emoji(0, '🥐', until: k.last, x: .36, y: .31, size: .19, style: const {'loop': 'float'});
}

/// Match day: score board, two colours, a stamp for the winner.
void _matchDay(TemplateKit k) {
  final n = k.count(5);
  for (var i = 0; i < n; i++) {
    k.scene(i, i == 0 ? 2.4 : 1.8, filter: 'blockbuster', much: .7, zoom: i.isEven ? .16 : -.16, effect: i == 2 ? 'speedLines' : null, mix: .7);
    k.cut(const ['whipUp', 'handSwing', 'blockGlitch'][i % 3], .35);
  }
  k.shape(0, 'triangle', {'color': '#1746A2'}, h: .5, y: .25, z: 2, opacity: .92);
  k.shape(0, 'triangle', {'color': '#E63946', 'right': true}, h: .36, y: .32, z: 3, opacity: .92);
  k.text(0, k.word(0), _t('RussoOne', .16, '#FFFFFF', {'caps': true, 'in': 'slideLeft', 'animSec': .3}), at: .2, y: .3);
  if (k.last > 0) {
    k.shape(1, 'rect', {'color': '#E60B0F1A', 'radius': .2, 'in': 'slideDown'}, until: k.last, w: .92, h: .09, y: -.4, z: 4);
    k.shape(1, 'rect', {'color': '#FFD60A', 'radius': .15, 'in': 'pop'}, until: k.last, w: .26, h: .075, y: -.4, z: 5);
    k.text(1, k.word(1), _t('Staatliches', .075, '#FFFFFF', {'in': 'slideRight'}), until: k.last, x: -.3, y: -.4);
    k.text(1, k.word(2), _t('Staatliches', .075, '#FFFFFF', {'in': 'slideLeft'}), until: k.last, x: .3, y: -.4);
    k.text(1, k.word(3), _t('PassionOne', .1, '#0B0F1A', {'in': 'pop'}), until: k.last, y: -.4, z: 6);
    k.text(k.last, k.word(4), _t('BowlbyOne', .15, '#FFD60A', {'box': '#FFD60A', 'boxMode': 'outline', 'radius': .1, 'in': 'zoom', 'animSec': .25, 'shadow': .1}), at: .5, y: .26, turn: -9);
  }
}

/// Pets: paw prints, speech bubbles and a silly face.
void _pets(TemplateKit k) {
  k.background({'type': 'solid', 'color': '#FFD166'}, pattern: 'dots', style: {'color': '#FFC23C', 'gap': .16, 'dot': .3});
  final n = k.count(4);
  for (var i = 0; i < n; i++) {
    k.scene(i, 2.5, w: .84, h: .56, y: .06, turn: i.isEven ? 2 : -2, frame: {'radius': .14, 'border': .03, 'color': '#FFFFFF', 'shadow': .35}, filter: 'meadow', much: .5, zoom: .08, effect: i == 2 ? 'fisheye' : null, mix: .9);
    k.cut(i.isEven ? 'jelly' : 'splashDrops', .6);
    k.text(i, k.word(1 + i % 4), _t('Chewy', .085, '#3B2A1A', {'box': '#FFFFFF', 'radius': .8, 'in': 'pop', 'loop': 'wiggle'}), at: .4, x: i.isEven ? .12 : -.12, y: -.255);
    k.emoji(i, const ['🐾', '🦴', '🐶', '🐱'][i % 4], x: i.isEven ? -.34 : .34, y: .37, at: .5, size: .2, style: const {'in': 'pop', 'loop': 'bounce'});
  }
  k.text(0, k.word(0), _t('LuckiestGuy', .13, '#EF476F', {'stroke': .06, 'strokeColor': '#FFFFFF', 'in': 'pop'}), until: k.last, y: -.39);
}

/// A tape from the nineties: camera signs, blue screen, bad tracking.
void _throwback(TemplateKit k) {
  final n = k.count(5);
  for (var i = 0; i < n; i++) {
    k.scene(i, 2.2, filter: 'expired', much: .55, zoom: .05);
    k.cut(i.isEven ? 'vhsJump' : 'staticCut', .4);
  }
  k.grade(0, k.last, effect: 'camcorder');
  k.text(0, k.word(0), _t('VT323', .16, '#FFFFFF', {'box': '#1B2BD8', 'boxMode': 'line', 'radius': 0, 'in': 'type', 'animSec': .9}), at: .2);
  k.text(0, k.word(1), _t('VT323', .075, '#FFFFFF', {'align': 'left', 'shadow': .1, 'out': 'none', 'in': 'none'}), until: k.last, x: -.22, y: .43);
  for (var i = 1; i < n; i++) {
    k.text(i, k.word(2 + (i - 1) % 3), _t('VT323', .1, '#FFE94D', {'fx': 'glitch', 'in': 'none', 'out': 'none'}), at: .3, y: .28);
  }
  k.shape(0, 'corners', {'color': '#CCFFFFFF', 'stroke': .006, 'length': .1}, until: k.last, w: .9, h: .92, z: 4);
}

/// Night out: mirrored neon letters, laser light and a list of names.
void _nightOut(TemplateKit k) {
  k.background({'type': 'solid', 'color': '#05010C'});
  final n = k.count(6);
  for (var i = 0; i < n; i++) {
    i % 3 == 2 ? k.scene(i, 1.8, effect: 'mirrorFrames', filter: 'neonNight') : k.scene(i, 1.5, w: .9, h: .62, y: i.isEven ? -.1 : .1, frame: {'radius': .05}, filter: 'neonNight', zoom: .12);
    k.cut(const ['neonSweep', 'rgbSplit', 'radialBurst'][i % 3], .35);
  }
  k.grade(0, 1 > k.last ? k.last : 1, effect: 'laserShow');
  k.text(0, k.word(0), _t('Monoton', .15, '#FF3DDC', {'fx': 'neon', 'glowColor': '#FF3DDC', 'in': 'fade'}), y: .33, until: 1 > k.last ? k.last : 1);
  if (k.last > 2) k.text(3, k.word(1), _t('Audiowide', .1, '#19F0FF', {'fx': 'neon', 'glowColor': '#1788FF', 'in': 'zoom'}), y: -.33);
  k.text(k.last, k.word(2), _t('Righteous', .1, '#FFFFFF', {'fx': 'glow', 'glowColor': '#8B5CFF', 'in': 'slideUp'}), at: .3, y: .36);
  k.shape(k.last, 'stars', {'color': '#FFFFFF', 'count': 40, 'loop': 'flash'}, z: 6);
}

/// Podcast: a round portrait, sound waves and the sentence that matters.
void _podcast(TemplateKit k) {
  k.background({'type': 'gradient', 'from': '#1F2833', 'to': '#0B0C10'});
  final n = k.count(2);
  for (var i = 0; i < n; i++) {
    k.scene(i, 5, w: .38 / k.canvas, h: .38, x: 0, y: -.17, frame: {'radius': .5, 'border': .03, 'color': '#66FCF1', 'shadow': .5}, filter: 'studio', much: .5);
    k.cut('dissolve', .5);
    k.text(i, k.word(2 + i % 2), _t('Prompt', .062, '#FFFFFF', {'wordIn': 'fade', 'in': 'none', 'wide': .84}), at: .4, y: .25);
  }
  k.shape(0, 'ring', {'color': '#45A29E', 'stroke': .012, 'loop': 'pulse'}, until: k.last, w: .45 / k.canvas, h: .45, y: -.17, z: 1);
  k.shape(0, 'bars', {'color': '#66FCF1', 'color2': '#45A29E', 'count': 34, 'loop': 'bounce'}, until: k.last, w: .8, h: .08, y: .1, z: 3);
  k.text(0, k.word(0), _t('ArchivoBlack', .06, '#0B0C10', {'box': '#66FCF1', 'radius': .2, 'in': 'slideDown'}), until: k.last, y: -.435);
  k.text(0, k.word(1), _t('Barlow', .046, '#C5C6C7', {'in': 'fade'}), until: k.last, y: .43);
}

/// Top five: a number, a picture, a name; the list counts down.
void _topFive(TemplateKit k) {
  const c = ['#EF476F', '#F78C6B', '#FFD166', '#06D6A0', '#118AB2'];
  final n = k.count(5);
  for (var i = 0; i < n; i++) {
    k.scene(i, i == n - 1 ? 3.4 : 2.4, w: .8, h: .84, x: .1, y: .08, filter: 'vivid', much: .35, zoom: .09);
    k.cut('pushUp', .45);
    final place = math.max<int>(1, n - i);
    k.shape(i, 'rect', {'color': c[i % 5]}, w: .2, x: -.4, z: 3);
    k.text(i, '$place', _t('PassionOne', .36, '#FFFFFF', {'in': 'slideDown', 'animSec': .3, 'out': 'none', 'shadow': .06}), x: -.38, y: -.22);
    k.text(i, k.word(1 + i % 5), _t('Kanit', .08, '#FFFFFF', {'box': c[i % 5], 'boxMode': 'word', 'radius': .1, 'wordIn': 'side', 'in': 'none', 'wide': .7}), at: .35, x: .1, y: .36);
  }
  k.background({'type': 'solid', 'color': '#1B1B1E'});
  k.text(0, k.word(0), _t('Staatliches', .1, '#FFFFFF', {'in': 'fade'}), until: k.last, x: .1, y: -.43);
}

/// A story told in chat bubbles that come in one after the other.
void _chatStory(TemplateKit k) {
  k.background({'type': 'blur'});
  final n = k.count(3);
  for (var i = 0; i < n; i++) {
    k.scene(i, 4.4, w: .92, h: .4, y: -.27, frame: {'radius': .06}, zoom: .06, filter: 'silk', much: .4);
    k.cut('fingerSwipe', .7);
  }
  k.shape(0, 'rect', {'color': '#F2F2F7', 'radius': .05}, until: k.last, w: .92, h: .5, y: .22, z: 2);
  for (var i = 0; i < n; i++) {
    for (var j = 0; j < 3; j++) {
      final me = j == 1, w = k.word(1 + (i * 3 + j) % 6);
      k.text(i, w, _t('Barlow', .055, me ? '#FFFFFF' : '#1C1C1E', {'box': me ? '#3478F6' : '#FFFFFF', 'radius': .55, 'in': 'pop', 'out': 'none', 'animSec': .25}), at: .4 + j * 1.1, x: me ? .16 : -.16, y: .09 + j * .115, z: 5);
    }
  }
  k.text(0, k.word(0), _t('Barlow', .05, '#8E8E93', {'out': 'none'}), until: k.last, y: .01);
}

/// For a mother: pressed flowers, a big letter card and handwriting.
void _forMum(TemplateKit k) {
  k.background({'type': 'solid', 'color': '#FDF1EC'}, pattern: 'petals', style: {'color': '#F4B6A6', 'count': 34});
  final n = k.count(4);
  for (var i = 0; i < n; i++) {
    k.scene(i, 3, w: .7, h: .54, y: .06, filter: 'blossom', much: .6, frame: {'radius': .02, 'border': .02, 'color': '#FFFFFF', 'shadow': .3}, zoom: .05);
    k.cut('cloudMix', .9);
  }
  k.grade(0, k.last, effect: 'floralFrame');
  k.text(0, k.word(0), _t('GreatVibes', .19, '#B5485D', {'in': 'fade', 'animSec': 1, 'fx': 'halo', 'glowColor': '#FFFFFF'}), until: k.last, y: -.3);
  for (var i = 0; i < n; i++) {
    k.text(i, k.word(1 + i % 4), _t('Courgette', .062, '#7A3B46', {'box': '#EEFFFFFF', 'boxMode': 'line', 'radius': .4, 'wordIn': 'fade', 'in': 'none'}), at: .5, y: .3);
  }
}

/// A car or motorbike: speed, three facts and a dark road.
void _carShow(TemplateKit k) {
  const o = '#FF6B00';
  k.background({'type': 'solid', 'color': '#0A0A0A'});
  final n = k.count(5);
  for (var i = 0; i < n; i++) {
    k.scene(i, i == 0 ? 2.8 : 2, filter: 'northWind', much: .6, slide: i.isEven ? .1 : -.1, effect: i == 1 ? 'tunnelBlur' : null, mix: .6);
    k.cut(const ['whipPan', 'scanReveal', 'triangles'][i % 3], .4);
    if (i > 0) {
      k.shape(i, 'slant', {'color': o, 'lean': .4, 'in': 'slideRight', 'animSec': .3}, at: .15, w: .5, h: .16, x: -.22, y: .33);
      k.text(i, k.word(2 + (i - 1) % 3), _t('Audiowide', .062, '#0A0A0A', {'in': 'slideRight', 'animSec': .4}), at: .25, x: -.2, y: .33);
    }
  }
  k.text(0, k.word(0), _t('Audiowide', .13, '#FFFFFF', {'in': 'slideLeft', 'animSec': .4, 'shadow': .15}), at: .2, y: -.3);
  k.text(0, k.word(1), _t('Barlow', .055, o, {'spacing': .2, 'caps': true, 'in': 'fade'}), at: .6, y: -.21);
  k.shape(0, 'rect', {'color': o, 'in': 'slideRight'}, until: k.last, h: .006, y: .45, z: 4);
  k.text(k.last, k.word(5), _t('Audiowide', .07, '#FFFFFF', {'fx': 'shimmer', 'in': 'fade'}), at: .6, y: -.36);
}
