import 'package:butterfly/services/note_map.dart';
import 'package:butterfly/views/home/note_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('names stay readable and apart in a wide sky', (tester) async {
    tester.view
      ..physicalSize = const Size(1280, 800)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final stars = [
      for (var i = 0; i < 14; i++) NoteStar(path: '/Fach $i.bfly', pages: 3),
    ];
    String? opened;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: NoteMap(
            stars: Future.value(stars),
            onOpen: (path) => opened = path,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final names = [
      for (var i = 0; i < 14; i++) tester.getRect(find.text('Fach $i')),
    ];
    for (final (index, name) in names.indexed) {
      expect(name.height, greaterThan(11));
      for (final other in names.skip(index + 1)) {
        expect(name.overlaps(other), isFalse);
      }
    }
    // Also next to the name, where only the enlarged part reaches.
    await tester.tapAt(names[3].centerLeft - const Offset(8, 0));
    expect(opened, '/Fach 3.bfly');
  });
}
