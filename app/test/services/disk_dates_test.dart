import 'dart:io';

import 'package:butterfly/services/trash.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lw_file_system/lw_file_system.dart';

void main() {
  test('Notizen auf dem Gerät bekommen ihr Änderungsdatum', () async {
    final folder = Directory.systemTemp.createTempSync('daten');
    addTearDown(() => folder.deleteSync(recursive: true));
    final day = DateTime(2026, 5, 4, 12);
    File('${folder.path}/Uni/Mathe.bfly')
      ..createSync(recursive: true)
      ..writeAsStringSync('abc')
      ..setLastModifiedSync(day);
    final server = DateTime(2020);
    final result = await withDiskDates([
      FileSystemFile<String>(AssetLocation.local('/Uni/Mathe.bfly')),
      FileSystemFile<String>(AssetLocation.local('Fehlt.bfly')),
      FileSystemFile<String>(
        const AssetLocation(remote: 'server', path: 'Uni/Mathe.bfly'),
        lastModified: server,
      ),
    ], folder.path);
    expect(result.map((e) => e.lastModified), [day, null, server]);
    expect(result.first.size, 3);
  });
}
