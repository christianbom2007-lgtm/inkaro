import 'dart:async';
import 'dart:math';

import 'package:butterfly/bloc/document_bloc.dart';
import 'package:butterfly/cubits/transform.dart';
import 'package:butterfly/services/chapters.dart';
import 'package:butterfly/services/claude_chapters.dart';
import 'package:butterfly/services/logger.dart';
import 'package:butterfly/src/generated/i18n/app_localizations.dart';
import 'package:butterfly/widgets/editable_list_tile.dart';
import 'package:butterfly/widgets/feel.dart';
import 'package:butterfly/widgets/symbol.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

/// The table of contents of a notebook.
class ChaptersView extends StatefulWidget {
  final VoidCallback? onNavigate;
  const ChaptersView({super.key, this.onNavigate});

  @override
  State<ChaptersView> createState() => _ChaptersViewState();
}

class _ChaptersViewState extends State<ChaptersView> {
  /// Null until the pages were looked through.
  List<Chapter>? _chapters;
  int _asked = 0;

  StreamSubscription<ClaudeChaptersState>? _proposals;

  DocumentBloc get _bloc => context.read<DocumentBloc>();
  ClaudeChapters? get _claude => context.read<ClaudeChapters?>();
  String get _path =>
      _bloc.editorController.saveCubit.state.location.pathWithoutLeadingSlash;

  @override
  void initState() {
    super.initState();
    _proposals = _claude?.stream.listen((_) => unawaited(_load()));
    unawaited(_claude?.look());
    unawaited(_load());
  }

  @override
  void dispose() {
    unawaited(_proposals?.cancel());
    super.dispose();
  }

  Future<void> _load() async {
    final state = _bloc.state;
    if (state is! DocumentLoadSuccess) return;
    final asked = ++_asked;
    List<Chapter> chapters;
    try {
      chapters = await loadChapters(state, _claude?.of(_path) ?? const []);
    } catch (error, stackTrace) {
      talker.warning('Kapitel lesen', error, stackTrace);
      chapters = _chapters ?? const [];
    }
    // A newer question is already on its way.
    if (!mounted || asked != _asked) return;
    setState(() => _chapters = chapters);
  }

  DocumentPage? _pageOf(String id) => switch (_bloc.state) {
    final DocumentLoadSuccess state =>
      id == state.pageName ? state.page : state.data.getPage(id),
    _ => null,
  };

  Future<void> _create() async {
    final state = _bloc.state;
    if (state is! DocumentLoadSuccess) return;
    // Where the view is now, not where it is after typing.
    final y = topOfView(_bloc, state.page);
    final result = await openDialog<(String, bool)>(
      context: context,
      builder: (_) => const _NewChapterDialog(),
    );
    if (result == null || !mounted) return;
    final page = _pageOf(state.pageName);
    if (page == null) return;
    _bloc.add(
      WaypointCreated(
        Waypoint(freeName(page, result.$1), Point(0, y), null, result.$2),
        pageName: state.pageName,
      ),
    );
  }

  /// A proposal becomes part of the notebook with its first change.
  void _change(Chapter chapter, Waypoint waypoint) => _bloc.add(
    chapter.proposed
        ? WaypointCreated(waypoint, pageName: chapter.page)
        : WaypointChanged(
            chapter.waypoint.name,
            waypoint,
            pageName: chapter.page,
          ),
  );

  void _remove(Chapter chapter) {
    if (chapter.proposed) {
      unawaited(_claude?.hide(_path, chapter.name));
    } else {
      _bloc.add(WaypointRemoved(chapter.waypoint.name, pageName: chapter.page));
    }
  }

  void _rename(Chapter chapter, String value) {
    final name = value.trim();
    final page = _pageOf(chapter.page);
    if (name.isEmpty || page == null) return setState(() {});
    _hideOld(chapter);
    _change(
      chapter,
      chapter.waypoint.copyWith(
        name: freeName(page, name, except: chapter.waypoint.name),
      ),
    );
  }

