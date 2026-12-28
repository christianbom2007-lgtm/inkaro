import 'package:butterfly/widgets/feel.dart';

import 'dart:async';
import 'dart:ui' as ui;

import 'package:butterfly/helpers/brightness.dart';
import 'package:butterfly/models/notes_column.dart';
import 'package:butterfly/widgets/color_field.dart';
import 'package:butterfly/widgets/notes_column.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:material_ui/material_ui.dart';
import 'package:butterfly/src/generated/i18n/app_localizations.dart';
import 'package:material_leap/material_leap.dart';
import 'package:butterfly/widgets/symbol.dart';

import '../pages.dart';

const _defaultScalePercent = 100.0;

@immutable
class PageDialogCallback {
  final List<int> pages;
  final bool spreadToPages, createAreas, createExportPreset, invert;
  final SRGBColor background;
  final String name;
  final double scale;
  final NotesColumn column;

  const PageDialogCallback(
    this.pages,
    this.spreadToPages,
    this.createAreas,
    this.createExportPreset,
    this.background,
    this.invert,
    this.name, {
    required this.scale,
    required this.column,
  });
}

/// Small pictures of the pages of a document. Each is drawn when it is first
/// looked at, so that a long script opens as quickly as a short one.
class PagePictures {
  final int count;
  final Future<ui.Image> Function(int index) _draw;
  final _pictures = <int, ui.Image>{};
  final _asked = <int, Completer<ui.Image?>>{};
  Future<void>? _running;
  bool _closed = false;

  PagePictures(this.count, this._draw);

  ui.Image? operator [](int index) => _pictures[index];

  Future<ui.Image?> of(int index) {
    if (_pictures[index] case final picture?) return Future.value(picture);
    final wish = _asked[index] ??= Completer();
    _running ??= _work().whenComplete(() => _running = null);
    return wish.future;
  }

  /// Out of view again, so others come first.
  void forget(int index) {
    if (_asked[index] case final wish? when wish != _current) {
      _asked.remove(index);
      wish.complete(null);
    }
  }

  Completer<ui.Image?>? _current;

  /// One after the other. The document cannot do more at once anyway.
  Future<void> _work() async {
    while (_asked.isNotEmpty) {
      final index = _asked.keys.first, wish = _current = _asked[index]!;
      try {
        final picture = _closed ? null : await _draw(index);
        if (_closed) {
          picture?.dispose();
          wish.complete(null);
        } else {
          _pictures[index] = picture!;
          wish.complete(picture);
        }
      } catch (error, stackTrace) {
        wish.completeError(error, stackTrace);
      } finally {
        _asked.remove(index);
        _current = null;
      }
    }
  }

  /// The document may only be closed after this.
  Future<void> dispose() async {
    _closed = true;
    await _running;
    for (final picture in _pictures.values) {
      picture.dispose();
    }
    _pictures.clear();
  }
}

class _PagePicture extends StatefulWidget {
  final PagePictures pictures;
  final int index;
  const _PagePicture(this.pictures, this.index, {super.key});

  @override
  State<_PagePicture> createState() => _PagePictureState();
}

class _PagePictureState extends State<_PagePicture> {
  late final _picture = widget.pictures.of(widget.index);

  @override
  void dispose() {
    widget.pictures.forget(widget.index);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _picture,
    initialData: widget.pictures[widget.index],
    builder: (context, picture) => switch (picture) {
      AsyncSnapshot(data: final image?) => RawImage(
        image: image,
        fit: .contain,
      ),
      AsyncSnapshot(hasError: true) => const Tooltip(
        message: 'Diese Seite ließ sich nicht zeichnen',
        child: PhosphorIcon(PhosphorIconsLight.imageBroken),
      ),
      _ => const SizedBox(width: 90, height: 120),
    },
  );
}

class ImportPagesDialog extends StatefulWidget {
  final PagePictures pages;
  final String? name;
  final bool spreadToPages;

  /// Whether the open page is a sheet, that cuts off what lies below it.
  final bool onSheet;

