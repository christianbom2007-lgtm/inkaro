import 'package:butterfly/services/app_symbol.dart';
import 'package:butterfly/widgets/look.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('jede Farbe hat ihr Symbol für Android', () {
    expect(androidSymbols, hasLength(accents.length));
    for (final (index, (_, color)) in accents.indexed) {
      expect(nearestSymbol(color), androidSymbols[index]);
    }
    expect(nearestSymbol(const Color(0xFFFF2222)), 'rot');
    expect(nearestSymbol(const Color(0xFF888888)), 'graphit');
  });

  testWidgets('Windows bekommt das Symbol in zwei Größen', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    const channel = MethodChannel('linwood.dev/butterfly/window');
    final messenger = tester.binding.defaultBinaryMessenger;
    Map? sent;
    messenger.setMockMethodCallHandler(channel, (call) async {
      sent = call.arguments as Map;
      return null;
    });
    await tester.runAsync(() => applyAppSymbol(accents[2].$2));
    debugDefaultTargetPlatformOverride = null;
    messenger.setMockMethodCallHandler(channel, null);
    final small = sent!['small'] as Uint8List, big = sent!['big'] as Uint8List;
    expect(small.length, 32 * 32 * 4);
    expect(big.length, 64 * 64 * 4);
    // Rounded corner: transparent outside, covered in the middle.
    expect(big[3], 0);
    expect(big[(32 * 64 + 32) * 4 + 3], 255);
  });
}
