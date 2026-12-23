import 'package:butterfly/bloc/document_bloc.dart';
import 'package:butterfly/cubits/editor_controller.dart';
import 'package:butterfly/handlers/handler.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _Context extends Mock implements EventContext {}

class _Controller extends Mock implements EditorController {}

class _Tools extends Mock implements ToolCubit {}

class _Bloc extends Mock implements DocumentBloc {}

class _State extends Mock implements DocumentLoadSuccess {}

class _BuildContext extends Mock implements BuildContext {}

void main() {
  setUpAll(() {
    registerFallbackValue(_Controller());
    registerFallbackValue(_Bloc());
    registerFallbackValue(_BuildContext());
  });

  late _Context context;
  late _Tools tools;

  setUp(() {
    context = _Context();
    tools = _Tools();
    final controller = _Controller(), state = _State();
    when(() => controller.toolCubit).thenReturn(tools);
    when(() => state.info)
        .thenReturn(DocumentInfo(tools: [HandTool(), PenTool(), LabelTool()]));
    when(() => context.getState()).thenReturn(state);
    when(() => context.getEditorController()).thenReturn(controller);
    when(() => context.getDocumentBloc()).thenReturn(_Bloc());
    when(() => context.buildContext).thenReturn(_BuildContext());
    when(
      () => tools.changeTool(
        any(),
        any(),
        index: any(named: 'index'),
        context: any(named: 'context'),
      ),
    ).thenAnswer((_) async => null);
  });

  int? changed() {
    final calls = verify(
      () => tools.changeTool(
        any(),
        any(),
        index: captureAny(named: 'index'),
        context: any(named: 'context'),
      ),
    )..called(1);
    return calls.captured.single as int?;
  }

  void nothing() => verifyNever(
    () => tools.changeTool(
      any(),
      any(),
      index: any(named: 'index'),
      context: any(named: 'context'),
    ),
  );

  void click(
    HandHandler hand,
    Offset at, [
    PointerDeviceKind kind = PointerDeviceKind.mouse,
  ]) => hand.onTapUp(TapUpDetails(kind: kind, localPosition: at), context);

  test('ein Doppelklick mit der Hand führt zum Text', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final hand = HandHandler();
    click(hand, const Offset(50, 50));
    nothing();
    click(hand, const Offset(53, 51));
    expect(changed(), 2);
    // A third click does not start again.
    click(hand, const Offset(53, 51));
    nothing();
  });

  test('zwei Klicks an verschiedenen Stellen und ein Finger tun nichts', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final hand = HandHandler();
    click(hand, const Offset(50, 50));
    click(hand, const Offset(400, 50));
    click(hand, const Offset(50, 50), PointerDeviceKind.touch);
    click(hand, const Offset(50, 50), PointerDeviceKind.touch);
    nothing();
  });

  test('auf dem Tablet bleibt die Hand eine Hand', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final hand = HandHandler();
    click(hand, const Offset(50, 50));
    click(hand, const Offset(50, 50));
    nothing();
  });
}
