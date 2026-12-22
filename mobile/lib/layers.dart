import 'package:flutter/material.dart';

/// Row groups on the timeline, top to bottom.
enum TrackKind { overlay, text, audio }

int _layerCounter = 0;
String newLayerId() =>
    '${DateTime.now().microsecondsSinceEpoch}_${_layerCounter++}';

/// Photo or video that floats above the main video.
class OverlayLayer {
  final String id;
  final String path;
  final bool isVideo;
  final double aspectRatio;
  double startSec;
  double durSec;
  double inSec;
  double offsetX;
  double offsetY;
  double scale;
  double rotation;
  double opacity;
  String blendMode;
  String chromaKeyColor;
  double chromaKeyTolerance;
  String maskShape;
  bool flipH;
  bool flipV;
  String animPreset;
  double animDurationSec;
  String filterName;
  double filterIntensity;

  OverlayLayer({
    required this.id,
    required this.path,
    required this.isVideo,
    this.aspectRatio = 1.0,
    this.startSec = 0.0,
    this.durSec = 3.0,
    this.inSec = 0.0,
    this.offsetX = 0.0,
    this.offsetY = 0.0,
    this.scale = 0.55,
    this.rotation = 0.0,
    this.opacity = 1.0,
    this.blendMode = 'normal',
    this.chromaKeyColor = 'none',
    this.chromaKeyTolerance = 0.35,
    this.maskShape = 'none',
    this.flipH = false,
    this.flipV = false,
    this.animPreset = 'none',
    this.animDurationSec = 0.5,
    this.filterName = 'none',
    this.filterIntensity = 1.0,
  });
}

/// Text overlay on the timeline.
class TextLayer {
  final String id;
  String text;
  double startSec;
  double durSec;
  double offsetX;
  double offsetY;
  double fontSize;
  Color color;
  Color bgColor;
  bool bold;
  bool italic;
  String align;
  String animPreset;
  String fontFamily;
  Color strokeColor;
  double strokeWidth;
  Color shadowColor;
  double shadowBlur;
  double letterSpacing;
  String templateId;

  TextLayer({
    required this.id,
    required this.text,
    this.startSec = 0.0,
    this.durSec = 3.0,
    this.offsetX = 0.0,
    this.offsetY = 0.0,
    this.fontSize = 32.0,
    this.color = Colors.white,
    this.bgColor = Colors.transparent,
    this.bold = true,
    this.italic = false,
    this.align = 'center',
    this.animPreset = 'none',
    this.fontFamily = 'sans-serif',
    this.strokeColor = Colors.black,
    this.strokeWidth = 0.0,
    this.shadowColor = Colors.transparent,
    this.shadowBlur = 0.0,
    this.letterSpacing = 0.0,
    this.templateId = 'none',
  });
}

/// Audio / music / voiceover clip on the audio track.
class AudioLayer {
  final String id;
  final String path;
  final String name;
  double startSec;
  double durSec;
  double inSec;
  double volume; // 0.0 - 2.0

  AudioLayer({
    required this.id,
    required this.path,
    required this.name,
    this.startSec = 0.0,
    this.durSec = 3.0,
    this.inSec = 0.0,
    this.volume = 1.0,
  });
}

/// Clip metadata used by the multi-track timeline widget.
class EditorClip {
  final String id;
  final Duration effectiveDuration;
  final bool transitionToHere;
  final double speed;
  final List<dynamic> thumbnails;

  const EditorClip({
    required this.id,
    this.effectiveDuration = Duration.zero,
    this.transitionToHere = false,
    this.speed = 1.0,
    this.thumbnails = const [],
  });
}
