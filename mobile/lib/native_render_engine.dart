import 'dart:io';
import 'dart:typed_data';
import 'package:ffmpeg_kit_flutter_new_min_gpl/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new_min_gpl/ffprobe_kit.dart';
import 'package:ffmpeg_kit_flutter_new_min_gpl/return_code.dart';
import 'package:gal/gal.dart';
import 'package:google_mlkit_selfie_segmentation/google_mlkit_selfie_segmentation.dart';
import 'package:path_provider/path_provider.dart';

class NativeRenderEngine {
  static List<int> getDimensions(String resolution, String aspectRatio) {
    int shortSide = 1080;
    if (resolution == '720p') shortSide = 720;
    if (resolution == '2K') shortSide = 1440;
    if (resolution == '4K') shortSide = 2160;

    int even(num v) {
      final r = v.round();
      return r.isEven ? r : r + 1;
    }

    switch (aspectRatio) {
      case '16:9':
        return [even(shortSide * 16 / 9), shortSide];
      case '1:1':
        return [shortSide, shortSide];
      case '4:5':
        return [shortSide, even(shortSide * 5 / 4)];
      case '9:16':
      default:
        return [shortSide, even(shortSide * 16 / 9)];
    }
  }

  static String buildColorFilter({
    required String filterName,
    required double brightness,
    required double contrast,
  }) {
    final baseEq =
        'eq=brightness=${(brightness * 0.3).toStringAsFixed(2)}:contrast=${contrast.toStringAsFixed(2)}';
    switch (filterName) {
      case 'Cinematic':
        return '$baseEq,curves=b=\'0/0.05 1/0.95\':r=\'0/0 1/1.05\'';
      case 'Warm':
        return '$baseEq,colorbalance=rs=0.12:gs=0.04:bs=-0.10';
      case 'Vivid':
        return '$baseEq,eq=saturation=1.45';
      case 'B&W':
        return '$baseEq,hue=s=0';
      default:
        return baseEq;
    }
  }

  static String _mapTransition(String transition) {
    switch (transition) {
      case 'Dissolve':
        return 'dissolve';
      case 'Wipe Left':
        return 'wipeleft';
      case 'Slide Up':
        return 'slideup';
      case 'Zoom':
        return 'smoothup';
      case 'Fade':
      default:
        return 'fade';
    }
  }

  /// atempo only accepts 0.5-2.0 on many FFmpeg builds, so chain it.
  static String _atempoChain(double speed) {
    final parts = <String>[];
    double s = speed;
    while (s > 2.0) {
      parts.add('atempo=2.0');
      s /= 2.0;
    }
    while (s < 0.5) {
      parts.add('atempo=0.5');
      s /= 0.5;
    }
    parts.add('atempo=${s.toStringAsFixed(4)}');
    return parts.join(',');
  }

  static Future<bool> _hasAudioStream(String filePath) async {
    try {
      final session = await FFprobeKit.getMediaInformation(filePath);
      final info = session.getMediaInformation();
      if (info == null) return false;
      for (final stream in info.getStreams()) {
        if (stream.getType() == 'audio') return true;
      }
    } catch (_) {}
    return false;
  }

  /// drawtext needs a real font file on Android.
  static String _fontOption() {
    if (!Platform.isAndroid) return '';
    const candidates = [
      '/system/fonts/Roboto-Regular.ttf',
      '/system/fonts/DroidSans.ttf',
      '/system/fonts/NotoSans-Regular.ttf',
    ];
    for (final f in candidates) {
      if (File(f).existsSync()) return "fontfile='$f':";
    }
    return '';
  }

  static String _escapeDrawText(String text) {
    return text
        .replaceAll('\\', '\\\\')
        .replaceAll("'", '\u2019')
        .replaceAll('"', '\u201D')
        .replaceAll(':', '\\:')
        .replaceAll('%', '\\%')
        .replaceAll('\n', ' ');
  }

  static Future<Uint8List?> generateAiPersonMask(String imagePath) async {
    final segmenter = SelfieSegmenter(
      mode: SegmenterMode.single,
      enableRawSizeMask: true,
    );
    try {
      final inputImage = InputImage.fromFilePath(imagePath);
      final mask = await segmenter.processImage(inputImage);
      if (mask == null) return null;
      final bytes = Uint8List(mask.confidences.length);
      for (int i = 0; i < mask.confidences.length; i++) {
        bytes[i] = mask.confidences[i] > 0.65 ? 255 : 0;
      }
      return bytes;
    } finally {
      await segmenter.close();
    }
  }

