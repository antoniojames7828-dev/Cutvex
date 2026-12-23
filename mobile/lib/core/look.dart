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

class CutvexLogo extends StatelessWidget {
  final double size;
  const CutvexLogo({super.key, required this.size});
  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          gradient: kBrand,
          borderRadius: BorderRadius.circular(size * .26),
        ),
        child: Icon(Icons.content_cut_rounded, color: Colors.white, size: size * .56),
      );
}

/// Says when a tool arrives. Used on everything that does not work yet.
class PhaseTag extends StatelessWidget {
  final int phase;
  final Color color;
  const PhaseTag(this.phase, {super.key, required this.color});
  @override
  Widget build(BuildContext context) => Text('Phase $phase',
      style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: color));
}

/// [above] keeps the message clear of buttons at the bottom of the screen.
void toast(BuildContext context, String text, {double above = 12}) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      content: Text(text),
      behavior: SnackBarBehavior.floating,
      margin: EdgeInsets.fromLTRB(16, 0, 16, above),
    ));
}

void notYet(BuildContext context, String tool, int phase, {double above = 12}) =>
    toast(context, '$tool is not built yet. It comes in Phase $phase.', above: above);

/// Height of the editor's controls, timeline and toolbar; messages appear above them.
const kEditorPanel = 350.0;
