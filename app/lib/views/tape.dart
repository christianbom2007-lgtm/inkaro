import 'dart:math';

import 'package:butterfly/bloc/document_bloc.dart';
import 'package:butterfly/cubits/transform.dart';
import 'package:butterfly/handlers/handler.dart';
import 'package:butterfly/models/viewport.dart';
import 'package:butterfly/renderers/renderer.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

void setTapes(DocumentBloc bloc, Iterable<ShapeElement> tapes, bool open) {
  final changed = {
    for (final tape in tapes)
      if (tape.id != null && isTapeOpen(tape) != open)
        tape.id!: [setTapeOpen(tape, open)],
  };
  if (changed.isEmpty) return;
  bloc
    ..add(ElementsChanged(changed, pageName: bloc.state.pageName))
    ..delayedBake();
}

/// Covers or shows everything on the page at once.
void setAllTapes(DocumentBloc bloc, bool open) {
  final state = bloc.state;
  if (state is! DocumentLoadSuccess) return;
  setTapes(
    bloc,
    state.page.content.whereType<ShapeElement>().where(isTape),
    open,
  );
}

/// A tap lifts a strip of tape, another one puts it back.
class TapeLayer extends StatelessWidget {
  final CameraViewport viewport;
  const TapeLayer(this.viewport, {super.key});

  @override
  Widget build(BuildContext context) {
    final tapes = [
      for (final renderer in viewport.visibleElements)
        if (renderer is ShapeRenderer && isTape(renderer.element)) renderer,
    ];
    if (tapes.isEmpty) return const SizedBox.shrink();
    return BlocBuilder<TransformCubit, CameraTransform>(
      builder: (context, transform) => Stack(
        children: [
          for (final tape in tapes)
            Positioned.fromRect(
              key: ValueKey(tape.element.id),
              rect: Rect.fromCenter(
                center: transform.globalToLocal(tape.rect.center),
                width: tape.rect.width * transform.size,
                height: tape.rect.height * transform.size,
              ),
              child: Transform.rotate(
                angle: tape.rotation * pi / 180 + transform.rotation,
                child: Semantics(
                  button: true,
                  label: isTapeOpen(tape.element)
                      ? 'Wieder zudecken'
                      : 'Aufdecken',
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => setTapes(context.read<DocumentBloc>(), [
                      tape.element,
                    ], !isTapeOpen(tape.element)),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
