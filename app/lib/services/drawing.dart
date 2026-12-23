import 'dart:convert';
import 'dart:math';

import 'package:butterfly/bloc/document_bloc.dart';
import 'package:butterfly/cubits/editor_controller.dart';
import 'package:butterfly/services/page_strip.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:material_ui/material_ui.dart';

/// Puts a picture the app has drawn into the middle of the view. What it was
/// drawn from goes along in [extra], so that it can be changed later. With
/// [old] the new one takes its place.
void placeDrawing(
  BuildContext context,
  EditorController controller,
  DocumentBloc bloc, {
  required String svg,
  required Size size,
  required Map<String, dynamic> extra,
  required String pageName,
  PadElement? old,
}) {
  final state = bloc.state;
  if (state is! DocumentLoadSuccess) return;
  final source = UriData.fromString(
    svg,
    mimeType: 'image/svg+xml',
    encoding: utf8,
    base64: true,
  ).toString();
  if (old is SvgElement) {
    // It keeps its width, the height follows the new picture.
    final scale = size.width == 0 ? 1.0 : old.width / size.width;
    bloc.add(
      ElementsChanged({
        old.id!: [
          old.copyWith(
            source: source,
            height: size.height * scale.abs() * old.height.sign,
            extra: {...old.extra, ...extra},
          ),
        ],
      }, pageName: pageName),
    );
    return;
  }
  final camera = controller.transformCubit.state;
  final view = MediaQuery.maybeSizeOf(context) ?? const Size(1200, 800);
  var middle = camera.localToGlobal(view.center(Offset.zero));
  // It must not land beside the sheet when only a corner is in view.
  if (sheetOf(state.page) case final sheet?) {
    double within(double at, double from, double to, double length) =>
        to - from < length
        ? from + length / 2
        : at.clamp(from + length / 2, to - length / 2);
    middle = Offset(
      within(middle.dx, sheet.left, sheet.right, size.width),
      within(middle.dy, sheet.top, sheet.bottom, size.height),
    );
  }
  // Beneath what is there already, as long as the sheet has room.
  final end = sheetOf(state.page)?.bottom ?? double.infinity;
  final taken = [
    for (final renderer in controller.rendererCubit.renderers)
      if (!state.invisibleLayers.contains(renderer.layer))
        ?renderer.expandedRect,
  ]..sort((a, b) => a.top.compareTo(b.top));
  var top = middle.dy - size.height / 2;
  for (final rect in taken) {
    final wanted = Rect.fromLTWH(
      middle.dx - size.width / 2,
      top,
      size.width,
      size.height,
    );
    if (rect.overlaps(wanted)) top = rect.bottom + 16;
  }
  if (top + size.height <= end) {
    middle = Offset(middle.dx, top + size.height / 2);
  }
  bloc.add(
    ElementsCreated([
      SvgElement(
        id: createUniqueId(),
        source: source,
        width: size.width,
        height: size.height,
        position: Point(
          middle.dx - size.width / 2,
          middle.dy - size.height / 2,
        ),
        extra: extra,
      ),
    ], pageName: pageName),
  );
}
