import 'dart:async';

import 'package:butterfly/services/logger.dart';
import 'package:butterfly/services/task_widget.dart';
import 'package:butterfly/widgets/feel.dart';
import 'package:butterfly/widgets/symbol.dart';
import 'package:material_ui/material_ui.dart';

const _icons = {
  HomeWidget.tasks: PhosphorIconsLight.checkSquare,
  HomeWidget.day: PhosphorIconsLight.listBullets,
  HomeWidget.month: PhosphorIconsLight.calendarBlank,
  HomeWidget.countdown: PhosphorIconsLight.flag,
  HomeWidget.start: PhosphorIconsLight.lightning,
  HomeWidget.recent: PhosphorIconsLight.clock,
};

/// All widgets for the home screen in one place.
Future<void> showHomeWidgets(BuildContext context) => openDialog<void>(
  context: context,
  builder: (context) => const _HomeWidgets(),
);

class _HomeWidgets extends StatefulWidget {
  const _HomeWidgets();

  @override
  State<_HomeWidgets> createState() => _HomeWidgetsState();
}

class _HomeWidgetsState extends State<_HomeWidgets> {
  /// Said here, because a message at the edge would be below the dialog.
  bool _byHand = false;

  Future<void> _pin(HomeWidget widget) async {
    var asked = false;
    try {
      asked = await TaskWidget.pin(widget);
    } catch (error, stackTrace) {
      talker.warning('Widget anheften', error, stackTrace);
    }
    if (mounted) setState(() => _byHand = !asked);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Widgets'),
    contentPadding: const EdgeInsets.fromLTRB(8, 16, 8, 0),
    content: SizedBox(
      width: 420,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final widget in HomeWidget.values)
              ListTile(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                leading: PhosphorIcon(_icons[widget]!),
                title: Text(widget.label),
                subtitle: Text(widget.text),
                trailing: const PhosphorIcon(PhosphorIconsLight.plus),
                onTap: () => unawaited(_pin(widget)),
              ),
            if (_byHand)
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: Text(
                  'Dieser Startbildschirm nimmt sie nur von Hand: Halte dort '
                  'eine freie Stelle gedrückt und wähle unter Widgets Inkaro.',
                ),
              ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => unawaited(TaskWidget.settings()),
        child: const Text('Durchsichtigkeit'),
      ),
      FilledButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Fertig'),
      ),
    ],
  );
}
