import 'dart:async';
import 'dart:math';

import 'package:butterfly/bloc/document_bloc.dart';
import 'package:butterfly/dialogs/code.dart';
import 'package:butterfly/services/logger.dart';
import 'package:butterfly/services/pdf_search.dart';
import 'package:butterfly/visualizer/element.dart';
import 'package:butterfly/visualizer/tool.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:butterfly/src/generated/i18n/app_localizations.dart';
import 'package:keybinder/keybinder.dart';
import 'package:butterfly/widgets/symbol.dart';

class SearchIntent extends Intent {
  const SearchIntent();
}

const searchShortcut = ShortcutDefinition(
  id: 'search',
  intent: SearchIntent(),
  defaultActivator: SingleActivator(LogicalKeyboardKey.keyF, control: true),
);

typedef _Sheets = List<(String, PdfElement)>;

/// Searches what was typed, and lists the sheets of PDFs to look at next.
(List<SearchResult>, _Sheets) _searchNote(
  (NoteData, String, String, DocumentPage) e,
) {
  final (note, query, currentName, current) = e;
  return (
    note.search(searchPattern(query), currentName, current).take(20).toList(),
    [
      for (final id in note.getPages(true))
        for (final element
            in (id == currentName ? current : note.getPage(id))?.content ??
                const <PadElement>[])
          if (element is PdfElement) (id, element),
    ],
  );
}

/// One query with everything that was found so far.
class _Search extends ChangeNotifier {
  static const most = 30;

  final String query;
  final DocumentLoaded state;
  final results = <SearchResult>[];
  var done = false, failed = false, _over = false;

  _Search(this.query, this.state);

  Future<void> run(PdfSearch pdfs) async {
    // The next letter usually comes right away.
    await Future<void>.delayed(const Duration(milliseconds: 150));
    if (_over) return;
    try {
      final (typed, sheets) = await compute(_searchNote, (
        state.data.setInfo(state.info),
        query,
        state.pageName,
        state.page,
      ));
      if (_over) return;
      results.addAll(typed);
      if (results.isNotEmpty) notifyListeners();
      await for (final hit in pdfs.find(state, sheets, query)) {
        if (_over) return;
        results.add(hit);
        notifyListeners();
        if (results.length >= most) break;
      }
    } catch (error, stackTrace) {
      talker.warning('Suche', error, stackTrace);
      failed = results.isEmpty;
    }
    if (_over) return;
    done = true;
    notifyListeners();
  }

  @override
  void dispose() {
    _over = true;
    super.dispose();
  }
}

class SearchButton extends StatefulWidget {
  final SearchController controller;
  final Widget Function(BuildContext context, Widget searchButton)?
  anchorBuilder;
  final OutlinedBorder? viewShape;
  final bool? isFullScreen;

  const SearchButton({
    super.key,
    required this.controller,
    this.anchorBuilder,
    this.viewShape,
    this.isFullScreen,
  });

  @override
  State<SearchButton> createState() => _SearchButtonState();
}

class _SearchButtonState extends State<SearchButton> {
  final _pdfs = PdfSearch();
  _Search? _search;

  void _forget() {
    // The list still listens until it is built again.
    final old = _search;
    _search = null;
    if (old == null) return;
    old._over = true;
    WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
  }

  @override
  void dispose() {
    _forget();
    super.dispose();
  }

  _Search _getSearch(DocumentLoaded state, String query) {
    final search = _search;
    if (search != null &&
        search.query == query &&
        identical(search.state, state)) {
      return search;
    }
    _forget();
    final next = _search = _Search(query, state);
    unawaited(next.run(_pdfs));
    return next;
  }

