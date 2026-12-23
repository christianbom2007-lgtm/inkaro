import 'package:butterfly/widgets/feel.dart';
import 'package:butterfly/widgets/notes_column.dart';
import 'package:butterfly/bloc/document_bloc.dart';
import 'package:butterfly/dialogs/background/dialog.dart';
import 'package:butterfly/dialogs/new_notebook.dart';
import 'package:butterfly/models/cover.dart';
import 'package:butterfly/models/notes_column.dart';
import 'package:butterfly/models/paper.dart';
import 'package:butterfly/services/page_strip.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

/// Whether the open page is a sheet, so that other paper can be put under it.
bool canChangePaper(DocumentState state) =>
    state is DocumentLoadSuccess && isPaper(state.page.backgrounds);

/// Offers other paper on a sheet, and the background settings elsewhere.
Future<void> showPaperDialog(BuildContext context, DocumentBloc bloc) =>
    openDialog<void>(
      context: context,
      builder: (_) => BlocProvider.value(
        value: bloc,
        child: switch (bloc.state) {
          DocumentLoadSuccess(:final page) when NotesColumn.of(page) != null =>
            const NotesColumnDialog(),
          final state when canChangePaper(state) => const PaperDialog(),
          _ => const BackgroundDialog(),
        },
      ),
    );

/// Puts [paper] under one page. What is written there stays where it is.
/// Black and white ink change places when the paper turns dark or light.
void changePaper(DocumentBloc bloc, Paper paper, String pageName) {
  final state = bloc.state;
  if (state is! DocumentLoadSuccess) return;
  final page = pageName == state.pageName
      ? state.page
      : state.data.getPage(pageName);
  if (page == null) return;
  final old = sheetAreaOf(page);
  _putUnder(
    bloc,
    page,
    pageName,
    paper.toBackground(),
    paper.toArea(old?.name ?? 'Blatt'),
    dark: paper.dark,
  );
}

/// Gives a PDF page another column for notes.
void changeNotesColumn(
  DocumentBloc bloc,
  NotesColumn column,
  String pageName, {
  required bool dark,
}) {
  final state = bloc.state;
  if (state is! DocumentLoadSuccess) return;
  final page = pageName == state.pageName
      ? state.page
      : state.data.getPage(pageName);
  final sheet = page == null ? null : sheetAreaOf(page);
  if (page == null || sheet == null) return;
  final pdf = NotesColumn.of(page)?.$2;
  if (pdf == null) return;
  final size = Size(pdf, sheet.height);
  _putUnder(
    bloc,
    page,
    pageName,
    column.backgroundFor(size, dark: dark),
    column.areaFor(size, sheet.name),
    dark: dark,
  );
}

void _putUnder(
  DocumentBloc bloc,
  DocumentPage page,
  String pageName,
  Background background,
  Area sheet, {
  required bool dark,
}) {
  final old = sheetAreaOf(page);
  final wasDark = isDarkPaper(page.backgrounds);
  final besidePdf = NotesColumn.of(page) != null;
  bloc.add(
    DocumentBackgroundsChanged(
      [background],
      pageName: pageName,
      areas: [
        if (old == null) sheet,
        for (final area in page.areas)
          area.name == old?.name
              ? area.copyWith(width: sheet.width, height: sheet.height)
              : area,
      ],
    ),
  );
  if (wasDark == dark) return;
  final elements = <String, List<PadElement>>{};
  for (final layer in page.layers) {
    for (final element in layer.content) {
      final id = element.id;
      if (id == null) continue;
      final json = element.toJson();
      final swapped = {..._swapInk(json) as Map};
      // The page of the PDF has the tone of the paper beside it.
      if (besidePdf && element is PdfElement) swapped['invert'] = dark;
      if (swapped.toString() == json.toString()) continue;
      elements[id] = [PadElement.fromJson(Map<String, dynamic>.from(swapped))];
    }
  }
  if (elements.isNotEmpty) {
    bloc.add(ElementsChanged(elements, pageName: pageName));
  }
}

/// Whether the way from one page to another leads from dark to light paper or
/// back.
bool changesPaperTone(DocumentState previous, DocumentState current) =>
    previous is DocumentLoadSuccess &&
    current is DocumentLoadSuccess &&
    previous.pageName != current.pageName &&
    isPaper(previous.page.backgrounds) &&
    isPaper(current.page.backgrounds) &&
    isDarkPaper(previous.page.backgrounds) !=
        isDarkPaper(current.page.backgrounds);

