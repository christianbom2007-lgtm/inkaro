import 'package:butterfly/cubits/settings.dart';
import 'package:butterfly/models/kit.dart';
import 'package:butterfly/services/usage.dart';
import 'package:butterfly/views/app_bar.dart' show titleButtonIcon;
import 'package:butterfly/widgets/feel.dart';
import 'package:butterfly/widgets/symbol.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

/// After some weeks it is clear which buttons are only in the way. Asked once,
/// between two notes and never while somebody writes.
void offerToTidy(BuildContext context) {
  final cubit = context.read<SettingsCubit>();
  final unused = Usage.unused(cubit.state);
  if (unused.isEmpty) return;
  Usage.answered();
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      duration: const Duration(seconds: 12),
      persist: false,
      content: Text(
        unused.length == 1
            ? 'Den Knopf „${unused.single.label}“ hast du noch nie gebraucht.'
            : '${unused.length} Knöpfe über dem Blatt hast du noch nie '
                  'gebraucht.',
      ),
      action: SnackBarAction(
        label: 'Aufräumen',
        onPressed: () {
          if (!context.mounted) return;
          openDialog<void>(
            context: context,
            builder: (_) => _TidyDialog(unused, cubit),
          );
        },
      ),
    ),
  );
}

class _TidyDialog extends StatefulWidget {
  final List<TitleButton> unused;
  final SettingsCubit cubit;
  const _TidyDialog(this.unused, this.cubit);

  @override
  State<_TidyDialog> createState() => _TidyDialogState();
}

class _TidyDialogState extends State<_TidyDialog> {
  late final _gone = {...widget.unused};

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Ungenutzte Knöpfe'),
    content: SizedBox(
      width: 380,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final button in widget.unused)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                secondary: PhosphorIcon(titleButtonIcon(button)),
                title: Text(button.label),
                value: _gone.contains(button),
                onChanged: (on) => setState(
                  () => on! ? _gone.add(button) : _gone.remove(button),
                ),
              ),
            const SizedBox(height: 8),
            Text(
              'Sie stehen danach im Menü mit den drei Punkten.',
              style: TextTheme.of(context).bodySmall,
            ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Alle behalten'),
      ),
      FilledButton(
        onPressed: _gone.isEmpty
            ? null
            : () {
                widget.cubit.changeKit(
                  (kit) => kit.copyWith(
                    buttons: [
                      for (final button in kit.buttons)
                        if (!_gone.contains(button)) button,
                    ],
                  ),
                );
                Navigator.pop(context);
              },
        child: const Text('Ausblenden'),
      ),
    ],
  );
}
