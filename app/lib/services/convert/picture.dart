import 'dart:math';
import 'dart:ui' as ui;

import 'package:butterfly/services/convert/file_check.dart';
import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;

/// Reads a picture from outside. Its size is looked at before it is unpacked,
/// because a small file can claim to be larger than the whole memory.
Future<ui.Image> readPicture(Uint8List bytes, {int longest = 6000}) async {
  try {
    return await _decode(bytes, longest);
  } on ImportRefused {
    rethrow;
  } catch (_) {
    final other = await compute(_convert, bytes);
    if (other != null) return _decode(other, longest);
    throw const ImportRefused(
      'Dieses Bild kann das Gerät nicht lesen. Fotos im HEIC-Format gehen auf '
      'Android direkt, unter Windows speicherst du sie vorher als JPG.',
    );
  }
}

Future<ui.Image> _decode(Uint8List bytes, int longest) async {
  final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
  try {
    final descriptor = await ui.ImageDescriptor.encoded(buffer);
    try {
      final (width, height) = (descriptor.width, descriptor.height);
      if (width * height > 400000000) throw const ImportRefused(_large);
      final scale = min(1.0, longest / max(width, height));
      final codec = await descriptor.instantiateCodec(
        targetWidth: scale < 1 ? max(1, (width * scale).round()) : null,
        targetHeight: scale < 1 ? max(1, (height * scale).round()) : null,
      );
      try {
        return (await codec.getNextFrame()).image;
      } finally {
        codec.dispose();
      }
    } finally {
      descriptor.dispose();
    }
  } finally {
    buffer.dispose();
  }
}

const _large = 'Das Bild hat zu viele Bildpunkte.';

/// Formats that the device does not know, such as TIFF.
Uint8List? _convert(Uint8List bytes) {
  try {
    final decoder = img.findDecoderForData(bytes);
    final info = decoder?.startDecode(bytes);
    if (info == null) return null;
    if (info.width * info.height > 60000000) {
      throw const ImportRefused(_large);
    }
    final image = decoder!.decode(bytes, frame: 0);
    return image == null ? null : img.encodePng(image);
  } on ImportRefused {
    rethrow;
  } catch (_) {
    return null;
  }
}