/// Makes sure that the pens can be seen on the open page.
void fitPens(DocumentBloc bloc) {
  final state = bloc.state;
  if (state is! DocumentLoadSuccess) return;
  _changePens(bloc, dark: isDarkPaper(state.page.backgrounds));
}

/// Pens that are black or white take the ink that can be seen on the new paper.
void _changePens(DocumentBloc bloc, {required bool dark}) {
  final state = bloc.state;
  if (state is! DocumentLoadSuccess) return;
  final tools = [
    for (final tool in state.info.tools)
      if (tool.id != null)
        if (inkedFor(tool, dark: dark) case final changed
            when !identical(changed, tool))
          changed,
  ];
  if (tools.isNotEmpty) bloc.add(ToolsChanged(tools));
}

/// The tool with ink that can be seen, or the same one if it already can.
Tool inkedFor(Tool tool, {required bool dark}) {
  final json = tool.toJson();
  final swapped = _swapInk(json, only: dark ? _black : _white) as Map;
  return swapped.toString() == json.toString()
      ? tool
      : Tool.fromJson(Map<String, dynamic>.from(swapped));
}

const _black = 0xFF000000, _white = 0xFFFFFFFF;

/// With [only] just this ink is changed, so that nothing becomes invisible.
Object? _swapInk(Object? value, {int? only}) => switch (value) {
  _black when only != _white => _white,
  _white when only != _black => _black,
  // Pictures keep their colours.
  final Map map when map.containsKey('source') => map,
  final Map map => <String, dynamic>{
    for (final MapEntry(:key, :value) in map.entries)
      key as String: _swapInk(value, only: only),
  },
  final List list => [for (final e in list) _swapInk(e, only: only)],
  _ => value,
};

class PaperDialog extends StatefulWidget {
  const PaperDialog({super.key});

  @override
  State<PaperDialog> createState() => _PaperDialogState();
}

class _PaperDialogState extends State<PaperDialog> {
  late final DocumentBloc _bloc = context.read<DocumentBloc>();
  late bool _dark;
  bool _everywhere = false;
  Paper? _paper;

  @override
  void initState() {
    super.initState();
    final state = _bloc.state as DocumentLoadSuccess;
    _dark = isDarkPaper(state.page.backgrounds);
    final current = state.page.backgrounds
        .whereType<SvgBackground>()
        .firstOrNull;
    for (final paper in Paper.all) {
      final own = paper.toBackground() as SvgBackground;
      if (own.source == current?.source) _paper = paper;
    }
  }

