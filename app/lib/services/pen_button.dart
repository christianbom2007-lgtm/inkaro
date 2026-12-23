import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A key that a pen sends when its button is pressed.
typedef PenKey = ({int code, String name, String device});

/// The buttons of pens that do not report them with their movements, as many
/// Lenovo pens do. Holding the button works like on any other pen. A pen that
/// only reports a click switches the button on and with the next click off.
class PenButton {
  static final instance = PenButton();

  static const _channel = MethodChannel('inkaro/stiftknopf');
  static const _stored = 'stiftknopf_tasten';

  /// Longer than that and somebody holds the button instead of clicking.
  static const _click = Duration(milliseconds: 350);

  /// A pen that tells its button both ways needs this long to show it.
  static const _settle = Duration(milliseconds: 150);

  /// What counts as pressed, in the numbers of Flutter.
  final buttons = ValueNotifier(0);

  /// True while a click keeps the button on.
  final locked = ValueNotifier(false);

  /// The learned keys and which button they stand for, 1 or 2.
  final keys = ValueNotifier<Map<int, int>>(const {});

  Completer<PenKey?>? _learning;
  final _clock = Stopwatch();
  Timer? _timer;
  bool _used = false, _closing = false;

  static int _bit(int button) =>
      button == 1 ? kPrimaryStylusButton : kSecondaryStylusButton;

  bool get _supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  Future<void> start() async {
    if (!_supported) return;
    _channel.setMethodCallHandler(handle);
    final prefs = await SharedPreferences.getInstance();
    keys.value = parseKeys(prefs.getString(_stored));
    await _send();
  }

  @visibleForTesting
  static Map<int, int> parseKeys(String? source) {
    try {
      final json = jsonDecode(source ?? '{}');
      return {
        if (json is Map)
          for (final MapEntry(:key, :value) in json.entries.take(16))
            if ((int.tryParse('$key'), value) case (final code?, final int b)
                when code > 0 && code < 100000 && (b == 1 || b == 2))
              code: b,
      };
    } on FormatException {
      return const {};
    }
  }

  Future<void> _send() =>
      _channel.invokeMethod<void>('keys', keys.value).catchError((_) {});

  Future<void> _store(Map<int, int> value) async {
    keys.value = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _stored,
      jsonEncode({for (final e in value.entries) '${e.key}': e.value}),
    );
    if (_supported) await _send();
  }

  Future<void> forget() => _store(const {});

  /// Waits for the next key of the pen and makes it the [button]. Null if none
  /// came, which means that the tablet keeps the button for itself.
  Future<PenKey?> learn(
    int button, {
    Duration wait = const Duration(seconds: 10),
  }) async {
    if (!_supported) return null;
    _learning?.complete(null);
    final learning = _learning = Completer<PenKey?>();
    await _channel.invokeMethod<void>('learn', true);
    final key = await learning.future.timeout(wait, onTimeout: () => null);
    if (_learning == learning) _learning = null;
    if (key == null) {
      await _channel.invokeMethod<void>('learn', false);
    } else {
      await _store({...keys.value, key.code: button});
    }
    return key;
  }

  void cancelLearning() {
    _learning?.complete(null);
    _learning = null;
  }

  @visibleForTesting
  Future<void> handle(MethodCall call) async {
    final arguments = call.arguments;
    switch (call.method) {
      case 'key':
        final bit = _bit((arguments as Map)['button'] as int);
        arguments['down'] == true ? _press(bit) : _release(bit);
      case 'held':
        final held = arguments as int;
        buttons.value =
            ((held & 1) != 0 ? kPrimaryStylusButton : 0) |
            ((held & 2) != 0 ? kSecondaryStylusButton : 0);
      case 'movementsTell':
        reset();
      case 'learned':
        final map = arguments as Map;
        _learning?.complete((
          code: map['code'] as int,
          name: '${map['name']}',
          device: '${map['device']}',
        ));
        _learning = null;
    }
  }

  void _press(int bit) {
    _timer?.cancel();
    _closing = locked.value && buttons.value == bit;
    _used = false;
    _clock
      ..reset()
      ..start();
    locked.value = false;
    buttons.value = bit;
  }

  void _release(int bit) {
    if (buttons.value != bit) return;
    if (_closing || _used || _clock.elapsed > _click) return reset();
    _timer = Timer(_settle, () {
      // Written meanwhile, or let go already.
      if (buttons.value == bit) locked.value = true;
    });
  }

  /// The pen touches the page, and the button changes what it does.
  void use() => _used = true;

  void reset() {
    _timer?.cancel();
    locked.value = false;
    buttons.value = 0;
    _closing = false;
  }

  /// The event as if the pen had told its button itself.
  T press<T extends PointerEvent>(T event) {
    if (buttons.value == 0 || event.kind != PointerDeviceKind.stylus) {
      return event;
    }
    if (event is PointerDownEvent) use();
    if (event is PointerUpEvent || event is PointerCancelEvent) return event;
    return event
            .copyWith(buttons: event.buttons | buttons.value)
            .transformed(event.transform)
        as T;
  }
}
