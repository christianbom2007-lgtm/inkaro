import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:keybinder/keybinder.dart';

/// Goes to one of the other open notebooks.
class ChangeTabIntent extends Intent {
  final int step;
  const ChangeTabIntent(this.step);
}

const nextTabShortcut = ShortcutDefinition(
  id: 'next_tab',
  intent: ChangeTabIntent(1),
  defaultActivator: SingleActivator(LogicalKeyboardKey.tab, control: true),
);

const previousTabShortcut = ShortcutDefinition(
  id: 'previous_tab',
  intent: ChangeTabIntent(-1),
  defaultActivator: SingleActivator(
    LogicalKeyboardKey.tab,
    control: true,
    shift: true,
  ),
);
