import 'dart:async';
import 'dart:typed_data';

import 'package:butterfly/api/open.dart';
import 'package:butterfly/dialogs/new_notebook.dart';
import 'package:butterfly/models/cover.dart';
import 'package:butterfly/models/cover_art.dart';
import 'package:butterfly/services/favorites.dart';
import 'package:butterfly/services/logger.dart';
import 'package:butterfly/services/note_cover.dart';
import 'package:butterfly/widgets/feel.dart';
import 'package:butterfly/widgets/motion.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:material_ui/material_ui.dart';
import 'package:butterfly/widgets/symbol.dart';
import 'package:synchronized/synchronized.dart';

/// Asks what the notebook shows on the start page. Its pages stay as they are.
Future<(Uint8List, CoverChoice)?> showCoverDialog(
  BuildContext context,
  NoteData note,
) => openDialog<(Uint8List, CoverChoice)>(
  context: context,
  builder: (_) => CoverDialog(note: note),
);

class CoverDialog extends StatefulWidget {
  final NoteData note;
  const CoverDialog({super.key, required this.note});

  @override
  State<CoverDialog> createState() => _CoverDialogState();
}

class _CoverDialogState extends State<CoverDialog> {
  late final _pages = widget.note.getPagesWithNames();
  late CoverPalette _palette = Favorites.current.value.palette;
  CoverStyle? _style = Favorites.current.value.style;

  /// Pages are drawn one after the other, and only those that are looked at.
  final _drawing = Lock();
  final _pictures = <String, Future<Uint8List?>>{};
  bool _busy = false;
  String? _message;

  Future<Uint8List?> _pictureOf(String id) => _pictures.putIfAbsent(
    id,
    () => _drawing.synchronized(() async {
      if (!mounted) return null;
      try {
        return await drawCover(widget.note, id, width: 240);
      } catch (error, stackTrace) {
        talker.warning('Bild der Seite', error, stackTrace);
        return null;
      }
    }),
  );

  Future<void> _take(
    Future<Uint8List?> Function() draw,
    CoverChoice choice,
  ) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    String? message;
    try {
      final picture = await draw();
      if (!mounted) return;
      if (picture != null) return Navigator.pop(context, (picture, choice));
    } catch (error, stackTrace) {
      talker.warning('Titelblatt', error, stackTrace);
      message = 'Dieses Bild ließ sich nicht lesen.';
    }
    if (mounted) {
      setState(() {
        _busy = false;
        _message = message;
      });
    }
  }

  void _takePage((String, String) page, {bool follow = false}) => unawaited(
    _take(
      () => drawCover(widget.note, page.$2),
      CoverChoice(page: follow ? null : page.$1),
    ),
  );

  void _takeFile() => unawaited(
    _take(() async {
      final files = await importFilesWithExtensions(const [
        'png',
        'jpg',
        'jpeg',
        'webp',
        'bmp',
        'gif',
      ], multiple: false);
      final file = files.firstOrNull;
      return file == null ? null : await coverFromPicture(file.$1);
    }, CoverChoice.own),
  );

  Widget _row({required int count, required IndexedWidgetBuilder builder}) =>
      SizedBox(
        height: 176,
        child: SideFade(
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: count,
            separatorBuilder: (_, _) => const SizedBox(width: 12),
            itemBuilder: builder,
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final text = TextTheme.of(context);
    final now = CoverChoice.of(widget.note);
    return AlertDialog(
      title: const Text('Titelblatt'),
      scrollable: true,
      content: SizedBox(
        width: 780,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'So liegt das Notizbuch auf der Startseite. An den Seiten '
              'ändert sich nichts.',
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (_pages.firstOrNull case final first?)
                  FilledButton.tonalIcon(
                    onPressed: _busy
                        ? null
                        : () => _takePage(first, follow: true),
                    icon: const PhosphorIcon(
                      PhosphorIconsLight.arrowsClockwise,
                    ),
                    label: const Text('Immer die erste Seite'),
                  ),
                OutlinedButton.icon(
                  onPressed: _busy ? null : _takeFile,
                  icon: const PhosphorIcon(PhosphorIconsLight.image),
                  label: const Text('Eigenes Bild'),
                ),
              ],
            ),
            if (_message case final message?)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                  message,
                  style: TextStyle(color: ColorScheme.of(context).error),
                ),
              ),
            const SizedBox(height: 20),
            Text('Seite aus dem Notizbuch', style: text.titleMedium),
            const SizedBox(height: 8),
            _row(
              count: _pages.length,
              builder: (context, index) {
                final page = _pages[index];
                return PreviewTile(
                  label: page.$1,
                  selected: !now.fixed && now.page == page.$1,
                  onTap: () => _takePage(page),
                  child: FutureBuilder(
                    future: _pictureOf(page.$2),
                    builder: (context, snapshot) => switch (snapshot.data) {
                      final picture? => Image.memory(
                        picture,
                        fit: BoxFit.cover,
                        gaplessPlayback: true,
                      ),
                      null when snapshot.connectionState != .done =>
                        const Skeleton(),
                      null => const SizedBox.expand(),
                    },
                  ),
                );
              },
            ),
            const SizedBox(height: 20),
            Text('Gestaltet', style: text.titleMedium),
            const SizedBox(height: 8),
            PaletteChips(
              selected: _palette,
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
              onSelected: (design) => unawaited(
                _take(
                  () => Cover(
                    design,
                    _palette,
                    style: _style,
                  ).toImage(coverWidth),
                  CoverChoice.own,
                ),
              ),
            ),
          ],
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
}
