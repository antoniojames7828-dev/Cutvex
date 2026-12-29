import 'package:flutter/material.dart';

/// Fonts packed inside the app in four groups, by the name of their file in assets/fonts (free licences, see LICENSES.txt there).
const kFontGroups = {
  'Simple': {'Poppins': 'Modern', 'Lato': 'Clean', 'Barlow': 'Sign', 'Kanit': 'Studio', 'Prompt': 'Soft', 'DMSerif': 'Book', 'AbrilFatface': 'Elegant'},
  'Bold': {'NunitoBlack': 'Thick round', 'Anton': 'Headline', 'BebasNeue': 'Tall', 'ArchivoBlack': 'Block', 'PassionOne': 'Strong', 'RussoOne': 'Sport', 'BowlbyOne': 'Heavy round', 'AlfaSlab': 'Slab', 'Staatliches': 'Poster', 'Bungee': 'Street'},
  'Retro': {'Righteous': 'Retro', 'Monoton': 'Disco', 'Audiowide': 'Racer', 'Shrikhand': 'Seventies', 'Limelight': 'Theatre', 'Lobster': 'Diner', 'SpecialElite': 'Old typewriter', 'VT323': 'Terminal', 'PressStart2P': 'Arcade'},
  'Playful': {'Bangers': 'Comic', 'TitanOne': 'Round', 'LuckiestGuy': 'Lucky', 'Chewy': 'Chewy', 'Boogaloo': 'Boogie', 'Sniglet': 'Bubble', 'Pacifico': 'Beach', 'Courgette': 'Brush', 'Satisfy': 'Signature', 'GreatVibes': 'Wedding', 'CaveatBrush': 'Hand', 'GochiHand': 'School', 'PermanentMarker': 'Marker'},
};
final kOwnFonts = {for (final g in kFontGroups.values) ...g};

/// Fonts that belong to Android.
const kPhoneFonts = {
  '': 'Standard', 'sans-serif-black': 'Heavy', 'sans-serif-condensed': 'Narrow', 'serif': 'Serif',
  'monospace': 'Typewriter', 'cursive': 'Script', 'casual': 'Casual',
};

const _own = 'asset:';

/// Every font as it is stored in a project, with the name shown to the user.
Map<String, String> allFonts(Map<String, String> added) =>
    {'': 'Standard', for (final e in kOwnFonts.entries) '$_own${e.key}': e.value, ...{...kPhoneFonts}..remove(''), ...added};

/// How a stored font is drawn by Flutter.
TextStyle fontStyle(String stored, {bool bold = true}) => stored.startsWith(_own)
    ? TextStyle(fontFamily: stored.substring(_own.length), fontWeight: bold ? FontWeight.bold : null)
    : TextStyle(
        fontFamily: stored.isEmpty || stored.startsWith('/') ? null : stored,
        fontWeight: stored == 'sans-serif-black' ? FontWeight.w900 : bold ? FontWeight.bold : null);

/// Choosing a font also sets the weight it was made for.
Map<String, Object?> useFont(String stored) => {'font': stored, 'bold': !stored.startsWith(_own)};
