import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:butterfly/services/logger.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// The two pictures of their own somebody can give the app. They stay on this
/// device and are never part of a design that is sent to others.
class OwnPicture extends ValueNotifier<ui.Image?> {
  final String _name;
  final int _longest;
  OwnPicture._(this._name, this._longest) : super(null);

  static final backdrop = OwnPicture._('hintergrund', 2560);
  static final logo = OwnPicture._('logo', 512);

  /// Larger files are no pictures somebody would put behind their paper.
  static const maxBytes = 40 * 1024 * 1024;

  Future<File> _file() async => File(
    p.join((await getApplicationSupportDirectory()).path, 'eigene_$_name.png'),
  );

  static Future<void> loadAll() async {
    if (kIsWeb) return;
    await Future.wait([backdrop._load(), logo._load()]);
  }

  Future<void> _load() async {
    try {
      final file = await _file();
      if (!await file.exists()) return;
      _show(await _decode(await file.readAsBytes()));
    } catch (error, stackTrace) {
      talker.warning('Eigenes Bild', error, stackTrace);
    }
  }

  void _show(ui.Image? image) {
    final old = value;
    value = image;
    // The last frame may still be drawing it.
    if (old != null) Future.delayed(const Duration(seconds: 1), old.dispose);
  }

  /// Takes over what [bytes] shows. Only the drawn picture is kept, so place
  /// and time of a photo and anything hidden in the file are gone.
  Future<void> change(Uint8List bytes) async {
    if (bytes.length > maxBytes) {
      throw const FormatException('Das Bild ist zu groß');
    }
    final image = await _decode(bytes);
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      final file = await _file();
      final fresh = File('${file.path}.neu');
      await fresh.writeAsBytes(data!.buffer.asUint8List(), flush: true);
      await fresh.rename(file.path);
    } catch (_) {
      image.dispose();
      rethrow;
    }
    _show(image);
  }

  Future<void> remove() async {
    _show(null);
    final file = await _file();
    if (await file.exists()) await file.delete();
  }

  Future<ui.Image> _decode(Uint8List bytes) async {
    final codec = await ui.instantiateImageCodecWithSize(
      await ui.ImmutableBuffer.fromUint8List(bytes),
      getTargetSize: (width, height) {
        final scale = _longest / max(width, height);
        if (scale >= 1) return const ui.TargetImageSize();
        return ui.TargetImageSize(
          width: max(1, (width * scale).round()),
          height: max(1, (height * scale).round()),
        );
      },
    );
    try {
      return (await codec.getNextFrame()).image;
    } finally {
      codec.dispose();
    }
  }
}
