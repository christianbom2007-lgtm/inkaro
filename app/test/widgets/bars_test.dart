import 'package:butterfly/cubits/settings.dart';
import 'package:butterfly/models/kit.dart';
import 'package:butterfly/models/kit_presets.dart';
import 'package:butterfly/widgets/bars.dart';
import 'package:butterfly/widgets/look.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late SettingsCubit cubit;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    cubit = SettingsCubit(await SharedPreferences.getInstance());
    WritingSpot.now.value = null;
  });
  tearDown(() => cubit.close());

  Future<void> pump(WidgetTester tester, Widget child) => tester.pumpWidget(
    MaterialApp(
      home: BlocProvider.value(
        value: cubit,
        child: BlocBuilder<SettingsCubit, ButterflySettings>(
          builder: (context, settings) => Look(kit: settings.kit, child: child),
        ),
      ),
    ),
  );

  testWidgets('a bar can be dragged to an edge and into the middle', (
    tester,
  ) async {
    await pump(
      tester,
      const Align(
        alignment: Alignment.topLeft,
        child: BarHandle(
          direction: Axis.vertical,
          child: SizedBox(width: 60, height: 60),
        ),
      ),
    );
    Future<void> drag(Offset to) async {
      final finger = await tester.startGesture(const Offset(30, 30));
      await finger.moveTo(const Offset(80, 80));
      await finger.moveTo(to);
      await tester.pump();
      await finger.up();
      await tester.pump();
    }

    await drag(const Offset(400, 590));
    expect(cubit.state.dock, ToolbarPosition.bottom);
    await drag(const Offset(10, 300));
    expect(cubit.state.dock, ToolbarPosition.left);
    await drag(const Offset(400, 300));
    expect(cubit.state.kit.place, isNotNull);
    await drag(const Offset(790, 300));
    expect(cubit.state.kit.place, isNull);
    expect(cubit.state.dock, ToolbarPosition.right);
  });

  testWidgets('the picture lands even if the bar is built anew', (
    tester,
  ) async {
    await pump(
      tester,
      Builder(
        builder: (context) => BlocBuilder<SettingsCubit, ButterflySettings>(
          builder: (context, settings) => Align(
            key: ValueKey(settings.dock),
            alignment: Alignment.topLeft,
            child: const YieldsToPen(
              child: BarHandle(
                direction: Axis.vertical,
                child: SizedBox(width: 60, height: 60),
              ),
            ),
          ),
        ),
      ),
    );
    final painted = find.byType(CustomPaint).evaluate().length;
    for (final to in const [Offset(400, 590), Offset(10, 300)]) {
      final finger = await tester.startGesture(const Offset(30, 30));
      await finger.moveTo(const Offset(80, 80));
      await tester.pump(const Duration(milliseconds: 40));
      expect(find.byType(CustomPaint).evaluate().length, painted + 1);
      await finger.moveTo(to);
      await tester.pump(const Duration(milliseconds: 40));
      await finger.up();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byType(CustomPaint).evaluate().length, painted);
    }
  });

  testWidgets('a free bar never leaves the screen', (tester) async {
    for (final place in const [(0.0, 0.0), (1.0, 1.0), (.5, 1.0)]) {
      await pump(
        tester,
        FreeBar(
          place: place,
          child: const SizedBox(key: ValueKey('bar'), width: 200, height: 50),
        ),
      );
      final rect = tester.getRect(find.byKey(const ValueKey('bar')));
      expect(rect.left, greaterThanOrEqualTo(0));
      expect(rect.right, lessThanOrEqualTo(800));
      expect(rect.bottom, lessThanOrEqualTo(600));
    }
  });

  for (final way in WhileWriting.values) {
    testWidgets('bars behave as chosen while writing: ${way.name}', (
      tester,
    ) async {
      await cubit.changeKit((kit) => kit.copyWith(writing: way));
      var pressed = 0;
      await pump(
        tester,
        Align(
          alignment: Alignment.topLeft,
          child: YieldsToPen(
            child: TextButton(
              onPressed: () => pressed++,
              child: const Text('Stift'),
            ),
          ),
        ),
      );
      double opacity() =>
          tester.widget<AnimatedOpacity>(find.byType(AnimatedOpacity)).opacity;
      WritingSpot.now.write(const Offset(500, 500));
      await tester.pump();
      final far = way == WhileWriting.stay || way == WhileWriting.dodge;
      expect(opacity(), far ? 1 : lessThan(.5));
      WritingSpot.now.write(const Offset(20, 20));
      await tester.pumpAndSettle();
      expect(opacity(), way == WhileWriting.stay ? 1 : lessThan(.5));
      await tester.tap(find.byType(TextButton), warnIfMissed: false);
      expect(pressed, way == WhileWriting.stay ? 1 : 0);
      WritingSpot.now.lift();
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(opacity(), 1);
      await tester.tap(find.byType(TextButton));
      expect(pressed, way == WhileWriting.stay ? 2 : 1);
    });
  }

  test('presets can be taken back and the usual one restores all', () async {
    final before = cubit.state.kit;
    await KitPreset.left.choose(cubit);
    expect(KitPreset.of(cubit.state), KitPreset.left);
    expect(cubit.canUndoKit, isTrue);
    await cubit.undoKit();
    expect(cubit.state.kit, before);
    for (final preset in KitPreset.values) {
      await preset.choose(cubit);
      expect(KitPreset.of(cubit.state), preset);
    }
    await cubit.resetKit();
    expect(KitPreset.of(cubit.state), KitPreset.usual);
  });
}
