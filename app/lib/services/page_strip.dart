import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:butterfly/helpers/brightness.dart';
import 'package:butterfly/bloc/document_bloc.dart';
import 'package:butterfly/cubits/editor_controller.dart';
import 'package:butterfly/cubits/transform.dart';
import 'package:butterfly/models/cover.dart';
import 'package:butterfly/models/notes_column.dart';
import 'package:butterfly/models/paper.dart';
import 'package:butterfly/cubits/settings.dart';
import 'package:butterfly/services/logger.dart';
import 'package:butterfly/services/note_export.dart';
import 'package:butterfly/services/page_effects.dart';
import 'package:butterfly/helpers/rect.dart';
import 'package:butterfly/renderers/renderer.dart';
import 'package:butterfly/src/generated/i18n/app_localizations.dart';
import 'package:butterfly/view_painter.dart';
import 'package:butterfly/views/navigator/constants.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_leap/material_leap.dart';
import 'package:material_ui/material_ui.dart';

/// The sheet of a page, or null for an endless surface such as a whiteboard.
Rect? sheetOf(DocumentPage page) => sheetAreaOf(page)?.rect;

/// Areas can be marked on a sheet as well. It stays the same sheet.
Area? sheetAreaOf(DocumentPage page) {
  final paper = isPaper(page.backgrounds);
  if (page.areas.length != 1 && !paper) return null;
  final area =
      page.areas.firstWhereOrNull((e) => e.isInitial) ?? page.areas.firstOrNull;
  if (area == null || !area.isInitial && !paper) return null;
  return area.width > 0 && area.height > 0 ? area : null;
}

/// Counts on from the last numbered sheet. A cover has no number.
String nextPageName(AppLocalizations loc, NoteData data) {
  final names = {for (final e in data.getPagesWithNames()) e.$1};
  for (var i = names.length + 1; i > 0; i--) {
    if (names.contains(loc.pageIndex(i))) return loc.pageIndex(i + 1);
  }
  return loc.pageIndex(names.length + 1);
}

/// The number for a page right behind the open one. Numbers have gaps after a
/// page was removed, so the position in the list is something else.
int? indexBehind(DocumentLoadSuccess state) =>
    switch (state.data.getPageIndex(state.pageName)) {
      final index? => index + 1,
      null => null,
    };

/// Adds a sheet that looks like the current one. Behind the title page it looks
/// like the first sheet.
void addSheet(BuildContext context, {int? index}) {
  final bloc = context.read<DocumentBloc>();
  final state = bloc.state;
  if (state is! DocumentLoadSuccess) return;
  var source = state.page;
  if (isCoverPage(source)) {
    source =
        state.data
            .getPages(true)
            .map(state.data.getPage)
            .nonNulls
            .where((e) => !isCoverPage(e))
            .firstOrNull ??
        source;
  }
  final area = state.currentArea ?? sheetAreaOf(source);
  var backgrounds = source.backgrounds;
  if (NotesColumn.of(source) case (final column, _) when area != null) {
    backgrounds = [
      column.emptySheet(area.rect.size, dark: isDarkPaper(backgrounds)),
    ];
  }
  final loc = AppLocalizations.of(context);
  final details = PageAddedDetails(
    index: index,
    name: nextPageName(loc, state.data),
    initialArea: area == null
        ? null
        : InitialAreaDetails(
            width: area.width,
            height: area.height,
            name: loc.areaIndex(1),
          ),
  );
  bloc.add(
    PagesAdded([details.copyWith(page: details.resolvePage(backgrounds))]),
  );
}

class _Sheet {
  /// Whether its imports are shown dark.
  bool dark = false;
  Uint8List? raw;

  /// The sheet in the coordinates of its own page.
  Rect? rect;
  bool endless = false;
  ui.Image? image;

  /// Half as large each time. A large picture drawn very small would lose
  /// every other line of its paper.
  final _smaller = <ui.Image>[];

