import 'dart:async';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:butterfly/api/save.dart';
import 'package:butterfly/bloc/document_bloc.dart';
import 'package:butterfly/cubits/editor_controller.dart';
import 'package:butterfly/services/art.dart';
import 'package:butterfly/services/convert/picture.dart';
import 'package:butterfly/services/logger.dart';
import 'package:butterfly/services/note_export.dart';
import 'package:butterfly/services/page_strip.dart';
import 'package:butterfly/views/page_peek.dart';
import 'package:butterfly/widgets/feel.dart';
import 'package:butterfly/widgets/motion.dart';
import 'package:butterfly/widgets/symbol.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:lw_sysapi/lw_sysapi.dart';
import 'package:material_leap/material_leap.dart';
import 'package:material_ui/material_ui.dart';

void _say(BuildContext context, String text) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

/// Asks for a picture. Says so if it cannot be read.
Future<ui.Image?> pickPicture(
  BuildContext context, {
  int longest = 3000,
}) async {
  try {
    final file = await SystemFileDialogs.pickFile(
      extensions: const ['png', 'jpg', 'jpeg', 'webp', 'bmp', 'gif', 'heic'],
    );
    if (file == null) return null;
    return await readPicture(await file.readAsBytes(), longest: longest);
  } catch (error, stackTrace) {
    talker.warning('Bild lesen', error, stackTrace);
    if (context.mounted) {
      _say(context, 'Dieses Bild lässt sich nicht lesen. PNG und JPG gehen.');
    }
    return null;
  }
}

/// A picture as it is, in grey or the other way round.
class const ViewedPicture(
  final ui.Image image, {
  super.key,
  final bool grey = false,
  final bool mirrored = false,
}) extends StatelessWidget {
  static const _values = ColorFilter.matrix([
    .2126, .7152, .0722, 0, 0, //
    .2126, .7152, .0722, 0, 0, //
    .2126, .7152, .0722, 0, 0, //
    0, 0, 0, 1, 0,
  ]);

  @override
  Widget build(BuildContext context) {
    final picture = RawImage(
      image: image,
      fit: BoxFit.contain,
      filterQuality: FilterQuality.medium,
    );
    return TweenAnimationBuilder(
      tween: Tween(end: mirrored ? pi : 0.0),
      duration: motion(context, 320),
      curve: Curves.easeInOutCubic,
      builder: (_, turn, child) => Transform(
        alignment: Alignment.center,
        transform: Matrix4.identity()
          ..setEntry(3, 2, .0006)
          ..rotateY(turn),
        child: child,
      ),
      child: grey
          ? ColorFiltered(colorFilter: _values, child: picture)
          : picture,
    );
  }
}

/// Puts a picture pale and firm onto a layer of its own beneath the one in
/// use, which stays the one that is drawn on.
Future<void> addTracing(BuildContext context) async {
  final bloc = context.read<DocumentBloc>();
  final controller = context.read<EditorController>();
  final view = MediaQuery.sizeOf(context);
  final picture = await pickPicture(context);
  if (picture == null) return;
  final Size size = Size(picture.width.toDouble(), picture.height.toDouble());
  final data = await picture.toByteData(format: ui.ImageByteFormat.png);
  picture.dispose();
  final state = bloc.state;
  if (data == null || state is! DocumentLoadSuccess) return;
  final camera = controller.transformCubit.state;
  // On a sheet it fills most of it, on a whiteboard what is in view.
  final place =
      sheetOf(state.page) ??
      Rect.fromPoints(
        camera.localToGlobal(Offset.zero),
        camera.localToGlobal(view.bottomRight(Offset.zero)),
      );
  await placeTracing(
    bloc,
    data.buffer.asUint8List(),
    size,
    place.deflate(place.shortestSide * .06),
  );
}

