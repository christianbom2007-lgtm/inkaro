import 'dart:async';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:butterfly/bloc/document_bloc.dart';
import 'package:butterfly/services/asset.dart';
import 'package:butterfly/services/note_export.dart';
import 'package:butterfly/services/page_text.dart';
import 'package:butterfly/widgets/feel.dart';
import 'package:butterfly/widgets/motion.dart';
import 'package:butterfly/widgets/picture_viewer.dart';
import 'package:butterfly/widgets/symbol.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A notebook as running text in a size that can be read on a phone. What was
/// written by hand is shown as a picture below.
class ReaderPage extends StatefulWidget {
  final NoteData note;
  final String title;

  /// Opens the page with this id to write on it. Hidden if it is null.
  final ValueChanged<String>? onOpen;
  final String? start;
  const ReaderPage({
    super.key,
    required this.note,
    required this.title,
    this.onOpen,
    this.start,
  });

  static const sizeKey = 'lesen_groesse', smallest = 14.0, largest = 30.0;

  @override
  State<ReaderPage> createState() => _ReaderPageState();
}

class _ReaderPageState extends State<ReaderPage> {
  final _assets = AssetService();
  late final _pages = widget.note.getPagesWithNames().toList();
  late int _index = max(0, _pages.indexWhere((e) => e.$2 == widget.start));
  late final _controller = PageController(initialPage: _index);
  final _texts = <String, Future<PageText>>{};
  final _pictures = <String, Future<ui.Image?>>{};
  double _size = 18;

  @override
  void initState() {
    super.initState();
    unawaited(_loadSize());
  }

  Future<void> _loadSize() async {
    final prefs = await SharedPreferences.getInstance();
    final size = prefs.getDouble(ReaderPage.sizeKey);
    if (size != null && mounted) {
      setState(
        () => _size = size.clamp(ReaderPage.smallest, ReaderPage.largest),
      );
    }
  }

  Future<void> _resize(double by) async {
    setState(
      () => _size = (_size + by).clamp(ReaderPage.smallest, ReaderPage.largest),
    );
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(ReaderPage.sizeKey, _size);
  }

  @override
  void dispose() {
    _controller.dispose();
    for (final picture in _pictures.values) {
      unawaited(picture.then((e) => e?.dispose()));
    }
    unawaited(_assets.dispose());
    super.dispose();
  }

  Future<PageText> _textOf(String id) =>
      _texts[id] ??= readPageText(_assets, widget.note, id);

  Future<ui.Image> _draw(String id, double width) => drawPage(
    widget.note,
    widget.note.getPage(id)!,
    scaleFor: (bounds) =>
        min(width / bounds.width, 4 * width / bounds.longestSide),
  );

  Future<ui.Image?> _pictureOf(String id) => _pictures[id] ??= () {
    final width = MediaQuery.sizeOf(context).width;
    final ratio = min(2.5, MediaQuery.devicePixelRatioOf(context));
    return _draw(
      id,
      width * ratio,
    ).then<ui.Image?>((e) => e, onError: (_) => null);
  }();

  /// Pictures of pages far away only take room.
  void _forget() {
    final near = {
      for (var i = _index - 2; i <= _index + 2; i++)
        if (i >= 0 && i < _pages.length) _pages[i].$2,
    };
    _pictures.removeWhere((id, picture) {
      if (near.contains(id)) return false;
      unawaited(picture.then((e) => e?.dispose()));
      return true;
    });
  }

