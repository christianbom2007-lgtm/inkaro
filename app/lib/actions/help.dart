import 'package:butterfly/dialogs/shortcuts.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:keybinder/keybinder.dart';

class HelpIntent extends Intent {
  const HelpIntent();
}

const helpShortcut = ShortcutDefinition(
  id: 'help',
  intent: HelpIntent(),
  defaultActivator: SingleActivator(LogicalKeyboardKey.f1),
);

class HelpAction extends Action<HelpIntent> {
  final BuildContext context;

  HelpAction(this.context);

  @override
  Future<void> invoke(HelpIntent intent) => showShortcuts(context);
}