@visibleForTesting
Future<void> placeTracing(
  DocumentBloc bloc,
  List<int> png,
  Size size,
  Rect place,
) async {
  final state = bloc.state;
  if (state is! DocumentLoadSuccess) return;
  final scale = min(place.width / size.width, place.height / size.height);
  final id = createUniqueId(), pageName = state.pageName;
  final at = place.center - Offset(size.width, size.height) * scale / 2;
  Future<void> until(bool Function(DocumentLoadSuccess state) done) async {
    if (done(state)) return;
    await bloc.stream
        .firstWhere((e) => e is DocumentLoadSuccess && done(e))
        .timeout(const Duration(seconds: 5));
  }

  final index = max(
    0,
    state.page.layers.indexWhere((e) => e.id == state.currentLayer),
  );
  bloc.add(LayerCreated(id: id, name: 'Vorlage', pageName: pageName));
  await until((e) => e.page.layers.any((e) => e.id == id));
  bloc.add(LayerOrderChanged(id, index, pageName: pageName));
  bloc.add(
    ElementsCreated(
      [
        ImageElement(
          id: createUniqueId(),
          source: UriData.fromBytes(png, mimeType: 'image/png').toString(),
          width: size.width,
          height: size.height,
          position: Point(at.dx, at.dy),
          constraints: ElementConstraints.scaled(scaleX: scale, scaleY: scale),
        ),
      ],
      pageName: pageName,
      layer: id,
    ),
  );
  await bloc.stream
      .firstWhere(
        (e) =>
            e is DocumentLoadSuccess &&
            e.page.layers.any((e) => e.id == id && e.content.isNotEmpty),
      )
      .timeout(const Duration(seconds: 5));
  bloc.add(LayerChanged(id, opacity: .35, locked: true, pageName: pageName));
}

/// What helps with drawing and is not needed for notes.
class DrawingAidsButton extends StatelessWidget {
  const DrawingAidsButton({super.key});

  @override
  Widget build(BuildContext context) => MenuAnchor(
    menuChildren: [
      MenuItemButton(
        leadingIcon: const PhosphorIcon(PhosphorIconsLight.image),
        onPressed: () => addTracing(context),
        child: const Text('Bild zum Abpausen'),
      ),
      MenuItemButton(
        leadingIcon: const PhosphorIcon(PhosphorIconsLight.frameCorners),
        onPressed: () => choosePictureBeside(context),
        child: const Text('Vorlage daneben zeigen'),
      ),
      MenuItemButton(
        leadingIcon: const PhosphorIcon(PhosphorIconsLight.flipHorizontal),
        onPressed: () => showInMirror(context),
        child: const Text('Im Spiegel ansehen'),
      ),
      MenuItemButton(
        leadingIcon: const PhosphorIcon(PhosphorIconsLight.playCircle),
        onPressed: () => showReel(context),
        child: const Text('Zeitraffer'),
      ),
      MenuItemButton(
        leadingIcon: const PhosphorIcon(PhosphorIconsLight.stackSimple),
        onPressed: () => exportLayers(context),
        child: const Text('Ebenen einzeln ausgeben'),
      ),
    ],
    builder: (context, controller, _) => Material(
      color: ColorScheme.of(context).surfaceContainerHigh,
      shape: const CircleBorder(),
      child: IconButton(
        tooltip: 'Hilfen zum Zeichnen',
        icon: const PhosphorIcon(PhosphorIconsLight.palette),
        onPressed: () =>
            controller.isOpen ? controller.close() : controller.open(),
      ),
    ),
  );
}

/// Every layer as a clear picture, together in one file.
Future<void> exportLayers(BuildContext context) async {
  final state = context.read<DocumentBloc>().state;
  if (state is! DocumentLoadSuccess) return;
  if (state.page.content.isEmpty) {
    _say(context, 'Auf dieser Seite ist noch nichts.');
    return;
  }
  _say(context, 'Die Ebenen werden gezeichnet.');
  try {
    final bytes = await layersAsZip(state.data, state.page);
    if (bytes == null || !context.mounted) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    await exportFile(
      context: context,
      bytes: bytes,
      mimeType: 'application/zip',
      uniformTypeIdentifier: 'public.zip-archive',
      share: false,
      fileName: '${sanitizeExportFileName(state.metadata.name)} Ebenen.zip',
      label: 'Ebenen',
    );
  } catch (error, stackTrace) {
    talker.warning('Ebenen ausgeben', error, stackTrace);
    if (context.mounted) {
      _say(context, 'Die Ebenen ließen sich nicht ausgeben.');
    }
  }
}

