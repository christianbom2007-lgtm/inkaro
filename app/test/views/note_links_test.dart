import 'dart:math';

import 'package:butterfly/views/note_links.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('eine Verknüpfung übersteht Speichern und Laden', () {
    final link = createNoteLink(
      'Uni/Ideen.bfly',
      const Point(1, 2),
      dark: true,
    );
    final loaded = PadElement.fromJson(link.toJson());
    expect(noteLinkOf(loaded), 'Uni/Ideen.bfly');
  });

  test('verschobene Notizen werden wiedergefunden, mehrdeutige nicht', () {
    const notes = ['/A.bfly', 'Uni/Ideen.bfly', 'X/B.bfly', 'Y/B.bfly'];
    expect(resolveNoteLink('Uni/Ideen.bfly', notes), 'Uni/Ideen.bfly');
    expect(resolveNoteLink('/Alt/Ideen.bfly', notes), 'Uni/Ideen.bfly');
    expect(resolveNoteLink('Z/B.bfly', notes), isNull);
    expect(resolveNoteLink('fehlt.bfly', notes), isNull);
  });
}
