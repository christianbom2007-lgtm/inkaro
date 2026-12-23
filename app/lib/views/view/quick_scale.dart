import 'package:flutter/gestures.dart';

/// Notices earlier than usual that two fingers zoom. Flutter waits until they
/// have moved 18 points apart, which feels as if the page were stuck.
class QuickScaleRecognizer extends ScaleGestureRecognizer {
  QuickScaleRecognizer({super.debugOwner});

  static const slop = 10.0;

  final _starts = <int, Offset>{};
  final _places = <int, Offset>{};
  bool _decided = false;

  /// One finger moves the page after the same short way.
  @override
  set gestureSettings(DeviceGestureSettings? settings) =>
      super.gestureSettings = const DeviceGestureSettings(touchSlop: slop / 2);

  @override
  void handleEvent(PointerEvent event) {
    final pointer = event.pointer;
    switch (event) {
      case PointerDownEvent():
        _places[pointer] = event.position;
        // The way counts from where the last finger came down.
        _starts
          ..clear()
          ..addAll(_places);
      case PointerMoveEvent():
        _places[pointer] = event.position;
      case PointerUpEvent() || PointerCancelEvent():
        _places.remove(pointer);
        _starts.remove(pointer);
        if (_places.isEmpty) _decided = false;
    }
    if (!_decided && _starts.length > 1 && _hasMoved) {
      _decided = true;
      resolve(GestureDisposition.accepted);
    }
    super.handleEvent(event);
  }

  bool get _hasMoved =>
      _starts.entries.any((e) => (_places[e.key]! - e.value).distance > slop);

  @override
  void rejectGesture(int pointer) {
    _places.remove(pointer);
    _starts.remove(pointer);
    if (_places.isEmpty) _decided = false;
    super.rejectGesture(pointer);
  }
}
