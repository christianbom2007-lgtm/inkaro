import 'dart:math';
import 'dart:ui' as ui;

import 'package:butterfly/services/logger.dart';
import 'package:butterfly/services/photo.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

enum PhotoAction { done, copy, insert }

class PhotoEdit {
  final PhotoAction action;
  final Corners corners;
  final int quarterTurns;
  final ScanLook look;
  final Pixels result;
  const PhotoEdit(
    this.action,
    this.corners,
    this.quarterTurns,
    this.look,
    this.result,
  );
}

/// Cuts a picture to size and pulls crooked photos straight.
class PhotoEditor extends StatefulWidget {
  final Pixels source;
  final String title, doneLabel;

  /// A photographed sheet: the corners are looked up and the paper is cleaned.
  final bool scan;

  /// Whether the original can be replaced, or only parts can be taken from it.
  final bool canReplace, canCopy;

  /// Copies the writing in a part of the picture, where it is known.
  final Future<bool> Function(Rect part)? copyText;

  /// Where to start instead of searching, and what to say about it.
  final Corners? corners;
  final int quarterTurns;
  final ScanLook? look;
  final String? hint;

  const PhotoEditor({
    super.key,
    required this.source,
    this.title = 'Zuschneiden',
    this.doneLabel = 'Fertig',
    this.scan = false,
    this.canReplace = true,
    this.canCopy = false,
    this.copyText,
    this.corners,
    this.quarterTurns = 0,
    this.look,
    this.hint,
  });

  @override
  State<PhotoEditor> createState() => _PhotoEditorState();
}

class _PhotoEditorState extends State<PhotoEditor> {
  ui.Image? _image, _preview;
  late Corners _corners = widget.corners ?? Corners.full;
  late bool _free = widget.scan;
  late ScanLook _look =
      widget.look ?? (widget.scan ? ScanLook.document : ScanLook.photo);
  late int _turns = widget.quarterTurns;
  int _previewRun = 0;
  bool _busy = false, _searching = false, _showPreview = false;
  int? _dragged;
  late String? _hint = widget.hint;

  @override
  void initState() {
    super.initState();
    _prepare();
  }

  @override
  void dispose() {
    _image?.dispose();
    _preview?.dispose();
    super.dispose();
  }

  Future<void> _prepare() async {
    final image = await widget.source.toImage();
    if (!mounted) return image.dispose();
    setState(() => _image = image);
    if (widget.scan && widget.corners == null) await _search();
  }

  Future<void> _search() async {
    setState(() => _searching = true);
    SheetOnPhoto? found;
    try {
      found = await searchSheet(widget.source);
    } catch (error, stackTrace) {
      talker.warning('Blattsuche', error, stackTrace);
    }
    if (!mounted) return;
    setState(() {
      _searching = false;
      _corners = found?.corners ?? Corners.full;
      _free = true;
      _hint = scanHint(widget.source, found) ?? 'Blatt gefunden.';
    });
  }

  Future<Pixels> _compute({int longest = 3200}) => straighten(
    widget.source,
    _corners,
    look: _look,
    quarterTurns: _turns,
    longest: longest,
    // An upright cut keeps its shape. Only slanted sheets are worked out.
    sheet: _free,
  );

  Future<void> _refreshPreview() async {
    final run = ++_previewRun;
    if (!_showPreview) return;
    final image = await (await _compute(longest: 1400)).toImage();
    if (!mounted || run != _previewRun || !_showPreview) {
      return image.dispose();
    }
    setState(() {
      _preview?.dispose();
      _preview = image;
    });
  }

  Future<void> _finish(PhotoAction action) async {
    setState(() => _busy = true);
    try {
      final result = await _compute();
      if (!mounted) return;
      Navigator.of(context)
          .pop(PhotoEdit(action, _corners, _turns, _look, result));
    } catch (error, stackTrace) {
      talker.error('Bild bearbeiten', error, stackTrace);
      if (mounted) {
        setState(() {
          _busy = false;
          _hint = 'Das Bild ließ sich nicht bearbeiten.';
        });
      }
    }
  }

