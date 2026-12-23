import 'dart:async';

import 'package:butterfly/bloc/document_bloc.dart';
import 'package:butterfly_api/butterfly_api.dart';

/// Changes to elements that are made faster than the document takes them over.
///
/// The document answers a moment after an event was added. A second change
/// that started from the old state would undo the first one, and a text for a
/// symbol that is not there yet would be lost. Here every change starts only
/// when the one before has arrived.
class ElementQueue {
  static final _queues = Expando<ElementQueue>();

  final DocumentBloc bloc;
  Future<void> _last = Future.value();

  ElementQueue._(this.bloc);

  /// The one queue of an open document.
  factory ElementQueue.of(DocumentBloc bloc) =>
      _queues[bloc] ??= ElementQueue._(bloc);

  static const _patience = Duration(seconds: 3);

  /// Completes when everything asked for until now is in the document.
  Future<void> get settled => _last;

  T? find<T extends PadElement>(String id, [String? pageName]) {
    final state = bloc.state;
    if (state is! DocumentLoadSuccess) return null;
    final page = pageName == null || pageName == state.pageName
        ? state.page
        : state.data.getPage(pageName);
    for (final layer in page?.layers ?? const <DocumentLayer>[]) {
      for (final element in layer.content) {
        if (element.id == id && element is T) return element;
      }
    }
    return null;
  }

  /// Changes the element [id] on the page that is open now, even if another
  /// one is open when it is its turn. Without a result the element is removed.
  Future<void> change<T extends PadElement>(
    String id,
    T? Function(T element) change,
  ) {
    final state = bloc.state;
    if (state is! DocumentLoadSuccess) return Future.value();
    final pageName = state.pageName;
    return _last = _last.then((_) async {
      // It may have been added just now.
      await _until(() => find<T>(id, pageName) != null);
      if (bloc.isClosed) return;
      final before = find<T>(id, pageName);
      if (before == null) return;
      final after = change(before);
      if (after == before) return;
      bloc.add(
        after == null
            ? ElementsRemoved([id], pageName: pageName)
            : ElementsChanged({
                id: [after],
              }, pageName: pageName),
      );
      await _until(() => !identical(find<T>(id, pageName), before));
      if (!bloc.isClosed) unawaited(bloc.delayedBake());
    });
  }

  Future<void> _until(bool Function() arrived) async {
    if (bloc.isClosed || arrived()) return;
    await bloc.stream
        .firstWhere((_) => arrived(), orElse: () => bloc.state)
        .timeout(_patience, onTimeout: () => bloc.state);
  }
}