  /// The picture for a place that is [width] pixels wide.
  ui.Image? imageFor(double width) {
    var image = this.image;
    if (image == null) return null;
    for (var i = 0; image!.width > 2 * width && image.width > 200; i++) {
      if (i == _smaller.length) {
        final size = Size(image.width / 2, image.height / 2);
        final recorder = ui.PictureRecorder();
        ui.Canvas(recorder).drawImageRect(
          image,
          Offset.zero & (size * 2),
          Offset.zero & size,
          Paint()..filterQuality = FilterQuality.low,
        );
        final picture = recorder.endRecording();
        _smaller.add(
          picture.toImageSync(size.width.ceil(), size.height.ceil()),
        );
        picture.dispose();
      }
      image = _smaller[i];
    }
    return image;
  }

  void dispose() {
    image?.dispose();
    image = null;
    for (final image in _smaller) {
      image.dispose();
    }
    _smaller.clear();
  }
}

/// All sheets of a notebook lying below each other.
///
/// Only the current page is live. Its neighbours are pictures, so scrolling
/// costs next to nothing however full they are. When the view comes to rest on
/// a neighbour, or the pen touches it, that page becomes the current one, at
/// exactly the place where its picture was.
class PageStrip extends ChangeNotifier {
  static const gap = 32.0, _reach = 3;

  final DocumentBloc bloc;
  final EditorController controller;
  final _sheets = <String, _Sheet>{};

  DocumentLoadSuccess? _state;
  List<String> _ids = const [];
  int _index = 0;

  /// Whether the picture of the current page is still as good as the page.
  bool _arriving = false;
  Rect? _current;
  Map<int, Rect> _places = const {};

  Size viewport = Size.zero;
  double pixelRatio = 1;

  /// Set by the canvas, which draws them.
  PageEffects? effects;
  Timer? _rest;
  bool _drawing = false, _disposed = false, _placed = false;
  String? _wanted;

  late final StreamSubscription<EditorViewState> _panels;

  PageStrip(this.bloc, this.controller) {
    var open = controller.viewCubit.state.navigatorEnabled;
    // Opening or closing the panel changes the room for the sheets.
    _panels = controller.viewCubit.stream.listen((state) {
      if (open == state.navigatorEnabled) return;
      open = state.navigatorEnabled;
      if (active) {
        controller.transformCubit.moveConstrained(
          Offset.zero,
          runtime: controller,
        );
      }
    });
  }

  bool get active => _current != null;
  int get index => _index;
  int get count => _ids.length;

  /// Everything that can be scrolled to, around the current page.
  Rect? get bounds {
    var result = _current;
    if (result == null) return null;
    for (final rect in _places.values) {
      result = result!.expandToInclude(rect);
    }
    return result;
  }

  void update(DocumentState state) {
    if (state is! DocumentLoadSuccess) return;
    if (controller.settingsCubit.state.singlePages) {
      _state = _current = null;
      _places = const {};
      return;
    }
    final old = _state;
    _state = state;
    if (old != null && old.pageName != state.pageName) {
      _arriving = true;
      effects?.changedPage();
    }
    if (old == null ||
        !identical(old.data, state.data) ||
        old.pageName != state.pageName) {
      _ids = state.data.getPages(true);
      _index = max(0, _ids.indexOf(state.pageName));
    }
    _current = controller.saveCubit.state.embedding != null || _ids.isEmpty
        ? null
        : sheetOf(state.page);
    _layout();
    _place();
  }

  void _layout() {
    final current = _current;
    if (current == null) {
      _places = const {};
      return;
    }
    final places = <int, Rect>{};
    var bottom = current.bottom, top = current.top;
    Size sizeOf(int i) => _sheets[_ids[i]]?.rect?.size ?? current.size;
    for (var i = _index + 1; i < _ids.length && i <= _index + _reach; i++) {
      final size = sizeOf(i);
      places[i] =
          Offset(current.center.dx - size.width / 2, bottom + gap) & size;
      bottom = places[i]!.bottom;
    }
    for (var i = _index - 1; i >= 0 && i >= _index - _reach; i--) {
      final size = sizeOf(i);
      places[i] =
          Offset(current.center.dx - size.width / 2, top - gap - size.height) &
          size;
      top = places[i]!.top;
    }
    _places = places;
  }

  /// A notebook that is opened for the first time fills the width.
  void _place() {
    final current = _current;
    if (_placed || current == null || viewport.isEmpty) return;
    _placed = true;
    final camera = controller.transformCubit.state;
    if (camera.position != Offset.zero || camera.size != 1) return;
    controller.transformCubit.teleport(
      topOf(current, fitWidth(current)),
      fitWidth(current),
    );
  }