  Future<void> _copyText() async {
    final points = _corners.points;
    final xs = points.map((e) => e.dx), ys = points.map((e) => e.dy);
    final found = await widget.copyText!(
      Rect.fromLTRB(
        xs.reduce(min),
        ys.reduce(min),
        xs.reduce(max),
        ys.reduce(max),
      ),
    );
    if (!mounted) return;
    setState(
      () => _hint = found
          ? 'Text kopiert.'
          : 'In diesem Ausschnitt steht kein Text, nur Bild.',
    );
  }

  void _drag(int handle, Offset delta) {
    Offset clamp(Offset e) => Offset(e.dx.clamp(0, 1), e.dy.clamp(0, 1));
    final p = _corners.points;
    var next = _corners;
    if (handle < 4) {
      final to = clamp(p[handle] + delta);
      if (_free) {
        next = _corners.replace(handle, to);
      } else {
        // The neighbours follow, so that it stays a rectangle.
        final across = [3, 2, 1, 0][handle], beside = [1, 0, 3, 2][handle];
        next = _corners
            .replace(handle, to)
            .replace(across, Offset(to.dx, p[across].dy))
            .replace(beside, Offset(p[beside].dx, to.dy));
      }
    } else {
      final a = handle - 4, b = (a + 1) % 4;
      final move = _free
          ? delta
          : a.isEven
          ? Offset(0, delta.dy)
          : Offset(delta.dx, 0);
      next = _corners
          .replace(a, clamp(p[a] + move))
          .replace(b, clamp(p[b] + move));
    }
    final q = next.points;
    final small = [for (var i = 0; i < 4; i++) (q[i] - q[(i + 1) % 4]).distance]
        .reduce(min);
    if (!next.isConvex || small < .02) return;
    setState(() {
      _corners = next;
      _hint = null;
    });
  }

  void _setFree(bool value) => setState(() {
    _free = value;
    if (value) return;
    final xs = _corners.points.map((e) => e.dx);
    final ys = _corners.points.map((e) => e.dy);
    final l = xs.reduce(min), r = xs.reduce(max);
    final t = ys.reduce(min), b = ys.reduce(max);
    _corners = Corners([
      Offset(l, t),
      Offset(r, t),
      Offset(r, b),
      Offset(l, b),
    ]);
  });

