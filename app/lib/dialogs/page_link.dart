import 'dart:async';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:butterfly/models/paper.dart';
import 'package:butterfly/services/logger.dart';
import 'package:butterfly/services/note_export.dart';
import 'package:butterfly/services/page_previews.dart';
import 'package:butterfly/services/page_strip.dart';
import 'package:butterfly/widgets/feel.dart';
import 'package:butterfly/widgets/motion.dart';
import 'package:butterfly/widgets/symbol.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:material_ui/material_ui.dart';
import 'package:synchronized/synchronized.dart';

/// The page of a notebook a link leads to, by its name, because the id changes
/// when pages are moved. Null for the notebook as a whole. With [picture] the
/// link shows the page.
typedef PageChoice = ({String? page, bool picture});

/// Asks for the page a link to [name] leads to. [current] is the page the link
/// stands on, by its id, if it is the same notebook.
Future<PageChoice?> showPageChoice(
  BuildContext context, {
  required String name,
  required NoteData note,
  String? current,
}) => openDialog<PageChoice>(
  context: context,
  builder: (_) => PageChoiceDialog(name: name, note: note, current: current),
);

class PageChoiceDialog extends StatefulWidget {
  final String name;
  final NoteData note;
  final String? current;
  const PageChoiceDialog({
    super.key,
    required this.name,
    required this.note,
    this.current,
  });

  @override
  State<PageChoiceDialog> createState() => _PageChoiceDialogState();
}

class _PageChoiceDialogState extends State<PageChoiceDialog> {
  final _previews = PagePreviews();

  /// One after the other. The pages in sight come first that way.
  final _drawing = Lock();
  late final _pages = [
    for (final page in widget.note.getPagesWithNames())
      if (page.$2 != widget.current) page,
  ];
  static bool _picture = false;
  String _wanted = '';

  @override
  void initState() {
    super.initState();
    _previews.use(widget.note, widget.note.getInfo() ?? const DocumentInfo());
  }

  @override
  void dispose() {
    unawaited(_drawing.synchronized(_previews.dispose));
    super.dispose();
  }

  Future<void> _load(String id) => _drawing.synchronized(() async {
    if (!mounted || _previews.of(id) != null || await _previews.load(id)) {
      return;
    }
    final page = widget.note.getPage(id);
    if (page == null || !mounted) return;
    try {
      await _previews.draw(
        id,
        page,
        widget.note.getInfo() ?? const DocumentInfo(),
        sheetOf(page)?.size,
      );
    } catch (error, stackTrace) {
      talker.warning('Seitenbild für einen Link', error, stackTrace);
    }
  });

  void _choose(String? page) => Navigator.pop<PageChoice>(context, (
    page: page,
    picture: page != null && _picture,
  ));

