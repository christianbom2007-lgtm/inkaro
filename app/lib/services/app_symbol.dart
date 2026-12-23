import 'dart:ui' as ui;

import 'package:butterfly/models/edition.dart';
import 'package:butterfly/services/logger.dart';
import 'package:butterfly/widgets/look.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';

/// Android only knows the symbols that are part of the app, in the order of
/// [accents].
const androidSymbols = [
  'blau',
  'tuerkis',
  'gruen',
  'orange',
  'rot',
  'pink',
  'violett',
  'graphit',
];

/// The symbol that comes closest to a colour the person mixed.
String nearestSymbol(Color accent) {
  final wanted = HSLColor.fromColor(accent);
  if (wanted.saturation < .2) return androidSymbols.last;
  var best = androidSymbols.first;
  var distance = double.infinity;
  for (final (index, (_, color)) in accents.indexed) {
    if (index == accents.length - 1) continue;
    final hue = (HSLColor.fromColor(color).hue - wanted.hue).abs();
    final turn = hue > 180 ? 360 - hue : hue;
    if (turn < distance) (best, distance) = (androidSymbols[index], turn);
  }
  return best;
}

Future<Uint8List> _draw(Color accent, int size) async {
  final info = await vg.loadPicture(SvgStringLoader(crystalSvg(accent)), null);
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder)
    ..scale(size / info.size.width)
    ..drawPicture(info.picture);
  final picture = recorder.endRecording();
  final image = await picture.toImage(size, size);
  final bytes = await image.toByteData(
    format: ui.ImageByteFormat.rawStraightRgba,
  );
  image.dispose();
  picture.dispose();
  info.picture.dispose();
  return bytes!.buffer.asUint8List();
}

/// Gives the app symbol outside of the app the chosen colour: on the home
/// screen of Android, in the title bar and the task bar of Windows.
Future<void> applyAppSymbol(Color accent) async {
  if (Edition.ownLogo) return;
  try {
    switch (defaultTargetPlatform) {
      case TargetPlatform.android when !kIsWeb:
        await const MethodChannel('linwood.dev/butterfly')
            .invokeMethod<void>('setSymbol', nearestSymbol(accent));
      case TargetPlatform.windows when !kIsWeb:
        await const MethodChannel('linwood.dev/butterfly/window')
            .invokeMethod<void>('setIcon', {
              'small': await _draw(accent, 32),
              'big': await _draw(accent, 64),
            });
      default:
    }
  } on MissingPluginException {
    // Without the native part, as in tests, the symbol stays as it is.
  } catch (error, stackTrace) {
    talker.warning('App-Symbol nicht geändert', error, stackTrace);
  }
}