  @override
  Widget build(BuildContext context) {
    final colors = ColorScheme.of(context);
    final ready = _image != null && !_searching && !_busy;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title),
        actions: [
          if (widget.copyText != null)
            TextButton.icon(
              onPressed: ready ? _copyText : null,
              icon: const PhosphorIcon(PhosphorIconsLight.textT),
              label: const Text('Text kopieren'),
            ),
          if (widget.canCopy) ...[
            TextButton.icon(
              onPressed: ready ? () => _finish(PhotoAction.copy) : null,
              icon: const PhosphorIcon(PhosphorIconsLight.copy),
              label: const Text('Ausschnitt kopieren'),
            ),
            TextButton.icon(
              onPressed: ready ? () => _finish(PhotoAction.insert) : null,
              icon: const PhosphorIcon(PhosphorIconsLight.stackPlus),
              label: const Text('Daneben einfügen'),
            ),
          ],
          if (widget.canReplace)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: FilledButton.icon(
                onPressed: ready ? () => _finish(PhotoAction.done) : null,
                icon: const PhosphorIcon(PhosphorIconsLight.check),
                label: Text(widget.doneLabel),
              ),
            ),
        ],
      ),
      body: SafeArea(
        child: Row(
          children: [
            Expanded(
              child: Column(
                children: [
                  if (_searching || _hint != null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(28, 12, 28, 0),
                      child: ScanNote(
                        _searching ? 'Suche das Blatt …' : _hint!,
                        busy: _searching,
                      ),
                    ),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.all(28),
                      child: _busy || _image == null
                          ? const Center(child: CircularProgressIndicator())
                          : _showPreview
                          ? Center(
                              child: _preview == null
                                  ? const CircularProgressIndicator()
                                  : RawImage(image: _preview),
                            )
                          : _buildCanvas(colors),
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(width: 220, child: _buildControls(ready)),
          ],
        ),
      ),
    );
  }

  Widget _buildControls(bool ready) => ListView(
    padding: const EdgeInsets.all(12),
    children: [
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Vorschau'),
        value: _showPreview,
        onChanged: ready
            ? (value) {
                setState(() {
                  _showPreview = value;
                  _preview?.dispose();
                  _preview = null;
                });
                _refreshPreview();
              }
            : null,
      ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Schräges entzerren'),
        value: _free,
        onChanged: ready && !_showPreview ? _setFree : null,
      ),
      const Divider(),
      RadioGroup<ScanLook>(
        groupValue: _look,
        onChanged: (value) {
          if (value == null || !ready) return;
          setState(() => _look = value);
          _refreshPreview();
        },
        child: Column(
          children: [
            for (final look in ScanLook.values)
              RadioListTile(
                contentPadding: EdgeInsets.zero,
                value: look,
                title: Text(look.label),
                subtitle: switch (look) {
                  ScanLook.photo => const Text('unverändert'),
                  ScanLook.document => const Text('weißes Papier'),
                  ScanLook.blackWhite => const Text('nur Schrift'),
                  ScanLook.dark => const Text('helle Schrift'),
                },
              ),
          ],
        ),
      ),
      const Divider(),
      TextButton.icon(
        onPressed: ready
            ? () {
                setState(() => _turns = (_turns + 1) % 4);
                _refreshPreview();
              }
            : null,
        icon: const PhosphorIcon(PhosphorIconsLight.arrowClockwise),
        label: Text(_turns == 0 ? 'Drehen' : 'Gedreht um ${_turns * 90}°'),
      ),
      TextButton.icon(
        onPressed: ready && !_showPreview ? _search : null,
        icon: const PhosphorIcon(PhosphorIconsLight.magicWand),
        label: const Text('Blatt suchen'),
      ),
      TextButton.icon(
        onPressed: ready && !_showPreview
            ? () => setState(() => _corners = Corners.full)
            : null,
        icon: const PhosphorIcon(PhosphorIconsLight.cornersOut),
        label: const Text('Ganzes Bild'),
      ),
    ],
  );

  Widget _buildCanvas(ColorScheme colors) => LayoutBuilder(
    builder: (context, constraints) {
      final fitted = applyBoxFit(
        BoxFit.contain,
        Size(widget.source.width.toDouble(), widget.source.height.toDouble()),
        constraints.biggest,
      ).destination;
      Offset at(Offset e) => Offset(e.dx * fitted.width, e.dy * fitted.height);
      final p = _corners.points;
      final handles = [
        ...p,
        for (var i = 0; i < 4; i++) (p[i] + p[(i + 1) % 4]) / 2,
      ];
      const touch = 56.0;
      return Center(
        child: SizedBox.fromSize(
          size: fitted,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned.fill(
                child: CustomPaint(
                  painter: _CropPainter(
                    _image!,
                    _corners,
                    colors.primary,
                    _dragged,
                  ),
                ),
              ),
              if (_searching)
                const Center(child: CircularProgressIndicator())
              else
                for (var i = 0; i < handles.length; i++)
                  Positioned(
                    left: at(handles[i]).dx - touch / 2,
                    top: at(handles[i]).dy - touch / 2,
                    width: touch,
                    height: touch,
                    child: GestureDetector(
                      key: ValueKey('griff$i'),
                      behavior: HitTestBehavior.opaque,
                      onPanStart: (_) => setState(() => _dragged = i),
                      onPanEnd: (_) => setState(() => _dragged = null),
                      onPanCancel: () => setState(() => _dragged = null),
                      onPanUpdate: (details) => _drag(
                        i,
                        Offset(
                          details.delta.dx / fitted.width,
                          details.delta.dy / fitted.height,
                        ),
                      ),
                    ),
                  ),
            ],
          ),
        ),
      );
    },
  );
}

