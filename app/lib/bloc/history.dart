import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter/foundation.dart';

/// A bloc whose changes can be taken back.
///
/// Every step keeps the state before and after it, so the number of steps
/// decides how much memory a long session needs.
abstract class HistoryBloc<Event, State> extends Bloc<Event, State> {
  static const maxSteps = 200;

  final _undo = <(State before, State after)>[];
  final _redo = <(State before, State after)>[];

  HistoryBloc(super.initialState);

  /// Whether going from [before] to [after] is a step of its own. Moving
  /// around in a note is none.
  @protected
  bool isStep(State before, State after) => true;

  /// What to show when going back to [old], which had become [replaced]. Some
  /// things stay as they are now.
  @protected
  State restored(State old, State replaced) => old;

  bool get canUndo => _undo.isNotEmpty;
  bool get canRedo => _redo.isNotEmpty;

  @override
  void emit(State state) {
    final before = this.state;
    if (isStep(before, state)) {
      _undo.add((before, state));
      _redo.clear();
      if (_undo.length > maxSteps) _undo.removeAt(0);
    }
    _show(state);
  }

  // ignore: invalid_use_of_visible_for_testing_member
  void _show(State state) => super.emit(state);

  @mustCallSuper
  void undo() {
    if (!canUndo) return;
    final step = _undo.removeLast();
    _redo.add(step);
    _show(restored(step.$1, step.$2));
  }

  @mustCallSuper
  void redo() {
    if (!canRedo) return;
    final step = _redo.removeLast();
    _undo.add(step);
    _show(restored(step.$2, step.$1));
  }

  void clearHistory() {
    _undo.clear();
    _redo.clear();
  }
}
