import 'package:butterfly/widgets/feel.dart';

import 'dart:io';
import 'dart:typed_data';

import 'package:butterfly/api/open.dart';
import 'package:butterfly/bloc/document_bloc.dart';
import 'package:butterfly/dialogs/compare.dart';
import 'package:butterfly/services/logger.dart';
import 'package:butterfly/services/note_export.dart';
import 'package:butterfly/services/trash.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:flutter/foundation.dart' show compute;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

typedef _Preview = ({NoteData? note, List<String> pages, int size});

String _format(DateTime time) =>
    DateFormat('d.M.y, HH:mm').format(time.toLocal());

/// Shows what [path] looked like before. Returns whether the note changed.
Future<bool> showVersionsDialog(BuildContext context, String path) async =>
    await openDialog<bool>(
      context: context,
      builder: (_) =>
          VersionsDialog(path: path.replaceFirst(RegExp('^/+'), '')),
    ) ??
    false;

/// The same for the open note, which is opened anew afterwards.
Future<void> showVersionsOfOpenNote(BuildContext context) async {
  final bloc = context.read<DocumentBloc>();
  final router = GoRouter.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final location = bloc.editorController.saveCubit.state.location;
  if (location.isRemote || location.absolute) {
    messenger.showSnackBar(
      const SnackBar(
        content: Text(
          'Ältere Fassungen gibt es für Notizen, die in Inkaro liegen.',
        ),
      ),
    );
    return;
  }
  await bloc.save();
  if (!context.mounted) return;
  if (!await showVersionsDialog(context, location.path)) return;
  if (router.canPop()) {
    router.pop();
  } else {
    router.go('/');
  }
  // The page has to be gone first, or it would keep its old content.
  await Future<void>.delayed(const Duration(milliseconds: 400));
  final target = router.routerDelegate.navigatorKey.currentContext;
  if (target != null && target.mounted) {
    await openFile(target, false, location);
  }
}

class VersionsDialog extends StatefulWidget {
  final String path;
  const VersionsDialog({super.key, required this.path});

  @override
  State<VersionsDialog> createState() => _VersionsDialogState();
}

class _VersionsDialogState extends State<VersionsDialog> {
  late final Future<List<VersionEntry>> _versions = _load();
  final _previews = <String, Future<_Preview>>{};
  VersionEntry? _selected;
  bool _busy = false;
  String? _message;

  Future<List<VersionEntry>> _load() async {
    final versions = await (await openNoteStore()).versions(widget.path);
    _selected = versions.firstOrNull;
    return versions;
  }

  Future<_Preview> _preview(VersionEntry version) => _previews.putIfAbsent(
    version.file.path,
    () async => compute(_read, await version.file.readAsBytes()),
  );

  static _Preview _read(Uint8List bytes) {
    final note = NoteFile(bytes).load();
    return (
      note: note,
      pages: note?.getPages(true) ?? const [],
      size: bytes.length,
    );
  }

