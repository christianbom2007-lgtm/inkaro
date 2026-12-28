import 'package:butterfly/services/folder_looks.dart';
import 'package:butterfly/dialogs/trio.dart';
import 'package:butterfly/theme.dart';
import 'package:butterfly/widgets/feel.dart';
import 'package:butterfly/widgets/motion.dart';
import 'package:butterfly/widgets/symbol.dart';
import 'package:butterfly/widgets/world_picker.dart';
import 'package:material_ui/material_ui.dart';

/// Colour and symbol of a folder. What is touched is seen in the sidebar at
/// once, so there is nothing to confirm.
Future<void> showFolderLook(BuildContext context, String path, String name) =>
    openDialog<void>(
      context: context,
      builder: (_) => _FolderLookDialog(path: path, name: name),
    );

class _FolderLookDialog extends StatelessWidget {
  final String path, name;
  const _FolderLookDialog({required this.path, required this.name});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: FolderLooks.all,
    builder: (context, _, _) {
      final look = FolderLooks.of(path);
      final colors = ColorScheme.of(context);
      final tint = look.color?.color ?? colors.onSurface;
      return AlertDialog(
        title: Row(
          children: [
            PhosphorIcon(look.symbol.icon, color: tint, size: 28),
            const SizedBox(width: 12),
            Expanded(
              child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
          ],
        ),
        content: SizedBox(
          width: 440,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  children: [
                    for (final color in [null, ...FolderColor.values])
                      _Choice(
                        label: color?.label ?? 'Ohne Farbe',
                        selected: look.color == color,
                        onTap: () => FolderLooks.put(path, (
                          color: color,
                          symbol: look.symbol,
                          world: look.world,
                        )),
                        child: CircleAvatar(
                          radius: 13,
                          backgroundColor: color?.color ?? colors.onSurface,
                          child: color != null
                              ? null
                              : CircleAvatar(
                                  radius: 11.5,
                                  backgroundColor: colors.surfaceContainerHigh,
                                ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                Wrap(
                  children: [
                    for (final symbol in FolderSymbol.values)
                      _Choice(
                        label: symbol.label,
                        selected: look.symbol == symbol,
                        onTap: () => FolderLooks.put(path, (
                          color: look.color,
                          symbol: symbol,
                          world: look.world,
                        )),
                        child: PhosphorIcon(symbol.icon, color: tint, size: 26),
                      ),
                  ],
                ),
                const Divider(height: 28),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Eigene Farbwelt'),
                  subtitle: const Text(
                    'Gilt in diesem Ordner und in seinen Notizbüchern',
                  ),
                  value: look.world != null,
                  onChanged: (on) => FolderLooks.put(path, (
                    color: look.color,
                    symbol: look.symbol,
                    world: on ? ColorWorld.forest.design : null,
                  )),
                ),
                AnimatedSize(
                  duration: motion(context, 220),
                  curve: Curves.easeOutCubic,
                  alignment: Alignment.topCenter,
                  child: look.world == null
                      ? const SizedBox(width: double.infinity)
                      : WorldPicker(
                          design: look.world!,
                          pickTrio: (start) => editTrio(context, start),
                          onDesign: (design) => FolderLooks.put(path, (
                            color: look.color,
                            symbol: look.symbol,
                            world: design,
                          )),
                        ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Fertig'),
          ),
        ],
      );
    },
  );
}

class _Choice extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final Widget child;
  const _Choice({
    required this.label,
    required this.selected,
    required this.onTap,
    required this.child,
  });

  @override
  Widget build(BuildContext context) => Semantics(
    selected: selected,
    button: true,
    child: Tooltip(
      message: label,
      child: Press(
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: AnimatedContainer(
            duration: motion(context, 180),
            curve: Curves.easeOut,
            width: 48,
            height: 48,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                width: 2,
                color: ColorScheme.of(context).primary
                    .withValues(alpha: selected ? 1 : 0),
              ),
            ),
            child: child,
          ),
        ),
      ),
    ),
  );
}
