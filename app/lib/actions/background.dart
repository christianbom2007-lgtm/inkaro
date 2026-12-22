import 'package:butterfly/bloc/document_bloc.dart';
import 'package:butterfly/dialogs/paper.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:keybinder/keybinder.dart';

class BackgroundIntent extends Intent {
  const BackgroundIntent();
}

const backgroundShortcut = ShortcutDefinition(
  id: 'background',
  intent: BackgroundIntent(),
  defaultActivator: SingleActivator(LogicalKeyboardKey.keyB, control: true),
);

class BackgroundAction extends Action<BackgroundIntent> {
  final BuildContext context;

  BackgroundAction(this.context);

  @override
  Future<void> invoke(BackgroundIntent intent) {
    return showPaperDialog(context, context.read<DocumentBloc>());
  }
}
