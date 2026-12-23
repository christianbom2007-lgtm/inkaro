import 'dart:async';
import 'dart:typed_data';

import 'package:butterfly/api/file_system.dart';
import 'package:butterfly/bloc/document_bloc.dart';
import 'package:butterfly/dialogs/new_notebook.dart';
import 'package:butterfly/models/paper.dart';
import 'package:butterfly/services/logger.dart';
import 'package:butterfly/services/note_cover.dart';
import 'package:butterfly/services/page_templates.dart';
import 'package:butterfly/services/page_strip.dart';
import 'package:butterfly/src/generated/i18n/app_localizations.dart';
import 'package:butterfly/views/note_links.dart';
import 'package:butterfly/widgets/feel.dart';
import 'package:butterfly/widgets/motion.dart';
import 'package:butterfly/widgets/symbol.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

/// Own pages to start with, and the way to keep the open one as such.
Future<void> showPageTemplates(BuildContext context) async {
  final bloc = context.read<DocumentBloc>();
  final system = context.read<ButterflyFileSystem>().buildDocumentSystem();
  final loc = AppLocalizations.of(context);
  final open = bloc.state;
  if (open is! DocumentLoadSuccess) return;
  final path = bloc.editorController.saveCubit.state.location.path;
  if (path.split('/').last == '$templateNote.bfly') {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Jede Seite in diesem Notizbuch ist eine Vorlage.'),
      ),
    );
    return;
  }
  final choice = await openDialog<Object>(
    context: context,
    builder: (_) => PageTemplatesDialog(
      read: () => readTemplates(system),
      onSave: (name, date, course) async {
        final state = bloc.state;
        if (state is! DocumentLoadSuccess) return;
        final page = withFields(
          packPage(state.data, state.page),
          isDarkPaper(state.page.backgrounds)
              ? Paper.standardDark
              : Paper.standard,
          date: date,
          course: course,
        );
        await saveTemplate(system, page, name);
      },
    ),
  );
  final state = bloc.state;
  if (choice == null || state is! DocumentLoadSuccess) return;
  if (choice is String) {
    if (context.mounted) await openNoteLink(context, choice);
    return;
  }
  final (note, id) = choice as (NoteData, String);
  final page = note.getPage(id);
  if (page == null) return;
  final pages = state.data.getPages(true);
  final index = pages.indexOf(state.pageName) + 1;
  bloc.add(
    PagesAdded([
      PageAddedDetails(
        index: index,
        name: nextPageName(loc, state.data),
        page: fillTemplate(
          packPage(note, page),
          templateFields(
            course: state.metadata.name,
            now: DateTime.now(),
            number: index + 1,
          ),
        ),
      ),
    ]),
  );
}

typedef SaveTemplate = Future<void> Function(
  String name,
  bool date,
  bool course,
);

/// Returns a page with its notebook, or the path of all templates to change
/// them.
class PageTemplatesDialog extends StatefulWidget {
  final Future<({NoteData note, String path})?> Function() read;
  final SaveTemplate onSave;
  const PageTemplatesDialog({
    super.key,
    required this.read,
    required this.onSave,
  });

  @override
  State<PageTemplatesDialog> createState() => _PageTemplatesDialogState();
}

class _PageTemplatesDialogState extends State<PageTemplatesDialog> {
  late var _templates = widget.read();
  final _pictures = <String, Future<Uint8List?>>{};

  Future<void> _save() async {
    final saved = await openDialog<bool>(
      context: context,
      builder: (_) => _SaveTemplateDialog(onSave: widget.onSave),
    );
    if (saved != true || !mounted) return;
    setState(() {
      _pictures.clear();
      _templates = widget.read();
    });
  }

