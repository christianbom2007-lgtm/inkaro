import 'package:butterfly/cubits/settings.dart';
import 'package:butterfly/dialogs/bars.dart';
import 'package:butterfly/models/kit.dart';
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
  });
  tearDown(() => cubit.close());

  Future<void> pump(WidgetTester tester, Widget child) => tester.pumpWidget(
    BlocProvider.value(
      value: cubit,
      child: MaterialApp(
        home: Scaffold(
          body: BlocBuilder<SettingsCubit, ButterflySettings>(
            builder: (context, settings) =>
                Look(kit: settings.kit, child: child),
          ),
        ),
      ),
    ),
  );

  Future<void> tapMap(WidgetTester tester, double x, double y) async {
    final map = tester.getRect(find.byType(AspectRatio));
    await tester.tapAt(map.topLeft + Offset(map.width * x, map.height * y));
    await tester.pumpAndSettle();
  }

  testWidgets('a tap in the picture puts the tools there', (tester) async {
    await pump(tester, const SingleChildScrollView(child: BarsArranger()));
    await tapMap(tester, .02, .1);
    expect(cubit.state.dock, ToolbarPosition.left);
    expect(cubit.state.kit.align, BarAlign.start);
    expect(find.text('Links, am oberen Ende'), findsOneWidget);
    await tapMap(tester, .9, .98);
    expect(cubit.state.dock, ToolbarPosition.bottom);
    expect(cubit.state.kit.align, BarAlign.end);
    await tapMap(tester, .5, .5);
    expect(cubit.state.dock, isNull);
    expect(find.text('Frei auf dem Blatt'), findsOneWidget);
    await tester.tap(find.text('Farben'));
    await tester.pumpAndSettle();
    await tapMap(tester, .4, .5);
    expect(cubit.state.colorsDock, isNull);
    await tapMap(tester, .4, .97);
    expect(cubit.state.colorsDock, OptionsPanelPosition.bottom);
    await tester.ensureVisible(find.text('Ursprüngliche Plätze'));
    await tester.tap(find.text('Ursprüngliche Plätze'));
    await tester.pumpAndSettle();
    expect(cubit.state.dock, ToolbarPosition.right);
    expect(cubit.state.kit, const Kit());
  });

  testWidgets('fixed bars cannot be moved by accident', (tester) async {
    await pump(
      tester,
      const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          BarHandle(
            direction: Axis.vertical,
            child: SizedBox(key: ValueKey('handle'), width: 60, height: 60),
          ),
          Expanded(child: SingleChildScrollView(child: BarsArranger())),
        ],
      ),
    );
    await tester.ensureVisible(find.text('Leisten festsetzen'));
    await tester.tap(find.text('Leisten festsetzen'));
    await tester.pumpAndSettle();
    expect(cubit.state.kit.locked, isTrue);
    await tester.drag(
      find.byKey(const ValueKey('handle')),
      const Offset(300, 200),
    );
    await tester.pumpAndSettle();
    expect(cubit.state.dock, ToolbarPosition.right);
    await tester.ensureVisible(find.byType(AspectRatio));
    await tapMap(tester, .02, .5);
    expect(cubit.state.dock, ToolbarPosition.right);
    expect(tester.takeException(), isNull);
  });

  test('place, part of the edge and the lock are kept', () {
    const kit = Kit(
      locked: true,
      align: BarAlign.start,
      colorsPlace: (.25, .75),
    );
    expect(Kit.parse(kit.toString()), kit);
    expect(
      Kit.parse('{"align":"nowhere","colorsPlace":[1],"locked":3}'),
      const Kit(),
    );
  });
}