  /// The PDF becomes a notebook, there is no open page.
  final bool ownNotebook;
  final NotesColumn column;

  /// What could not be taken over from the original document.
  final Set<String> missing;

  const ImportPagesDialog({
    super.key,
    required this.pages,
    this.name,
    this.spreadToPages = false,
    this.onSheet = false,
    this.ownNotebook = false,
    this.column = const NotesColumn(),
    this.missing = const {},
  });

  @override
  State<ImportPagesDialog> createState() => _ImportPagesDialogState();
}

class _ImportPagesDialogState extends State<ImportPagesDialog> {
  final Set<int> _selected = {};
  final _thumbnailScroll = ScrollController();
  late NotesColumn _column = widget.column;
  late bool _spreadToPages = widget.spreadToPages;
  bool _createAreas = true, _createExportPreset = true, _invert = false;
  SRGBColor _background = BasicColors.whiteTransparent;
  String _name = '';
  double _scalePercent = _defaultScalePercent;

  Iterable<int> get _pageIndexes => Iterable.generate(widget.pages.count);

  @override
  void initState() {
    super.initState();
    _selected.addAll(_pageIndexes);
    _name = widget.name ?? '';
  }

  @override
  void dispose() {
    _thumbnailScroll.dispose();
    super.dispose();
  }

  Future<void> _selectPages() async {
    final loc = AppLocalizations.of(context);
    final selected = await openDialog<List<String>>(
      context: context,
      builder: (context) => SelectPagesDialog(
        pages: [
          for (final index in _pageIndexes)
            (loc.pageIndex(index + 1), '$index'),
        ],
        initialSelected: _selected.map((index) => '$index'),
      ),
    );
    if (!mounted || selected == null) return;
    setState(() {
      _selected
        ..clear()
        ..addAll(selected.map(int.parse));
    });
  }

