import 'package:butterfly/widgets/feel.dart';

import 'dart:async';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:butterfly/api/file_system.dart';
import 'package:butterfly/api/open.dart';
import 'package:butterfly/bloc/document_bloc.dart';
import 'package:butterfly/dialogs/art.dart';
import 'package:butterfly/cubits/editor_controller.dart';
import 'package:butterfly/services/drive_sync.dart';
import 'package:butterfly/services/logger.dart';
import 'package:butterfly/services/note_export.dart';
import 'package:butterfly/views/main.dart';
import 'package:butterfly/views/note_links.dart';
import 'package:butterfly/widgets/look.dart';
import 'package:butterfly/widgets/motion.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:lw_file_system/lw_file_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:butterfly/widgets/symbol.dart';

/// A page that is shown beside the one that is written on.
class const PeekTarget({
  /// Without a path it is a page of the note that is open.
  final String? path,
  final String? page,

  /// A picture to draw from, instead of a page.
  final ui.Image? picture,
});

/// Stays while other notes are opened, like a sheet left on the desk.
final pagePeek = ValueNotifier<PeekTarget?>(null);

/// Asks for a picture and leaves it beside the paper to draw from.
Future<void> choosePictureBeside(BuildContext context) async {
  final picture = await pickPicture(context, longest: 2000);
  if (picture == null) return;
  final old = pagePeek.value?.picture;
  pagePeek.value = PeekTarget(picture: picture);
  if (old != null) Future.delayed(const Duration(seconds: 1), old.dispose);
}

String _nameOf(String path) =>
    path.split('/').last.replaceFirst(RegExp(r'\.bfly$'), '');

/// Asks which note to show in the small window.
Future<void> choosePagePeek(BuildContext context) async {
  final system = context.read<ButterflyFileSystem>().buildDocumentSystem();
  final own = context
      .read<EditorController>()
      .saveCubit
      .state
      .location
      .pathWithoutLeadingSlash;
  final state = context.read<DocumentBloc>().state;
  final notes = (await noteFiles(system))
      .map((e) => e.replaceFirst(RegExp('^/+'), ''))
      .where((e) => e != own);
  if (!context.mounted) return;
  final pages = state is DocumentLoadSuccess
      ? state.data.getPagesWithNames()
      : const <(String, String)>[];
  final current = state is DocumentLoadSuccess ? state.pageName : null;
  final target = await openDialog<PeekTarget>(
    context: context,
    builder: (context) => SimpleDialog(
      title: const Text('Seite daneben zeigen'),
      children: [
        if (pages.length > 1) const _Heading('In dieser Notiz'),
        for (final (name, id) in pages)
          if (id != current)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, PeekTarget(page: id)),
              child: ListTile(
                leading: const PhosphorIcon(PhosphorIconsLight.file),
                title: Text(name),
              ),
            ),
        if (notes.isNotEmpty) const _Heading('Andere Notizen'),
        for (final note in notes)
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, PeekTarget(path: note)),
            child: ListTile(
              leading: const PhosphorIcon(PhosphorIconsLight.notebook),
              title: Text(_nameOf(note)),
              subtitle: note.contains('/')
                  ? Text(note.substring(0, note.lastIndexOf('/')))
                  : null,
            ),
          ),
        if (pages.length < 2 && notes.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 24, vertical: 8),
            child: Text(
              'Hier gibt es noch keine andere Seite und keine andere Notiz.',
            ),
          ),
      ],
    ),
  );
  if (target != null) pagePeek.value = target;
}

class const _Heading(final String text) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(24, 12, 24, 4),
    child: Text(
      text,
      style: TextTheme.of(context).labelLarge
          ?.copyWith(color: ColorScheme.of(context).primary),
    ),
  );
}

/// The small window above the page.
class PagePeekLayer extends StatelessWidget {
  const PagePeekLayer({super.key});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: pagePeek,
    builder: (context, target, _) => target == null
        ? const SizedBox.shrink()
        : LayoutBuilder(
            builder: (context, constraints) =>
                _PeekWindow(target: target, room: constraints.biggest),
          ),
  );
}