  void _openResult(SearchResult result) {
    final bloc = context.read<DocumentBloc>();
    final state = bloc.state;
    if (!widget.controller.isOpen || state is! DocumentLoaded) return;
    widget.controller.closeView(null);

    if (result is ToolResult) {
      if (result.index < 0 || result.index >= state.info.tools.length) return;
      final controller = bloc.editorController;
      controller.toolCubit.resetSelection();
      controller.toolCubit.changeTool(
        controller,
        bloc,
        index: result.index,
        context: context,
      );
      return;
    }
    final page = result.getPage();
    if (page == null) return;
    var position = result.getPosition();
    if (position != null && result is ElementResult) {
      // Not into the corner, where the bars are.
      final transform = bloc.transformCubit;
      final camera = transform.state;
      final view = MediaQuery.sizeOf(context) / camera.size;
      final left = camera.position.dx;
      final stays =
          (transform.strip?.active ?? false) &&
          position.x >= left &&
          position.x < left + view.width * .9;
      position = Point(
        stays ? left : position.x - view.width * .25,
        position.y - view.height * .35,
      );
    }
    bloc.add(
      PageChanged(
        page,
        position: position,
        zoom: result is WaypointResult ? result.waypoint.scale : null,
      ),
    );
  }

  Future<void> _submit(DocumentBloc bloc) async {
    final query = widget.controller.text.trim();
    final state = bloc.state;
    if (query.isEmpty || state is! DocumentLoaded) return;
    final search = _getSearch(state, query);
    if (search.results.isEmpty && !search.done) {
      final found = Completer<void>();
      void look() {
        if (!found.isCompleted) found.complete();
      }

      search.addListener(look);
      await found.future;
      search.removeListener(look);
    }
    if (!mounted ||
        !widget.controller.isOpen ||
        _search != search ||
        search.results.isEmpty) {
      return;
    }
    _openResult(search.results.first);
  }

  PhosphorIconData _getIcon(SearchResult item) => switch (item) {
    ElementResult e when codeIn(e.element) != null => PhosphorIconsLight.code,
    ElementResult e => e.element.icon(),
    WaypointResult _ => PhosphorIconsLight.mapPin,
    AreaResult _ => PhosphorIconsLight.selection,
    PageResult _ => PhosphorIconsLight.book,
    ToolResult e => e.tool.icon(),
  };

  String _getLocalizedName(SearchResult item, BuildContext context) =>
      switch (item) {
        ElementResult e when codeIn(e.element) != null => 'Programm',
        ElementResult e => e.element.getLocalizedName(context),
        WaypointResult _ => AppLocalizations.of(context).waypoint,
        AreaResult _ => AppLocalizations.of(context).area,
        PageResult _ => AppLocalizations.of(context).page,
        ToolResult _ => AppLocalizations.of(context).tool,
      };

  String _getDisplay(SearchResult item, BuildContext context) => switch (item) {
    PageResult e =>
      NoteData.getPageNameFromRealName(e.name).isEmpty
          ? AppLocalizations.of(context).untitled
          : NoteData.getPageNameFromRealName(e.name),
    ElementResult e => e.text,
    AreaResult e => e.area.name,
    WaypointResult e => e.waypoint.name ?? '',
    ToolResult e => e.tool.getDisplay(context),
  };

