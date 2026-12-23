import 'dart:io';

import 'package:butterfly/dialogs/design.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('die Galerie zeigt jede Datei aus dem Ordner', () async {
    expect(
      await galleryDesigns(),
      hasLength(Directory('designs').listSync().length),
    );
  });
}
