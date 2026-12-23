import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:butterfly/cubits/settings.dart';
import 'package:butterfly/cubits/transform.dart';
import 'package:butterfly/renderers/renderer.dart';
import 'package:butterfly/services/page_effects.dart';
import 'package:butterfly/widgets/motion.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:dart_leap/dart_leap.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

ui.Image _sheet() {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)
    ..drawRect(
      const Rect.fromLTWH(0, 0, 400, 560),
      Paint()..color = const Color(0xFFFFFFFF),
    );
  final line = Paint()
    ..color = const Color(0xFF2458E6)
    ..strokeWidth = 6;
  for (var y = 40.0; y < 540; y += 40) {
    canvas.drawLine(Offset(30, y), Offset(y.toInt() % 3 * 40 + 260, y), line);
  }
  return recorder.endRecording().toImageSync(400, 560);
}

PenRenderer _stroke(SRGBColor color) => PenRenderer(
  PenElement(
    id: 'a',
    points: const [PathPoint(100, 200), PathPoint(300, 220)],
    property: PenProperty(
      strokeWidth: 12,
      paint: SolidElementPaint(color: color),
    ),
  ),
);

void main() {
  Future<PageEffects> show(
    WidgetTester tester, {
    bool Function(PageEffect)? isOn,
  }) async {
    final effects = PageEffects(tester, isOn ?? (_) => true);
    addTearDown(effects.dispose);
    await tester.pumpWidget(
      RepaintBoundary(
        key: const Key('bild'),
        child: ColoredBox(
          color: const Color(0xFF15181E),
          child: CustomPaint(
            size: Size.infinite,
            painter: PageEffectsPainter(effects, const CameraTransform()),
          ),
        ),
      ),
    );
    return effects;
  }

  Future<ui.Image> picture(WidgetTester tester, String name) async {
    final image = await tester.runAsync(
      () => captureImage(tester.element(find.byKey(const Key('bild')))),
    );
    final folder = Platform.environment['BILDER'];
    if (folder != null) {
      await tester.runAsync(() async {
        final data = await image!.toByteData(format: ui.ImageByteFormat.png);
        await File('$folder/$name.png')
            .writeAsBytes(data!.buffer.asUint8List());
      });
    }
    return image!;
  }

  Future<Color> pixel(WidgetTester tester, ui.Image image, Offset at) async {
    final data = await tester.runAsync(image.toByteData);
    final index = (at.dy.round() * image.width + at.dx.round()) * 4;
    return Color.fromARGB(
      255,
      data!.getUint8(index),
      data.getUint8(index + 1),
      data.getUint8(index + 2),
    );
  }

  for (final (removed, forward, name) in [
    (false, true, 'umblaettern'),
    (false, false, 'zurueck'),
    (true, true, 'zerknuellen'),
  ]) {
    testWidgets('$name: das Blatt ist erst da und dann weg', (tester) async {
      final effects = await show(tester);
      final image = _sheet();
      effects.leave(
        image,
        const Rect.fromLTWH(200, 20, 400, 560),
        removed: removed,
        forward: forward,
        back: Colors.white,
      );
      // The original may go at once, as it does when the page is redrawn.
      image.dispose();
      await tester.pump();
      const spot = Offset(400, 310);
      var shot = await picture(tester, '${name}_0');
      expect(
        (await pixel(tester, shot, spot)).computeLuminance(),
        closeTo(1, .02),
      );
      for (var i = 1; i < 9; i++) {
        await tester.pump(const Duration(milliseconds: 80));
        shot = await picture(tester, '${name}_$i');
      }
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 60));
      }
      await tester.pump();
      shot = await picture(tester, '${name}_9');
      expect(await pixel(tester, shot, spot), const Color(0xFF15181E));
      expect(effects.isActive, false);
      expect(tester.binding.hasScheduledFrame, false);
    });
  }

  testWidgets('Krümel fallen, werden weggepustet und kosten dann nichts', (
    tester,
  ) async {
    final effects = await show(tester);
    for (var i = 0; i < 12; i++) {
      effects.rub(Offset(200 + i * 15, 300), 14, Colors.blue);
    }
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    await picture(tester, 'kruemel_0');
    expect(effects.isActive, true);
    effects.blow();
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 40));
    }
    await picture(tester, 'kruemel_1');
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(effects.isActive, false);
    expect(tester.binding.hasScheduledFrame, false);
  });

  testWidgets('Tinte glänzt und trocknet, Textmarker nicht', (tester) async {
    final effects = await show(tester);
    effects.dry(_stroke(const SRGBColor(0x40FFEE00)));
    expect(effects.isActive, false);
    effects.dry(_stroke(const SRGBColor(0xFF2458E6)));
    await tester.pump();
    await picture(tester, 'tinte');
    expect(effects.isActive, true);
    await tester.pump(const Duration(seconds: 2));
    await tester.pump();
    expect(effects.isActive, false);
  });

  testWidgets('Ausgeschaltet geschieht nichts', (tester) async {
    final effects = await show(tester, isOn: (_) => false);
    final image = _sheet();
    for (final removed in [true, false]) {
      effects.leave(
        image,
        const Rect.fromLTWH(0, 0, 400, 560),
        removed: removed,
        forward: true,
        back: Colors.white,
      );
    }
    effects
      ..rub(Offset.zero, 5, Colors.red)
      ..dry(_stroke(const SRGBColor(0xFF2458E6)));
    expect(effects.isActive, false);
    image.dispose();
  });

  testWidgets('Titelblätter neigen sich mit dem Tablet und der Maus', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: DepthCover(
            radius: BorderRadius.circular(8),
            child: const SizedBox(width: 200, height: 260),
          ),
        ),
      ),
    );
    Matrix4 matrix() => tester
        .widget<Transform>(
          find.descendant(
            of: find.byType(DepthCover),
            matching: find.byType(Transform),
          ),
        )
        .transform;
    final flat = matrix();
    for (var i = 0; i < 20; i++) {
      DeviceTilt.feel(const Offset(0, .5));
    }
    await tester.pump();
    expect(matrix(), flat, reason: 'Ruhig gehalten bleibt alles flach');
    for (var i = 0; i < 10; i++) {
      DeviceTilt.feel(const Offset(.3, .5));
    }
    await tester.pump();
    expect(matrix(), isNot(flat));
    // The new way of holding it becomes the usual one.
    for (var i = 0; i < 900; i++) {
      DeviceTilt.feel(const Offset(.3, .5));
    }
    expect(DeviceTilt.value.value.distance, lessThan(.02));

    final mouse = await tester.createGesture(kind: ui.PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(
      tester.getCenter(find.byType(DepthCover)) + const Offset(90, 100),
    );
    await tester.pumpAndSettle();
    expect(matrix().storage.map((e) => e.abs()).reduce(max), greaterThan(0));
    expect(matrix(), isNot(flat));
  });

  test('ab Werk an und aus, und ein Schalter für alles', () {
    const fresh = ButterflySettings();
    const off = {
      PageEffect.ink,
      PageEffect.fan,
      PageEffect.wear,
      PageEffect.secret,
      PageEffect.depth,
      PageEffect.shelf,
    };
    for (final effect in PageEffect.values) {
      final atStart = !off.contains(effect);
      expect(effect.isOn(fresh), atStart, reason: effect.name);
      final changed = fresh.copyWith(flags: [effect.flag]);
      expect(effect.isOn(changed), !atStart);
      // All off means all off, but what was chosen is still known.
      final none = fresh.copyWith(flags: [effect.flag, PageEffect.allOff]);
      expect(effect.isOn(none), isFalse);
      expect(effect.isChosen(none), !atStart);
    }
  });

  Future<int> bright(WidgetTester tester) async {
    late int count;
    await tester.runAsync(() async {
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(const Key('bild')),
      );
      final image = await boundary.toImage();
      final data = (await image.toByteData())!;
      count = 0;
      for (var i = 0; i < data.lengthInBytes; i += 4) {
        if (data.getUint8(i) > 90) count++;
      }
    });
    return count;
  }

  testWidgets('die Spur des Laserpointers verglüht ganz', (tester) async {
    // It is a tool, so it also works while all effects are off.
    final effects = await show(tester, isOn: (_) => false);
    expect(await bright(tester), 0);
    for (var i = 0; i < 20; i++) {
      effects.shine(
        1,
        Offset(100 + i * 12, 200),
        color: const Color(0xFFFF3B4E),
        width: 6,
        hold: .3,
        fade: 1.1,
        together: false,
        start: i == 0,
      );
      await tester.pump(const Duration(milliseconds: 16));
    }
    final whole = await bright(tester);
    expect(whole, greaterThan(400));
    effects.dim(1);
    await tester.pump(const Duration(milliseconds: 900));
    expect(await bright(tester), inExclusiveRange(0, whole));
    await tester.pump(const Duration(seconds: 2));
    await tester.pump();
    expect(await bright(tester), 0);
    expect(effects.isActive, isFalse);
    // Nothing goes on moving afterwards, that would cost battery.
    await tester.pumpAndSettle();
  });

  testWidgets('Geheimtinte ist nur eine Spur, und Reiben zeigt sie kurz', (
    tester,
  ) async {
    addTearDown(() => PenRenderer.hidesSecrets = false);
    final plain = _stroke(SRGBColor.white);
    final secret = PenRenderer(
      plain.element.copyWith(extra: const {secretInk: true}),
    );
    PenRenderer.hidesSecrets = false;
    // Whoever turns the effect off can read everything.
    expect(secret.isSecret, isTrue);
    expect(secret.isHidden, isFalse);
    PenRenderer.hidesSecrets = true;
    expect(secret.isHidden, isTrue);
    expect(plain.isHidden, isFalse);

    final effects = await show(tester);
    effects.reveal(secret, seconds: 1);
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(const Duration(milliseconds: 500));
    expect(await bright(tester), greaterThan(100));
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(await bright(tester), 0);
    expect(effects.isActive, isFalse);
  });
}