  Widget _buildResult(BuildContext context, SearchResult result, String query) {
    final colors = ColorScheme.of(context);
    final page = result.getPage();
    final pageName = page == null ? '' : NoteData.getPageNameFromRealName(page);
    final kind = _getLocalizedName(result, context);
    final subtitle = page == null || result is PageResult
        ? kind
        : '$kind · ${pageName.isEmpty ? AppLocalizations.of(context).untitled : pageName}';
    final text = _getDisplay(result, context).replaceAll(RegExp(r'\s+'), ' ');
    final pattern = searchPattern(query);
    final firstMatch = pattern.firstMatch(text);
    final start = firstMatch == null || firstMatch.start < 48
        ? 0
        : firstMatch.start - 32;
    final finish = start + 200 < text.length ? start + 200 : text.length;
    final excerpt =
        '${start > 0 ? '…' : ''}${text.substring(start, finish)}${finish < text.length ? '…' : ''}';
    final spans = <TextSpan>[];
    var end = 0;
    for (final match in pattern.allMatches(excerpt)) {
      spans.add(TextSpan(text: excerpt.substring(end, match.start)));
      spans.add(
        TextSpan(
          text: excerpt.substring(match.start, match.end),
          style: TextStyle(fontWeight: FontWeight.bold, color: colors.primary),
        ),
      );
      end = match.end;
    }
    spans.add(TextSpan(text: excerpt.substring(end)));
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      child: ListTile(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        leading: Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: colors.primaryContainer,
            borderRadius: BorderRadius.circular(10),
          ),
          child: PhosphorIcon(
            _getIcon(result),
            size: 20,
            color: colors.onPrimaryContainer,
          ),
        ),
        title: Text.rich(
          TextSpan(children: spans),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis),
        trailing: PhosphorIcon(
          PhosphorIconsLight.arrowUpRight,
          size: 18,
          color: colors.onSurfaceVariant,
        ),
        onTap: () => _openResult(result),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bloc = context.read<DocumentBloc>();
    final loc = AppLocalizations.of(context);
    return SearchAnchor(
      searchController: widget.controller,
      viewShape: widget.viewShape,
      isFullScreen: widget.isFullScreen,
      viewHintText: loc.searchDocument,
      viewConstraints: const BoxConstraints(
        minWidth: 400,
        maxWidth: 560,
        maxHeight: 480,
      ),
      shrinkWrap: true,
      textInputAction: TextInputAction.search,
      viewOnOpen: () {
        _forget();
        // The last word is still there, and the next one replaces it.
        final last = widget.controller.text;
        widget.controller.selection = TextSelection(
          baseOffset: 0,
          extentOffset: last.length,
        );
      },
      viewOnSubmitted: (_) => _submit(bloc),
      builder: (BuildContext context, SearchController controller) {
        final searchButton = Actions(
          actions: {
            SearchIntent: CallbackAction<SearchIntent>(
              onInvoke: (_) {
                controller.openView();
                return null;
              },
            ),
          },
          child: IconButton(
            icon: const PhosphorIcon(PhosphorIconsLight.magnifyingGlass),
            tooltip: loc.search,
            onPressed: controller.openView,
          ),
        );
        return widget.anchorBuilder?.call(context, searchButton) ??
            searchButton;
      },
      suggestionsBuilder: (context, controller) {
        final query = controller.text.trim();
        final state = bloc.state;
        if (query.isEmpty) {
          _forget();
          return [
            _SearchMessage(
              icon: PhosphorIconsLight.magnifyingGlass,
              title: loc.searchDocument,
              message: loc.searchDocumentHelp,
            ),
          ];
        }
        if (state is! DocumentLoaded) return const <Widget>[];
        final search = _getSearch(state, query);
        return [
          ListenableBuilder(
            listenable: search,
            builder: (context, _) {
              final results = search.results;
              final waiting = Padding(
                padding: EdgeInsets.all(results.isEmpty ? 24 : 12),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const SizedBox.square(
                      dimension: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    const SizedBox(width: 12),
                    Text(loc.loading),
                  ],
                ),
              );
              if (search.failed) {
                return _SearchMessage(
                  icon: PhosphorIconsLight.warningCircle,
                  title: loc.searchFailed,
                  message: loc.searchFailedHelp,
                );
              }
              if (results.isEmpty && !search.done) return waiting;
              if (results.isEmpty) {
                return _SearchMessage(
                  icon: PhosphorIconsLight.magnifyingGlass,
                  title: loc.searchNoResults,
                  message: loc.searchNoResultsHelp,
                );
              }
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final result in results)
                      _buildResult(context, result, query),
                    if (!search.done) waiting,
                  ],
                ),
              );
            },
          ),
        ];
      },
    );
  }
}

class _SearchMessage extends StatelessWidget {
  final PhosphorIconData icon;
  final String title;
  final String message;

  const _SearchMessage({
    required this.icon,
    required this.title,
    required this.message,
  });

  @override
  Widget build(BuildContext context) {
    final colors = ColorScheme.of(context);
    final text = TextTheme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          PhosphorIcon(icon, size: 32, color: colors.onSurfaceVariant),
          const SizedBox(height: 12),
          Text(title, style: text.titleMedium, textAlign: TextAlign.center),
          const SizedBox(height: 8),
          Text(
            message,
            style: text.bodyMedium?.copyWith(color: colors.onSurfaceVariant),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}
