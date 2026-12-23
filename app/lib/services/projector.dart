import 'dart:async';
import 'dart:ui' as ui;

import 'package:butterfly/services/logger.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// A second screen, such as a projector or a television.
class Projector {
  static const _channel = MethodChannel('inkaro/beamer');

  /// The size of the second screen, or null while there is none.
  final screen = ValueNotifier<ui.Size?>(null);
  bool _closed = false;

  static bool get isSupported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.windows);

  static ui.Size? _size(Object? value) => switch (value) {
    {'width': final int width, 'height': final int height}
        when width > 0 && height > 0 =>
      ui.Size(width.toDouble(), height.toDouble()),
    _ => null,
  };

  Future<void> start() async {
    if (!isSupported) return;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'changed' && !_closed) {
        screen.value = _size(call.arguments);
      }
    });
    final size = _size(await _ask('screen'));
    if (!_closed) screen.value = size;
  }

  Future<Object?> _ask(String method, [Object? arguments]) async {
    if (!isSupported) return null;
    try {
      return await _channel.invokeMethod<Object?>(method, arguments);
    } on MissingPluginException {
      return null;
    } on PlatformException catch (error, stackTrace) {
      talker.warning('Beamer', error, stackTrace);
      return null;
    }
  }

  /// Whether the picture can be seen there now.
  Future<bool> show(ui.Image image) async {
    final data = await image.toByteData();
    if (data == null || _closed) return false;
    return await _ask('show', {
          'pixels': data.buffer.asUint8List(),
          'width': image.width,
          'height': image.height,
        }) ==
        true;
  }

  /// A red dot at a place from 0 to 1, or none.
  void point(ui.Offset? place) =>
      unawaited(_ask('point', {'x': ?place?.dx, 'y': ?place?.dy}));

  Future<void> close() async {
    _closed = true;
    if (isSupported) _channel.setMethodCallHandler(null);
    await _ask('close');
    screen.dispose();
  }
}