  void _submit() => Navigator.pop(
    context,
    PageDialogCallback(
      _pageIndexes.where(_selected.contains).toList(),
      _spreadToPages,
      _createAreas,
      _createExportPreset,
      _background,
      _invert,
      _name,
      scale: _scalePercent / 100,
      column: _column,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return Dialog(
      insetPadding: EdgeInsets.symmetric(
        horizontal: MediaQuery.sizeOf(context).width < 730 ? 12 : 32,
        vertical: 16,
      ),
      constraints: const BoxConstraints(maxWidth: 940, maxHeight: 660),
      clipBehavior: .antiAlias,
      child: LayoutBuilder(
        builder: (context, constraints) => Column(
          crossAxisAlignment: .stretch,
          children: [
            Header(
              centerTitle: false,
              leading: const PhosphorIcon(PhosphorIconsLight.filePdf),
              title: Text(loc.importPdf),
            ),
            if (widget.missing.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: Text(
                  'Nicht übernommen: ${widget.missing.join(', ')}. Als PDF '
                  'gespeichert bleibt alles, wie es ist.',
                  style: TextTheme.of(context).bodySmall,
                ),
              ),
            const Divider(height: 1),
            Expanded(
              child: constraints.maxWidth < 680
                  ? SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: .stretch,
                        children: [
                          _buildPagePane(context, compact: true),
                          const Divider(height: 1),
                          _buildSettings(context),
                        ],
                      ),
                    )
                  : Row(
                      crossAxisAlignment: .stretch,
                      children: [
                        Expanded(
                          child: _buildPagePane(context, compact: false),
                        ),
                        SizedBox(
                          width: 320,
                          child: SingleChildScrollView(
                            primary: false,
                            child: _buildSettings(context),
                          ),
                        ),
                      ],
                    ),
            ),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.all(16),
              child: OverflowBar(
                alignment: .end,
                overflowAlignment: .end,
                spacing: 8,
                children: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: Text(
                      MaterialLocalizations.of(context).cancelButtonLabel,
                    ),
                  ),
                  SaysWhy(
                    reason: _selected.isEmpty
                        ? 'Wähle mindestens eine Seite aus'
                        : null,
                    child: FilledButton.icon(
                      onPressed: _selected.isEmpty ? null : _submit,
                      icon: const PhosphorIcon(
                        PhosphorIconsLight.arrowSquareIn,
                      ),
                      label: Text(loc.import),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPagePane(BuildContext context, {required bool compact}) {
    final colorScheme = ColorScheme.of(context);
    final loc = AppLocalizations.of(context);
    final allSelected = _selected.length == widget.pages.count;
    return Material(
      color: colorScheme.surfaceContainerLow,
      child: Column(
        crossAxisAlignment: .stretch,
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(20, 4, 8, 4),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    loc.pdfImportSelectionCount(
                      _selected.length,
                      widget.pages.count,
                    ),
                    style: TextTheme.of(context).titleSmall,
                  ),
                ),
                IconButton(
                  tooltip: allSelected ? loc.deselect : loc.selectAll,
                  icon: PhosphorIcon(
                    allSelected
                        ? PhosphorIconsLight.selectionSlash
                        : PhosphorIconsLight.selectionAll,
                  ),
                  onPressed: widget.pages.count == 0
                      ? null
                      : () => setState(() {
                          _selected.clear();
                          if (!allSelected) _selected.addAll(_pageIndexes);
                        }),
                ),
                IconButton(
                  tooltip: loc.invertSelection,
                  icon: const PhosphorIcon(PhosphorIconsLight.selectionInverse),
                  onPressed: widget.pages.count == 0
                      ? null
                      : () => setState(() {
                          final inverted = _pageIndexes.toSet().difference(
                            _selected,
                          );
                          _selected
                            ..clear()
                            ..addAll(inverted);
                        }),
                ),
                IconButton(
                  tooltip: loc.selectPages,
                  icon: const PhosphorIcon(PhosphorIconsLight.listNumbers),
                  onPressed: widget.pages.count == 0 ? null : _selectPages,
                ),
              ],
            ),
          ),
          if (compact)
            SizedBox(
              height: 152,
              child: ScrollConfiguration(
                behavior: ScrollConfiguration.of(context)
                    .copyWith(scrollbars: false),
                child: Scrollbar(
                  controller: _thumbnailScroll,
                  child: ListView.separated(
                    controller: _thumbnailScroll,
                    scrollDirection: .horizontal,
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                    itemCount: widget.pages.count,
                    separatorBuilder: (context, index) =>
                        const SizedBox(width: 10),
                    itemBuilder: (context, index) => SizedBox(
                      width: 118,
                      child: _buildThumbnail(context, index),
                    ),
                  ),
                ),
              ),
            )
          else
            Expanded(
              child: GridView.builder(
                primary: false,
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
                gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: 205,
                  mainAxisExtent: 196,
                  crossAxisSpacing: 12,
                  mainAxisSpacing: 12,
                ),
                itemCount: widget.pages.count,
                itemBuilder: _buildThumbnail,
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildThumbnail(BuildContext context, int index) {
    final label = AppLocalizations.of(context).pageIndex(index + 1);
    final selected = _selected.contains(index);
    void setSelected(bool? value) => setState(() {
      if (value == true) {
        _selected.add(index);
      } else {
        _selected.remove(index);
      }
    });

    return Card.filled(
      margin: EdgeInsets.zero,
      clipBehavior: .antiAlias,
      child: InkWell(
        canRequestFocus: false,
        excludeFromSemantics: true,
        onTap: () => setSelected(!selected),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
          child: Column(
            children: [
              Expanded(
                child: Center(
                  child: DecoratedBox(
                    decoration: BoxDecoration(color: _background.toColor()),
                    child: ColorFiltered(
                      colorFilter: _invert
                          ? darkPageFilter
                          : const ColorFilter.mode(
                              Colors.transparent,
                              BlendMode.dst,
                            ),
                      child: _PagePicture(
                        widget.pages,
                        index,
                        key: ValueKey(index),
                      ),
                    ),
                  ),
                ),
              ),
              Row(
                children: [
                  Expanded(
                    child: ExcludeSemantics(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: .ellipsis,
                        style: TextTheme.of(context).bodySmall,
                      ),
                    ),
                  ),
                  Checkbox(
                    value: selected,
                    onChanged: setSelected,
                    semanticLabel: label,
                    materialTapTargetSize: .shrinkWrap,
                    visualDensity: .compact,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSettings(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 24),
      child: Column(
        crossAxisAlignment: .stretch,
        children: [
          if (!widget.ownNotebook) ...[
            Text('Einfügen', style: TextTheme.of(context).titleSmall),
            const SizedBox(height: 8),
            SegmentedButton<bool>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: true, label: Text('Eigene Blätter')),
                ButtonSegment(value: false, label: Text('Auf diese Seite')),
              ],
              selected: {_spreadToPages},
              onSelectionChanged: (value) =>
                  setState(() => _spreadToPages = value.single),
            ),
            const SizedBox(height: 8),
            Text(
              _spreadToPages
                  ? 'Jede PDF-Seite wird ein Blatt hinter der offenen Seite.'
                  : widget.onSheet
                  ? 'Alle gewählten Seiten als Bilder, so verkleinert, dass '
                        'sie ganz auf das Blatt passen.'
                  : 'Alle gewählten Seiten als Bilder untereinander.',
              style: TextTheme.of(context).bodySmall,
            ),
            const SizedBox(height: 20),
          ],
          if (_spreadToPages) ...[
            NotesColumnPicker(
              value: _column,
              dark: _invert,
              onChanged: (value) => setState(() => _column = value),
            ),
            const SizedBox(height: 20),
          ],
          if (_spreadToPages || !widget.onSheet)
            ExactSlider(
              header: Text(
                loc.pdfScale,
                style: TextTheme.of(context).titleSmall,
              ),
              label: '%',
              value: _scalePercent,
              defaultValue: _defaultScalePercent,
              min: 10,
              max: 1000,
              sliderStep: 1,
              fractionDigits: 0,
              clampValue: true,
              inline: false,
              onChanged: (value) => setState(() => _scalePercent = value),
            ),
          const SizedBox(height: 12),
          TextFormField(
            decoration: InputDecoration(
              labelText: LeapLocalizations.of(context).name,
              filled: true,
            ),
            initialValue: _name,
            onChanged: (value) => _name = value,
          ),
          const SizedBox(height: 8),
          SwitchListTile(
            contentPadding: .zero,
            secondary: const PhosphorIcon(PhosphorIconsLight.moon),
            value: _invert,
            onChanged: (value) => setState(() => _invert = value),
            title: const Text('Dunkel anzeigen'),
            subtitle: const Text('Die Datei bleibt, wie sie ist'),
          ),
          const Divider(height: 1),
          ExpansionTile(
            tilePadding: .zero,
            leading: const PhosphorIcon(PhosphorIconsLight.slidersHorizontal),
            title: Text(loc.moreOptions),
            children: [
              if (!_spreadToPages && !widget.onSheet)
                CheckboxListTile(
                  contentPadding: .zero,
                  value: _createAreas,
                  onChanged: (value) => setState(() => _createAreas = value!),
                  title: Text(loc.createAreas),
                ),
              if (_spreadToPages || !widget.onSheet)
                CheckboxListTile(
                  contentPadding: .zero,
                  value: _createExportPreset,
                  onChanged: (value) =>
                      setState(() => _createExportPreset = value!),
                  title: Text(loc.pdfImportCreateExportPreset),
                ),
              const Divider(height: 1),
              ColorField(
                value: _background.withValues(a: 255),
                custom: true,
                onChanged: (value) => setState(() {
                  _background = value.withValues(a: _background.a);
                }),
                title: Text(loc.background),
              ),
              ExactSlider(
                header: Text(loc.alpha),
                value: _background.a.toDouble(),
                fractionDigits: 0,
                min: 0,
                max: 255,
                sliderStep: 1,
                defaultValue: 255,
                clampValue: true,
                inline: false,
                onChanged: (value) => setState(() {
                  _background = _background.withValues(a: value.toInt());
                }),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
