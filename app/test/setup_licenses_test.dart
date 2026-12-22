import 'package:butterfly/setup.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('the licence page names everything the app brings along', (
    tester,
  ) async {
    setupLicenses();
    final packages = await tester.runAsync(
      () async => {
        await for (final entry in LicenseRegistry.licenses) ...entry.packages,
      },
    );
    expect(
      packages,
      containsAll([
        'Comfortaa',
        'Roboto',
        'Noto Sans Arabic',
        'PDFium',
        'onenote_parser (Rust)',
      ]),
    );
  });
}