  static Future<void> renderTimeline({
    required List<dynamic> clips,
    required String resolution,
    required String aspectRatio,
    required int fps,
    required String overlayText,
    required dynamic pipOverlay,
    String? customAudioPath,
    required double totalDurationSec,
    required void Function(double progress) onProgress,
    required void Function(String outputPath) onSuccess,
    required void Function(String error) onError,
    // New, optional: timeline timing for the upper tracks.
    double textStartSec = 0.0,
    double? textDurSec,
    double audioStartSec = 0.0,
    double? audioDurSec,
  }) async {
    try {
      if (clips.isEmpty) {
        onError('Add at least one clip before exporting.');
        return;
      }

      final dir = await getTemporaryDirectory();
      final outPath =
          '${dir.path}/cutvex_${DateTime.now().millisecondsSinceEpoch}.mp4';

      final dims = getDimensions(resolution, aspectRatio);
      final outW = dims[0];
      final outH = dims[1];

      final List<String> inputs = [];
      final List<String> filterChains = [];
      final List<double> effectiveDurations = [];

      // ------------------------------------------------------------ clips
      for (int i = 0; i < clips.length; i++) {
        final clip = clips[i];
        inputs.add('-i "${clip.sourcePath}"');

        final colorFilter = buildColorFilter(
          filterName: clip.filter,
          brightness: clip.brightness,
          contrast: clip.contrast,
        );

        final double speed = (clip.speed as num).toDouble().clamp(0.25, 4.0);
        final double trimStart = (clip.trimStartSec as num).toDouble();
        final double dur = (clip.duration as num).toDouble();
        final double vol = (clip.volume as num).toDouble().clamp(0.0, 2.0);
        effectiveDurations.add(dur / speed);

        filterChains.add(
          '[$i:v]trim=start=${trimStart.toStringAsFixed(3)}:duration=${dur.toStringAsFixed(3)},'
          'setpts=(PTS-STARTPTS)/$speed,'
          'scale=$outW:$outH:force_original_aspect_ratio=increase,crop=$outW:$outH,'
          'setsar=1,fps=$fps,$colorFilter,format=yuv420p[v$i]',
        );

        final hasAudio = await _hasAudioStream(clip.sourcePath);
        if (hasAudio && vol > 0.01) {
          filterChains.add(
            '[$i:a]atrim=start=${trimStart.toStringAsFixed(3)}:duration=${dur.toStringAsFixed(3)},'
            'asetpts=PTS-STARTPTS,${_atempoChain(speed)},volume=${vol.toStringAsFixed(2)},'
            'aresample=44100:async=1,aformat=sample_fmts=fltp:channel_layouts=stereo[a$i]',
          );
        } else {
          final outDur = (dur / speed).toStringAsFixed(3);
          filterChains.add(
            'anullsrc=channel_layout=stereo:sample_rate=44100,'
            'atrim=duration=$outDur,aformat=sample_fmts=fltp:channel_layouts=stereo[a$i]',
          );
        }
      }

      // ------------------------------------------- joins and transitions
      String lastVideoLabel = '[v0]';
      String lastAudioLabel = '[a0]';

      if (clips.length > 1) {
        double runningOffset = effectiveDurations[0];
        for (int i = 1; i < clips.length; i++) {
          final String trans = clips[i].transitionToHere ?? 'None';
          final nextV = '[vx$i]';
          final nextA = '[ax$i]';

          if (trans != 'None' &&
              runningOffset > 0.6 &&
              effectiveDurations[i] > 0.6) {
            const double transDur = 0.45;
            final double offset = (runningOffset - transDur).clamp(0.1, 9999.0);
            final xfadeName = _mapTransition(trans);
            filterChains.add(
              '$lastVideoLabel[v$i]xfade=transition=$xfadeName:duration=$transDur:offset=${offset.toStringAsFixed(3)}$nextV',
            );
            filterChains.add(
              '$lastAudioLabel[a$i]acrossfade=d=$transDur$nextA',
            );
            runningOffset += effectiveDurations[i] - transDur;
          } else {
            filterChains.add(
              '$lastVideoLabel[v$i]concat=n=2:v=1:a=0$nextV',
            );
            filterChains.add(
              '$lastAudioLabel[a$i]concat=n=2:v=0:a=1$nextA',
            );
            runningOffset += effectiveDurations[i];
          }
          lastVideoLabel = nextV;
          lastAudioLabel = nextA;
        }
      }

      int nextInputIdx = clips.length;

      // ------------------------------------------------------ overlay (PiP)
      if (pipOverlay != null) {
        final bool pipIsVideo = pipOverlay.isVideo == true;
        final double pipStart =
            (pipOverlay.startSec as num).toDouble().clamp(0.0, 99999.0);
        final double pipDur =
            (pipOverlay.durSec as num).toDouble().clamp(0.2, 99999.0);
        final double pipEnd = pipStart + pipDur;

        if (pipIsVideo) {
          inputs.add('-i "${pipOverlay.path}"');
        } else {
          // A still image must be looped so it lasts for its duration.
          inputs.add(
            '-loop 1 -framerate $fps -t ${pipDur.toStringAsFixed(3)} -i "${pipOverlay.path}"',
          );
        }

        final pipW = (((outW * (pipOverlay.scale as num)) / 2).round()) * 2;
        final pipX = ((pipOverlay.normX * outW) - (pipW / 2)).round();
        final pipY =
            ((pipOverlay.normY * outH) - ((pipW / pipOverlay.aspectRatio) / 2))
                .round();

        final trimPart = pipIsVideo
            ? 'trim=duration=${pipDur.toStringAsFixed(3)},'
            : '';
        // Shift the overlay stream so it begins at its timeline start.
        filterChains.add(
          '[$nextInputIdx:v]${trimPart}format=rgba,'
          'setpts=PTS-STARTPTS+${pipStart.toStringAsFixed(3)}/TB,'
          'scale=$pipW:-2[pipv]',
        );
        filterChains.add(
          '$lastVideoLabel[pipv]overlay=$pipX:$pipY:format=auto:eof_action=pass:'
          "enable='between(t,${pipStart.toStringAsFixed(3)},${pipEnd.toStringAsFixed(3)})'[vpip]",
        );
        lastVideoLabel = '[vpip]';
        nextInputIdx++;
      }

      // ------------------------------------------------------ custom audio
      if (customAudioPath != null &&
          customAudioPath.isNotEmpty &&
          await File(customAudioPath).exists()) {
        inputs.add('-i "$customAudioPath"');
        final delayMs = (audioStartSec * 1000).round().clamp(0, 9999999);
        final lenPart = (audioDurSec != null && audioDurSec > 0.05)
            ? 'atrim=duration=${audioDurSec.toStringAsFixed(3)},'
            : '';
        filterChains.add(
          '[$nextInputIdx:a]${lenPart}asetpts=PTS-STARTPTS,'
          'aresample=44100,aformat=sample_fmts=fltp:channel_layouts=stereo,'
          'adelay=$delayMs:all=1[cust]',
        );
        filterChains.add(
          '$lastAudioLabel[cust]amix=inputs=2:duration=first:'
          'dropout_transition=0:normalize=0[aout]',
        );
        lastAudioLabel = '[aout]';
        nextInputIdx++;
      }

      // ------------------------------------------------------------- text
      if (overlayText.isNotEmpty) {
        final safeText = _escapeDrawText(overlayText);
        final tStart = textStartSec.clamp(0.0, 99999.0);
        final tEnd = (textDurSec != null && textDurSec > 0.05)
            ? tStart + textDurSec
            : 99999.0;
        filterChains.add(
          '$lastVideoLabel drawtext=${_fontOption()}text=\'$safeText\':fontcolor=white:'
          'fontsize=${(outH * 0.036).round()}:box=1:boxcolor=black@0.65:'
          'boxborderw=14:x=(w-text_w)/2:y=h-th-${(outH * 0.09).round()}:'
          "enable='between(t,${tStart.toStringAsFixed(3)},${tEnd.toStringAsFixed(3)})'[vout]",
        );
        lastVideoLabel = '[vout]';
      }

      final command =
          '${inputs.join(' ')} -filter_complex "${filterChains.join('; ')}" '
          '-map "$lastVideoLabel" -map "$lastAudioLabel" '
          '-c:v libx264 -preset ultrafast -crf 20 -pix_fmt yuv420p '
          '-c:a aac -b:a 192k -movflags +faststart -y "$outPath"';

      await FFmpegKit.executeAsync(
        command,
        (session) async {
          try {
            final code = await session.getReturnCode();
            if (ReturnCode.isSuccess(code)) {
              if (!await Gal.hasAccess()) await Gal.requestAccess();
              await Gal.putVideo(outPath);
              onSuccess(outPath);
            } else {
              final log = await session.getOutput();
              final lines = (log ?? '')
                  .split('\n')
                  .where((l) => l.trim().isNotEmpty)
                  .toList();
              onError(lines.isEmpty ? 'FFmpeg render failed' : lines.last);
            }
          } catch (e) {
            onError(e.toString());
          }
        },
        null,
        (stats) {
          final totalMs = (totalDurationSec * 1000).clamp(1, 9999999);
          onProgress((stats.getTime() / totalMs).clamp(0.05, 0.95));
        },
      );
    } catch (e) {
      onError(e.toString());
    }
  }
}
