import 'package:flutter/material.dart';

/// Row groups on the timeline, top to bottom.
enum TrackKind { overlay, text, audio }

int _layerCounter = 0;
String newLayerId() =>
    '${DateTime.now().microsecondsSinceEpoch}_${_layerCounter++}';

/// Photo or video that floats above the main video.
class OverlayLayer {
  final String id;
  String path;
  bool isVideo;
  double aspectRatio;
  double normX;
  double normY;
  double scale;
  double startSec;
  double durSec;
  double inSec; // where in the source the layer starts playing

  OverlayLayer({
    required this.id,
    required this.path,
    required this.isVideo,
    this.aspectRatio = 1.0,
    this.normX = 0.5,
    this.normY = 0.35,
    this.scale = 0.38,
    this.startSec = 0.0,
    this.durSec = 3.0,
    this.inSec = 0.0,
  });

  OverlayLayer copy({String? newId}) => OverlayLayer(
        id: newId ?? id,
        path: path,
        isVideo: isVideo,
        aspectRatio: aspectRatio,
        normX: normX,
        normY: normY,
        scale: scale,
        startSec: startSec,
        durSec: durSec,
        inSec: inSec,
      );
}

class TextLayer {
  final String id;
  String text;
  Color color;
  double normX;
  double normY;
  double fontScale;
  double startSec;
  double durSec;

  TextLayer({
    required this.id,
    required this.text,
    this.color = Colors.white,
    this.normX = 0.5,
    this.normY = 0.78,
    this.fontScale = 1.0,
    this.startSec = 0.0,
    this.durSec = 3.0,
  });

  /// 0xRRGGBB value, used by the export engine.
  int get rgb => color.value & 0xFFFFFF;

  TextLayer copy({String? newId}) => TextLayer(
        id: newId ?? id,
        text: text,
        color: color,
        normX: normX,
        normY: normY,
        fontScale: fontScale,
        startSec: startSec,
        durSec: durSec,
      );
}

class AudioLayer {
  final String id;
  String path;
  String name;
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

  AudioLayer copy({String? newId}) => AudioLayer(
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