  Widget _tile(int index, NoteData note, (String, String) page) => Appear(
    index: index,
    child: Press(
      depth: .04,
      child: PreviewTile(
        label: page.$1,
        landscape: false,
        selected: false,
        onTap: () => Navigator.pop(context, (note, page.$2)),
        child: FutureBuilder(
          future: _pictures.putIfAbsent(
            page.$2,
            () => drawCover(note, page.$2, width: 300),
          ),
          builder: (_, snapshot) => switch (snapshot.data) {
            final picture? => Image.memory(
              picture,
              fit: BoxFit.contain,
              gaplessPlayback: true,
            ),
            null when snapshot.connectionState == ConnectionState.done =>
              const Center(child: PhosphorIcon(PhosphorIconsLight.file)),
            null => const Skeleton(radius: 6),
          },
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _templates,
    builder: (context, snapshot) {
      final data = snapshot.data;
      final pages = data?.note.getPagesWithNames() ?? const [];
      return AlertDialog(
        title: const Text('Seitenvorlagen'),
        content: SizedBox(
          width: 640,
          height: 460,
          child: switch (snapshot) {
            _ when snapshot.connectionState != ConnectionState.done =>
              const Loading(),
            AsyncSnapshot(hasError: true) => const Center(
              child: Text('Die Vorlagen ließen sich nicht lesen.'),
            ),
            _ when pages.isEmpty => Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 380),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    PhosphorIcon(
                      PhosphorIconsLight.copy,
                      size: 48,
                      color: ColorScheme.of(context).primary,
                    ),
                    const SizedBox(height: 16),
                    const Text(
                      'Speichere eine Seite, die du immer wieder brauchst: '
                      'ein Deckblatt für Übungen, ein Protokoll, einen '
                      'Wochenplan.',
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),
            ),
            _ => GridView.extent(
              maxCrossAxisExtent: 160,
              childAspectRatio: .66,
              crossAxisSpacing: 14,
              mainAxisSpacing: 14,
              padding: const EdgeInsets.only(bottom: 8),
              children: [
                for (final (index, page) in pages.indexed)
                  _tile(index, data!.note, page),
              ],
            ),
          },
        ),
        actions: [
          if (data != null)
            TextButton(
              onPressed: () => Navigator.pop(context, data.path),
              child: const Text('Vorlagen bearbeiten'),
            ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Schließen'),
          ),
          FilledButton.icon(
            onPressed: _save,
            icon: const PhosphorIcon(PhosphorIconsLight.plus),
            label: const Text('Diese Seite speichern'),
          ),
        ],
      );
    },
  );
}

class _SaveTemplateDialog extends StatefulWidget {
  final SaveTemplate onSave;
  const _SaveTemplateDialog({required this.onSave});

  @override
  State<_SaveTemplateDialog> createState() => _SaveTemplateDialogState();
}

class _SaveTemplateDialogState extends State<_SaveTemplateDialog> {
  final _name = TextEditingController();
  bool _date = false, _course = false, _failed = false, _busy = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    if (name.isEmpty || _busy) return;
    setState(() => _busy = true);
    try {
      await widget.onSave(name, _date, _course);
      if (mounted) Navigator.pop(context, true);
    } catch (error, stackTrace) {
      talker.error('Seitenvorlage', error, stackTrace);
      if (mounted) {
        setState(() {
          _failed = true;
          _busy = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final empty = _name.text.trim().isEmpty;
    return AlertDialog(
      title: const Text('Als Vorlage speichern'),
      scrollable: true,
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _name,
              autofocus: true,
              maxLength: 60,
              onChanged: (_) => setState(() => _failed = false),
              onSubmitted: (_) => _save(),
              decoration: InputDecoration(
                labelText: 'Name der Vorlage',
                errorText: _failed
                    ? 'Die Vorlage ließ sich nicht speichern.'
                    : null,
              ),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Datum oben rechts'),
              value: _date,
              onChanged: (value) => setState(() => _date = value),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Fach oben links'),
              subtitle: const Text('Der Name des Notizbuchs'),
              value: _course,
              onChanged: (value) => setState(() => _course = value),
            ),
            const SizedBox(height: 8),
            Text(
              'Getippter Text darf {datum}, {tag}, {wochentag}, {fach} und '
              '{seite} enthalten. Beim Einfügen steht dort das Richtige.',
              style: TextTheme.of(context).bodySmall
                  ?.copyWith(color: ColorScheme.of(context).onSurfaceVariant),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Abbrechen'),
        ),
        SaysWhy(
          reason: empty ? 'Gib der Vorlage einen Namen' : null,
          child: FilledButton(
            onPressed: empty || _busy ? null : _save,
            child: Text(_busy ? 'Wird gespeichert' : 'Vorlage speichern'),
          ),
        ),
      ],
    );
  }
}