  EdgeInsets get insets => roomForBars(
    controller.settingsCubit.state,
    viewport.width,
    navigator: controller.viewCubit.state.navigatorEnabled,
  );

  double fitWidth(Rect sheet) =>
      ((viewport.width - insets.horizontal) / sheet.width).clamp(.2, 3.0);

  Offset topOf(Rect sheet, double size) => Offset(
    sheet.left -
        max(
              insets.left,
              insets.left +
                  (viewport.width - insets.horizontal - sheet.width * size) / 2,
            ) /
            size,
    sheet.top - insets.top / size,
  );

  /// The page at a place given in the coordinates of the current page.
  int indexAt(Offset position) {
    if (_current == null) return _index;
    var best = _index;
    var distance = _distance(_current!, position.dy);
    for (final MapEntry(:key, :value) in _places.entries) {
      final other = _distance(value, position.dy);
      if (other < distance) (best, distance) = (key, other);
    }
    return best;
  }

  static double _distance(Rect rect, double y) => y < rect.top
      ? rect.top - y
      : y > rect.bottom
      ? y - rect.bottom
      : 0;

  /// Whether enough of the current page is visible to go on working on it.
  bool get _inView {
    final view = controller.transformCubit.state.localToGlobalRect(
      Offset.zero & viewport,
    );
    final seen =
        min(view.bottom, _current!.bottom) - max(view.top, _current!.top);
    return seen > view.height / 4;
  }

  /// Called whenever the camera moved.
  void moved(CameraTransform camera) {
    _rest?.cancel();
    final friction = camera.friction;
    if (active && !controller.isEditingText) {
      final middle = camera.localToGlobal(viewport.center(Offset.zero));
      final target = indexAt(middle);
      if ((target - _index).abs() >= 2) unawaited(makeCurrent(target));
    }
    _rest = Timer(
      Duration(milliseconds: 140 + ((friction?.duration ?? 0) * 1000).round()),
      _resting,
    );
  }

  Future<void> _resting() async {
    if (_disposed || bloc.isClosed) return;
    if (controller.inputCubit.state.pointers.isNotEmpty) {
      _rest = Timer(const Duration(milliseconds: 140), _resting);
      return;
    }
    if (active && !controller.isEditingText && !_inView) {
      final middle = controller.transformCubit.state.localToGlobal(
        viewport.center(Offset.zero),
      );
      await makeCurrent(indexAt(middle));
    }
    if (_disposed || bloc.isClosed) return;
    await bloc.delayedBake(testTransform: true);
    unawaited(_drawPictures());
  }

  /// Makes a neighbour the live page without moving anything on the screen.
  Future<void> makeCurrent(int index) async {
    final state = bloc.state;
    if (index == _index || state is! DocumentLoadSuccess) return;
    final id = _ids.elementAtOrNull(index);
    if (id == null || !_places.containsKey(index) || _wanted == id) return;
    _wanted = id;
    final done = bloc.stream
        .firstWhere((e) => e is DocumentLoadSuccess && e.pageName == id)
        .timeout(const Duration(seconds: 10));
    bloc.add(PageChanged(id));
    try {
      await done;
    } catch (_) {
      // Another page was opened meanwhile, or the note was closed.
    } finally {
      if (_wanted == id) _wanted = null;
    }
  }

  /// How far the page that is being opened lies from the current one. Null if
  /// it was not reached by scrolling.
  Offset? shiftTo(String id, DocumentPage page) {
    if (_wanted != id) return null;
    final place = _places[_ids.indexOf(id)], own = sheetOf(page);
    return place == null || own == null
        ? null
        : place.topCenter - own.topCenter;
  }