  void _apply() {
    final paper = _paper;
    final state = _bloc.state;
    if (paper == null || state is! DocumentLoadSuccess) return;
    final pages = [
      if (_everywhere)
        for (final name in state.data.getPages(true))
          if (state.data.getPage(name) case final page?
              when isPaper(page.backgrounds) &&
                  !isCoverPage(page) &&
                  NotesColumn.of(page) == null)
            name,
      if (!_everywhere) state.pageName,
    ];
    final wasDark = isDarkPaper(state.page.backgrounds);
    for (final name in pages) {
      changePaper(_bloc, paper, name);
    }
    if (wasDark != paper.dark) _changePens(_bloc, dark: paper.dark);
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final text = TextTheme.of(context);
    final papers = Paper.all.where((e) => e.dark == _dark).toList();
    final sizes = {for (final paper in papers) paper.size};
    return AlertDialog(
      title: const Text('Papier wechseln'),
      content: SizedBox(
        width: 720,
        height: 620,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Was du geschrieben hast, bleibt an seiner Stelle.'),
            const SizedBox(height: 12),
            Wrap(
              spacing: 16,
              runSpacing: 8,
              children: [
                SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(value: true, label: Text('Dunkel')),
                    ButtonSegment(value: false, label: Text('Hell')),
                  ],
                  selected: {_dark},
                  onSelectionChanged: (value) => setState(() {
                    _dark = value.single;
                    _paper = _paper?.toned(_dark);
                  }),
                ),
                SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(value: false, label: Text('Diese Seite')),
                    ButtonSegment(value: true, label: Text('Alle Seiten')),
                  ],
                  selected: {_everywhere},
                  onSelectionChanged: (value) =>
                      setState(() => _everywhere = value.single),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Expanded(
              child: CustomScrollView(
                slivers: [
                  for (final size in sizes) ...[
                    SliverPadding(
                      padding: const EdgeInsets.only(top: 12, bottom: 8),
                      sliver: SliverToBoxAdapter(
                        child: Text(size.label, style: text.titleMedium),
                      ),
                    ),
                    SliverGrid.extent(
                      maxCrossAxisExtent: 150,
                      childAspectRatio: .7,
                      crossAxisSpacing: 12,
                      mainAxisSpacing: 12,
                      children: [
                        for (final paper in papers.where((e) => e.size == size))
                          PreviewTile(
                            key: ValueKey(paper.name),
                            label: paper.shortName,
                            landscape: paper.landscape,
                            selected: paper.name == _paper?.name,
                            onTap: () => setState(() => _paper = paper),
                            child: PaperImage(paper),
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton.icon(
          icon: const Icon(PhosphorIconsLight.image),
          onPressed: () {
            final navigator = Navigator.of(context)..pop();
            openDialog<void>(
              context: navigator.context,
              builder: (_) => BlocProvider.value(
                value: _bloc,
                child: const BackgroundDialog(),
              ),
            );
          },
          label: const Text('Eigenes Bild'),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Abbrechen'),
        ),
        SaysWhy(
          reason: _paper == null ? 'Wähle zuerst ein anderes Papier' : null,
          child: FilledButton(
            onPressed: _paper == null ? null : _apply,
            child: const Text('Wechseln'),
          ),
        ),
      ],
    );
  }
}

/// The same for a page of a PDF: its size stays, the room beside it changes.
class NotesColumnDialog extends StatefulWidget {
  const NotesColumnDialog({super.key});

  @override
  State<NotesColumnDialog> createState() => _NotesColumnDialogState();
}

class _NotesColumnDialogState extends State<NotesColumnDialog> {
  late final DocumentBloc _bloc = context.read<DocumentBloc>();
  late NotesColumn _column;
  late bool _dark;
  bool _everywhere = true;

  @override
  void initState() {
    super.initState();
    final page = (_bloc.state as DocumentLoadSuccess).page;
    _column = NotesColumn.of(page)!.$1;
    _dark = isDarkPaper(page.backgrounds);
  }

  void _apply() {
    final state = _bloc.state;
    if (state is! DocumentLoadSuccess) return;
    final wasDark = isDarkPaper(state.page.backgrounds);
    for (final name
        in _everywhere ? state.data.getPages(true) : [state.pageName]) {
      changeNotesColumn(_bloc, _column, name, dark: _dark);
    }
    if (wasDark != _dark) _changePens(_bloc, dark: _dark);
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Platz für Notizen'),
    scrollable: true,
    content: SizedBox(
      width: 420,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Was du geschrieben hast, bleibt an seiner Stelle. Ist die Spalte '
            'schmaler, kommt der Rest beim Verbreitern zurück.',
          ),
          const SizedBox(height: 20),
          NotesColumnPicker(
            value: _column,
            dark: _dark,
            onChanged: (value) => setState(() => _column = value),
          ),
          const SizedBox(height: 20),
          // A segmented button in a wrap cannot be measured by a dialog.
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 12,
            children: [
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: true, label: Text('Dunkel')),
                  ButtonSegment(value: false, label: Text('Hell')),
                ],
                selected: {_dark},
                onSelectionChanged: (value) =>
                    setState(() => _dark = value.single),
              ),
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: false, label: Text('Diese Seite')),
                  ButtonSegment(value: true, label: Text('Alle PDF-Seiten')),
                ],
                selected: {_everywhere},
                onSelectionChanged: (value) =>
                    setState(() => _everywhere = value.single),
              ),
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
      FilledButton(onPressed: _apply, child: const Text('Übernehmen')),
    ],
  );
}

class PaperImage extends StatelessWidget {
  final Paper paper;
  const PaperImage(this.paper, {super.key});

  @override
  Widget build(BuildContext context) => ColoredBox(
    // The sheet itself is there at once, its lines follow.
    color: Color(paper.color.value),
    child: FutureBuilder(
      future: paper.toCorner(),
      builder: (context, snapshot) => AnimatedOpacity(
        opacity: snapshot.data == null ? 0 : 1,
        duration: const Duration(milliseconds: 160),
        child: RawImage(
          image: snapshot.data,
          fit: BoxFit.none,
          scale: 1.6,
          alignment: Alignment.topLeft,
          width: double.infinity,
          height: double.infinity,
        ),
      ),
    ),
  );
}
