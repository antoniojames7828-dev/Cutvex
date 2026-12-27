import 'package:flutter/material.dart';

const kBlue = Color(0xFF4F8CFF);
const kViolet = Color(0xFF8B5CFF);
const kPink = Color(0xFFFF4D8D);
const kBrand = LinearGradient(
    begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [kBlue, kViolet, kPink]);

/// Colours for the Black and White themes. The editor always uses black.
class Look {
  final Color bg, card, line, text, dim;
  const Look._(this.bg, this.card, this.line, this.text, this.dim);
  static const black = Look._(Color(0xFF000000), Color(0xFF15161C), Color(0xFF2A2C36),
      Color(0xFFFFFFFF), Color(0xFF9A9EAD));
  static const white = Look._(Color(0xFFFFFFFF), Color(0xFFF2F3F7), Color(0xFFDDDFE7),
      Color(0xFF0E0F14), Color(0xFF5F6373));
  static Look of(bool isWhite) => isWhite ? white : black;
}

/// The logo made by tools/make_icon.py, the same picture as the app icon.
class CutvexLogo extends StatelessWidget {
  final double size;
  const CutvexLogo({super.key, required this.size});
  @override
  Widget build(BuildContext context) =>
      Image.asset('assets/brand/logo.png', width: size, height: size, filterQuality: FilterQuality.medium, semanticLabel: 'Cutvex');
}

/// [above] keeps the message clear of buttons at the bottom of the screen.
void toast(BuildContext context, String text, {double above = 12}) {
  // Always small and low on the screen: a message never lies over the video.
  above = above.clamp(12.0, 66.0);
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      content: Text(text, textAlign: TextAlign.center, style: const TextStyle(fontSize: 12.5, height: 1.25, color: Colors.white)),
      behavior: SnackBarBehavior.floating,
      backgroundColor: const Color(0xF22C303C),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      duration: Duration(milliseconds: 1800 + text.length * 35),
      margin: EdgeInsets.fromLTRB(28, 0, 28, above),
    ));
}

/// Height of the editor's controls, timeline and toolbar; messages appear above them.
const kEditorPanel = 456.0;
