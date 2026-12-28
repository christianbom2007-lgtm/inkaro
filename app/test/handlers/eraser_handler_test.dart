import 'dart:async';
import 'dart:math';

import 'package:butterfly/bloc/document_bloc.dart';
import 'package:butterfly/cubits/editor_controller.dart';
import 'package:butterfly/cubits/settings.dart';
import 'package:butterfly/cubits/transform.dart';
import 'package:butterfly/renderers/cursors/eraser.dart';
import 'package:butterfly/handlers/handler.dart';
import 'package:butterfly/models/defaults.dart';
import 'package:butterfly/models/viewport.dart';
import 'package:butterfly/renderers/renderer.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:dart_leap/dart_leap.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _MockContext extends Mock implements EventContext {}

class _MockState extends Mock implements DocumentLoadSuccess {}

class _MockBloc extends Mock implements DocumentBloc {}

class _MockController extends Mock implements EditorController {}

void main() {
  setUpAll(() {
    registerFallbackValue(Offset.zero);
    registerFallbackValue(ElementsRemoved(const []));
  });

  group('stroke clipping', () {
    test('cuts sparse segments exactly and interpolates pressure', () {
      const points = [PathPoint(0, 0, 0.5), PathPoint(100, 0, 1)];
      final result = cutPenPointsForEraser(points, const Offset(50, 0), 10)!;

      expect(result.map((path) => path.length), [2, 2]);
      expect(result.first.first, same(points.first));
      expect(result.last.last, same(points.last));
      expect(result.first.last.x, closeTo(40, 1e-10));
      expect(result.first.last.pressure, closeTo(0.7, 1e-10));
      expect(result.last.first.x, closeTo(60, 1e-10));
      expect(result.last.first.pressure, closeTo(0.8, 1e-10));
    });

    test('small cuts on long strokes need only two new points', () {
      const points = [PathPoint(0, 0), PathPoint(1000000, 0)];
      final result = cutPenPointsForEraser(points, const Offset(12345, 0), 1)!;

      expect(result.expand((path) => path), hasLength(4));
      expect(result.first.last.x, closeTo(12344, 1e-8));
      expect(result.last.first.x, closeTo(12346, 1e-8));
    });

    test('preserves untouched, tangent, and boundary-only strokes', () {
      const points = [PathPoint(0, 0), PathPoint(100, 0)];
      expect(cutPenPointsForEraser(points, const Offset(50, 20), 10), isNull);
      expect(cutPenPointsForEraser(points, const Offset(50, 10), 10), isNull);
      expect(cutPenPointsForEraser(points, const Offset(110, 0), 10), isNull);
    });

    test('handles isolated points, repeated points, and complete removal', () {
      expect(cutPenPointsForEraser([], Offset.zero, 10), isNull);
      expect(
        cutPenPointsForEraser([PathPoint(20, 0)], Offset.zero, 10),
        isNull,
      );
      expect(
        cutPenPointsForEraser([PathPoint(0, 0)], Offset.zero, 10),
        isEmpty,
      );
      expect(
        cutPenPointsForEraser(
          [PathPoint(0, 0), PathPoint(0, 0)],
          Offset.zero,
          10,
        ),
        isEmpty,
      );
      expect(
        cutPenPointsForEraser(
          [PathPoint(-1, 0), PathPoint(1, 0)],
          Offset.zero,
          10,
        ),
        isEmpty,
      );
    });

    test('handles strokes starting or ending inside the eraser', () {
      final leaving = cutPenPointsForEraser(
        [PathPoint(0, 0), PathPoint(20, 0)],
        Offset.zero,
        10,
      )!;
      final entering = cutPenPointsForEraser(
        [PathPoint(20, 0), PathPoint(0, 0)],
        Offset.zero,
        10,
      )!;
      expect(leaving.single.map((point) => point.x), [10, 20]);
      expect(entering.single.map((point) => point.x), [20, 10]);
    });

    test('keeps separate fragments on repeated crossings', () {
      final result = cutPenPointsForEraser(
        [PathPoint(-20, 0), PathPoint(20, 0), PathPoint(-20, 0)],
        Offset.zero,
        10,
      )!;
      expect(
        result.map((path) => path.map((point) => point.x).toList()).toList(),
        [
          [-20, -10],
          [10, 20, 10],
          [-10, -20],
        ],
      );
    });

    test('preserves points far from a cut without resampling them', () {
      const points = [
        PathPoint(-1000000, 0),
        PathPoint(-20, 0),
        PathPoint(20, 0),
        PathPoint(1000000, 0),
      ];
      final result = cutPenPointsForEraser(points, Offset.zero, 10)!;
      expect(result.map((path) => path.length), [3, 3]);
      expect(result.first[1], same(points[1]));
      expect(result.last[1], same(points[2]));
    });

    test('ignores invalid eraser sizes', () {
      for (final radius in [0.0, -1.0, double.nan, double.infinity]) {
        expect(
          cutPenPointsForEraser([PathPoint(0, 0)], Offset.zero, radius),
          isNull,
        );
      }
    });

    test('clips vertical and diagonal strokes at the circle boundary', () {
      for (final (start, end, entry, exit) in [
        (PathPoint(3, -20), PathPoint(3, 20), Offset(3, -4), Offset(3, 4)),
        (PathPoint(-30, -40), PathPoint(30, 40), Offset(-3, -4), Offset(3, 4)),
      ]) {
        final paths = cutPenPointsForEraser([start, end], Offset.zero, 5)!;
        expect(paths, hasLength(2));
        expect(paths.first.last.x, closeTo(entry.dx, 1e-10));
        expect(paths.first.last.y, closeTo(entry.dy, 1e-10));
        expect(paths.last.first.x, closeTo(exit.dx, 1e-10));
        expect(paths.last.first.y, closeTo(exit.dy, 1e-10));
      }
    });

    test('a fast movement leaves no gaps', () {
      final result = cutPenPointsForEraser(
        [for (var x = 0.0; x <= 400; x += 5) PathPoint(x, 0)],
        const Offset(300, 0),
        10,
        from: const Offset(100, 0),
      )!;
      expect(result, hasLength(2));
      expect(result.first.last.x, closeTo(90, 1e-6));
      expect(result.last.first.x, closeTo(310, 1e-6));
    });

    test('the way of the eraser equals many small steps', () {
      final random = Random(4);
      for (var i = 0; i < 300; i++) {
        Offset any() =>
            Offset(random.nextDouble() * 200, random.nextDouble() * 200);
        final a = any(), b = any(), from = any(), to = any();
        final whole = cutPenPointsForEraser(
          [PathPoint(a.dx, a.dy), PathPoint(b.dx, b.dy)],
          to,
          15,
          from: from,
        );
        double length(List<List<PathPoint>> parts) => [
          for (final part in parts)
            for (var k = 1; k < part.length; k++)
              Offset(
                part[k].x - part[k - 1].x,
                part[k].y - part[k - 1].y,
              ).distance,
        ].fold(0.0, (x, y) => x + y);
        var steps = [
          [PathPoint(a.dx, a.dy), PathPoint(b.dx, b.dy)],
        ];
        for (var k = 0; k <= 400; k++) {
          final at = Offset.lerp(from, to, k / 400)!;
          steps = [
            for (final part in steps)
              ...cutPenPointsForEraser(part, at, 15) ?? [part],
          ];
        }
        expect(
          length(
            whole ??
                [
                  [PathPoint(a.dx, a.dy), PathPoint(b.dx, b.dy)],
                ],
          ),
          closeTo(length(steps), .6),
          reason: '$a $b $from $to',
        );
      }
    });
  });

  group('eraser input', () {
    late _MockContext context;
    late _MockBloc bloc;
    late TransformCubit transform;
    late RendererCubit renderers;
    late EraserHandler handler;
    late List<DocumentEvent> events;
    late SettingsCubit settings;
    late int refreshes;

    PenElement pen(String id, {double y = 0, double width = 5}) => PenElement(
      id: id,
      collection: 'notes',
      points: [PathPoint(0, y, 0.5), PathPoint(400, y, 1)],
      property: PenProperty(strokeWidth: width),
    );
    void show(List<PadElement> elements) => renderers.setViewport(
      CameraViewport.unbaked(
        unbakedElements: [for (final e in elements) Renderer.fromInstance(e)],
      ),
    );
    void use(EraserMode mode, [double width = 10]) =>
        handler = EraserHandler(EraserTool(mode: mode, strokeWidth: width));

    Future<void> down([double x = 0, double y = 0]) => handler.onPointerDown(
      PointerDownEvent(kind: PointerDeviceKind.stylus, position: Offset(x, y)),
      context,
    );
    Future<void> move(double x, [double y = 0]) => handler.onPointerMove(
      PointerMoveEvent(position: Offset(x, y)),
      context,
    );
    Future<void> up(double x, [double y = 0]) =>
        handler.onPointerUp(PointerUpEvent(position: Offset(x, y)), context);
    List<PenElement> pieces(int event, String id) =>
        (events[event] as ElementsChanged).elements[id]!.cast<PenElement>();

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      context = _MockContext();
      bloc = _MockBloc();
      final controller = _MockController();
      transform = TransformCubit(1);
      settings = SettingsCubit(await SharedPreferences.getInstance());
      renderers = RendererCubit(settings);
      final state = _MockState();
      when(() => state.untouchableLayers).thenReturn(const {'hidden'});
      when(() => state.currentLayer).thenReturn('');
      when(() => state.currentCollection).thenReturn('');
      when(() => state.pageName).thenReturn('Seite');
      use(EraserMode.path);
      events = [];
      refreshes = 0;
      when(() => context.getEditorController()).thenReturn(controller);
      when(() => controller.transformCubit).thenReturn(transform);
      when(() => controller.settingsCubit).thenReturn(settings);
      when(() => controller.viewCubit).thenReturn(EditorViewCubit());
      when(() => controller.rendererCubit).thenReturn(renderers);
      when(() => context.getDocumentBloc()).thenReturn(bloc);
      when(() => context.getState()).thenReturn(state);
      when(() => context.refreshForegrounds()).thenAnswer((_) async {});
      when(() => context.refresh()).thenAnswer((_) async {
        refreshes++;
      });
      when(() => bloc.add(any())).thenAnswer((invocation) {
        events.add(invocation.positionalArguments.single as DocumentEvent);
      });
    });

    tearDown(() async {
      handler.dispose(bloc);
      await transform.close();
    });

    test('whole strokes: a fast swipe takes everything it crosses', () async {
      show([for (var i = 1; i <= 9; i++) pen('$i', y: i * 40)]);
      // Two events far apart, as they come from a quick hand.
      unawaited(down(200, 0));
      unawaited(move(200, 380));
      await up(200, 381);
      expect((events.single as ElementsRemoved).elements, [
        for (var i = 1; i <= 9; i++) '$i',
      ]);
      expect(refreshes, 1);
    });

    test('pieces: nothing remains between two events', () async {
      use(EraserMode.stroke);
      show([pen('a')]);
      await down(100);
      await move(200);
      await move(300);
      await up(300);
      final left = pieces(0, 'a');
      expect(left, hasLength(2));
      expect(left.first.points.last.x, closeTo(87.5, 1e-6));
      expect(left.last.points.first.x, closeTo(312.5, 1e-6));
      expect(left.map((e) => e.points.length), [2, 2]);
      expect(left.map((e) => e.collection), ['notes', 'notes']);
      expect(left.map((e) => e.id).toSet(), hasLength(2));
      expect(left.every((e) => e.id != 'a'), isTrue);
    });

    test('thick strokes are hit at their edge and really get a gap', () async {
      use(EraserMode.stroke, 5);
      show([pen('thick', width: 40)]);
      await down(200, 22);
      await up(200, 22);
      expect(pieces(0, 'thick'), hasLength(2));
      use(EraserMode.stroke, 5);
      await down(200);
      await up(200);
      final [a, b] = pieces(1, 'thick');
      expect(b.points.first.x - a.points.last.x - 40, closeTo(10, 1e-6));
    });

    test('putting the pen down again quickly loses nothing', () async {
      use(EraserMode.stroke);
      show([pen('a')]);
      await down(100);
      // No release arrives, for example because the pen left the glass.
      final again = down(300);
      await Future<void>.delayed(Duration.zero);
      final first = pieces(0, 'a');
      expect(first, hasLength(2));
      // The page gets the pieces only now. The second place waits for them.
      expect(events, hasLength(1));
      expect(handler.rendererStates.keys, ['a']);
      show(first);
      await again;
      await up(300);
      expect(events, hasLength(2));
      final second = (events[1] as ElementsChanged).elements;
      expect(second.keys, [first.last.id]);
      expect(second.values.single, hasLength(2));
    });

    test('a cancelled touch keeps what is erased', () async {
      show([pen('a')]);
      await down(100);
      handler.onPointerCancel(const PointerCancelEvent(), context);
      await Future<void>.delayed(Duration.zero);
      expect((events.single as ElementsRemoved).elements, ['a']);
    });

    test('hidden layers and pictures stay', () async {
      renderers.setViewport(
        CameraViewport.unbaked(
          unbakedElements: [
            Renderer.fromInstance(pen('b'), 'hidden'),
            Renderer.fromInstance(
              ImageElement(id: 't', source: '', width: 9, height: 9),
            ),
          ],
        ),
      );
      await down();
      await up(100);
      expect(events, isEmpty);
    });

    PenElement marker(String id, {double y = 0}) => PenElement(
      id: id,
      collection: 'notes',
      points: [PathPoint(0, y, 1), PathPoint(400, y, 1)],
      property: const PenProperty(
        strokeWidth: 20,
        paint: .solid(color: SRGBColor(0x80FFEB3B)),
      ),
    );
    ShapeElement line(String id, int color) => ShapeElement(
      id: id,
      collection: 'notes',
      firstPosition: const Point(200, -20),
      secondPosition: const Point(200, 20),
      property: ShapeProperty(
        shape: const LineShape(),
        paint: .solid(color: SRGBColor(color)),
      ),
    );

    test('only markers: the ink below and above stays', () async {
      final elements = [
        marker('marker'),
        pen('ink'),
        line('straight marker', 0x80FFEB3B),
        line('straight ink', 0xFF000000),
      ];
      for (final mode in EraserMode.values) {
        await settings.setFlags({ButterflySettings.onlyMarkersFlag: false});
        use(mode);
        show(elements);
        events.clear();
        Set<String> touched() => switch (events.single) {
          final ElementsChanged e => e.elements.keys.toSet(),
          final ElementsRemoved e => e.elements.toSet(),
          _ => {},
        };
        await down(200);
        await up(200);
        expect(touched(), {for (final e in elements) e.id});

        await settings.setFlags({ButterflySettings.onlyMarkersFlag: true});
        use(mode);
        events.clear();
        await down(200);
        await up(200);
        expect(touched(), {'marker', 'straight marker'}, reason: '$mode');
      }
    });

    test('a fresh app erases everything', () {
      expect(settings.state.erasesOnlyMarkers, isFalse);
    });

    test('leaving the tool ignores what is still waiting', () async {
      show([pen('a')]);
      final first = down();
      handler.dispose(bloc);
      await first;
      await up(50);
      expect(handler.rendererStates, isEmpty);
      expect(events, isEmpty);
    });

    test('the circle is only there while a pen erases', () async {
      final controller = _MockController();
      when(() => controller.settingsCubit).thenReturn(settings);
      bool circle() => handler
          .createForegrounds(
            controller,
            DocumentDefaults.createDocument(),
            const DocumentPage(),
            const DocumentInfo(),
          )
          .whereType<EraserCursor>()
          .isNotEmpty;
      void hover(PointerDeviceKind kind) =>
          handler.onPointerHover(PointerHoverEvent(kind: kind), context);

      hover(PointerDeviceKind.stylus);
      expect(circle(), isFalse);
      await down();
      expect(circle(), isTrue);
      await up(1);
      expect(circle(), isFalse);
      hover(PointerDeviceKind.stylus);
      expect(circle(), isFalse);
      // The mouse has no other cursor.
      hover(PointerDeviceKind.mouse);
      expect(circle(), isTrue);
    });

    test('repeated hits do not refresh the canvas again', () async {
      show([pen('same')]);
      await down();
      await move(30);
      await move(60);
      await up(61);
      expect(refreshes, 1);
      expect((events.single as ElementsRemoved).elements, ['same']);
    });
  });
}
