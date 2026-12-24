import 'package:butterfly/bloc/document_bloc.dart';
import 'package:butterfly/handlers/handler.dart';
import 'package:butterfly/views/diagram.dart';
import 'package:butterfly/views/mindmap.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:butterfly_api/butterfly_models.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:keybinder/keybinder.dart';

import '../cubits/editor_controller.dart';

class SelectAllIntent extends Intent {
  const SelectAllIntent();
}

const selectAllShortcut = ShortcutDefinition(
  id: 'select_all',
  intent: SelectAllIntent(),
  defaultActivator: SingleActivator(LogicalKeyboardKey.keyA, control: true),
);

class SelectAllAction extends Action<SelectAllIntent> {
  final BuildContext context;

  SelectAllAction(this.context);

  @override
  Future<void> invoke(SelectAllIntent intent) async {
    final cubit = context.read<EditorController>();
    // A thought or a symbol that is being typed is finished first.
    mindmapFocus.value = null;
    diagramFocus.value = null;
    if (cubit.toolCubit.getHandler(
      editable: cubit.saveCubit.state.embedding?.editable != false,
    ) is SelectHandler) {
      return;
    }
    final bloc = context.read<DocumentBloc>();
    final handler = await cubit.toolCubit.changeTemporaryHandler(
      context,
      cubit,
      SelectTool(),
      bloc: bloc,
      temporaryState: TemporaryState.removeAfterClick,
    );
    if (handler is! SelectHandler) return;
    // Delete goes to whatever has the keys.
    cubit.focusNode.requestFocus();
    handler.selectAll(bloc);
  }
}

/// Deletes, copies or cuts what is selected, also while a button has the keys
/// or nobody has clicked on the page yet. Text fields take them before.
class SelectionKeyAction<T extends Intent> extends Action<T> {
  final BuildContext context;

  SelectionKeyAction(this.context);

  Action<T>? get _action {
    final cubit = context.read<EditorController>();
    if (cubit.saveCubit.state.embedding?.editable == false) return null;
    final handler = cubit.toolCubit.getHandler();
    return handler is SelectHandler && handler.selected.isNotEmpty
        ? handler.getActions(context)[T] as Action<T>?
        : null;
  }

  @override
  bool isEnabled(T intent) => _action != null;

  @override
  Object? invoke(T intent) => _action?.invoke(intent);
}
