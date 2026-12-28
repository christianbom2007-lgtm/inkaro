import 'dart:async';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:butterfly/api/file_system.dart';
import 'package:butterfly/api/open.dart';
import 'package:butterfly/bloc/document_bloc.dart';
import 'package:butterfly/renderers/renderer.dart';
import 'package:butterfly/services/logger.dart';
import 'package:butterfly/services/note_export.dart';
import 'package:butterfly/services/terms.dart';
import 'package:butterfly/views/main.dart';
import 'package:butterfly/views/note_links.dart';
import 'package:butterfly/widgets/feel.dart';
import 'package:butterfly/widgets/motion.dart';
import 'package:butterfly/widgets/symbol.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:lw_file_system/lw_file_system.dart';
import 'package:material_ui/material_ui.dart';

/// Gives what is selected a name, under which the whole subject finds it.
Future<void> showNameTerm(
  BuildContext context,
  DocumentBloc bloc,
  List<Renderer<PadElement>> renderers,
) async {
  final state = bloc.state;
  if (state is! DocumentLoadSuccess) return;
  final elements = [
    for (final renderer in renderers)
      if (renderer.element.id != null) renderer.element,
  ];
  if (elements.isEmpty) return;
  final old = elements.map(termOf).nonNulls.firstOrNull;
  final typed = elements
      .whereType<TextElement>()
      .map((e) => e.area.paragraph.text.split('\n').first)
      .firstOrNull;
  // The word before a colon or dash is usually what is explained.
  final guess = cleanTerm((typed ?? '').split(RegExp('[:=–]| - ')).first);
  final messenger = ScaffoldMessenger.maybeOf(context);
  final known = termsIn(await state.saveData(), pathOfOpen(bloc)).meanings;
  if (!context.mounted) return;
  final term = await openDialog<String>(
    context: context,
    builder: (_) => _NameTermDialog(
      old: old,
      name: old ?? (guess.length <= 40 ? guess : ''),
      taken: [
        for (final place in known)
          if (place.term != old) place.term,
      ],
    ),
  );
  if (term == null || bloc.state is! DocumentLoadSuccess) return;
  bloc.add(
    ElementsChanged({
      for (final element in elements)
        element.id!: [
          element.copyWith(
            extra: {
              for (final MapEntry(:key, :value) in element.extra.entries)
                if (key != termKey) key: value,
              if (term.isNotEmpty) termKey: term,
            },
          ),
        ],
    }, pageName: state.pageName),
  );
  messenger?.showSnackBar(
    SnackBar(
      content: Text(
        term.isEmpty
            ? 'Kein Begriff mehr'
            : '„$term“ ist jetzt im ganzen Fach verlinkbar',
      ),
    ),
  );
}

class _NameTermDialog extends StatefulWidget {
  final String? old;
  final String name;
  final List<String> taken;
  const _NameTermDialog({
    required this.old,
    required this.name,
    required this.taken,
  });

  @override
  State<_NameTermDialog> createState() => _NameTermDialogState();
}

class _NameTermDialogState extends State<_NameTermDialog> {
  late final _name = TextEditingController(text: widget.name);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  String? get _reason {
    final name = cleanTerm(_name.text);
    if (name.isEmpty) return 'Der Begriff braucht einen Namen.';
    return widget.taken.any((e) => sameTerm(e, name))
        ? '„$name“ ist in diesem Notizbuch schon erklärt.'
        : null;
  }

  void _save() {
    if (_reason == null) Navigator.pop(context, cleanTerm(_name.text));
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.old == null ? 'Als Begriff merken' : 'Begriff ändern'),
    content: SizedBox(
      width: 420,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Das Ausgewählte ist die Erklärung. Alle Notizbücher in diesem '
            'Ordner können darauf verweisen.',
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _name,
            autofocus: true,
            maxLength: 80,
            textInputAction: TextInputAction.done,
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _save(),
            decoration: const InputDecoration(labelText: 'Begriff'),
          ),
        ],
      ),
    ),
    actions: [
      if (widget.old != null)
        TextButton(
          onPressed: () => Navigator.pop(context, ''),
          child: const Text('Nicht mehr merken'),
        ),
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Abbrechen'),
      ),
      SaysWhy(
        reason: _reason,
        child: FilledButton(
          onPressed: _reason == null ? _save : null,
          child: const Text('Merken'),
        ),
      ),
    ],
  );
}

