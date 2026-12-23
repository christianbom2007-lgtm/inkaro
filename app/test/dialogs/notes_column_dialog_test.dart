import 'package:butterfly/bloc/document_bloc.dart';
import 'package:butterfly/dialogs/paper.dart';
import 'package:butterfly/models/notes_column.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';

class _Bloc extends Mock implements DocumentBloc {}

class _State extends Mock implements DocumentLoadSuccess {}

void main() {
  testWidgets('room for notes can be changed on a PDF page', (tester) async {
    tester.view.physicalSize = const Size(1600, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final page = DocumentPage(
      backgrounds: [
        Background.texture(
          texture: SurfaceTexture.pattern(),
          extra: {
            NotesColumn.key: [794.0, 'wide', 'squared'],
          },
        ),
      ],
    );
    final bloc = _Bloc(), state = _State();
    when(() => state.page).thenReturn(page);
    when(() => bloc.state).thenReturn(state);
    when(() => bloc.stream).thenAnswer((_) => const Stream.empty());
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showPaperDialog(context, bloc),
            child: const Text('auf'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('auf'));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Platz für Notizen').hitTestable(), findsOneWidget);
    expect(find.text('Übernehmen').hitTestable(), findsOneWidget);
  });
}
