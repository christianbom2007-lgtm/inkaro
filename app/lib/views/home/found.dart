import 'dart:async';

import 'package:butterfly/services/note_index.dart';
import 'package:butterfly/widgets/found_text.dart';
import 'package:butterfly/widgets/symbol.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:lw_file_system/lw_file_system.dart';
import 'package:material_ui/material_ui.dart';

/// What the search of the start page found: notebooks by their name, and
/// pages by what is written on them.
class FoundNotes extends StatefulWidget {
  final String query;

  /// The notebooks to look into.
  final List<FileSystemFile<NoteFile>> files;
  final NoteIndex index;
  final Future<NoteFile?> Function(FileSystemFile<NoteFile> file) read;

  /// Cards of the notebooks whose name fits.
  final List<Widget> names;
  final void Function(FileSystemFile<NoteFile> file, String page) onOpen;

  const FoundNotes({
    super.key,
    required this.query,
    required this.files,
    required this.index,
    required this.read,
    required this.names,
    required this.onOpen,
  });

  @override
  State<FoundNotes> createState() => _FoundNotesState();
}

class _FoundNotesState extends State<FoundNotes> {
  /// More pages of a notebook only show after a tap.
  static const _few = 3;

  List<FoundNote> _found = const [];
  final _whole = <String>{};
  Timer? _wait;
  int _run = 0;
  bool _done = false;

  @override
  void initState() {
    super.initState();
    widget.index.addListener(_look);
    _update();
    _look();
  }

  @override
  void didUpdateWidget(FoundNotes old) {
    super.didUpdateWidget(old);
    if (!identical(old.files, widget.files)) _update();
    if (old.query != widget.query) {
      _whole.clear();
      _done = false;
      _look();
    }
  }

  @override
  void dispose() {
    _wait?.cancel();
    _run++;
    widget.index.removeListener(_look);
    super.dispose();
  }

  void _update() {
    final files = {for (final file in widget.files) file.path: file};
    unawaited(
      widget.index.update([
        for (final file in widget.files)
          (
            path: file.path,
            version:
                '${file.lastModified?.microsecondsSinceEpoch}-${file.size}',
          ),
      ], (path) => widget.read(files[path]!)),
    );
  }

  void _look() {
    // The next letter usually comes right away. While notebooks are read, what
    // they add is shown in steps.
    if (_wait?.isActive ?? false) return;
    _wait = Timer(const Duration(milliseconds: 150), () async {
      final run = ++_run, query = widget.query;
      final found = await widget.index.find(query, () => run != _run);
      if (!mounted || run != _run || found == null) return;
      setState(() {
        _found = found;
        _done = widget.query == query;
      });
      if (widget.query != query) _look();
    });
  }

  static String _name(String path) =>
      path.split('/').last.replaceFirst(RegExp(r'\.bfly$'), '');

  @override
  Widget build(BuildContext context) {
    final files = {for (final file in widget.files) file.path: file};
    final found = [
      for (final note in _found)
        if (files.containsKey(note.path)) note,
    ];
    final left = widget.index.left;
    final style = TextTheme.of(context);
    final muted = ColorScheme.of(context).onSurfaceVariant;
    if (widget.names.isEmpty && found.isEmpty && _done && left == 0) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            PhosphorIcon(
              PhosphorIconsLight.magnifyingGlass,
              size: 48,
              color: muted,
            ),
            const SizedBox(height: 12),
            const Text('Nichts gefunden.'),
          ],
        ),
      );
    }
    Widget title(String text) => SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(28, 12, 28, 8),
        child: Text(text, style: style.titleMedium),
      ),
    );
    return CustomScrollView(
      slivers: [
        if (left > 0)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(28, 4, 28, 8),
              child: Row(
                children: [
                  const SizedBox.square(
                    dimension: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      left == 1
                          ? 'Ein Notizbuch wird noch gelesen.'
                          : 'Noch $left Notizbücher werden gelesen. '
                                'Das dauert nur beim ersten Mal.',
                      style: style.bodySmall?.copyWith(color: muted),
                    ),
                  ),
                ],
              ),
            ),
          ),
        if (widget.names.isNotEmpty) ...[
          title('Notizbücher'),
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 28),
            sliver: SliverGrid.builder(
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 360,
                mainAxisExtent: 80,
                mainAxisSpacing: 12,
                crossAxisSpacing: 12,
              ),
              itemCount: widget.names.length,
              itemBuilder: (_, index) => widget.names[index],
            ),
          ),
        ],
        if (found.isNotEmpty) ...[
          title('Auf den Seiten'),
          SliverList.builder(
            itemCount: found.length,
            itemBuilder: (_, index) =>
                _note(found[index], files[found[index].path]!),
          ),
        ],
        const SliverToBoxAdapter(child: SizedBox(height: 28)),
      ],
    );
  }

  Widget _note(FoundNote note, FileSystemFile<NoteFile> file) {
    final colors = ColorScheme.of(context), style = TextTheme.of(context);
    final pattern = anyWord(widget.query);
    final all = _whole.contains(note.path) || note.pages.length <= _few + 1;
    final folder = file.path
        .split('/')
        .where((e) => e.isNotEmpty)
        .toList()
        .reversed
        .skip(1)
        .toList()
        .reversed
        .join(' › ');
    return Padding(
      padding: const EdgeInsets.fromLTRB(28, 0, 28, 12),
      child: Material(
        color: colors.surfaceContainer,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: Row(
                children: [
                  PhosphorIcon(
                    PhosphorIconsLight.notebook,
                    size: 20,
                    color: colors.primary,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      folder.isEmpty
                          ? _name(note.path)
                          : '${_name(note.path)} · $folder',
                      style: style.titleSmall,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    note.pages.length == 1
                        ? '1 Seite'
                        : '${note.pages.length} Seiten',
                    style: style.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            for (final (:page, :text)
                in all ? note.pages : note.pages.take(_few))
              ListTile(
                key: ValueKey('${note.path}#${page.id}'),
                contentPadding: const EdgeInsets.symmetric(horizontal: 16),
                title: FoundText(
                  text.text,
                  pattern: pattern,
                  style: style.bodyMedium,
                ),
                subtitle: Text(
                  [
                    page.name.isEmpty ? 'Seite ohne Namen' : page.name,
                    if (text.origin == TextOrigin.pdf) 'im PDF',
                  ].join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: PhosphorIcon(
                  PhosphorIconsLight.arrowUpRight,
                  size: 18,
                  color: colors.onSurfaceVariant,
                ),
                onTap: () => widget.onOpen(file, page.id),
              ),
            if (!all)
              TextButton(
                onPressed: () => setState(() => _whole.add(note.path)),
                child: Text('${note.pages.length - _few} weitere Seiten'),
              ),
          ],
        ),
      ),
    );
  }
}