  /// What was taken over must not be proposed again next to it.
  void _hideOld(Chapter chapter) {
    if (chapter.proposed) unawaited(_claude?.hide(_path, chapter.name));
  }

  /// The chapter goes to where the view is, also on another page.
  void _moveHere(Chapter chapter) {
    final state = _bloc.state;
    if (state is! DocumentLoadSuccess) return;
    final place = Point(
      chapter.waypoint.position.x,
      topOfView(_bloc, state.page),
    );
    _hideOld(chapter);
    if (chapter.page == state.pageName) {
      return _change(chapter, chapter.waypoint.copyWith(position: place));
    }
    _bloc.add(
      WaypointCreated(
        chapter.waypoint.copyWith(
          name: freeName(state.page, chapter.name),
          position: place,
        ),
        pageName: state.pageName,
      ),
    );
    if (!chapter.proposed) _remove(chapter);
  }

  Future<void> _paste() async {
    final bloc = _bloc;
    final known = _chapters;
    if (known == null) return;
    await openDialog<void>(
      context: context,
      builder: (_) => ChapterListDialog(bloc: bloc, known: known),
    );
  }

  Future<void> _copy() async {
    final messenger = ScaffoldMessenger.of(context);
    await Clipboard.setData(ClipboardData(text: writeChapters(_chapters!)));
    messenger.showSnackBar(
      const SnackBar(content: Text('Die Kapitel sind kopiert.')),
    );
  }

