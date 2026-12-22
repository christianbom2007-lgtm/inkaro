import 'dart:math';
import 'dart:async';

import 'package:butterfly/views/scanner.dart';
import 'package:camera/camera.dart';
import 'package:camera_platform_interface/camera_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

/// A tablet camera with focus but without a light.
class _Camera extends CameraPlatform with MockPlatformInterfaceMixin {
  final errors = StreamController<CameraErrorEvent>.broadcast();
  final focus = <Point<double>?>[];

  @override
  Future<List<CameraDescription>> availableCameras() async => const [
    CameraDescription(
      name: 'hinten',
      lensDirection: CameraLensDirection.back,
      sensorOrientation: 0,
    ),
  ];

  @override
  Future<int> createCameraWithSettings(
    CameraDescription cameraDescription,
    MediaSettings mediaSettings,
  ) async {
    expect(mediaSettings.enableAudio, isFalse);
    return 1;
  }

  @override
  Future<void> initializeCamera(
    int cameraId, {
    ImageFormatGroup imageFormatGroup = ImageFormatGroup.unknown,
  }) async {}

  @override
  Stream<CameraInitializedEvent> onCameraInitialized(int cameraId) =>
      Stream.value(
        const CameraInitializedEvent(
          1,
          1600,
          1200,
          ExposureMode.auto,
          true,
          FocusMode.auto,
          true,
        ),
      );

  @override
  Stream<CameraErrorEvent> onCameraError(int cameraId) => errors.stream;

  @override
  Stream<CameraClosingEvent> onCameraClosing(int cameraId) =>
      const Stream.empty();

  @override
  Stream<DeviceOrientationChangedEvent> onDeviceOrientationChanged() =>
      const Stream.empty();

  @override
  Widget buildPreview(int cameraId) => const ColoredBox(color: Colors.grey);

  @override
  Future<void> setFlashMode(int cameraId, FlashMode mode) async {
    if (mode == FlashMode.torch) {
      errors.add(const CameraErrorEvent(1, 'No flash unit'));
    }
  }

  @override
  Future<void> setFocusPoint(int cameraId, Point<double>? point) async =>
      focus.add(point);

  @override
  Future<void> setExposurePoint(int cameraId, Point<double>? point) async {}

  @override
  Future<void> dispose(int cameraId) async {}
}

void main() {
  for (final size in const [Size(1400, 920), Size(420, 860)]) {
    testWidgets('scanner focuses and admits a missing light at $size', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final camera = _Camera();
      final before = CameraPlatform.instance;
      CameraPlatform.instance = camera;
      addTearDown(() => CameraPlatform.instance = before);
      await tester.pumpWidget(const MaterialApp(home: ScannerPage()));
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(tester.takeException(), isNull);
      expect(find.byTooltip('Foto aufnehmen'), findsOneWidget);

      await tester.tap(find.byType(CameraPreview));
      await tester.pump();
      expect(camera.focus.single!.x, closeTo(.5, .01));

      await tester.tap(find.byTooltip('Licht'));
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(find.byTooltip('Licht'), findsNothing);
      expect(find.text('Dieses Gerät hat kein Licht.'), findsOneWidget);
      expect(find.byTooltip('Foto aufnehmen'), findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
    });
  }
}
