import 'package:butterfly/actions/shortcuts.dart';
import 'package:butterfly/settings/home.dart';
import 'package:butterfly/widgets/feel.dart';
import 'package:flutter/services.dart';
import 'package:keybinder/keybinder.dart';
import 'package:material_ui/material_ui.dart';

/// What the keys do on the start page. Those that can be changed come from the
/// settings, so the list never says something else than what happens.
abstract final class HomeKeys {
  static const whiteboard = SingleActivator(
    LogicalKeyboardKey.keyN,
    control: true,
    shift: true,
  );
  static const find = SingleActivator(LogicalKeyboardKey.keyF, control: true);
  static const import = SingleActivator(LogicalKeyboardKey.keyO, control: true);
  static const settings = SingleActivator(
    LogicalKeyboardKey.comma,
    control: true,
  );
  static const selectAll = SingleActivator(
    LogicalKeyboardKey.keyA,
    control: true,
  );
  static const rename = SingleActivator(LogicalKeyboardKey.f2);
  static const delete = SingleActivator(LogicalKeyboardKey.delete);
  static const reload = SingleActivator(LogicalKeyboardKey.f5);
}

Future<void> showShortcuts(BuildContext context) => openDialog<void>(
  context: context,
  builder: (_) => const _ShortcutsDialog(),
);

class _ShortcutsDialog extends StatelessWidget {
  const _ShortcutsDialog();

  @override
  Widget build(BuildContext context) {
    ShortcutActivator set(ShortcutDefinition e) => keybinder.getActivator(e.id);
    final home = <(String, ShortcutActivator)>[
      ('Neues Notizbuch', set(newShortcut)),
      ('Neues Whiteboard', HomeKeys.whiteboard),
      ('Suchen', HomeKeys.find),
      ('Dateien importieren', HomeKeys.import),
      ('Umbenennen', HomeKeys.rename),
      ('In den Papierkorb', HomeKeys.delete),
      ('Alle auswählen', HomeKeys.selectAll),
      ('Aktualisieren', HomeKeys.reload),
      ('Einstellungen', HomeKeys.settings),
    ];
    final note = <(String, ShortcutActivator)>[
      for (final e in [
        undoShortcut,
        redoShortcut,
        saveShortcut,
        searchShortcut,
        pasteShortcut,
        selectAllShortcut,
        nextPageShortcut,
        previousPageShortcut,
        zoomInShortcut,
        zoomOutShortcut,
        fullScreenShortcut,
      ])
        (e.getLocalizedName(context), set(e)),
      ('PDF exportieren', set(pdfExportShortcut)),
      ('Erstes Werkzeug', set(changeToolShortcuts.first)),
    ];
    final wide = MediaQuery.sizeOf(context).width >= 760;
    final groups = [_Group('Startseite', home), _Group('Im Notizbuch', note)];
    return AlertDialog(
      title: const Text('Tastenkürzel'),
      content: SizedBox(
        width: wide ? 680 : 340,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (wide)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: groups.first),
                    const SizedBox(width: 40),
                    Expanded(child: groups.last),
                  ],
                )
              else ...[
                groups.first,
                const SizedBox(height: 20),
                groups.last,
              ],
              const SizedBox(height: 16),
              Text(
                'Mit gedrückter Strg-Taste wählst du mehrere Notizbücher aus, '
                'mit der Umschalttaste alle dazwischen. Dateien kannst du '
                'einfach ins Fenster ziehen. Im Notizbuch beginnt ein '
                'Doppelklick mit der Hand einen Text.',
                style: TextStyle(
                  color: ColorScheme.of(context).onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () {
            final navigator = Navigator.of(context);
            final outer = navigator.context;
            navigator.pop();
            openSettingsPage(outer, 'inputs.keyboard');
          },
          child: const Text('Tasten ändern'),
        ),
        FilledButton(
          autofocus: true,
          onPressed: () => Navigator.pop(context),
          child: const Text('Fertig'),
        ),
      ],
    );
  }
}

class _Group extends StatelessWidget {
  final String title;
  final List<(String, ShortcutActivator)> keys;
  const _Group(this.title, this.keys);

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(title, style: TextTheme.of(context).titleMedium),
      const SizedBox(height: 8),
      for (final (label, activator) in keys)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            children: [
              Expanded(child: Text(label, overflow: TextOverflow.ellipsis)),
              const SizedBox(width: 8),
              for (final key in _split(
                ShortcutLocalizer.localize(context, activator),
              ))
                _KeyCap(key),
            ],
          ),
        ),
    ],
  );

  /// The plus key itself is a key, too.
  static Iterable<String> _split(String text) => text.endsWith('++')
      ? [...text.substring(0, text.length - 2).split('+'), '+']
      : text == '+'
      ? ['+']
      : text.split('+');
}

class _KeyCap extends StatelessWidget {
  final String label;
  const _KeyCap(this.label);

  static const _names = {
    'Control': 'Strg',
    'Ctrl': 'Strg',
    'Shift': 'Umschalt',
    'Delete': 'Entf',
    'Page Down': 'Bild ab',
    'Page Up': 'Bild auf',
    'Add': '+',
    'Minus': '−',
  };

  @override
  Widget build(BuildContext context) {
    final colors = ColorScheme.of(context);
    return Container(
      margin: const EdgeInsets.only(left: 4),
      padding: const EdgeInsets.fromLTRB(8, 2, 8, 4),
      constraints: const BoxConstraints(minWidth: 28),
      decoration: BoxDecoration(
        color: colors.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: colors.outlineVariant),
        boxShadow: [
          // The key stands a little above the board.
          BoxShadow(color: colors.outlineVariant, offset: const Offset(0, 1.5)),
        ],
      ),
      child: Text(
        _names[label] ?? label,
        textAlign: TextAlign.center,
        style: const TextStyle(fontSize: 13),
      ),
    );
  }
}