class _PeekWindow extends StatefulWidget {
  final PeekTarget target;
  final Size room;
  const _PeekWindow({required this.target, required this.room});

  @override
  State<_PeekWindow> createState() => _PeekWindowState();
}

class _PeekWindowState extends State<_PeekWindow> with WidgetsBindingObserver {
  static const _smallest = Size(220, 200);

  /// Height of the title and the buttons.
  static const _bars = 96.0;
  static Offset? _lastPosition;
  static Size _lastSize = const Size(340, 440);

  late Offset _position =
      _lastPosition ?? Offset(widget.room.width - _lastSize.width - 96, 88);
  final _view = TransformationController();

  NoteData? _note;
  List<(String, String)> _pages = const [];
  String? _page;
  ui.Image? _image;
  Object? _drawn;
  bool _failed = false, _drawing = false, _again = false;

  /// Shows the light and dark of a picture, or whether it is balanced.
  bool _grey = false, _mirrored = false;
  Timer? _wait;
  late final StreamSubscription<DocumentState> _edits;
  StreamSubscription<void>? _files;

  bool get _isPicture => widget.target.picture != null;
  bool get _isOwn => widget.target.path == null && !_isPicture;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _page = widget.target.page;
    _edits = context.read<DocumentBloc>().stream.listen((_) {
      if (_isOwn) _later();
    });
    _files = context.read<DriveSync?>()?.filesChanged.listen((_) {
      if (!_isOwn) unawaited(_load());
    });
    // The size of the screen is only known after the first frame.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_load());
    });
  }

  @override
  void didUpdateWidget(_PeekWindow old) {
    super.didUpdateWidget(old);
    if (identical(old.target, widget.target)) return;
    _page = widget.target.page;
    _note = null;
    unawaited(_load());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Another program may have changed the note in the meantime.
    if (state == AppLifecycleState.resumed && !_isOwn) unawaited(_load());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _wait?.cancel();
    unawaited(_edits.cancel());
    unawaited(_files?.cancel());
    _image?.dispose();
    _view.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final target = widget.target, path = target.path;
    if (target.picture case final picture?) {
      final old = _image;
      setState(() {
        _image = picture.clone();
        _failed = _grey = _mirrored = false;
        _view.value = Matrix4.identity();
      });
      old?.dispose();
      return;
    }
    try {
      if (path != null) {
        final system = context
            .read<ButterflyFileSystem>()
            .buildDocumentSystem();
        final found = resolveNoteLink(path, await noteFiles(system));
        final asset = found == null ? null : await system.getAsset(found);
        final file = asset is FileSystemFile<NoteFile> ? asset.data : null;
        final note = file == null || file.isEncrypted() ? null : file.load();
        if (!mounted || !identical(target, widget.target)) return;
        if (note == null) return setState(() => _failed = true);
        _note = note;
      }
      await _draw();
    } catch (error, stackTrace) {
      talker.warning('Seite daneben', error, stackTrace);
      if (mounted) setState(() => _failed = true);
    }
  }

  /// After a change it waits until nothing was written for a moment.
  void _later() {
    _wait?.cancel();
    _wait = Timer(const Duration(milliseconds: 700), () {
      if (!mounted) return;
      final input = context.read<EditorController>().inputCubit;
      input.state.pointers.isEmpty ? unawaited(_draw()) : _later();
    });
  }

  Future<void> _draw() async {
    if (_isPicture) return;
    if (_drawing) {
      _again = true;
      return;
    }
    _drawing = true;
    try {
      do {
        _again = false;
        await _drawOnce();
      } while (_again && mounted);
    } finally {
      _drawing = false;
    }
  }

  Future<void> _drawOnce() async {
    final state = context.read<DocumentBloc>().state;
    if (_isOwn && state is! DocumentLoadSuccess) return;
    final note = _isOwn ? (state as DocumentLoadSuccess).data : _note;
    if (note == null) return;
    final pages = note.getPagesWithNames();
    // The page may have been deleted.
    var id = _page;
    if (!pages.any((e) => e.$2 == id)) id = pages.firstOrNull?.$2;
    final page = _isOwn && state is DocumentLoadSuccess && state.pageName == id
        ? state.page
        : id == null
        ? null
        : note.getPage(id);
    if (page == null) return setState(() => _failed = true);
    final look = (id, page, note.getInfo());
    if (_drawn == look && _image != null) return;
    final width = _lastSize.width * MediaQuery.devicePixelRatioOf(context) * 2;
    final image = await drawPage(
      note,
      page,
      // Sharp enough to look closer, small enough to stay out of the way.
      scaleFor: (bounds) =>
          min(width / bounds.width, 2600 / bounds.longestSide),
    );
    if (!mounted) return image.dispose();
    final old = _image;
    final turned = id != _page || _drawn == null;
    setState(() {
      _pages = pages;
      _page = id;
      _image = image;
      _drawn = look;
      _failed = false;
      if (turned) _fillWidth(image);
    });
    // The old picture is still on the screen until the next frame.
    WidgetsBinding.instance.addPostFrameCallback((_) => old?.dispose());
  }

  /// A whole sheet would be too small to read. Pinching still shows it.
  void _fillWidth(ui.Image image) {
    final width = max(_smallest.width, _lastSize.width);
    final height = max(_smallest.height, _lastSize.height) - _bars;
    final whole = min(width / image.width, height / image.height);
    final zoom = (width / (image.width * whole)).clamp(1.0, 3.0);
    _view.value = Matrix4.identity()
      ..translateByDouble(width * (1 - zoom) / 2, 0, 0, 1)
      ..scaleByDouble(zoom, zoom, 1, 1);
  }

  void _turn(int by) {
    final index = _pages.indexWhere((e) => e.$2 == _page) + by;
    if (index < 0 || index >= _pages.length) return;
    setState(() => _page = _pages[index].$2);
    _drawn = null;
    unawaited(_draw());
  }

  void _open() {
    final page = _page, path = widget.target.path;
    if (path == null) {
      if (page != null) context.read<DocumentBloc>().add(PageChanged(page));
      return;
    }
    if (page != null) ProjectPage.openAt(path, page);
    unawaited(openFile(context, false, AssetLocation.local(path)));
  }

  @override
  Widget build(BuildContext context) {
    final room = widget.room, colors = ColorScheme.of(context);
    final size = Size(
      _lastSize.width.clamp(min(_smallest.width, room.width), room.width),
      _lastSize.height.clamp(min(_smallest.height, room.height), room.height),
    );
    final position = Offset(
      _position.dx.clamp(0, max(0, room.width - size.width)),
      _position.dy.clamp(0, max(0, room.height - size.height)),
    );
    final index = _pages.indexWhere((e) => e.$2 == _page);
    final image = _image;
    final title = [
      if (_isPicture) 'Vorlage',
      if (widget.target.path case final path?) _nameOf(path),
      if (index >= 0) _pages[index].$1,
    ].join(' · ');
    return Stack(
      children: [
        Positioned.fromRect(
          rect: position & size,
          child: Appear(
            index: 0,
            child: GlassCard(
              margin: EdgeInsets.zero,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              child: Column(
                children: [
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onPanUpdate: (details) => setState(
                      () =>
                          _lastPosition = _position = position + details.delta,
                    ),
                    child: SizedBox(
                      height: 48,
                      child: Row(
                        children: [
                          const SizedBox(width: 14),
                          Expanded(
                            child: Text(
                              title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextTheme.of(context).titleSmall,
                            ),
                          ),
                          if (!_isPicture)
                            SaysWhy(
                              reason: index < 0
                                  ? 'Diese Seite gibt es nicht mehr'
                                  : null,
                              child: IconButton(
                                icon: const PhosphorIcon(
                                  PhosphorIconsLight.arrowSquareOut,
                                ),
                                tooltip: 'Diese Seite öffnen',
                                onPressed: index < 0 ? null : _open,
                              ),
                            ),
                          IconButton(
                            icon: const PhosphorIcon(PhosphorIconsLight.x),
                            tooltip: 'Schließen',
                            onPressed: () => pagePeek.value = null,
                          ),
                        ],
                      ),
                    ),
                  ),
                  Expanded(
                    child: ColoredBox(
                      color: colors.surfaceDim,
                      child: _failed
                          ? const Center(
                              child: Padding(
                                padding: EdgeInsets.all(16),
                                child: Text(
                                  'Diese Seite lässt sich nicht zeigen. Sie '
                                  'wurde gelöscht oder ist verschlüsselt.',
                                  textAlign: TextAlign.center,
                                ),
                              ),
                            )
                          : image == null
                          ? const Skeleton()
                          : InteractiveViewer(
                              transformationController: _view,
                              maxScale: 6,
                              child: Center(
                                child: Semantics(
                                  image: true,
                                  label: title,
                                  child: ViewedPicture(
                                    image,
                                    grey: _isPicture && _grey,
                                    mirrored: _isPicture && _mirrored,
                                  ),
                                ),
                              ),
                            ),
                    ),
                  ),
                  SizedBox(
                    height: 48,
                    child: Row(
                      children: [
                        if (_isPicture) ...[
                          IconButton(
                            icon: const PhosphorIcon(
                              PhosphorIconsLight.circleHalf,
                            ),
                            tooltip: 'Nur Hell und Dunkel',
                            isSelected: _grey,
                            onPressed: () => setState(() => _grey = !_grey),
                          ),
                          IconButton(
                            icon: const PhosphorIcon(
                              PhosphorIconsLight.flipHorizontal,
                            ),
                            tooltip: 'Spiegeln',
                            isSelected: _mirrored,
                            onPressed: () =>
                                setState(() => _mirrored = !_mirrored),
                          ),
                        ] else ...[
                          IconButton(
                            icon: const PhosphorIcon(
                              PhosphorIconsLight.caretLeft,
                            ),
                            tooltip: 'Vorige Seite',
                            onPressed: index > 0 ? () => _turn(-1) : null,
                          ),
                          if (index >= 0)
                            Text(
                              '${index + 1} / ${_pages.length}',
                              style: TextStyle(color: colors.onSurfaceVariant),
                            ),
                          IconButton(
                            icon: const PhosphorIcon(
                              PhosphorIconsLight.caretRight,
                            ),
                            tooltip: 'Nächste Seite',
                            onPressed: index >= 0 && index < _pages.length - 1
                                ? () => _turn(1)
                                : null,
                          ),
                        ],
                        const Spacer(),
                        IconButton(
                          icon: PhosphorIcon(
                            _isPicture
                                ? PhosphorIconsLight.image
                                : PhosphorIconsLight.list,
                          ),
                          tooltip: _isPicture
                              ? 'Anderes Bild wählen'
                              : 'Andere Seite wählen',
                          onPressed: () => _isPicture
                              ? choosePictureBeside(context)
                              : choosePagePeek(context),
                        ),
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onPanUpdate: (details) => setState(() {
                            _lastPosition = _position = position;
                            _lastSize = Size(
                              max(_smallest.width, size.width) +
                                  details.delta.dx,
                              max(_smallest.height, size.height) +
                                  details.delta.dy,
                            );
                          }),
                          onPanEnd: (_) {
                            // Drawn anew for the larger window.
                            _drawn = null;
                            unawaited(_draw());
                          },
                          child: Tooltip(
                            message: 'Größe ändern',
                            child: MouseRegion(
                              cursor: SystemMouseCursors.resizeDownRight,
                              child: SizedBox.square(
                                dimension: 44,
                                child: PhosphorIcon(
                                  PhosphorIconsLight.notches,
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