/// Mistakes in a drawing stand out when it is seen the other way round.
Future<void> showInMirror(BuildContext context) async {
  final state = context.read<DocumentBloc>().state;
  if (state is! DocumentLoadSuccess) return;
  final image = await drawPage(
    state.data,
    state.page,
    invisibleLayers: state.invisibleLayers,
    scaleFor: (bounds) => 1800 / bounds.longestSide,
  );
  if (!context.mounted) return image.dispose();
  await openDialog<void>(
    context: context,
    builder: (_) => _MirrorDialog(image),
  );
  // It is still seen while the window closes.
  Future.delayed(const Duration(seconds: 1), image.dispose);
}

class _MirrorDialog extends StatefulWidget {
  final ui.Image image;
  const _MirrorDialog(this.image);

  @override
  State<_MirrorDialog> createState() => _MirrorDialogState();
}

class _MirrorDialogState extends State<_MirrorDialog> {
  bool _mirrored = false, _grey = false;

  @override
  void initState() {
    super.initState();
    // Seen turning, it is clear what has happened to it.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => _mirrored = true);
    });
  }

  @override
  Widget build(BuildContext context) {
    final room = MediaQuery.sizeOf(context) * .8;
    final image = widget.image;
    final scale = min(
      min(room.width - 48, 1200) / image.width,
      (room.height - 150) / image.height,
    );
    return AlertDialog(
      title: const Text('Im Spiegel'),
      content: SizedBox(
        width: max(280, image.width * scale),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: SizedBox(
                width: image.width * scale,
                height: image.height * scale,
                child: InteractiveViewer(
                  maxScale: 6,
                  child: ViewedPicture(image, mirrored: _mirrored, grey: _grey),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilterChip(
                  label: const Text('Gespiegelt'),
                  selected: _mirrored,
                  onSelected: (v) => setState(() => _mirrored = v),
                ),
                FilterChip(
                  label: const Text('Nur Hell und Dunkel'),
                  selected: _grey,
                  onSelected: (v) => setState(() => _grey = v),
                ),
              ],
            ),
          ],
        ),
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Fertig'),
        ),
      ],
    );
  }
}

/// Plays how the page was drawn, or all pages like a flip book.
Future<void> showReel(BuildContext context) async {
  final state = context.read<DocumentBloc>().state;
  if (state is! DocumentLoadSuccess) return;
  await openDialog<void>(
    context: context,
    builder: (_) => ReelDialog(state: state),
  );
}

class ReelDialog extends StatefulWidget {
  final DocumentLoadSuccess state;
  const ReelDialog({super.key, required this.state});

  @override
  State<ReelDialog> createState() => _ReelDialogState();
}