/// What to link to: a notebook, a term in one, or a new whiteboard without a
/// path.
typedef LinkTarget = ({String? path, String? term});

Future<LinkTarget?> showLinkDialog(
  BuildContext context, {
  required List<String> notes,
  required Future<Terms> terms,
  String? own,
}) => openDialog<LinkTarget>(
  context: context,
  builder: (_) => LinkDialog(notes: notes, terms: terms, own: own),
);

class LinkDialog extends StatefulWidget {
  final List<String> notes;
  final Future<Terms> terms;

  /// The open notebook, if it has other pages to lead to.
  final String? own;
  const LinkDialog({
    super.key,
    required this.notes,
    required this.terms,
    this.own,
  });

  @override
  State<LinkDialog> createState() => _LinkDialogState();
}

class _LinkDialogState extends State<LinkDialog> {
  String _wanted = '';

  bool _fits(String value) => value.toLowerCase().contains(_wanted);

  Widget _title(String text) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
    child: Text(
      text,
      style: TextTheme.of(context).labelLarge
          ?.copyWith(color: ColorScheme.of(context).onSurfaceVariant),
    ),
  );

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Verknüpfen mit'),
    contentPadding: const EdgeInsets.fromLTRB(8, 16, 8, 0),
    content: SizedBox(
      width: 480,
      height: 480,
      child: FutureBuilder(
        future: widget.terms,
        builder: (context, snapshot) {
          final terms = [
            for (final place in snapshot.data?.meanings ?? const <TermPlace>[])
              if (_fits(place.term) || _fits(place.note)) place,
          ];
          final notes = [
            for (final note in widget.notes)
              if (_fits(note)) note,
          ];
          var index = 0;
          final rows = [
            if (_wanted.isEmpty)
              ListTile(
                leading: const PhosphorIcon(PhosphorIconsLight.plus),
                title: const Text('Neues Whiteboard'),
                onTap: () => Navigator.pop(context, (path: null, term: null)),
              ),
            if (widget.own case final own? when _wanted.isEmpty)
              ListTile(
                leading: const PhosphorIcon(PhosphorIconsLight.file),
                title: const Text('Seite in diesem Notizbuch'),
                onTap: () => Navigator.pop(context, (path: own, term: null)),
              ),
            if (terms.isNotEmpty) _title('Begriffe in diesem Fach'),
            for (final place in terms)
              ListTile(
                leading: const PhosphorIcon(PhosphorIconsLight.bookOpen),
                title: Text(place.term),
                subtitle: Text('${place.note}, ${place.pageName}'),
                onTap: () => Navigator.pop(context, (
                  path: place.path,
                  term: place.term,
                )),
              ),
            if (notes.isNotEmpty) _title('Notizbücher'),
            for (final note in notes)
              ListTile(
                leading: const PhosphorIcon(PhosphorIconsLight.notebook),
                title: Text(note.split('/').last.replaceFirst('.bfly', '')),
                subtitle: note.contains('/')
                    ? Text(note.substring(0, note.lastIndexOf('/')))
                    : null,
                onTap: () => Navigator.pop(context, (path: note, term: null)),
              ),
          ];
          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: TextField(
                  autofocus: true,
                  onChanged: (value) =>
                      setState(() => _wanted = value.trim().toLowerCase()),
                  decoration: const InputDecoration(
                    hintText: 'Begriff oder Notizbuch',
                    prefixIcon: PhosphorIcon(
                      PhosphorIconsLight.magnifyingGlass,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Expanded(
                child: rows.isEmpty
                    ? Center(
                        child: snapshot.hasData
                            ? Text('Nichts gefunden für „$_wanted“')
                            : const Loading(),
                      )
                    : ListView(
                        children: [
                          for (final row in rows)
                            Appear(index: index++, child: row),
                        ],
                      ),
              ),
            ],
          );
        },
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Abbrechen'),
      ),
    ],
  );
}

