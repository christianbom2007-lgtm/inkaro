import 'package:butterfly/helpers/device_role.dart';
import 'package:butterfly/widgets/feel.dart';
import 'package:butterfly/api/file_system.dart';
import 'package:butterfly/api/open.dart';
import 'package:butterfly/models/cover.dart';
import 'package:butterfly/models/defaults.dart';
import 'package:butterfly/models/paper.dart';
import 'package:butterfly/services/favorites.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:lw_file_system/lw_file_system.dart';
import 'package:material_ui/material_ui.dart';

/// Builds a notebook: a title page, if wanted, and one empty sheet.
Future<NoteData> buildNotebook(String name, Paper paper, Cover? cover) async {
  final template = await DocumentDefaults.createPaperTemplate(paper);
  var note = template.createDocument(name: name, createdAt: DateTime.now());
  final first = note.getPages(true).first;
  note = note.renamePage(first, 'Seite 1').$1;
  if (cover == null) return note;
  final fitted = Cover(cover.design, cover.palette, paper);
  note = note
      .addPage(fitted.toPage(name), 'Titelblatt', index: 0, addNumber: false)
      .$1;
  return note.setThumbnail(await fitted.toImage());
}

/// Asks for name, title page and paper, creates the notebook and opens it.
Future<void> showNewNotebookDialog(
  BuildContext context, {
  String directory = '',
  ExternalStorage? storage,
  Paper? paper,
}) async {
  final result = await openDialog<(String, Paper, Cover?)>(
    context: context,
    builder: (_) => NewNotebookDialog(paper: paper),
  );
  if (result == null || !context.mounted) return;
  final system = context.read<ButterflyFileSystem>().buildDocumentSystem(
    storage,
  );
  final (name, chosen, cover) = result;
  final note = await buildNotebook(name, chosen, cover);
  final file = await system.createFileWithName(
    directory: directory,
    name: name,
    suffix: '.bfly',
    note.toFile(),
  );
  if (!context.mounted) return;
  await openFile(context, false, file.location);
}

class NewNotebookDialog extends StatefulWidget {
  final Paper? paper;
  const NewNotebookDialog({super.key, this.paper});

  @override
  State<NewNotebookDialog> createState() => _NewNotebookDialogState();
}

class _NewNotebookDialogState extends State<NewNotebookDialog> {
  static const _suggested = 'Neues Notizbuch';
  final _name = TextEditingController(text: _suggested);
  late CoverPalette _palette = Favorites.current.value.palette;
  late CoverDesign? _design = Favorites.current.value.design;
  late Paper _paper = widget.paper ?? Favorites.current.value.paper;

  @override
  void initState() {
    super.initState();
    _name.selection = TextSelection(
      baseOffset: 0,
      extentOffset: _name.text.length,
    );
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _create() {
    final name = _name.text.trim();
    if (name.isEmpty) return;
    final design = _design;
    Navigator.of(context)
        .pop((name, _paper, design == null ? null : Cover(design, _palette)));
  }

  @override
  Widget build(BuildContext context) {
    final text = TextTheme.of(context);
    return AlertDialog(
      title: const Text('Neues Notizbuch'),
      scrollable: true,
      content: SizedBox(
        width: 780,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _name,
              // On a tablet the keyboard would cover the title pages.
              autofocus: !isWritingDevice,
              onTap: () {
                if (_name.text != _suggested) return;
                _name.selection = TextSelection(
                  baseOffset: 0,
                  extentOffset: _name.text.length,
                );
              },
              decoration: const InputDecoration(labelText: 'Name'),
              onSubmitted: (_) => _create(),
            ),
            const SizedBox(height: 20),
            Text('Titelblatt', style: text.titleMedium),
            const SizedBox(height: 8),
            PaletteChips(
              selected: _palette,
              onSelected: (palette) => setState(() => _palette = palette),
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 176,
              child: SideFade(
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: CoverDesign.values.length + 1,
                  separatorBuilder: (_, _) => const SizedBox(width: 12),
                  itemBuilder: (context, index) {
                    if (index == 0) {
                      return PreviewTile(
                        label: 'Ohne',
                        selected: _design == null,
                        onTap: () => setState(() => _design = null),
                        child: const SizedBox.expand(),
                      );
                    }
                    final design = CoverDesign.values[index - 1];
                    return PreviewTile(
                      label: design.label,
                      selected: design == _design,
                      onTap: () => setState(() => _design = design),
                      child: CoverImage(Cover(design, _palette)),
                    );
                  },
                ),
              ),
            ),
            const SizedBox(height: 20),
            DropdownMenu<String>(
              label: const Text('Papier'),
              width: 380,
              initialSelection: _paper.name,
              onSelected: (name) => setState(
                () => _paper = Paper.all.firstWhere((e) => e.name == name),
              ),
              dropdownMenuEntries: [
                for (final paper in [
                  ...Paper.all.where((e) => e.dark),
                  ...Paper.all.where((e) => !e.dark),
                ])
                  DropdownMenuEntry(value: paper.name, label: paper.name),
              ],
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Abbrechen'),
        ),
        FilledButton(onPressed: _create, child: const Text('Anlegen')),
      ],
    );
  }
}

class PaletteChips extends StatelessWidget {
  final CoverPalette selected;
  final ValueChanged<CoverPalette> onSelected;
  const PaletteChips({
    super.key,
    required this.selected,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      for (final palette in CoverPalette.all)
        ChoiceChip(
          label: Text(palette.name),
          avatar: _Swatch(palette),
          showCheckmark: false,
          selected: palette == selected,
          onSelected: (_) => onSelected(palette),
        ),
    ],
  );
}

/// A small sheet to choose from, with its name below.
class PreviewTile extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final Widget child;

  /// The sheet lies on its long side.
  final bool landscape;
  const PreviewTile({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    required this.child,
    this.landscape = false,
  });

  @override
  Widget build(BuildContext context) {
    final colors = ColorScheme.of(context);
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Column(
          children: [
            Expanded(
              child: Center(
                child: Container(
                  clipBehavior: Clip.antiAlias,
                  foregroundDecoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: selected ? colors.primary : colors.outlineVariant,
                      width: selected ? 3 : 1,
                    ),
                  ),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: AspectRatio(
                    aspectRatio: landscape ? 1.414 : 1 / 1.414,
                    child: child,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 4),
            Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
          ],
        ),
      ),
    );
  }
}

class _Swatch extends StatelessWidget {
  final CoverPalette palette;
  const _Swatch(this.palette);

  static Color _color(String hex) =>
      Color(0xFF000000 | int.parse(hex.substring(1), radix: 16));

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      border: Border.all(color: _color(palette.ground), width: 5),
      color: _color(palette.shape),
    ),
    child: const SizedBox.square(dimension: 20),
  );
}

class CoverImage extends StatelessWidget {
  final Cover cover;
  const CoverImage(this.cover, {super.key});

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: cover.toImage(),
    builder: (context, snapshot) => snapshot.data == null
        ? const SizedBox.expand()
        : Image.memory(
            snapshot.data!,
            fit: BoxFit.cover,
            gaplessPlayback: true,
          ),
  );
}
