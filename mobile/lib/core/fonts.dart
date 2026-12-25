import 'package:flutter/material.dart';

/// Fonts packed inside the app, by the name of their file in assets/fonts (free licences, see LICENSES.txt there).
const kOwnFonts = {
  'Poppins': 'Modern', 'Anton': 'Headline', 'BebasNeue': 'Tall', 'ArchivoBlack': 'Block', 'Bangers': 'Comic', 'TitanOne': 'Round',
  'Righteous': 'Retro', 'Lobster': 'Diner', 'Pacifico': 'Beach', 'CaveatBrush': 'Hand', 'PermanentMarker': 'Marker',
  'AbrilFatface': 'Elegant', 'SpecialElite': 'Old typewriter', 'PressStart2P': 'Arcade',
};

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
