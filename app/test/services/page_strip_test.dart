import 'dart:math';

import 'package:butterfly/services/page_strip.dart';
import 'package:butterfly/models/paper.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('sheets and whiteboards are told apart', () {
    final paper = Paper.all.first;
    final sheet = DocumentPage(
      backgrounds: [paper.toBackground()],
      areas: [paper.toArea('Blatt')],
    );
    expect(sheetOf(sheet)!.height, paper.toArea('Blatt').height);
    expect(sheetOf(const DocumentPage()), isNull);
    // A picture placed on a whiteboard brings its own area.
    expect(
      sheetOf(
        const DocumentPage(
          areas: [Area(width: 10, height: 10, position: Point(5, 5))],
        ),
      ),
      isNull,
    );
    // A PDF placed on a sheet brings one too. The sheet stays a sheet.
    expect(
      sheetOf(
        sheet.copyWith(
          areas: [
            ...sheet.areas,
            const Area(width: 10, height: 10, position: Point(5, 5)),
          ],
        ),
      ),
      sheetOf(sheet),
    );
  });
}
