import 'package:material_ui/material_ui.dart';

/// Says what a notebook of another app lost on its way.
class ForeignNotesDialog extends StatelessWidget {
  final Set<String> missing;

  const ForeignNotesDialog({super.key, required this.missing});

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Nicht alles kam mit'),
    scrollable: true,
    content: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 420),
      child: Column(
        mainAxisSize: .min,
        crossAxisAlignment: .start,
        children: [
          const Text('Die Striche sind da. Das hier fehlt:'),
          const SizedBox(height: 8),
          for (final part in missing) Text('• $part'),
          const SizedBox(height: 12),
          const Text(
            'Wenn alles genau so aussehen soll wie vorher, teile das Heft in '
            'der anderen App als PDF und importiere dieses.',
          ),
        ],
      ),
    ),
    actions: [
      FilledButton(
        onPressed: () => Navigator.of(context).pop(),
        child: Text(MaterialLocalizations.of(context).okButtonLabel),
      ),
    ],
  );
}
