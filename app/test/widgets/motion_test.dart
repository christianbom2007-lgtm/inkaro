import 'package:butterfly/widgets/motion.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

Widget app(Widget child, {bool still = false}) => MaterialApp(
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(disableAnimations: still),
    child: ThemeReveal(child: child!),
  ),
  home: Scaffold(body: Center(child: child)),
);

void main() {
  testWidgets('Halten bestätigt nur nach voller Zeit', (tester) async {
    var confirmed = 0;
    await tester.pumpWidget(
      app(
        HoldToConfirm(
          label: 'Löschen',
          icon: PhosphorIconsLight.trash,
          onConfirmed: () => confirmed++,
        ),
      ),
    );
    await tester.tap(find.text('Löschen'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(confirmed, 0);
    expect(find.text('Gedrückt halten'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    final hold = await tester.startGesture(
      tester.getCenter(find.byType(HoldToConfirm)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));
    expect(confirmed, 0);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
    expect(confirmed, 1);
    await hold.up();
    await tester.pump(const Duration(seconds: 3));
    expect(confirmed, 1);
  });

  testWidgets('die Markierung gleitet und bleibt am Ziel', (tester) async {
    var selected = 0, extra = false;
    late StateSetter update;
    await tester.pumpWidget(
      app(
        StatefulBuilder(
          builder: (context, set) {
            update = set;
            return SingleChildScrollView(
              child: PillGlide(
                selected: selected,
                color: Colors.blue,
                child: Column(
                  children: [
                    if (extra) const SizedBox(height: 60),
                    for (var i = 0; i < 4; i++)
                      PillEntry(
                        id: i,
                        child: SizedBox(key: ValueKey(i), height: 40),
                      ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    final pill = find.descendant(
      of: find.byType(AnimatedPositioned),
      matching: find.byType(DecoratedBox),
    );
    Rect entry(int i) => tester.getRect(find.byKey(ValueKey(i)));
    expect(tester.getRect(pill).top, entry(0).top);
    update(() => selected = 3);
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    expect(tester.getRect(pill).top, greaterThan(entry(0).top));
    expect(tester.getRect(pill).top, lessThan(entry(3).top));
    await tester.pumpAndSettle();
    expect(tester.getRect(pill).top, entry(3).top);
    update(() => extra = true);
    await tester.pumpAndSettle();
    expect(tester.getRect(pill).top, entry(3).top);
  });

  testWidgets('die Suche öffnet, sucht und räumt auf', (tester) async {
    final searched = <String>[];
    await tester.pumpWidget(app(SearchExpand(onChanged: searched.add)));
    expect(tester.getSize(find.byType(SearchExpand)).width, 40);
    await tester.tap(find.byTooltip('Suchen'));
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byType(SearchExpand)).width, 220);
    expect(tester.testTextInput.isVisible, isTrue);
    await tester.enterText(find.byType(TextField), 'Mathe ');
    expect(searched.last, 'Mathe');
    await tester.tap(find.byTooltip('Suche schließen'));
    await tester.pumpAndSettle();
    expect(searched.last, '');
    expect(tester.getSize(find.byType(SearchExpand)).width, 40);
    expect(tester.takeException(), isNull);
  });

  testWidgets('das Menü wächst aus dem Knopf und bleibt im Bild', (
    tester,
  ) async {
    var chosen = '';
    Widget menu(Alignment where) => app(
      Align(
        alignment: where,
        child: OriginMenu(
          icon: PhosphorIconsLight.dotsThreeVertical,
          tooltip: 'Mehr',
          entries: [
            for (final name in ['Eins', 'Zwei', 'Drei'])
              (name, PhosphorIconsLight.folder, () => chosen = name),
          ],
        ),
      ),
    );
    for (final where in [
      Alignment.topLeft,
      Alignment.topRight,
      Alignment.bottomRight,
      Alignment.bottomLeft,
    ]) {
      await tester.pumpWidget(menu(where));
      await tester.tap(find.byTooltip('Mehr'));
      await tester.pumpAndSettle();
      for (final name in ['Eins', 'Drei']) {
        final rect = tester.getRect(find.text(name));
        expect(rect.left, greaterThan(0));
        expect(rect.right, lessThan(800));
        expect(rect.top, greaterThan(0));
        expect(rect.bottom, lessThan(600));
      }
      await tester.tap(find.text('Zwei'));
      await tester.pumpAndSettle();
      expect(chosen, 'Zwei');
      expect(find.text('Eins'), findsNothing);
      chosen = '';
    }
  });

  testWidgets('der Knopf zeigt Ring und Haken, bei Fehlern keinen Haken', (
    tester,
  ) async {
    Widget button(bool busy, bool failed) => app(
      ProgressButton(
        icon: PhosphorIconsLight.arrowsClockwise,
        tooltip: 'Abgleichen',
        busy: busy,
        failed: failed,
        onPressed: () {},
      ),
    );
    await tester.pumpWidget(button(false, false));
    for (final failed in [false, true]) {
      await tester.pumpWidget(button(true, false));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      await tester.pumpWidget(button(false, failed));
      await tester.pump(const Duration(milliseconds: 400));
      expect(
        find.byIcon(PhosphorIconsLight.check),
        failed ? findsNothing : findsOneWidget,
      );
      await tester.pumpAndSettle(const Duration(seconds: 2));
      expect(find.byIcon(PhosphorIconsLight.arrowsClockwise), findsOneWidget);
    }
  });

  testWidgets('Karten neigen sich beim Wischen und kommen zur Ruhe', (
    tester,
  ) async {
    await tester.pumpWidget(
      app(
        VelocityTilt(
          child: ListView(
            children: [
              for (var i = 0; i < 60; i++)
                TiltTile(child: SizedBox(height: 80, child: Text('$i'))),
            ],
          ),
        ),
      ),
    );
    double lean() => tester
        .widgetList<Transform>(
          find.descendant(
            of: find.byType(TiltTile),
            matching: find.byType(Transform),
          ),
        )
        .first
        .transform
        .entry(2, 1)
        .abs();
    expect(lean(), 0);
    await tester.fling(find.byType(ListView), const Offset(0, -300), 3000);
    var most = 0.0;
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      most = lean() > most ? lean() : most;
    }
    expect(most, greaterThan(.01));
    expect(most, lessThanOrEqualTo(VelocityTilt.limit));
    await tester.pumpAndSettle();
    expect(lean(), 0);
  });

  testWidgets('Herz, Platzhalter und Farbwechsel laufen bis zum Ende', (
    tester,
  ) async {
    var filled = false, ready = false, changed = 0;
    late StateSetter update;
    for (final still in [false, true]) {
      await tester.pumpWidget(
        app(
          still: still,
          StatefulBuilder(
            builder: (context, set) {
              update = set;
              return Column(
                children: [
                  LiquidHeart(
                    filled: filled,
                    onPressed: () => set(() => filled = !filled),
                  ),
                  SizedBox(
                    height: 100,
                    child: SkeletonHandoff(
                      ready: ready,
                      skeleton: const Skeleton(),
                      child: const Text('Inhalt'),
                    ),
                  ),
                  Builder(
                    builder: (context) => TextButton(
                      onPressed: () =>
                          ThemeReveal.from(context, () => changed++),
                      child: const Text('Farbe'),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(Skeleton), findsOneWidget);
      update(() => ready = true);
      await tester.pumpAndSettle();
      expect(find.byType(Skeleton), findsNothing);
      expect(find.text('Inhalt'), findsOneWidget);
      await tester.tap(find.byTooltip('Zu den Favoriten'));
      await tester.pumpAndSettle();
      expect(filled, isTrue);
      await tester.runAsync(() async {
        await tester.tap(find.text('Farbe'));
        await Future<void>.delayed(const Duration(milliseconds: 200));
      });
      await tester.pumpAndSettle();
      expect(changed, still ? 2 : 1);
      // Taking the picture needs real time, the rest runs with the frames.
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 5)),
        );
      }
      await tester.pumpAndSettle();
      expect(find.byType(RawImage), findsNothing);
      expect(tester.takeException(), isNull);
      filled = false;
      ready = false;
    }
  });
}