  /// Takes a picture of the current page, which is about to be a neighbour.
  void keepCurrent() {
    final state = bloc.state;
    final rect = _current;
    if (state is! DocumentLoadSuccess || rect == null) return;
    if (controller.rendererCubit.renderedPage != state.pageName) return;
    final scale = _scaleOf(rect);
    // Pages of a PDF are only loaded while they can be seen, and only as sharp
    // as the zoom needs. A picture without them or with blurred ones is not
    // kept, the sheet is drawn again on its own.
    final complete = controller.rendererCubit.renderers.every(
      (e) => switch (e) {
        PdfRenderer(:final image, :final rect) =>
          image != null &&
              max(image.width, image.height) >=
                  .7 * min(rect.longestSide * scale, 1200),
        ImageRenderer(:final image) => image != null,
        _ => true,
      },
    );
    if (!complete && _sheets[state.pageName]?.image != null) return;
    try {
      final recorder = ui.PictureRecorder();
      ViewPainter(
        state.data,
        state.page,
        state.info,
        currentArea: sheetAreaOf(state.page),
        invisibleLayers: state.invisibleLayers,
        cameraViewport: controller.rendererCubit.state.cameraViewport.unbake(
          rendererStates: const {},
        ),
        transform: CameraTransform(scale, rect.topLeft, 1),
      ).paint(ui.Canvas(recorder)..scale(scale), rect.size);
      final picture = recorder.endRecording();
      final sheet = _sheets[state.pageName] ??= _Sheet();
      sheet
        ..dispose()
        ..rect = rect
        // The stored page is written during the change. Take it as it is then.
        ..raw = complete ? null : Uint8List(0)
        ..image = picture.toImageSync(
          (rect.width * scale).ceil(),
          (rect.height * scale).ceil(),
        );
      picture.dispose();
    } catch (error, stackTrace) {
      talker.warning('Bild der Seite', error, stackTrace);
    }
  }

  /// Lets the current sheet leave the screen: turned over, or crumpled if it
  /// was [removed]. Call this after [keepCurrent].
  void leaveCurrent({bool removed = false, bool forward = true}) {
    final effects = this.effects, state = bloc.state;
    final rect = _current, camera = controller.transformCubit.state;
    if (effects == null || rect == null || camera.rotation != 0) return;
    if (state is! DocumentLoadSuccess) return;
    final image = _sheets[state.pageName]?.image;
    final place = camera.globalToLocalRect(rect);
    if (image == null || !place.overlaps(Offset.zero & viewport)) return;
    effects.leave(
      image,
      place,
      removed: removed,
      forward: forward,
      back:
          state.page.backgrounds.firstOrNull?.defaultColor.toColor() ??
          Colors.white,
    );
  }

  double _scaleOf(Rect rect) =>
      (viewport.width * pixelRatio).clamp(700.0, 1700.0) / rect.width;

  /// Draws the neighbours while nothing else happens.
  Future<void> _drawPictures() async {
    if (_drawing || _disposed) return;
    _drawing = true;
    try {
      while (true) {
        final state = _state;
        if (_disposed || state == null || !active) return;
        _forgetDistant();
        String? next;
        for (final offset in const [1, -1, 2, -2]) {
          final index = _index + offset;
          if (index < 0 || index >= _ids.length) continue;
          final id = _ids[index];
          final raw = state.data.getRawPage(id);
          final sheet = _sheets[id];
          if (sheet?.image != null) sheet!.raw ??= raw;
          // The archive may hand out the same content as a new list each time.
          if (raw != null &&
              (sheet?.dark != hasDarkImports(state.info) ||
                  !identical(sheet?.raw, raw) &&
                      !listEquals(sheet?.raw, raw))) {
            next = id;
            break;
          }
        }
        if (next == null) return;
        if (controller.inputCubit.state.pointers.isNotEmpty ||
            SchedulerBinding.instance.transientCallbackCount > 0) {
          await Future<void>.delayed(const Duration(milliseconds: 300));
          continue;
        }
        await _draw(state, next);
      }
    } catch (error, stackTrace) {
      talker.warning('Bilder der Seiten', error, stackTrace);
    } finally {
      _drawing = false;
    }
  }

  Future<void> _draw(DocumentLoadSuccess state, String id) async {
    final raw = state.data.getRawPage(id)!;
    final sheet = _sheets[id] ??= _Sheet();
    final page = raw.length > 60000
        ? await compute(_decode, raw)
        : _decode(raw);
    if (_disposed) return;
    sheet
      ..raw = raw
      ..dark = hasDarkImports(state.info);
    if (page == null) return;
    final rect = sheetOf(page);
    final image = await drawPage(
      state.data,
      page,
      scaleFor: _scaleOf,
      invisibleLayers: const {},
      info: state.info,
    );
    if (_disposed || _sheets[id] != sheet || !identical(sheet.raw, raw)) {
      image.dispose();
      return;
    }
    sheet
      ..dispose()
      ..endless = rect == null
      ..rect = rect
      ..image = image;
    _layout();
    notifyListeners();
  }

