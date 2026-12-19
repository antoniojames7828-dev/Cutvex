import 'dart:convert';
import 'package:flutter/services.dart';

class NativeExportResult {
  final bool success;
  final String? outputPath;
  final String? error;

  const NativeExportResult({
    required this.success,
    this.outputPath,
    this.error,
  });
}

class NativeExporter {
  static const MethodChannel _channel = MethodChannel('cutvex/exporter');

  static Future<NativeExportResult> exportProject(
    Map<String, dynamic> payload,
  ) async {
    try {
      final result = await _channel.invokeMethod>(
        'exportTimeline',
        {'payloadJson': jsonEncode(payload)},
      );

      if (result == null) {
        return const NativeExportResult(
          success: false,
          error: 'Native exporter returned null.',
        );
      }

      final ok = result['success'] == true;
      final path = result['outputPath']?.toString();
      final error = result['error']?.toString();

      if (!ok || path == null || path.isEmpty) {
        return NativeExportResult(
          success: false,
          error: error ?? 'Native export failed without outputPath.',
        );
      }

      return NativeExportResult(success: true, outputPath: path);
    } on PlatformException catch (e) {
      return NativeExportResult(
        success: false,
        error: e.message ?? e.code,
      );
    }
  }
}