  @override
  Widget build(BuildContext context) {
    final shown = [
      for (final page in _pages)
        if (page.$1.toLowerCase().contains(_wanted)) page,
    ];
    return AlertDialog(
      title: Text('Seite in „${widget.name}“'),
      contentPadding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
      content: SizedBox(
        width: 620,
        height: 520,
        child: Column(
          children: [
            if (_pages.length > 8)
              TextField(
                onChanged: (value) =>
                    setState(() => _wanted = value.trim().toLowerCase()),
                decoration: const InputDecoration(
                  hintText: 'Seite suchen',
                  prefixIcon: PhosphorIcon(PhosphorIconsLight.magnifyingGlass),
                ),
              ),
            SwitchListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 4),
              title: const Text('Mit Bild der Seite'),
              value: _picture,
              onChanged: (value) => setState(() => _picture = value),
            ),
            Expanded(
              child: shown.isEmpty
                  ? Center(
                      child: Text(
                        _pages.isEmpty
                            ? 'Hier gibt es noch keine andere Seite.'
                            : 'Keine Seite heißt so.',
                      ),
                    )
                  : GridView.builder(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      gridDelegate:
                          const SliverGridDelegateWithMaxCrossAxisExtent(
                            maxCrossAxisExtent: 150,
                            mainAxisExtent: 180,
                            mainAxisSpacing: 12,
                            crossAxisSpacing: 12,
                          ),
                      itemCount: shown.length,
                      itemBuilder: (_, index) {
                        final (name, id) = shown[index];
                        return _PageTile(
                          key: ValueKey(id),
                          name: name,
                          load: () => _load(id),
                          preview: () => _previews.of(id)?.image,
                          onLoaded: () => _previews.forgetAllBut([id]),
                          onTap: () => _choose(name),
                        );
                      },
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
        if (widget.current == null)
          TextButton(
            onPressed: () => _choose(null),
            child: const Text('Ganzes Notizbuch'),
          ),
      ],
    );
  }
}

class _PageTile extends StatefulWidget {
  final String name;
  final Future<void> Function() load;
  final ui.Image? Function() preview;
  final VoidCallback onTap, onLoaded;
  const _PageTile({
    super.key,
    required this.name,
    required this.load,
    required this.preview,
    required this.onTap,
    required this.onLoaded,
  });

  @override
  State<_PageTile> createState() => _PageTileState();
}

class _PageTileState extends State<_PageTile> {
  /// A copy, because the others may push it out of the memory.
  ui.Image? _image;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    await widget.load();
    if (!mounted) return;
    setState(() => _image = widget.preview()?.clone());
    widget.onLoaded();
  }

  @override
  void dispose() {
    _image?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: widget.name,
    excludeSemantics: true,
    child: InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: widget.onTap,
      child: Column(
        children: [
          Expanded(
            child: Center(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: _image == null
                    ? const Skeleton()
                    : RawImage(image: _image, fit: BoxFit.contain),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(6),
            child: Text(
              widget.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    ),
  );
}

/// How wide the picture in a link is on the paper.
const _linkWidth = 75 * unitsPerMm;

/// A link that shows its page, as it looks now, with its name below.
Future<({List<int> png, Size size, double scale})> drawPageLink(
  NoteData note,
  DocumentPage page,
  String label, {
  required bool dark,
  TextStyle? style,
}) async {
  const scale = 3.0, edge = 1.5;
  final image = await drawPage(
    note,
    page,
    scaleFor: (bounds) => min(
      _linkWidth * scale / bounds.width,
      _linkWidth * 1.4 * scale / bounds.height,
    ),
  );
  final ink = Color(dark ? 0xFF9DB8FF : 0xFF2F5FD0);
  final text = TextPainter(
    text: TextSpan(
      text: label,
      style: const TextStyle(
        fontFamily: 'Roboto',
        fontSize: 13,
      ).merge(style).copyWith(color: ink),
    ),
    textDirection: TextDirection.ltr,
    maxLines: 1,
    ellipsis: '…',
  )..layout(maxWidth: max(image.width / scale, 90));
  final width = max(image.width / scale, text.width) + 2 * edge;
  final top = image.height / scale + 2 * edge;
  final size = Size(width, top + 4 + text.height);
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)..scale(scale);
  final sheet = Rect.fromLTWH(
    edge,
    edge,
    image.width / scale,
    image.height / scale,
  );
  final round = RRect.fromRectAndRadius(sheet, const Radius.circular(6));
  canvas
    ..save()
    ..clipRRect(round)
    ..drawImageRect(
      image,
      Offset.zero & Size(image.width.toDouble(), image.height.toDouble()),
      sheet,
      Paint()..filterQuality = FilterQuality.medium,
    )
    ..restore()
    ..drawRRect(
      round,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = edge
        ..color = ink,
    );
  text.paint(canvas, Offset(edge, top + 4));
  text.dispose();
  image.dispose();
  final picture = recorder.endRecording();
  final result = await picture.toImage(
    (size.width * scale).ceil(),
    (size.height * scale).ceil(),
  );
  picture.dispose();
  try {
    final png = await result.toByteData(format: ui.ImageByteFormat.png);
    return (
      png: png!.buffer.asUint8List() as List<int>,
      size: Size(result.width.toDouble(), result.height.toDouble()),
      scale: 1 / scale,
    );
  } finally {
    result.dispose();
  }
}

/// What somebody wants to do with a link they looked at.
enum LinkAction { open, beside }

/// The page behind a link. Null if it does not exist any more.
typedef LinkView = ({String title, ui.Image image, String page});

class LinkPreviewDialog extends StatelessWidget {
  final Future<LinkView?> view;
  const LinkPreviewDialog({super.key, required this.view});

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: view,
    builder: (context, snapshot) {
      final found = snapshot.data;
      final waiting = snapshot.connectionState != ConnectionState.done;
      return AlertDialog(
        title: Text(found?.title ?? 'Verknüpfung'),
        content: SizedBox(
          width: 520,
          child: waiting
              ? const SizedBox(height: 200, child: Loading())
              : found == null
              ? const Text(
                  'Die verknüpfte Notiz gibt es nicht mehr, oder sie ist '
                  'geschützt.',
                )
              : ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: MediaQuery.sizeOf(context).height * .55,
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: RawImage(image: found.image, fit: BoxFit.contain),
                  ),
                ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Schließen'),
          ),
          if (found != null) ...[
            TextButton(
              onPressed: () => Navigator.pop(context, LinkAction.beside),
              child: const Text('Daneben zeigen'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, LinkAction.open),
              child: const Text('Öffnen'),
            ),
          ],
        ],
      );
    },
  );
}