/// What went wrong with looking for the sheet, and what helps. Null if nothing.
String? scanHint(Pixels photo, SheetOnPhoto? found) {
  if (found != null) {
    return found.sure
        ? null
        : 'Stimmt der Rahmen? Sonst zieh die Ecken zurecht.';
  }
  return brightnessOf(photo) < 45
      ? 'Zu dunkel, um das Blatt zu erkennen. Mach Licht an, oder zieh die '
            'vier Ecken selbst auf den Rand.'
      : 'Kein Blatt erkannt. Zieh die vier Ecken auf den Rand, oder nimm das '
            'ganze Bild. Am besten klappt es, wenn das ganze Blatt zu sehen '
            'ist und der Untergrund eine andere Farbe hat.';
}

/// One line that says what the scanner is doing.
class ScanNote extends StatelessWidget {
  final String text;
  final bool busy, good;
  const ScanNote(this.text, {super.key, this.busy = false, this.good = false});

  @override
  Widget build(BuildContext context) {
    final colors = ColorScheme.of(context);
    return Semantics(
      liveRegion: true,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        decoration: BoxDecoration(
          color: good ? colors.primaryContainer : colors.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 10,
          children: [
            if (busy)
              const SizedBox.square(
                dimension: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            else
              PhosphorIcon(
                good ? PhosphorIconsLight.check : PhosphorIconsLight.info,
                size: 18,
                color: good ? colors.onPrimaryContainer : colors.onSurface,
              ),
            Flexible(
              child: Text(
                text,
                style: TextStyle(
                  color: good ? colors.onPrimaryContainer : colors.onSurface,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CropPainter extends CustomPainter {
  final ui.Image image;
  final Corners corners;
  final Color color;
  final int? dragged;
  const _CropPainter(this.image, this.corners, this.color, this.dragged);

  @override
  void paint(Canvas canvas, Size size) {
    final whole = Offset.zero & size;
    void drawImage() => canvas.drawImageRect(
      image,
      Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
      whole,
      Paint()..filterQuality = FilterQuality.medium,
    );
    drawImage();
    final points = [
      for (final e in corners.points)
        Offset(e.dx * size.width, e.dy * size.height),
    ];
    canvas.drawPath(
      Path()
        ..fillType = PathFillType.evenOdd
        ..addRect(whole)
        ..addPolygon(points, true),
      Paint()..color = const Color(0x99000000),
    );
    final line = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    canvas.drawPath(Path()..addPolygon(points, true), line);
    for (var i = 0; i < 4; i++) {
      final middle = (points[i] + points[(i + 1) % 4]) / 2;
      canvas.drawCircle(points[i], 9, Paint()..color = color);
      canvas.drawCircle(points[i], 4, Paint()..color = Colors.white);
      canvas.drawCircle(middle, 6, Paint()..color = color);
    }
    // The finger covers the corner, so it is shown enlarged beside it.
    final corner = dragged;
    if (corner == null || corner > 3) return;
    final point = points[corner];
    const radius = 60.0;
    final center = Offset(
      point.dx > size.width / 2 ? radius : size.width - radius,
      radius,
    );
    canvas.save();
    canvas.clipPath(
      Path()..addOval(Rect.fromCircle(center: center, radius: radius)),
    );
    canvas.drawPaint(Paint()..color = Colors.black);
    canvas.translate(center.dx - point.dx * 3, center.dy - point.dy * 3);
    canvas.scale(3);
    drawImage();
    canvas.drawPath(Path()..addPolygon(points, true), line..strokeWidth = 1);
    canvas.restore();
    canvas.drawCircle(center, radius, line..strokeWidth = 2);
  }

  @override
  bool shouldRepaint(_CropPainter old) =>
      old.image != image ||
      old.corners != corners ||
      old.dragged != dragged ||
      old.color != color;
}

Future<PhotoEdit?> showPhotoEditor(BuildContext context, PhotoEditor editor) =>
    Navigator.of(context, rootNavigator: true).push<PhotoEdit>(
      MaterialPageRoute(fullscreenDialog: true, builder: (context) => editor),
    );
