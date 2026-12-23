import 'dart:math';
import 'dart:typed_data';

import 'package:butterfly/services/photo.dart';
import 'package:butterfly/theme.dart';
import 'package:flutter/painting.dart';

/// Three colours that belong to a photo.
Future<Trio> trioOfPhoto(Uint8List bytes) async =>
    trioOfPixels((await Pixels.decode(bytes, longest: 72)).rgba);

/// The first colour carries, the second is light and calm, the third stands
/// out from the first.
Trio trioOfPixels(Uint8List rgba) {
  final sums = <int, List<int>>{};
  for (var i = 0; i + 3 < rgba.length; i += 4) {
    if (rgba[i + 3] < 128) continue;
    final r = rgba[i], g = rgba[i + 1], b = rgba[i + 2];
    final sum = sums.putIfAbsent(
      r >> 5 << 10 | g >> 5 << 5 | b >> 5,
      () => [0, 0, 0, 0],
    );
    sum[0]++;
    sum[1] += r;
    sum[2] += g;
    sum[3] += b;
  }
  if (sums.isEmpty) return ColorWorld.ink.trio;
  final found = [
    for (final [count, r, g, b] in sums.values)
      (
        HSLColor.fromColor(
          Color.fromARGB(255, r ~/ count, g ~/ count, b ~/ count),
        ),
        sqrt(count),
      ),
  ];
  HSLColor best(double Function(HSLColor color) worth) => found
      .reduce((a, b) => worth(b.$1) * b.$2 > worth(a.$1) * a.$2 ? b : a)
      .$1;
  final main = best(
    (e) => (.15 + e.saturation) * (1.1 - (e.lightness - .3).abs()),
  );
  double away(HSLColor e) {
    final distance = (e.hue - main.hue).abs() % 360;
    return min(distance, 360 - distance) / 180;
  }

  final accent = best(
    (e) =>
        (.05 + e.saturation) *
        (.15 + away(e)) *
        (1 - (e.lightness - .55).abs()),
  );
  final light = best((e) => e.lightness * e.lightness);
  return Trio(
    main
        .withLightness(main.lightness.clamp(.18, .36))
        .withSaturation(main.saturation.clamp(0, .7))
        .toColor(),
    light
        .withLightness(max(light.lightness, .91))
        .withSaturation(light.saturation.clamp(0, .6))
        .toColor(),
    accent.withLightness(accent.lightness.clamp(.55, .72)).toColor(),
  );
}