  void _forgetDistant() {
    _sheets.removeWhere((id, sheet) {
      final index = _ids.indexOf(id);
      if (index >= 0 && (index - _index).abs() <= _reach) return false;
      sheet.dispose();
      return true;
    });
  }

  /// Shows page [index] from its top.
  void go(int index) {
    final id = _ids.elementAtOrNull(index);
    if (id == null || index < 0 || index == _index) return;
    bloc.add(PageChanged(id));
  }

  /// Where to look when a page is opened from a list: at its top, as large as
  /// before.
  ({Offset position, double size})? cameraFor(DocumentPage page) {
    final rect = sheetOf(page);
    if (!active || rect == null || viewport.isEmpty) return null;
    final size = controller.transformCubit.state.size;
    return (position: topOf(rect, size), size: size);
  }

  /// Shows the picture of the current page until its PDF is loaded, so that
  /// nothing disappears when a neighbour is written on. False if there is none.
  bool paintArriving(Canvas canvas, {required bool complete}) {
    if (complete) _arriving = false;
    final rect = _current;
    if (!_arriving || rect == null) return false;
    final image = _sheets[_ids.elementAtOrNull(_index)]?.imageFor(
      rect.width * controller.transformCubit.state.size * pixelRatio,
    );
    if (image == null) return false;
    canvas.drawImageRect(
      image,
      Offset.zero & Size(image.width.toDouble(), image.height.toDouble()),
      rect,
      Paint()..filterQuality = FilterQuality.medium,
    );
    return true;
  }

  /// Paints the neighbours, and the current page as long as it is [loading].
  void paint(Canvas canvas, ColorScheme colors, {required bool loading}) {
    final paint = Paint()..filterQuality = FilterQuality.medium;
    void sheet(int index, Rect rect) {
      canvas.drawRect(
        rect.shift(const Offset(0, 3)).inflate(1),
        Paint()
          ..color = const Color(0x33000000)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
      );
      canvas.drawRect(rect, Paint()..color = colors.surface);
      final picture = _sheets[_ids[index]];
      final image = picture?.imageFor(
        rect.width * controller.transformCubit.state.size * pixelRatio,
      );
      if (image == null) return;
      final size = Size(image.width.toDouble(), image.height.toDouble());
      final fitted = applyBoxFit(BoxFit.contain, size, rect.size);
      canvas.drawImageRect(
        image,
        Offset.zero & size,
        picture!.endless
            ? Alignment.center.inscribe(fitted.destination, rect)
            : rect,
        paint,
      );
    }

    final view = canvas.getLocalClipBounds();
    for (final MapEntry(:key, :value) in _places.entries) {
      if (value.overlaps(view)) sheet(key, value);
    }
    if (loading && _current != null) sheet(_index, _current!);
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_panels.cancel());
    _rest?.cancel();
    for (final sheet in _sheets.values) {
      sheet.dispose();
    }
    _sheets.clear();
    super.dispose();
  }
}

DocumentPage? _decode(Uint8List raw) {
  try {
    return DocumentPage.fromJson(
      jsonDecode(utf8.decode(raw)) as Map<String, dynamic>,
    );
  } catch (_) {
    return null;
  }
}

/// What the bars around the page cover in a window that is [width] wide.
EdgeInsets roomForBars(
  ButterflySettings settings,
  double width, {
  bool navigator = false,
}) {
  final wide = width >= LeapBreakpoints.expanded;
  final panel =
      (wide && (settings.navigationRail || navigator)
          ? kNavigationRailWidth
          : 0.0) +
      (wide && navigator ? kNavigatorDrawerWidth : 0.0);
  final tools = width >= LeapBreakpoints.compact
      ? (settings.toolbarSize.size + 4) * settings.toolbarRows + 8
      : 0.0;
  return EdgeInsets.fromLTRB(
    16 +
        (settings.navigatorPosition == .left ? panel : 0) +
        (settings.dock == .left ? tools : 0),
    72,
    16 +
        (settings.navigatorPosition == .right ? panel : 0) +
        (settings.dock == .right ? tools : 0),
    72,
  );
}