class _ReelDialogState extends State<ReelDialog>
    with SingleTickerProviderStateMixin {
  late final _run = AnimationController(vsync: this);
  bool _pages = false, _saving = false;
  double _seconds = 6, _speed = 6;

  /// Only the line moves with it, not the whole window.
  final _done = ValueNotifier(0.0);
  Reel? _reel;
  String? _problem;
  int _asked = 0;

  int get _count => widget.state.data.getPagesWithNames().length;

  double get _length => _pages ? (_reel?.length ?? 1) / _speed : _seconds;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _asked++;
    _run.dispose();
    _done.dispose();
    _reel?.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final asked = ++_asked;
    _run.stop();
    final old = _reel;
    _done.value = 0;
    setState(() {
      _reel = null;
      _problem = null;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => old?.dispose());
    bool go(double done) {
      if (!mounted || asked != _asked) return false;
      // Every frame on the screen takes time from drawing the pictures.
      if (done - _done.value > .1) _done.value = done;
      return true;
    }

    final state = widget.state;
    try {
      final reel = _pages
          ? await filmPages(
              state.data,
              current: state.page,
              currentName: state.pageName,
              go: go,
            )
          : await filmPage(
              state.data,
              state.page,
              hidden: state.invisibleLayers,
              go: go,
            );
      if (!mounted || asked != _asked) return reel?.dispose();
      setState(() {
        _reel = reel;
        if (reel == null) _problem = 'Auf dieser Seite ist noch nichts.';
      });
      if (reel != null) _play(from: 0);
    } catch (error, stackTrace) {
      talker.warning('Zeitraffer', error, stackTrace);
      if (mounted && asked == _asked) {
        setState(() => _problem = 'Das ließ sich nicht abspielen.');
      }
    }
  }

  void _play({double? from}) {
    _run.duration = Duration(milliseconds: (_length * 1000).round());
    if (_pages) {
      if (from != null) _run.value = from;
      _run.repeat();
    } else {
      _run.forward(from: from ?? (_run.value >= 1 ? 0 : _run.value));
    }
  }

  void _speedChanged() {
    if (_run.isAnimating) _play();
  }

  Future<void> _save() async {
    final reel = _reel;
    if (reel == null || _saving) return;
    setState(() => _saving = true);
    try {
      final bytes = await encodeReel(reel, _length);
      if (!mounted) return;
      final name = sanitizeExportFileName(widget.state.metadata.name);
      await exportFile(
        context: context,
        bytes: bytes,
        mimeType: 'image/gif',
        uniformTypeIdentifier: 'com.compuserve.gif',
        share: false,
        fileName: '$name ${_pages ? 'Daumenkino' : 'Zeitraffer'}.gif',
        label: 'Film',
      );
    } catch (error, stackTrace) {
      talker.warning('Film speichern', error, stackTrace);
      if (mounted) _say(context, 'Der Film ließ sich nicht speichern.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.sizeOf(context);
    final reel = _reel;
    final width = min(720.0, screen.width - 96);
    final height = max(160.0, min(480.0, screen.height * .85 - 330));
    return AlertDialog(
      title: Text(_pages ? 'Daumenkino' : 'Zeitraffer'),
      scrollable: true,
      content: SizedBox(
        width: width,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_count > 1) ...[
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: SegmentedButton<bool>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(value: false, label: Text('Diese Seite')),
                    ButtonSegment(value: true, label: Text('Alle Seiten')),
                  ],
                  selected: {_pages},
                  onSelectionChanged: _saving
                      ? null
                      : (value) {
                          _pages = value.single;
                          _load();
                        },
                ),
              ),
              const SizedBox(height: 12),
            ],
            SizedBox(
              height: height,
              child: Center(
                child: reel == null
                    ? _problem != null
                          ? Text(_problem!)
                          : SizedBox(
                              width: 220,
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  RepaintBoundary(
                                    child: ValueListenableBuilder(
                                      valueListenable: _done,
                                      builder: (_, done, _) =>
                                          LinearProgressIndicator(
                                            value: done,
                                            borderRadius: BorderRadius.circular(
                                              4,
                                            ),
                                          ),
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                  Text(
                                    _pages
                                        ? 'Die Seiten werden gezeichnet'
                                        : 'Die Striche werden sortiert',
                                  ),
                                ],
                              ),
                            )
                    : Semantics(
                        image: true,
                        label: _pages ? 'Daumenkino' : 'Zeitraffer',
                        child: GestureDetector(
                          onTap: () => setState(
                            () => _run.isAnimating ? _run.stop() : _play(),
                          ),
                          child: AspectRatio(
                            aspectRatio: reel.width / reel.height,
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(12),
                              child: RepaintBoundary(
                                child: CustomPaint(
                                  painter: _ReelPainter(reel, _run),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
              ),
            ),
            const SizedBox(height: 8),
            AnimatedBuilder(
              animation: _run,
              builder: (context, _) => Row(
                children: [
                  IconButton(
                    tooltip: _run.isAnimating ? 'Anhalten' : 'Abspielen',
                    onPressed: reel == null
                        ? null
                        : () => setState(
                            () => _run.isAnimating ? _run.stop() : _play(),
                          ),
                    icon: PhosphorIcon(
                      _run.isAnimating
                          ? PhosphorIconsLight.pause
                          : PhosphorIconsLight.play,
                    ),
                  ),
                  Expanded(
                    child: Slider(
                      semanticFormatterCallback: (value) =>
                          '${(value * 100).round()} %',
                      value: _run.value,
                      onChanged: reel == null
                          ? null
                          : (value) {
                              _run.stop();
                              _run.value = value;
                            },
                    ),
                  ),
                ],
              ),
            ),
            if (_pages)
              ExactSlider(
                key: const ValueKey('tempo'),
                header: const Text('Bilder je Sekunde'),
                contentPadding: EdgeInsets.zero,
                value: _speed,
                min: 1,
                max: 24,
                sliderStep: 1,
                fractionDigits: 0,
                defaultValue: 6,
                onChangeEnd: (value) {
                  setState(() => _speed = value);
                  _speedChanged();
                },
              )
            else
              ExactSlider(
                key: const ValueKey('dauer'),
                header: const Text('Dauer in Sekunden'),
                contentPadding: EdgeInsets.zero,
                value: _seconds,
                min: 2,
                max: 30,
                sliderStep: 1,
                fractionDigits: 0,
                defaultValue: 6,
                onChangeEnd: (value) {
                  setState(() => _seconds = value);
                  _speedChanged();
                },
              ),
          ],
        ),
      ),
      actions: [
        SaysWhy(
          reason: reel == null
              ? _problem ?? 'Erst wenn der Film fertig ist'
              : null,
          child: OutlinedButton.icon(
            onPressed: reel == null || _saving ? null : _save,
            icon: AnimatedSwitcher(
              duration: motion(context, 160),
              child: _saving
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const PhosphorIcon(PhosphorIconsLight.export),
            ),
            label: Text(
              _saving ? 'Film wird geschrieben' : 'Als GIF speichern',
            ),
          ),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Fertig'),
        ),
      ],
    );
  }
}

class _ReelPainter extends CustomPainter {
  final Reel reel;
  final Animation<double> run;
  _ReelPainter(this.reel, this.run) : super(repaint: run);

  @override
  void paint(Canvas canvas, Size size) =>
      reel.paint(canvas, size, run.value * reel.length);

  @override
  bool shouldRepaint(_ReelPainter old) => old.reel != reel;
}

/// Colours that go with [start], or those of a photo. Gives back the chosen
/// one. [toBar] takes over a whole group.
Future<Color?> showMatchingColors(
  BuildContext context,
  Color start, {
  required void Function(List<Color> colors) toBar,
}) => openDialog<Color>(
  context: context,
  builder: (_) => _MatchingDialog(start, toBar),
);

class _MatchingDialog extends StatefulWidget {
  final Color start;
  final void Function(List<Color> colors) toBar;
  const _MatchingDialog(this.start, this.toBar);

  @override
  State<_MatchingDialog> createState() => _MatchingDialogState();
}

class _MatchingDialogState extends State<_MatchingDialog> {
  List<Color>? _photo;
  bool _busy = false;
  String? _problem, _taken;

  Future<void> _read() async {
    setState(() {
      _busy = true;
      _problem = null;
    });
    try {
      final file = await SystemFileDialogs.pickFile(
        extensions: const ['png', 'jpg', 'jpeg', 'webp', 'bmp', 'gif'],
      );
      if (file != null) {
        final colors = await colorsOfPhoto(await file.readAsBytes());
        if (mounted) setState(() => _photo = colors);
      }
    } catch (error, stackTrace) {
      talker.warning('Farben aus einem Foto', error, stackTrace);
      if (mounted) {
        setState(() => _problem = 'Dieses Bild lässt sich nicht lesen.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final groups = [
      if (_photo case final photo? when photo.isNotEmpty)
        ('Aus dem Bild', photo),
      ...matchingColors(widget.start),
    ];
    return AlertDialog(
      title: const Text('Passende Farben'),
      scrollable: true,
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (index, (name, colors)) in groups.indexed)
              Appear(
                key: ValueKey(name),
                index: index,
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 14),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(name, style: TextTheme.of(context).labelLarge),
                            const SizedBox(height: 4),
                            Wrap(
                              children: [
                                for (final color in colors)
                                  ColorButton(
                                    color: color,
                                    size: 40,
                                    onTap: () =>
                                        Navigator.of(context).pop(color),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: _taken == name
                            ? 'In der Farbleiste'
                            : 'Alle in die Farbleiste',
                        isSelected: _taken == name,
                        onPressed: () {
                          widget.toBar(colors);
                          setState(() => _taken = name);
                        },
                        icon: PhosphorIcon(
                          _taken == name
                              ? PhosphorIconsLight.check
                              : PhosphorIconsLight.plus,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            OutlinedButton.icon(
              onPressed: _busy ? null : _read,
              icon: const PhosphorIcon(PhosphorIconsLight.image),
              label: Text(_busy ? 'Bild wird gelesen' : 'Aus einem Foto'),
            ),
            if (_problem case final problem?)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  problem,
                  style: TextStyle(color: ColorScheme.of(context).error),
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Schließen'),
        ),
      ],
    );
  }
}