  Widget _picture(String id) => FutureBuilder(
    future: _pictureOf(id),
    builder: (context, snapshot) => switch (snapshot) {
      AsyncSnapshot(:final data?) => Semantics(
        button: true,
        label: 'Seite groß ansehen',
        child: GestureDetector(
          onTap: () => showPicture(context, widget.title, _draw(id, 2400)),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: RawImage(image: data, fit: BoxFit.fitWidth),
          ),
        ),
      ),
      AsyncSnapshot(connectionState: ConnectionState.done) => const Text(
        'Diese Seite ließ sich nicht zeichnen.',
      ),
      _ => const AspectRatio(aspectRatio: .7, child: Skeleton(radius: 12)),
    },
  );

  Widget _page(BuildContext context, int index) {
    final (name, id) = _pages[index];
    final colors = ColorScheme.of(context);
    return FutureBuilder(
      future: _textOf(id),
      builder: (context, snapshot) {
        final text = snapshot.data;
        if (text == null) return const Loading();
        final paragraphs = text.paragraphs;
        return ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
          children: [
            Text(
              name,
              style: TextTheme.of(context).titleSmall
                  ?.copyWith(color: colors.primary),
            ),
            const SizedBox(height: 12),
            for (final paragraph in paragraphs)
              Padding(
                padding: EdgeInsets.only(bottom: _size * .7),
                child: Text(
                  paragraph,
                  style: TextStyle(fontSize: _size, height: 1.5),
                ),
              ),
            if (text.hasPicture || paragraphs.isEmpty) ...[
              if (paragraphs.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 8, bottom: 12),
                  child: Text(
                    'So sieht die Seite aus. Antippen macht sie groß.',
                    style: TextStyle(color: colors.onSurfaceVariant),
                  ),
                ),
              _picture(id),
            ],
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final last = _pages.length - 1;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(
            tooltip: 'Schrift kleiner',
            onPressed: _size <= ReaderPage.smallest ? null : () => _resize(-2),
            icon: const PhosphorIcon(PhosphorIconsLight.minus),
          ),
          IconButton(
            tooltip: 'Schrift größer',
            onPressed: _size >= ReaderPage.largest ? null : () => _resize(2),
            icon: const PhosphorIcon(PhosphorIconsLight.plus),
          ),
          if (widget.onOpen case final open? when _pages.isNotEmpty)
            IconButton(
              tooltip: 'Diese Seite öffnen',
              onPressed: () => open(_pages[_index].$2),
              icon: const PhosphorIcon(PhosphorIconsLight.pencilSimple),
            ),
        ],
      ),
      body: SafeArea(
        child: _pages.isEmpty
            ? const Center(child: Text('Dieses Notizbuch hat keine Seiten.'))
            : Column(
                children: [
                  Expanded(
                    // Around the pages, because inside of them it would take
                    // the swipe that turns the page.
                    child: SelectionArea(
                      child: PageView.builder(
                        controller: _controller,
                        itemCount: _pages.length,
                        onPageChanged: (index) => setState(() {
                          _index = index;
                          _forget();
                        }),
                        itemBuilder: _page,
                      ),
                    ),
                  ),
                  if (last > 0)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(8, 0, 20, 4),
                      child: Row(
                        children: [
                          Expanded(
                            child: Slider(
                              max: last.toDouble(),
                              divisions: last,
                              value: _index.toDouble(),
                              label: 'Seite ${_index + 1}',
                              onChanged: (value) =>
                                  _controller.jumpToPage(value.round()),
                            ),
                          ),
                          Text(
                            '${_index + 1} von ${_pages.length}',
                            style: const TextStyle(
                              fontFeatures: [ui.FontFeature.tabularFigures()],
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

/// Shows the note that is open as text, starting at the page somebody is on.
Future<void> readOpenNote(BuildContext context) async {
  final bloc = context.read<DocumentBloc>();
  final state = bloc.state;
  if (state is! DocumentLoadSuccess) return;
  final note = await state.saveData();
  if (!context.mounted) return;
  final page = await Navigator.of(context).push<String>(
    MaterialPageRoute(
      builder: (context) => ReaderPage(
        note: note,
        title: note.name ?? 'Notizbuch',
        start: state.pageName,
        onOpen: (page) => Navigator.pop(context, page),
      ),
    ),
  );
  if (page != null && !bloc.isClosed) bloc.add(PageChanged(page));
}
