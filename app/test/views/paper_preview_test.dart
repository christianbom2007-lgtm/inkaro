import 'package:butterfly/dialogs/new_notebook.dart';
import 'package:butterfly/dialogs/paper.dart';
import 'package:butterfly/models/paper.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('papers lie the way they are and show their lines', (
    tester,
  ) async {
    for (final landscape in [false, true]) {
      final paper = Paper.all.firstWhere((e) => e.landscape == landscape);
      await tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: SizedBox(
              width: 150,
              height: 214,
              child: Material(
                child: PreviewTile(
                  label: paper.name,
                  landscape: paper.landscape,
                  selected: false,
                  onTap: () {},
                  child: PaperImage(paper),
                ),
              ),
            ),
          ),
        ),
      );
      final size = tester.getSize(find.byType(PaperImage));
      expect(size.width > size.height, landscape);
      await tester.runAsync(() => paper.toCorner());
      await tester.pumpAndSettle();
      final image = tester.widget<RawImage>(find.byType(RawImage)).image!;
      final bytes = (await tester.runAsync(image.toByteData))!;
      final colors = {
        for (var i = 0; i < bytes.lengthInBytes; i += 4) bytes.getUint32(i),
      };
      expect(colors.length, greaterThan(1));
    }
  });
}
