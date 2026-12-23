import 'package:butterfly/theme.dart';
import 'package:butterfly/widgets/feel.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('eine Reihe blendet nur dort aus, wo es weitergeht', (
    tester,
  ) async {
    Future<void> show(int count) => tester.pumpWidget(
      MaterialApp(
        home: SideFade(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (var i = 0; i < count; i++)
                  const SizedBox(width: 300, height: 50),
              ],
            ),
          ),
        ),
      ),
    );
    BlendMode mode() =>
        tester.widget<ShaderMask>(find.byType(ShaderMask)).blendMode;

    await show(1);
    await tester.pumpAndSettle();
    expect(mode(), BlendMode.dst);
    await show(9);
    await tester.pumpAndSettle();
    expect(mode(), BlendMode.dstIn);
    await tester.drag(find.byType(SideFade), const Offset(-300, 0));
    await tester.pumpAndSettle();
    expect(mode(), BlendMode.dstIn);
  });

  testWidgets('das Anführungszeichen hängt in den Rand', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [HangingText('Kalender'), HangingText('„Termin“ gleich')],
        ),
      ),
    );
    expect(tester.getTopLeft(find.text('Kalender')).dx, 0);
    expect(tester.getTopLeft(find.text('„Termin“ gleich')).dx, lessThan(0));
  });

  testWidgets('mit der Tabulatortaste sieht man, wo man ist', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: getThemeData('', true),
        home: Center(
          child: FilledButton(onPressed: () {}, child: const Text('Weiter')),
        ),
      ),
    );
    BorderSide side() =>
        (tester
                    .widget<Material>(
                      find.descendant(
                        of: find.byType(FilledButton),
                        matching: find.byType(Material),
                      ),
                    )
                    .shape!
                as OutlinedBorder)
            .side;
    expect(side(), BorderSide.none);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    expect(side().width, 2);
  });
}
