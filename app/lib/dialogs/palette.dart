import 'dart:math';

import 'package:butterfly/widgets/look_picker.dart';
import 'package:butterfly/dialogs/new_notebook.dart';
import 'package:butterfly/models/cover.dart';
import 'package:butterfly/models/cover_art.dart';
import 'package:butterfly/services/favorites.dart';
import 'package:butterfly/widgets/feel.dart';
import 'package:butterfly/widgets/motion.dart';
import 'package:butterfly/widgets/symbol.dart';
import 'package:material_ui/material_ui.dart';

/// Mixes colours for covers. [old] is one of the own mixtures or null for a
/// new one that starts with [start]. Returns what is to be used from now on.
Future<CoverPalette?> showPaletteDialog(
  BuildContext context, {
  required CoverPalette start,
  CoverPalette? old,
  CoverDesign? design,
  CoverStyle? style,
}) => openDialog<CoverPalette>(
  context: context,
  builder: (_) => _PaletteDialog(start, old, design, style),
);

class _PaletteDialog extends StatefulWidget {
  final CoverPalette start;
  final CoverPalette? old;
  final CoverDesign? design;
  final CoverStyle? style;
  const _PaletteDialog(this.start, this.old, this.design, this.style);

  @override
  State<_PaletteDialog> createState() => _PaletteDialogState();
}

class _PaletteDialogState extends State<_PaletteDialog> {
  static const _labels = ['Grund', 'Form', 'Akzent', 'Linien und Schrift'];

  late final _colors = [
    for (final hex in widget.start.colors)
      Color(0xFF000000 | int.parse(hex.substring(1), radix: 16)),
  ];
  late final _name = TextEditingController(text: widget.old?.name);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  CoverPalette get _palette =>
      CoverPalette.own(_name.text, _colors) ?? widget.start;

  Future<void> _pick(int index) async {
    final color = await pickLookColor(context, _colors[index]);
    if (color != null && mounted) setState(() => _colors[index] = color);
  }

  /// Colours that go together, whatever comes out: one hue for the ground and
  /// the shape, one across from it for the accent.
  void _surprise() {
    final random = Random();
    final hue = random.nextDouble() * 360;
    final other = (hue + 120 + random.nextDouble() * 120) % 360;
    final dark = random.nextDouble() < .7;
    Color tone(double hue, double saturation, double light) =>
        HSLColor.fromAHSL(1, hue, saturation, light).toColor();
    setState(() {
      _colors
        ..[0] = tone(hue, .35, dark ? .12 : .92)
        ..[1] = tone(hue, .55, dark ? .45 : .42)
        ..[2] = tone(other, .85, dark ? .74 : .45)
        ..[3] = dark ? Colors.white : tone(hue, .4, .12);
    });
  }

  Future<void> _save() async {
    final palette = _palette;
    await Favorites.current.value.replaceOwn(widget.old, palette);
    if (mounted) Navigator.pop(context, palette);
  }

  Future<void> _remove() async {
    await Favorites.current.value.replaceOwn(widget.old, null);
    if (mounted) Navigator.pop(context, CoverPalette.inkaro);
  }

  @override
  Widget build(BuildContext context) {
    final colors = ColorScheme.of(context);
    final design = widget.design ?? CoverDesign.diamond;
    return AlertDialog(
      title: const Text('Eigene Farben'),
      scrollable: true,
      content: SizedBox(
        width: 520,
        child: Wrap(
          spacing: 24,
          runSpacing: 20,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SizedBox(
              width: 170,
              height: 233,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: CoverImage(Cover(design, _palette, style: widget.style)),
              ),
            ),
            SizedBox(
              width: 300,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (index, label) in _labels.indexed)
                    Semantics(
                      button: true,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: () => _pick(index),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 6,
                          ),
                          child: Row(
                            children: [
                              AnimatedContainer(
                                duration: motion(context, 160),
                                width: 36,
                                height: 36,
                                decoration: BoxDecoration(
                                  color: _colors[index],
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: colors.outlineVariant,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(child: Text(label)),
                              PhosphorIcon(
                                PhosphorIconsLight.pencilSimple,
                                size: 18,
                                color: colors.onSurfaceVariant,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: _surprise,
                      icon: const PhosphorIcon(PhosphorIconsLight.shuffle),
                      label: const Text('Farben mischen'),
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _name,
                    maxLength: CoverPalette.maxName,
                    decoration: const InputDecoration(
                      labelText: 'Name',
                      hintText: 'Eigene',
                      counterText: '',
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      actions: [
        if (widget.old != null)
          TextButton(onPressed: _remove, child: const Text('Löschen')),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Abbrechen'),
        ),
        FilledButton(onPressed: _save, child: const Text('Farben speichern')),
      ],
    );
  }
}