  Future<void> _run(Future<bool> Function() action, String failure) async {
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      if (await action()) {
        if (mounted) Navigator.of(context).pop(true);
        return;
      }
      _message = failure;
    } catch (error, stackTrace) {
      talker.error(failure, error, stackTrace);
      _message = failure;
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<bool> _restore(VersionEntry version) async =>
      (await openNoteStore()).restoreVersion(widget.path, version);

  Future<void> _compare(List<VersionEntry> versions) async {
    final now = (await openNoteStore()).absolute(widget.path);
    if (!mounted) return;
    await showCompareDialog(
      context,
      versions: [
        NoteVersion(label: 'Jetzt', read: () => File(now).readAsBytes()),
        for (final version in versions)
          NoteVersion(
            label: _format(version.time),
            read: () => version.file.readAsBytes(),
          ),
      ],
      before: versions.indexOf(_selected!) + 1,
    );
  }

  Future<void> _copy(VersionEntry version) async {
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final store = await openNoteStore();
      final stamp = DateFormat('d.M.y HH-mm').format(version.time.toLocal());
      final base = widget.path.replaceFirst(RegExp(r'\.bfly$'), '');
      final path = await store.freeName('$base (Stand $stamp).bfly');
      final done = await store.replace(
        path,
        await version.file.readAsBytes(),
        null,
      );
      _message = done
          ? '„${path.split('/').last.replaceFirst('.bfly', '')}“ liegt jetzt '
                'neben der Notiz.'
          : 'Die Kopie ging nicht.';
    } catch (error, stackTrace) {
      talker.error('Kopie der Fassung ging nicht', error, stackTrace);
      _message = 'Die Kopie ging nicht.';
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width > 640;
    return AlertDialog(
      title: const Text('Ältere Fassungen'),
      content: SizedBox(
        width: 640,
        height: 420,
        child: FutureBuilder(
          future: _versions,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return const Center(
                child: Text('Die Fassungen lassen sich nicht lesen.'),
              );
            }
            final versions = snapshot.data;
            if (versions == null) {
              return const Loading();
            }
            if (versions.isEmpty) {
              return const Center(
                child: Text(
                  'Noch keine älteren Fassungen.\n'
                  'Beim Arbeiten hebt Inkaro alle zehn Minuten den vorigen '
                  'Stand auf.',
                  textAlign: TextAlign.center,
                ),
              );
            }
            final current = _selected ?? versions.first;
            final list = ListView(
              children: [
                for (final version in versions)
                  ListTile(
                    selected: version == current,
                    title: Text(_format(version.time)),
                    onTap: () => setState(() => _selected = version),
                  ),
              ],
            );
            final preview = _VersionPreview(
              key: ValueKey(current.file.path),
              preview: _preview(current),
            );
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: Flex(
                    direction: wide ? Axis.horizontal : Axis.vertical,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(flex: 2, child: list),
                      const SizedBox.square(dimension: 16),
                      Expanded(flex: 3, child: preview),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  _message ??
                      'Zurückholen ersetzt die Notiz. Der jetzige Stand bleibt '
                          'als Fassung erhalten.',
                  style: TextTheme.of(context).bodySmall,
                ),
              ],
            );
          },
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Schließen'),
        ),
        FutureBuilder(
          future: _versions,
          builder: (context, snapshot) => Wrap(
            spacing: 8,
            children: [
              TextButton(
                onPressed: _busy || _selected == null
                    ? null
                    : () => _compare(snapshot.data!),
                child: const Text('Vergleichen'),
              ),
              TextButton(
                onPressed: _busy || _selected == null
                    ? null
                    : () => _copy(_selected!),
                child: const Text('Als Kopie ablegen'),
              ),
              FilledButton(
                onPressed: _busy || _selected == null
                    ? null
                    : () => _run(
                        () => _restore(_selected!),
                        'Zurückholen ging nicht. Die Notiz ist unverändert.',
                      ),
                child: const Text('Zurückholen'),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _VersionPreview extends StatelessWidget {
  final Future<_Preview> preview;
  const _VersionPreview({super.key, required this.preview});

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: preview,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return const Center(child: Text('Diese Fassung ist nicht lesbar.'));
      }
      final data = snapshot.data;
      if (data == null) return const Loading();
      final megabytes = data.size / (1024 * 1024);
      return Column(
        children: [
          Expanded(
            child: data.note == null
                ? const Center(
                    child: Text('Verschlüsselt, daher ohne Vorschau'),
                  )
                : ListView.separated(
                    itemCount: data.pages.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 12),
                    itemBuilder: (context, index) => _PagePicture(
                      key: ValueKey(data.pages[index]),
                      note: data.note!,
                      page: data.pages[index],
                    ),
                  ),
          ),
          const SizedBox(height: 8),
          Text(
            '${data.pages.length} ${data.pages.length == 1 ? 'Seite' : 'Seiten'}, '
            '${megabytes < .1 ? '${(data.size / 1024).ceil()} KB' : '${megabytes.toStringAsFixed(1).replaceAll('.', ',')} MB'}',
            style: TextTheme.of(context).bodySmall,
          ),
        ],
      );
    },
  );
}

class _PagePicture extends StatefulWidget {
  final NoteData note;
  final String page;
  const _PagePicture({super.key, required this.note, required this.page});

  @override
  State<_PagePicture> createState() => _PagePictureState();
}

class _PagePictureState extends State<_PagePicture> {
  late final _picture = renderPage(widget.note, widget.page, quality: .6);

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _picture,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const SizedBox(
          height: 260,
          child: Center(child: CircularProgressIndicator()),
        );
      }
      final picture = snapshot.data;
      return ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: picture == null
            ? const SizedBox(
                height: 120,
                child: Center(child: Text('Leere Seite')),
              )
            : Image.memory(picture.jpeg, fit: BoxFit.contain),
      );
    },
  );
}
