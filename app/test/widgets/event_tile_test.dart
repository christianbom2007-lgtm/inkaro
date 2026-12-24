import 'package:butterfly/services/google_calendar.dart';
import 'package:butterfly/widgets/time_grid.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  /// The lines in which [text] stands.
  List<String> lines(WidgetTester tester, String text) {
    final paragraph = tester.renderObject<RenderParagraph>(
      find.descendant(of: find.text(text), matching: find.byType(RichText)),
    );
    final result = <String>[];
    double? top;
    for (var i = 0; i < text.length; i++) {
      final boxes = paragraph.getBoxesForSelection(
        TextSelection(baseOffset: i, extentOffset: i + 1),
      );
      if (boxes.isEmpty) continue;
      if (top == null || (boxes.first.top - top).abs() > 4) {
        top = boxes.first.top;
        result.add('');
      }
      result.last += text[i];
    }
    return result;
  }

  testWidgets('a narrow lesson never breaks a word in two', (tester) async {
    for (final width in [
      44.0,
      for (var i = 50.0; i < 100; i++) i,
      113.0,
      160.0,
    ]) {
      for (final title in [
        'Mathematik',
        'Geschichte',
        'Lineare Algebra',
        'Informatik',
      ]) {
        final start = DateTime(2026, 12, 21, 8, 15);
        await tester.pumpWidget(
          MaterialApp(
            home: Center(
              child: SizedBox(
                width: width,
                height: 90,
                child: EventTile(
                  event: CalendarEvent(
                    id: 'a',
                    title: title,
                    start: start,
                    end: start.add(const Duration(minutes: 90)),
                    place: 'Bibliothek',
                  ),
                  end: start.add(const Duration(minutes: 90)),
                  now: start,
                  onTap: () {},
                ),
              ),
            ),
          ),
        );
        expect(tester.takeException(), isNull);
        for (final text in [title, 'Bibliothek']) {
          for (final line in lines(tester, text).skip(1)) {
            expect(
              text.contains(' $line'),
              isTrue,
              reason: '$text at $width breaks before "$line"',
            );
          }
        }
      }
    }
  });
}
