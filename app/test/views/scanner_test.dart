import 'dart:math';
import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:butterfly/services/page_code.dart';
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
  Widget buildPreview(int cameraId) => printed != null
      ? RawImage(image: printed, fit: BoxFit.contain)
      : scene == null
      ? const ColoredBox(color: Colors.grey)
      : CustomPaint(size: Size.infinite, painter: _Table(scene!));

  /// The corners of the sheet as parts of the picture.
  List<Offset>? scene;
  File? photo;
  ui.Image? printed;
  int photos = 0;

  @override
  Future<XFile> takePicture(int cameraId) async {
    photos++;
    return XFile(photo!.path);
  }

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

class _Table extends CustomPainter {
  final List<Offset> sheet;
  const _Table(this.sheet);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = const Color(0xFF6B4A2F),
    );
    canvas.drawPath(
      Path()..addPolygon([
        for (final e in sheet) Offset(e.dx * size.width, e.dy * size.height),
      ], true),
      Paint()..color = const Color(0xFFF3EFE4),
    );
  }

  @override
  bool shouldRepaint(_Table old) => old.sheet != sheet;
}

void main() {
  testWidgets('the code of a printed sheet leads back to its page', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 920);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const code = PageCode(path: 'Uni/Mathe.bfly', page: 'Seite 3');
    final printed = (await tester.runAsync(() async {
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawColor(Colors.white, BlendMode.src);
      final sheet = await recorder.endRecording().toImage(794, 600);
      return drawPageCode(sheet, code, 1);
    }))!;
    CameraPlatform.instance = _Camera()..printed = printed;
    Object? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => result = await Navigator.of(context).push(
              MaterialPageRoute<PageCode>(
                builder: (_) => const ScannerPage(codeOnly: true),
              ),
            ),
            child: const Text('los'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('los'));
    for (var i = 0; i < 80 && result == null; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 25)),
      );
    }
    expect('$result', '$code');
    await tester.pumpAndSettle();
    expect(find.byType(ScannerPage), findsNothing);
  });

  testWidgets('a sheet held still is photographed and cut out by itself', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 920);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const sheet = [
      Offset(.25, .15),
      Offset(.75, .2),
      Offset(.8, .85),
      Offset(.2, .8),
    ];
    final folder = Directory.systemTemp.createTempSync('scan');
    addTearDown(() => folder.deleteSync(recursive: true));
    final camera = _Camera()..photo = File('${folder.path}/foto.png');
    await tester.runAsync(() async {
      final recorder = ui.PictureRecorder();
      const _Table(sheet).paint(Canvas(recorder), const Size(1200, 900));
      final image = await recorder.endRecording().toImage(1200, 900);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      camera.photo!.writeAsBytesSync(data!.buffer.asUint8List());
    });
    final before = CameraPlatform.instance;
    CameraPlatform.instance = camera;
    addTearDown(() => CameraPlatform.instance = before);
    await tester.pumpWidget(const MaterialApp(home: ScannerPage()));

    Future<void> wait(bool Function() done, {int rounds = 80}) async {
      for (var i = 0; i < rounds && !done(); i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 60)),
        );
        await tester.pump(const Duration(milliseconds: 170));
      }
    }

    // Nothing but the table: it says so and takes no photo.
    camera.scene = const [];
    await wait(() => false, rounds: 12);
    expect(camera.photos, 0);
    expect(find.textContaining('Halte die Kamera'), findsOneWidget);

    camera.scene = sheet;
    await tester.tap(find.byType(CameraPreview));
    await wait(
      () => find.textContaining('Blatt erkannt').evaluate().isNotEmpty,
    );
    expect(find.textContaining('Blatt erkannt'), findsOneWidget);
    await wait(
      () => find.textContaining('Ausgeschnitten').evaluate().isNotEmpty,
      rounds: 400,
    );
    expect(camera.photos, 1);
    expect(find.byTooltip('Ändern'), findsOneWidget);
    expect(find.textContaining('Ausgeschnitten'), findsOneWidget);
    expect(find.text('Als neue Seite'), findsOneWidget);

    // The same sheet is not taken twice.
    await wait(() => false, rounds: 25);
    expect(camera.photos, 1);
    expect(find.textContaining('nächste Blatt'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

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
