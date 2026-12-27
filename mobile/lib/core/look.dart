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
  final over = Overlay.maybeOf(context, rootOverlay: true);
  if (over == null) return;
  if (_message?.mounted ?? false) _message!.remove();
  late final OverlayEntry entry;
  entry = OverlayEntry(builder: (_) => _Message(text, () {
        if (entry.mounted) entry.remove();
      }));
  _message = entry;
  over.insert(entry);
}

OverlayEntry? _message;

/// A small line of text that comes and goes by itself. It stands over the lower rows of the timeline, never over the video
/// or the row of buttons, and a finger goes right through it.
class _Message extends StatefulWidget {
  final String text;
  final VoidCallback onGone;
  const _Message(this.text, this.onGone);
  @override
  State<_Message> createState() => _MessageState();
}

class _MessageState extends State<_Message> with SingleTickerProviderStateMixin {
  late final _time = AnimationController(vsync: this, duration: Duration(milliseconds: 1900 + widget.text.length * 35))
    ..addStatusListener((s) {
      if (s == AnimationStatus.completed) widget.onGone();
    })
    ..forward();

  @override
  void dispose() {
    _time.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final m = MediaQuery.of(context), typing = m.viewInsets.bottom > 80;
    return Positioned(
      left: 28,
      right: 28,
      bottom: typing ? m.viewInsets.bottom + 8 : m.padding.bottom + 104,
      child: IgnorePointer(
        child: FadeTransition(
          opacity: TweenSequence([
            TweenSequenceItem(tween: Tween(begin: 0.0, end: 1.0), weight: 6),
            TweenSequenceItem(tween: ConstantTween(1.0), weight: 84),
            TweenSequenceItem(tween: Tween(begin: 1.0, end: 0.0), weight: 10),
          ]).animate(_time),
          child: Center(
            child: Semantics(
              liveRegion: true,
              child: Material(
                color: const Color(0xEE2C303C),
                borderRadius: BorderRadius.circular(14),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
                  child: Text(widget.text, textAlign: TextAlign.center, maxLines: 3, overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12.5, height: 1.25, color: Colors.white)),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Height of the editor's controls, timeline and toolbar; messages appear above them.
const kEditorPanel = 456.0;