/// Shows what [term] means without leaving the page.
Future<void> showTerm(BuildContext context, String path, String term) async {
  final bloc = context.read<DocumentBloc>();
  final state = bloc.state;
  if (state is! DocumentLoadSuccess) return;
  final system = context.read<ButterflyFileSystem>().buildDocumentSystem();
  final own = pathOfOpen(bloc);
  Future<(TermView?, List<TermPlace>)> find() async {
    final files = await noteFiles(system);
    final open = await state.saveData();
    final target = path == own ? own : resolveNoteLink(path, files);
    if (target == null) return (null, const <TermPlace>[]);
    final NoteData? note;
    if (target == own) {
      note = open;
    } else {
      final asset = await system.getAsset(target);
      final file = asset is FileSystemFile<NoteFile> ? asset.data : null;
      note = file == null || file.isEncrypted() ? null : file.load();
    }
    if (note == null) return (null, const <TermPlace>[]);
    // Moved pages and new names of a term in other letters do no harm.
    final place = termsIn(
      note,
      target,
    ).meanings.where((e) => sameTerm(e.term, term)).firstOrNull;
    final page = place == null ? null : note.getPage(place.page);
    if (place == null || page == null) return (null, const <TermPlace>[]);
    final image = await drawPage(
      note,
      page,
      around: (element) => element.extra[termKey] == place.term,
      scaleFor: (bounds) => min(2, 1400 / bounds.longestSide),
    );
    final all = await termsOfSubject(system, files, own, open);
    return (
      TermView(place, image),
      [
        for (final link in all.links)
          if (sameTerm(link.term, term) &&
              (link.path != own || link.page != state.pageName))
            link,
      ],
    );
  }

  final found = find();
  final goal = await openDialog<TermPlace>(
    context: context,
    builder: (_) => TermDialog(term: term, found: found),
  );
  unawaited(
    found.then((e) => e.$1?.image.dispose(), onError: (Object _) => null),
  );
  if (goal == null || !context.mounted) return;
  if (goal.path == own) {
    bloc.add(PageChanged(goal.page));
    return;
  }
  ProjectPage.openAt(goal.path, goal.page);
  await openFile(context, false, AssetLocation.local(goal.path));
}

class const TermView(final TermPlace place, final ui.Image image);

class TermDialog extends StatelessWidget {
  final String term;
  final Future<(TermView?, List<TermPlace>)> found;
  const TermDialog({super.key, required this.term, required this.found});

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: found,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        talker.error('Begriff', snapshot.error, snapshot.stackTrace);
      }
      final waiting = snapshot.connectionState != ConnectionState.done;
      final view = snapshot.data?.$1;
      final links = snapshot.data?.$2 ?? const <TermPlace>[];
      final texts = TextTheme.of(context);
      return AlertDialog(
        title: Text(term),
        content: SizedBox(
          width: 560,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (waiting)
                  const SizedBox(height: 160, child: Center(child: Loading()))
                else if (view == null)
                  const Text(
                    'Die Erklärung gibt es nicht mehr. Vielleicht wurde sie '
                    'gelöscht oder das Notizbuch umbenannt.',
                  )
                else ...[
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 340),
                      child: RawImage(image: view.image, fit: BoxFit.contain),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '${view.place.note}, ${view.place.pageName}',
                    style: texts.bodySmall?.copyWith(
                      color: ColorScheme.of(context).onSurfaceVariant,
                    ),
                  ),
                  if (links.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    Text('Kommt auch vor in', style: texts.labelLarge),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final (index, link) in links.take(12).indexed)
                          Appear(
                            index: index,
                            child: ActionChip(
                              label: Text('${link.note}, ${link.pageName}'),
                              onPressed: () => Navigator.pop(context, link),
                            ),
                          ),
                      ],
                    ),
                  ],
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Schließen'),
          ),
          if (view != null)
            FilledButton(
              onPressed: () => Navigator.pop(context, view.place),
              child: const Text('Zur Stelle'),
            ),
        ],
      );
    },
  );
}
