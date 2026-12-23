import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:kineo_studio/main.dart';

void main() {
  testWidgets('opens on an empty timeline', (WidgetTester tester) async {
    // The app looks for a saved draft on start; point it at an empty folder.
    final dir = Directory.systemTemp.createTempSync('cutvex_test');
    addTearDown(() => dir.deleteSync(recursive: true));
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => dir.path,
    );

    await tester.pumpWidget(const KineoStudioApp());

    expect(find.text('Cutvex Editor'), findsOneWidget);
    expect(find.text('Tap + Media to build your timeline'), findsOneWidget);
    expect(find.text('Media'), findsOneWidget);
  });
}
