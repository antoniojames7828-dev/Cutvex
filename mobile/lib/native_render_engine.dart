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

    switch (aspectRatio) {
      case '16:9':
        return [(shortSide * 16 / 9).round(), shortSide];
      case '1:1':
        return [shortSide, shortSide];
      case '4:5':
        return [shortSide, (shortSide * 5 / 4).round()];
      case '9:16':
      default:
        return [shortSide, (shortSide * 16 / 9).round()];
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
  }) async {
    try {
      final dir = await getTemporaryDirectory();
      final outPath =
          '${dir.path}/cutvex_${DateTime.now().millisecondsSinceEpoch}.mp4';

      final dims = getDimensions(resolution, aspectRatio);
      final outW = dims[0];
      final outH = dims[1];

      final List<String> inputs = [];
      final List<String> filterChains = [];
      final List<double> effectiveDurations = [];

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
          'fps=$fps,$colorFilter,format=yuv420p[v$i]',
        );

        final hasAudio = await _hasAudioStream(clip.sourcePath);
        if (hasAudio && vol > 0.01) {
          filterChains.add(
            '[$i:a]atrim=start=${trimStart.toStringAsFixed(3)}:duration=${dur.toStringAsFixed(3)},'
            'asetpts=PTS-STARTPTS,atempo=$speed,volume=$vol,'
            'aresample=44100:async=1[a$i]',
          );
        } else {
          final outDur = (dur / speed).toStringAsFixed(3);
          filterChains.add(
            'anullsrc=channel_layout=stereo:sample_rate=44100,'
            'atrim=duration=$outDur[a$i]',
          );
        }
      }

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

      if (pipOverlay != null) {
        inputs.add('-i "${pipOverlay.path}"');
        final pipW = (outW * pipOverlay.scale).round();
        final pipX = ((pipOverlay.normX * outW) - (pipW / 2)).round();
        final pipY =
            ((pipOverlay.normY * outH) - ((pipW / pipOverlay.aspectRatio) / 2))
                .round();

        filterChains.add('[$nextInputIdx:v]scale=$pipW:-1[pipv]');
        filterChains.add(
          '$lastVideoLabel[pipv]overlay=$pipX:$pipY:shortest=1[vpip]',
        );
        lastVideoLabel = '[vpip]';
        nextInputIdx++;
      }

      if (customAudioPath != null &&
          customAudioPath.isNotEmpty &&
          await File(customAudioPath).exists()) {
        inputs.add('-i "$customAudioPath"');
        filterChains.add(
          '$lastAudioLabel[$nextInputIdx:a]amix=inputs=2:duration=first:dropout_transition=2[aout]',
        );
        lastAudioLabel = '[aout]';
        nextInputIdx++;
      }

      if (overlayText.isNotEmpty) {
        final safeText =
            overlayText.replaceAll("'", "\\'").replaceAll(':', '\\:');
        filterChains.add(
          '$lastVideoLabel drawtext=text=\'$safeText\':fontcolor=white:'
          'fontsize=${(outH * 0.036).round()}:box=1:boxcolor=black@0.65:'
          'boxborderw=14:x=(w-text_w)/2:y=h-th-${(outH * 0.09).round()}[vout]',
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
          final code = await session.getReturnCode();
          if (ReturnCode.isSuccess(code)) {
            await Gal.putVideo(outPath);
            onSuccess(outPath);
          } else {
            final log = await session.getOutput();
            onError(log?.split('\n').last ?? 'FFmpeg render failed');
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
