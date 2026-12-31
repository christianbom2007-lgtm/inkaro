import 'dart:math' show Point;
import 'dart:ui';

import 'package:butterfly/bloc/document_bloc.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:flutter/foundation.dart';

/// Where somebody was before a jump. [page] is the name of the page and not its
/// id, which changes when a page is added in front of it.
typedef JumpPlace = ({String note, String page, Offset position, double size});

/// The places somebody jumped away from, last one last. They stay while other
/// notebooks are opened.
///
/// Whoever jumps calls [rememberJump] first. The button below the page does the
/// rest.
final jumpPlaces = ValueNotifier<List<JumpPlace>>(const []);

const _most = 20;

String _noteOf(DocumentBloc bloc) =>
    bloc.editorController.saveCubit.state.location.pathWithoutLeadingSlash;

/// Returns the place, or null if there is none to go back to.
JumpPlace? rememberJump(DocumentBloc bloc) {
  final state = bloc.state;
  if (state is! DocumentLoadSuccess) return null;
  final camera = bloc.transformCubit.state;
  final place = (
    note: _noteOf(bloc),
    page: NoteData.getPageNameFromRealName(state.pageName),
    position: camera.position,
    size: camera.size,
  );
  final places = jumpPlaces.value;
  if (places.lastOrNull == place) return place;
  jumpPlaces.value = [...places.skip(places.length < _most ? 0 : 1), place];
  return place;
}

/// Somebody is back at [place] in another way, and so are all jumps after it.
void forgetJump(JumpPlace place) {
  final index = jumpPlaces.value.lastIndexOf(place);
  if (index >= 0) jumpPlaces.value = jumpPlaces.value.sublist(0, index);
}

/// The index of the page to go back to. Null if the last jump came from another
/// notebook, or if the page is gone.
int? jumpBackPage(DocumentBloc bloc) {
  final place = jumpPlaces.value.lastOrNull;
  final data = bloc.state.data;
  if (place == null || data == null || place.note != _noteOf(bloc)) return null;
  final index = data.getPages().indexOf(place.page);
  return index < 0 ? null : index;
}

void jumpBack(DocumentBloc bloc) {
  final index = jumpBackPage(bloc);
  if (index == null) return;
  final places = jumpPlaces.value;
  final place = places.last;
  bloc.add(
    PageChanged(
      bloc.state.data!.getPages(true)[index],
      position: Point(place.position.dx, place.position.dy),
      zoom: place.size,
    ),
  );
  jumpPlaces.value = places.sublist(0, places.length - 1);
}
