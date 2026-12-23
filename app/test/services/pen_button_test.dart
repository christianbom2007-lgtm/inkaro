import 'package:butterfly/services/pen_button.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late PenButton button;
  setUp(() => button = PenButton());
  Future<void> key(bool down, [int number = 1]) =>
      button.handle(MethodCall('key', {'button': number, 'down': down}));
  const touch = PointerDownEvent(
    kind: PointerDeviceKind.stylus,
    buttons: kStylusContact,
  );

  testWidgets('a held button counts while it is held', (tester) async {
    await key(true);
    expect(button.press(touch).buttons, kStylusContact | kPrimaryStylusButton);
    await key(false);
    expect(button.buttons.value, 0);
    await tester.pump(const Duration(seconds: 1));
    expect(button.locked.value, false);
  });

  testWidgets('a click switches it on, the next one off', (tester) async {
    await key(true);
    await key(false);
    await tester.pump(const Duration(milliseconds: 200));
    expect(button.locked.value, true);
    for (var i = 0; i < 3; i++) {
      expect(button.press(touch).buttons & kPrimaryStylusButton, isNot(0));
    }
    await key(true);
    await key(false);
    await tester.pump(const Duration(milliseconds: 200));
    expect(button.locked.value, false);
    expect(button.press(touch), same(touch));
  });

  testWidgets('a pen that also tells it with its movements never locks', (
    tester,
  ) async {
    await key(true);
    await key(false);
    await button.handle(const MethodCall('movementsTell'));
    await tester.pump(const Duration(seconds: 1));
    expect(button.locked.value, false);
    expect(button.buttons.value, 0);
  });

  testWidgets('fingers and the place stay untouched', (tester) async {
    await button.handle(const MethodCall('held', 2));
    const finger = PointerDownEvent();
    expect(button.press(finger), same(finger));
    final moved = const PointerMoveEvent(
      kind: PointerDeviceKind.stylus,
      position: Offset(100, 50),
      pressure: .4,
    ).transformed(Matrix4.translationValues(-30, -20, 0));
    final pressed = button.press(moved);
    expect(pressed.buttons & kSecondaryStylusButton, isNot(0));
    expect(pressed.localPosition, const Offset(70, 30));
    expect(pressed.pressure, .4);
  });

  test('only sensible learned keys are read', () {
    expect(PenButton.parseKeys('{"604":1,"x":1,"9":3,"-4":1,"7":"1"}'), {
      604: 1,
    });
    expect(PenButton.parseKeys('{'), isEmpty);
    expect(PenButton.parseKeys(null), isEmpty);
  });
}
