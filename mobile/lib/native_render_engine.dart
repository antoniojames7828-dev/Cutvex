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
    // Any number of layers; each needs the fields of OverlayLayer,
    // TextLayer and AudioLayer (see layers.dart).
    List<dynamic> overlays = const [],
    List<dynamic> texts = const [],
    List<dynamic> audios = const [],
    required double totalDurationSec,
    required void Function(double progress) onProgress,
    required void Function(String outputPath) onSuccess,
    required void Function(String error) onError,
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

      // --------------------------------------------------------- overlays
      for (int k = 0; k < overlays.length; k++) {
        final o = overlays[k];
        final bool isVideo = o.isVideo == true;
        final double st = (o.startSec as num).toDouble().clamp(0.0, 99999.0);
        final double du = (o.durSec as num).toDouble().clamp(0.2, 99999.0);
        final double inS = (o.inSec as num).toDouble().clamp(0.0, 99999.0);
        final double en = st + du;
        final int idx = nextInputIdx++;

        if (isVideo) {
          // Loop short videos so the layer can be longer than the file.
          inputs.add('-stream_loop -1 -i "${o.path}"');
        } else {
          inputs.add(
            '-loop 1 -framerate $fps -t ${du.toStringAsFixed(3)} -i "${o.path}"',
          );
        }

        final double sc = (o.scale as num).toDouble();
        final pipW = ((outW * sc) / 2).round() * 2;
        final pipX = (((o.normX as num) * outW) - (pipW / 2)).round();
        final pipY = (((o.normY as num) * outH) -
                ((pipW / (o.aspectRatio as num)) / 2))
            .round();

        final trimPart = isVideo
            ? 'trim=start=${inS.toStringAsFixed(3)}:duration=${du.toStringAsFixed(3)},'
            : '';
        filterChains.add(
          '[$idx:v]${trimPart}format=rgba,'
          'setpts=PTS-STARTPTS+${st.toStringAsFixed(3)}/TB,'
          'scale=$pipW:-2[pv$k]',
        );
        filterChains.add(
          '$lastVideoLabel[pv$k]overlay=$pipX:$pipY:format=auto:eof_action=pass:'
          "enable='between(t,${st.toStringAsFixed(3)},${en.toStringAsFixed(3)})'[vo$k]",
        );
        lastVideoLabel = '[vo$k]';
      }

      // ------------------------------------------------------- audio tracks
      final List<String> audioLabels = [lastAudioLabel];
      for (int k = 0; k < audios.length; k++) {
        final a = audios[k];
        final String path = a.path as String;
        if (!await File(path).exists()) continue;
        final double st = (a.startSec as num).toDouble().clamp(0.0, 99999.0);
        final double du = (a.durSec as num).toDouble();
        final double inS = (a.inSec as num).toDouble().clamp(0.0, 99999.0);
        final double vol = (a.volume as num).toDouble().clamp(0.0, 2.0);
        final delayMs = (st * 1000).round();
        final int idx = nextInputIdx++;
        inputs.add('-i "$path"');
        final lenPart = du > 0.05
            ? 'atrim=start=${inS.toStringAsFixed(3)}:duration=${du.toStringAsFixed(3)},'
            : (inS > 0 ? 'atrim=start=${inS.toStringAsFixed(3)},' : '');
        filterChains.add(
          '[$idx:a]${lenPart}asetpts=PTS-STARTPTS,'
          'aresample=44100,aformat=sample_fmts=fltp:channel_layouts=stereo,'
          'volume=${vol.toStringAsFixed(2)},adelay=$delayMs:all=1[ca$k]',
        );
        audioLabels.add('[ca$k]');
      }
      if (audioLabels.length > 1) {
        filterChains.add(
          '${audioLabels.join()}amix=inputs=${audioLabels.length}:duration=first:'
          'dropout_transition=0:normalize=0[aout]',
        );
        lastAudioLabel = '[aout]';
      }

      // ------------------------------------------------------- text layers
      final fontOpt = _fontOption();
      for (int k = 0; k < texts.length; k++) {
        final t = texts[k];
        final String raw = (t.text as String).trim();
        if (raw.isEmpty) continue;
        final safeText = _escapeDrawText(raw);
        final double st = (t.startSec as num).toDouble().clamp(0.0, 99999.0);
        final double en = st + (t.durSec as num).toDouble();
        final double nx = (t.normX as num).toDouble();
        final double ny = (t.normY as num).toDouble();
        final int fs = (outH * 0.036 * (t.fontScale as num).toDouble())
            .round()
            .clamp(10, 600);
        final String hex = (t.rgb as int).toRadixString(16).padLeft(6, '0');
        filterChains.add(
          '$lastVideoLabel drawtext=${fontOpt}text=\'$safeText\':fontcolor=0x$hex:'
          'fontsize=$fs:box=1:boxcolor=black@0.65:boxborderw=14:'
          'x=(w*${nx.toStringAsFixed(4)}-text_w/2):y=(h*${ny.toStringAsFixed(4)}-text_h/2):'
          "enable='between(t,${st.toStringAsFixed(3)},${en.toStringAsFixed(3)})'[vt$k]",
        );
        lastVideoLabel = '[vt$k]';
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