  Widget _tile(BuildContext context, Chapter chapter, bool selected) {
    final colors = ColorScheme.of(context);
    return EditableListTile(
      // The name is part of it, the field would keep the old one.
      key: ValueKey((chapter.page, chapter.name)),
      initialValue: chapter.name,
      showEditIcon: false,
      maxLines: 2,
      selected: selected,
      contentPadding: EdgeInsets.only(left: chapter.sub ? 32 : 12, right: 4),
      textStyle: chapter.sub
          ? const TextStyle(height: 1.25)
          : const TextStyle(fontWeight: FontWeight.w600, height: 1.25),
      leading: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 4,
        children: [
          SizedBox(
            width: 24,
            child: Text(
              '${chapter.number}',
              textAlign: TextAlign.end,
              style: TextTheme.of(context).labelLarge?.copyWith(
                color: selected ? colors.primary : colors.onSurfaceVariant,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
          SizedBox(
            width: 14,
            child: chapter.proposed
                ? Tooltip(
                    message: 'Von Claude vorgeschlagen',
                    child: PhosphorIcon(
                      PhosphorIconsLight.sparkle,
                      size: 14,
                      color: colors.primary,
                    ),
                  )
                : null,
          ),
        ],
      ),
      onTap: () {
        jumpToChapter(_bloc, chapter);
        widget.onNavigate?.call();
      },
      onSaved: (value) => _rename(chapter, value),
      actions: [
        if (chapter.proposed)
          MenuItemButton(
            leadingIcon: const PhosphorIcon(PhosphorIconsLight.check),
            onPressed: () => _change(chapter, chapter.waypoint),
            child: const Text('Ins Notizbuch übernehmen'),
          ),
        MenuItemButton(
          leadingIcon: PhosphorIcon(
            chapter.sub
                ? PhosphorIconsLight.textOutdent
                : PhosphorIconsLight.textIndent,
          ),
          onPressed: () =>
              _change(chapter, chapter.waypoint.copyWith(sub: !chapter.sub)),
          child: Text(
            chapter.sub ? 'Zum Kapitel machen' : 'Zum Unterkapitel machen',
          ),
        ),
        MenuItemButton(
          leadingIcon: const PhosphorIcon(PhosphorIconsLight.mapPin),
          onPressed: () => _moveHere(chapter),
          child: const Text('An diese Stelle verschieben'),
        ),
        MenuItemButton(
          leadingIcon: const PhosphorIcon(PhosphorIconsLight.trash),
          onPressed: () => _remove(chapter),
          child: Text(AppLocalizations.of(context).delete),
        ),
      ],
    );
  }

  Widget _list(BuildContext context, List<Chapter> chapters) =>
      BlocSelector<TransformCubit, CameraTransform, int>(
        selector: (camera) {
          final state = _bloc.state;
          if (state is! DocumentLoadSuccess) return -1;
          final number = state.data.getPages(true).indexOf(state.pageName) + 1;
          // A little below, so that a chapter counts right after the jump.
          final y = topOfView(_bloc, state.page) + 8 / camera.size;
          return chapterAt(chapters, number, y);
        },
        builder: (context, current) => ListView.builder(
          padding: const EdgeInsets.only(bottom: 88),
          itemCount: chapters.length,
          itemBuilder: (context, index) =>
              _tile(context, chapters[index], index == current),
        ),
      );

  Widget _empty(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 24, 24, 96),
      child: Column(
        spacing: 12,
        children: [
          const PhosphorIcon(PhosphorIconsLight.bookmarkSimple, size: 32),
          Text(
            'Noch keine Kapitel',
            style: TextTheme.of(context).titleMedium,
            textAlign: TextAlign.center,
          ),
          const Text(
            'Blättere zu einer Stelle und setze dort ein Kapitel. Ein Tipp in '
            'dieser Liste springt später wieder hin.',
            textAlign: TextAlign.center,
          ),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final chapters = _chapters;
    return BlocListener<DocumentBloc, DocumentState>(
      listenWhen: (previous, current) =>
          !identical(previous.data, current.data) ||
          previous.pageName != current.pageName ||
          previous.page?.waypoints != current.page?.waypoints,
      listener: (_, _) => unawaited(_load()),
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Wrap(
                alignment: WrapAlignment.end,
                children: [
                  const _ClaudeButton(),
                  if (chapters?.isNotEmpty ?? false)
                    TextButton.icon(
                      icon: const PhosphorIcon(PhosphorIconsLight.copy),
                      label: const Text('Kopieren'),
                      onPressed: _copy,
                    ),
                  TextButton.icon(
                    icon: const PhosphorIcon(PhosphorIconsLight.clipboardText),
                    label: const Text('Liste einfügen'),
                    onPressed: chapters == null ? null : _paste,
                  ),
                ],
              ),
            ),
            Expanded(
              child: Stack(
                children: [
                  Positioned.fill(
                    child: chapters == null
                        ? const Center(child: CircularProgressIndicator())
                        : chapters.isEmpty
                        ? _empty(context)
                        : _list(context, chapters),
                  ),
                  Align(
                    alignment: Alignment.bottomCenter,
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: FloatingActionButton.extended(
                        icon: const PhosphorIcon(PhosphorIconsLight.plus),
                        label: const Text('Kapitel hier setzen'),
                        onPressed: _create,
                      ),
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
}

/// Turns the proposals on, which makes the document that Claude writes into.
class _ClaudeButton extends StatelessWidget {
  const _ClaudeButton();

  @override
  Widget build(BuildContext context) {
    final claude = context.read<ClaudeChapters?>();
    if (claude == null) return const SizedBox.shrink();
    return BlocBuilder<ClaudeChapters, ClaudeChaptersState>(
      bloc: claude,
      builder: (context, state) => state.found || !claude.possible
          ? const SizedBox.shrink()
          : TextButton.icon(
              icon: const PhosphorIcon(PhosphorIconsLight.sparkle),
              label: const Text('Kapitel von Claude'),
              onPressed: () async {
                final messenger = ScaffoldMessenger.of(context);
                final done = await claude.create();
                messenger.showSnackBar(
                  SnackBar(
                    content: Text(
                      done
                          ? 'In deinem Google Drive liegt jetzt das Dokument '
                                '„${ClaudeChapters.title}“. Was Claude dort '
                                'einträgt, erscheint hier von selbst.'
                          : 'Google Drive ist gerade nicht erreichbar.',
                    ),
                  ),
                );
              },
            ),
    );
  }
}

class _NewChapterDialog extends StatefulWidget {
  const _NewChapterDialog();

  @override
  State<_NewChapterDialog> createState() => _NewChapterDialogState();
}

class _NewChapterDialogState extends State<_NewChapterDialog> {
  final _name = TextEditingController();
  var _sub = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _done() {
    final name = _name.text.trim();
    if (name.isNotEmpty) Navigator.of(context).pop((name, _sub));
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Kapitel hier setzen'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      spacing: 16,
      children: [
        TextField(
          controller: _name,
          autofocus: true,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(
            labelText: 'Name',
            border: OutlineInputBorder(),
          ),
          onSubmitted: (_) => _done(),
        ),
        SegmentedButton(
          segments: const [
            ButtonSegment(value: false, label: Text('Kapitel')),
            ButtonSegment(value: true, label: Text('Unterkapitel')),
          ],
          selected: {_sub},
          onSelectionChanged: (value) => setState(() => _sub = value.single),
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
      ),
      ListenableBuilder(
        listenable: _name,
        builder: (context, _) => FilledButton(
          onPressed: _name.text.trim().isEmpty ? null : _done,
          child: const Text('Setzen'),
        ),
      ),
    ],
  );
}

/// Takes a whole list of chapters, and shows what will come of it before
/// anything in the notebook changes.
class ChapterListDialog extends StatefulWidget {
  final DocumentBloc bloc;
  final List<Chapter> known;
  const ChapterListDialog({super.key, required this.bloc, required this.known});

  @override
  State<ChapterListDialog> createState() => _ChapterListDialogState();
}

class _ChapterListDialogState extends State<ChapterListDialog> {
  final _text = TextEditingController();
  int? _done;

  @override
  void initState() {
    super.initState();
    unawaited(_fromClipboard());
  }

  /// Only if it holds such a list. Anything else is none of our business.
  Future<void> _fromClipboard() async {
    try {
      final text = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
      if (!mounted || text == null || _text.text.isNotEmpty) return;
      if (parseChapters(text).isNotEmpty) _text.text = text;
    } catch (error, stackTrace) {
      talker.warning('Zwischenablage', error, stackTrace);
    }
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _add(List<ChapterLine> lines) async {
    setState(() => _done = 0);
    await addChapters(
      widget.bloc,
      lines,
      onProgress: (done) {
        if (mounted) setState(() => _done = done);
      },
    );
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: _done == null,
    child: ListenableBuilder(
      listenable: _text,
      builder: (context, _) {
        final pages = widget.bloc.state.data?.getPagesWithNames() ?? const [];
        final all = parseChapters(_text.text);
        final lines = newChapters(all, widget.known, pages);
        final skipped = all.length - lines.length;
        final done = _done;
        return AlertDialog(
          title: const Text('Kapitel aus einer Liste'),
          content: SizedBox(
            width: 440,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 12,
                children: [
                  const Text(
                    'Eine Zeile je Kapitel. Ein Strich davor macht es zum '
                    'Unterkapitel, die Prozente sagen, wie weit unten auf der '
                    'Seite es beginnt.',
                  ),
                  TextField(
                    controller: _text,
                    enabled: done == null,
                    minLines: 6,
                    maxLines: 12,
                    decoration: const InputDecoration(
                      hintText:
                          'Seite 2: Induktion\n- Seite 2, 25 %: Beispiel 1',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  if (done != null)
                    LinearProgressIndicator(value: done / max(1, lines.length))
                  else if (_text.text.trim().isNotEmpty)
                    Text(
                      [
                        if (lines.length == 1)
                          '1 Kapitel kommt dazu.'
                        else
                          '${lines.length} Kapitel kommen dazu.',
                        if (skipped > 0)
                          '$skipped ausgelassen, weil es sie schon gibt oder '
                              'die Seite fehlt.',
                      ].join(' '),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: done == null
                  ? () => Navigator.of(context).pop()
                  : null,
              child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
            ),
            FilledButton(
              onPressed: done == null && lines.isNotEmpty
                  ? () => _add(lines)
                  : null,
              child: const Text('Anlegen'),
            ),
          ],
        );
      },
    ),
  );
}
