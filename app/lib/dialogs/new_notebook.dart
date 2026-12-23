import 'package:butterfly/dialogs/palette.dart';
import 'package:butterfly/helpers/device_role.dart';
import 'package:butterfly/widgets/feel.dart';
import 'package:butterfly/api/file_system.dart';
import 'package:butterfly/api/open.dart';
import 'package:butterfly/models/cover.dart';
import 'package:butterfly/models/cover_art.dart';
import 'package:butterfly/models/defaults.dart';
import 'package:butterfly/models/paper.dart';
import 'package:butterfly/services/favorites.dart';
import 'package:butterfly/services/note_cover.dart';
import 'package:butterfly/widgets/symbol.dart';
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
  final fitted = Cover(
    cover.design,
    cover.palette,
    paper: paper,
    style: cover.style,
  );
  note = note
      .addPage(fitted.toPage(name), 'Titelblatt', index: 0, addNumber: false)
      .$1;
  return note.setThumbnail(await fitted.toImage(coverWidth));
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
  late CoverStyle? _style = Favorites.current.value.style;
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
    Navigator.of(context).pop((
      name,
      _paper,
      design == null ? null : Cover(design, _palette, style: _style),
    ));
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
              design: _design,
              style: _style,
              onSelected: (palette) => setState(() => _palette = palette),
            ),
            const SizedBox(height: 12),
            CoverStyleChips(
              selected: _style,
              onSelected: (style) => setState(() => _style = style),
            ),
            const SizedBox(height: 12),
            CoverPicker(
              palette: _palette,
              style: _style,
              design: _design,
              onNone: () => setState(() => _design = null),
              onSelected: (design) => setState(() => _design = design),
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

  /// What own colours are tried on.
  final CoverDesign? design;
  final CoverStyle? style;
  const PaletteChips({
    super.key,
    required this.selected,
    required this.onSelected,
    this.design,
    this.style,
  });

  Future<void> _mix(BuildContext context, [CoverPalette? old]) async {
    final palette = await showPaletteDialog(
      context,
      start: old ?? selected,
      old: old,
      design: design,
      style: style,
    );
    if (palette != null && context.mounted) onSelected(palette);
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: Favorites.current,
    builder: (context, favorites, _) => Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final palette in favorites.own)
          InputChip(
            label: Text(palette.name),
            avatar: _Swatch(palette),
            showCheckmark: false,
            selected: palette == selected,
            onSelected: (_) => onSelected(palette),
            deleteIcon: const PhosphorIcon(PhosphorIconsLight.pencilSimple),
            deleteButtonTooltipMessage: 'Farben ändern',
            onDeleted: () => _mix(context, palette),
          ),
        for (final palette in CoverPalette.all)
          ChoiceChip(
            label: Text(palette.name),
            avatar: _Swatch(palette),
            showCheckmark: false,
            selected: palette == selected,
            onSelected: (_) => onSelected(palette),
          ),
        ActionChip(
          avatar: const PhosphorIcon(PhosphorIconsLight.plus),
          label: const Text('Eigene Farben'),
          onPressed: () => _mix(context),
        ),
      ],
    ),
  );
}

class CoverStyleChips extends StatelessWidget {
  final CoverStyle? selected;
  final ValueChanged<CoverStyle?> onSelected;
  const CoverStyleChips({
    super.key,
    required this.selected,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      for (final style in [null, ...CoverStyle.values])
        ChoiceChip(
          label: Text(style?.label ?? 'Gemischt'),
          showCheckmark: false,
          selected: style == selected,
          onSelected: (_) => onSelected(style),
        ),
    ],
  );
}

/// All pictures for title pages, sorted by subject. [onNone] adds a tile for
/// notebooks without one.
class CoverPicker extends StatefulWidget {
  final CoverPalette palette;
  final CoverStyle? style;
  final CoverDesign? design;
  final VoidCallback? onNone;
  final ValueChanged<CoverDesign> onSelected;

  /// In a grid that fills the space instead of in one row.
  final bool grid;
  const CoverPicker({
    super.key,
    required this.palette,
    required this.style,
    required this.onSelected,
    this.design,
    this.onNone,
    this.grid = false,
  });

  @override
  State<CoverPicker> createState() => _CoverPickerState();
}

class _CoverPickerState extends State<CoverPicker> {
  late CoverGroup _group = widget.design?.group ?? .patterns;

  @override
  Widget build(BuildContext context) {
    final designs = _group.designs;
    final none = widget.onNone;
    final extra = none == null ? 0 : 1;
    Widget tile(BuildContext context, int index) {
      if (index < extra) {
        return PreviewTile(
          label: 'Ohne',
          selected: widget.design == null,
          onTap: none!,
          child: const SizedBox.expand(),
        );
      }
      final design = designs[index - extra];
      return SizedBox(
        width: 124,
        child: PreviewTile(
          label: design.label,
          selected: design == widget.design,
          onTap: () => widget.onSelected(design),
          child: CoverImage(Cover(design, widget.palette, style: widget.style)),
        ),
      );
    }

    final count = designs.length + extra;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SideFade(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              spacing: 8,
              children: [
                for (final group in CoverGroup.values)
                  ChoiceChip(
                    label: Text(group.label),
                    showCheckmark: false,
                    selected: group == _group,
                    onSelected: (_) => setState(() => _group = group),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        if (widget.grid)
          Expanded(
            child: GridView.builder(
              key: ValueKey(_group),
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 150,
                childAspectRatio: .62,
                crossAxisSpacing: 12,
                mainAxisSpacing: 12,
              ),
              itemCount: count,
              itemBuilder: tile,
            ),
          )
        else
          SizedBox(
            height: 176,
            child: SideFade(
              child: ListView.separated(
                key: ValueKey(_group),
                scrollDirection: Axis.horizontal,
                itemCount: count,
                separatorBuilder: (_, _) => const SizedBox(width: 12),
                itemBuilder: tile,
              ),
            ),
          ),
      ],
    );
  }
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
