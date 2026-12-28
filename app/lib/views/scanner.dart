import 'package:butterfly/widgets/feel.dart';

import 'dart:async';
import 'dart:math';

import 'package:butterfly/widgets/motion.dart';
import 'package:butterfly/views/page_code.dart';
import 'package:butterfly/services/page_code.dart';
import 'package:butterfly/api/open.dart';
import 'package:butterfly/bloc/document_bloc.dart';
import 'package:butterfly/cubits/editor_controller.dart';
import 'package:butterfly/dialogs/photo_editor.dart';
import 'package:butterfly/models/paper.dart';
import 'package:butterfly/services/logger.dart';
import 'package:butterfly/services/photo.dart';
import 'package:butterfly/views/scanner_live.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:butterfly/widgets/symbol.dart';

class ScannedSheet {
  final Uint8List bytes;
  final String extension;
  final int width, height;
  final ScanLook look;

  /// The photo it was cut from, to change that later.
  final Uint8List? photo;
  final Corners corners;
  final int quarterTurns;
  const ScannedSheet(
    this.bytes,
    this.extension,
    this.width,
    this.height,
    this.look, {
    this.photo,
    this.corners = Corners.full,
    this.quarterTurns = 0,
  });

  static Future<ScannedSheet> of(PhotoEdit edit, {Uint8List? photo}) async {
    final file = await compute(_encode, edit.result);
    return ScannedSheet(
      file.bytes,
      file.extension,
      edit.result.width,
      edit.result.height,
      edit.look,
      photo: photo,
      corners: edit.corners,
      quarterTurns: edit.quarterTurns,
    );
  }

  String get source => UriData.fromBytes(
    bytes,
    mimeType: extension == 'png' ? 'image/png' : 'image/jpeg',
  ).toString();

  /// The picture as large as possible in the middle of [area].
  ImageElement toElement(Rect area) {
    final scale = min(area.width / width, area.height / height);
    return PadElement.image(
      id: createUniqueId(),
      source: source,
      width: width.toDouble(),
      height: height.toDouble(),
      constraints: ElementConstraints.scaled(scaleX: scale, scaleY: scale),
      position: Point(
        area.center.dx - width * scale / 2,
        area.center.dy - height * scale / 2,
      ),
    ) as ImageElement;
  }

  /// A page of its own to write on, A4 like most paper.
  DocumentPage toPage(String name) {
    final paper = Paper(
      size: AreaSizePreset.a4,
      ruling: PaperRuling.blank,
      landscape: width > height,
      dark: look == ScanLook.dark,
    );
    final area = paper.toArea(name);
    return DocumentPage(
      backgrounds: [paper.toBackground()],
      areas: [area],
      layers: [
        DocumentLayer(
          id: createUniqueId(),
          content: [toElement(Rect.fromLTWH(0, 0, area.width, area.height))],
        ),
      ],
    );
  }
}

({Uint8List bytes, String extension}) _encode(Pixels pixels) => pixels.encode();

typedef ScanResult = ({List<ScannedSheet> sheets, bool asPages});

/// Photographs one sheet after the other, or takes photos that exist already.
class ScannerPage extends StatefulWidget {
  /// Only looks for the code on a printed sheet and returns it.
  final bool codeOnly;

  /// No page is open that a sheet could be put on.
  final bool pagesOnly;
  const ScannerPage({super.key, this.codeOnly = false, this.pagesOnly = false});

  @override
  State<ScannerPage> createState() => _ScannerPageState();
}

class _ScannerPageState extends State<ScannerPage> with WidgetsBindingObserver {
  final _sheets = <ScannedSheet>[];
  List<CameraDescription> _cameras = const [];
  CameraController? _controller;
  String? _message;
  bool _busy = true, _light = false, _starting = false;

  /// The message says that a sheet was cut out.
  bool _cut = false;

  /// Turned off for good once the device turned out to have no light.
  bool _hasLight = true;
  Offset? _focus;
  final _picture = GlobalKey();
  late final _live = LiveSheet(
    boundary: _picture,
    onSteady: _shoot,
    onCode: (code) {
      if (mounted && '$_code' != '$code') _found(code);
    },
  );

  /// The page the sheet in view was printed from.
  PageCode? _code;

  void _found(PageCode code) {
    if (!widget.codeOnly) return setState(() => _code = code);
    if (ModalRoute.of(context)?.isCurrent == true) {
      _code = code;
      Navigator.of(context).pop(code);
    }
  }

  Future<void> _openCode(PageCode code) async {
    if (await openPageCode(context, code) || !mounted) return;
    setState(() {
      _code = null;
      _message = 'Das Notizbuch „${code.name}“ ist nicht auf diesem Gerät.';
    });
  }

  /// Kept until the app is closed, like the look of the last sheet.
  static bool _automatic = true;
  static ScanLook _look = ScanLook.document;
  Timer? _focusTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _live.automatic = _automatic && !widget.codeOnly;
    _findCamera();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _focusTimer?.cancel();
    _noteTimer?.cancel();
    _live.dispose();
    _controller?.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final controller = _controller;
    if (state == AppLifecycleState.resumed) {
      if (controller == null && _cameras.isNotEmpty) _start(_cameras.first);
    } else if (state == AppLifecycleState.paused && controller != null) {
      _live.stop();
      setState(() => _controller = null);
      controller.dispose();
    }
  }

  Future<void> _findCamera() async {
    try {
      final cameras = await availableCameras();
      _cameras = [
        ...cameras.where((e) => e.lensDirection == CameraLensDirection.back),
        ...cameras.where((e) => e.lensDirection != CameraLensDirection.back),
      ];
    } catch (error) {
      talker.info('Keine Kamera: $error');
    }
    if (!mounted) return;
    if (_cameras.isEmpty) {
      setState(() {
        _busy = false;
        _message = 'Keine Kamera gefunden. Wähl stattdessen Fotos aus.';
      });
    } else {
      await _start(_cameras.first);
    }
  }

  Future<void> _start(CameraDescription camera) async {
    if (_starting) return;
    _starting = true;
    setState(() => _busy = true);
    _live.stop();
    final old = _controller;
    _controller = null;
    await old?.dispose();
    final controller = CameraController(
      camera,
      ResolutionPreset.max,
      enableAudio: false,
    );
    String? message;
    try {
      await controller.initialize();
      if (_light) await _setLight(controller, true);
    } catch (error, stackTrace) {
      talker.warning('Kamera', error, stackTrace);
      message = error is CameraException && error.code.contains('Denied')
          ? 'Inkaro darf die Kamera nicht benutzen. Erlaube es in den '
                'Einstellungen des Geräts.'
          : 'Die Kamera lässt sich nicht öffnen.';
    }
    _starting = false;
    if (!mounted || message != null) {
      await controller.dispose();
      if (!mounted) return;
    }
    setState(() {
      _controller = message == null
          ? (controller..addListener(_cameraChanged))
          : null;
      _message = message;
      _busy = false;
    });
    if (message == null) _live.start();
  }

  Future<void> _setLight(CameraController controller, bool on) async {
    try {
      await controller.setFlashMode(on ? FlashMode.torch : FlashMode.off);
    } catch (_) {
      _noLight();
    }
  }

  void _noLight() {
    if (!mounted) return;
    setState(() {
      _light = false;
      _hasLight = false;
      _message = 'Dieses Gerät hat kein Licht.';
    });
  }

  /// Android reports a missing light only afterwards, as an error of the
  /// camera, which itself goes on working.
  void _cameraChanged() {
    final controller = _controller;
    if (controller != null && controller.value.hasError && _light) _noLight();
  }

  /// Sharpens and exposes for the tapped place.
  Future<void> _focusOn(CameraController controller, Offset place) async {
    _focusTimer?.cancel();
    _focusTimer = Timer(const Duration(seconds: 1), () {
      if (mounted) setState(() => _focus = null);
    });
    setState(() => _focus = place);
    try {
      if (controller.value.focusPointSupported) {
        await controller.setFocusPoint(place);
      }
      if (controller.value.exposurePointSupported) {
        await controller.setExposurePoint(place);
      }
    } catch (error) {
      talker.info('Scharfstellen: $error');
    }
  }

  Widget _buildPreview(CameraController controller) => Stack(
    children: [
      RepaintBoundary(key: _picture, child: CameraPreview(controller)),
      Positioned.fill(child: LiveFrame(_live)),
      Positioned.fill(
        child: LayoutBuilder(
          builder: (context, box) => GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: (details) => _focusOn(
              controller,
              Offset(
                (details.localPosition.dx / box.maxWidth).clamp(0, 1),
                (details.localPosition.dy / box.maxHeight).clamp(0, 1),
              ),
            ),
            child: Stack(
              children: [
                if (_focus case final focus?)
                  Positioned(
                    left: focus.dx * box.maxWidth - 32,
                    top: focus.dy * box.maxHeight - 32,
                    child: Container(
                      width: 64,
                      height: 64,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 2),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
      if (_code case final code?)
        Positioned(
          left: 12,
          right: 12,
          top: 12,
          child: Center(
            child: Appear(
              index: 0,
              child: FilledButton.icon(
                onPressed: () => _openCode(code),
                icon: const PhosphorIcon(PhosphorIconsLight.qrCode),
                label: Text('${code.name}, ${code.page} öffnen'),
              ),
            ),
          ),
        ),
      Positioned(
        left: 12,
        right: 12,
        bottom: 12,
        child: Center(
          child: ListenableBuilder(
            listenable: _live,
            builder: (context, _) => _busy
                ? const ScanNote('Schneide das Blatt aus …', busy: true)
                : ScanNote(
                    _message ??
                        (widget.codeOnly
                            ? 'Halte den QR-Code des Ausdrucks ins Bild.'
                            : null) ??
                        (_live.state == LiveState.found && !_automatic
                            ? 'Blatt erkannt. Jetzt auslösen.'
                            : _live.state.text),
                    good:
                        _cut ||
                        _message == null &&
                            (_live.state == LiveState.found ||
                                _live.state == LiveState.taken),
                  ),
          ),
        ),
      ),
    ],
  );

  Future<void> _shoot() async {
    final controller = _controller;
    if (controller == null || _busy || !mounted) return;
    // Neither while another page lies on top nor for the same sheet again.
    if (ModalRoute.of(context)?.isCurrent == false) return;
    _live.taken();
    setState(() {
      _busy = true;
      _message = null;
      _cut = false;
    });
    Uint8List? bytes;
    try {
      bytes = await (await controller.takePicture()).readAsBytes();
    } catch (error, stackTrace) {
      talker.error('Foto', error, stackTrace);
      if (mounted) setState(() => _message = 'Das Foto ist nicht gelungen.');
    }
    if (bytes != null) await _add([bytes]);
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _pick() async {
    setState(() => _busy = true);
    try {
      final files = await importFiles(context, types: [AssetFileType.image]);
      await _add([for (final file in files) file.$1]);
    } catch (error, stackTrace) {
      talker.error('Fotos auswählen', error, stackTrace);
      _message = 'Die Fotos ließen sich nicht öffnen.';
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _add(List<Uint8List> photos) async {
    for (final (index, bytes) in photos.indexed) {
      Pixels pixels;
      try {
        pixels = await Pixels.decode(bytes);
      } catch (error, stackTrace) {
        talker.warning('Foto nicht lesbar', error, stackTrace);
        if (mounted) setState(() => _message = 'Ein Foto ist nicht lesbar.');
        continue;
      }
      // The photo is much sharper than the preview.
      final code = await findPageCode(pixels.rgba, pixels.width, pixels.height);
      if (!mounted) return;
      if (code != null) _found(code);
      if (widget.codeOnly) {
        if (code != null) return;
        setState(() => _message = 'Auf dem Foto ist kein QR-Code von Inkaro.');
        continue;
      }
      SheetOnPhoto? found;
      try {
        found = await searchSheet(pixels);
      } catch (error, stackTrace) {
        talker.warning('Blattsuche', error, stackTrace);
      }
      if (!mounted) return;
      PhotoEdit? edit;
      final cut = found != null && found.sure;
      if (cut) {
        // Clear enough. A tap on the small picture still changes everything.
        edit = PhotoEdit(
          PhotoAction.done,
          found.corners,
          0,
          _look,
          await straighten(pixels, found.corners, look: _look, sheet: true),
        );
      } else {
        edit = await showPhotoEditor(
          context,
          PhotoEditor(
            source: pixels,
            scan: true,
            title: photos.length > 1
                ? 'Foto ${index + 1} von ${photos.length}'
                : 'Blatt anpassen',
            doneLabel: 'Übernehmen',
            corners: found?.corners ?? Corners.full,
            look: _look,
            hint: scanHint(pixels, found),
          ),
        );
      }
      if (edit == null) continue;
      _look = edit.look;
      final sheet = await ScannedSheet.of(edit, photo: bytes);
      if (!mounted) return;
      setState(() {
        _sheets.add(sheet);
        _cut = cut;
        _message = cut
            ? 'Ausgeschnitten. Tippe unten auf das Bild, um es zu ändern.'
            : null;
      });
      _noteTimer?.cancel();
      _noteTimer = Timer(const Duration(seconds: 4), () {
        if (mounted && _cut) {
          setState(() {
            _cut = false;
            _message = null;
          });
        }
      });
    }
  }

  Timer? _noteTimer;

  /// Opens a sheet again with the photo it came from.
  Future<void> _change(int index) async {
    final old = _sheets[index], photo = old.photo;
    if (photo == null) return;
    setState(() => _busy = true);
    try {
      final pixels = await Pixels.decode(photo);
      if (!mounted) return;
      final edit = await showPhotoEditor(
        context,
        PhotoEditor(
          source: pixels,
          scan: true,
          title: 'Blatt anpassen',
          doneLabel: 'Übernehmen',
          corners: old.corners,
          quarterTurns: old.quarterTurns,
          look: old.look,
        ),
      );
      if (edit != null) {
        _look = edit.look;
        final sheet = await ScannedSheet.of(edit, photo: photo);
        final at = _sheets.indexOf(old);
        if (at >= 0) _sheets[at] = sheet;
      }
    } catch (error, stackTrace) {
      talker.error('Scan ändern', error, stackTrace);
      _message = 'Das Blatt ließ sich nicht öffnen.';
    }
    if (mounted) setState(() => _busy = false);
  }

  void _finish(bool asPages) =>
      Navigator.of(context).pop((sheets: _sheets, asPages: asPages));

  Future<void> _leave() async {
    if (_sheets.isEmpty) return Navigator.of(context).pop();
    final leave = await openDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Scans verwerfen?'),
        content: Text(
          _sheets.length == 1
              ? 'Der Scan ist noch nicht eingefügt.'
              : 'Die ${_sheets.length} Scans sind noch nicht eingefügt.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Verwerfen'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Behalten'),
          ),
        ],
      ),
    );
    if (leave == true && mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    final narrow = MediaQuery.sizeOf(context).width < 600;
    return PopScope(
      canPop: _sheets.isEmpty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leave();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(widget.codeOnly ? 'Ausdruck öffnen' : 'Scannen'),
          actions: [
            if (_cameras.length > 1)
              IconButton(
                tooltip: 'Andere Kamera',
                icon: const PhosphorIcon(PhosphorIconsLight.cameraRotate),
                onPressed: _busy || controller == null
                    ? null
                    : () => _start(
                        _cameras[(_cameras.indexOf(controller.description) +
                                1) %
                            _cameras.length],
                      ),
              ),
            if (controller != null && !widget.codeOnly)
              IconButton(
                tooltip: _automatic
                    ? 'Löst von selbst aus, sobald das Blatt ruhig liegt'
                    : 'Löst nur auf Knopfdruck aus',
                isSelected: _automatic,
                icon: PhosphorIcon(
                  _automatic
                      ? PhosphorIconsFill.lightning
                      : PhosphorIconsLight.lightningSlash,
                ),
                onPressed: () =>
                    setState(() => _live.automatic = _automatic = !_automatic),
              ),
            if (controller != null && _hasLight)
              IconButton(
                tooltip: 'Licht',
                icon: PhosphorIcon(
                  _light
                      ? PhosphorIconsFill.flashlight
                      : PhosphorIconsLight.flashlight,
                ),
                onPressed: () {
                  setState(() => _light = !_light);
                  _setLight(controller, _light);
                },
              ),
            const SizedBox(width: 12),
          ],
        ),
        body: SafeArea(
          child: Flex(
            direction: narrow ? Axis.vertical : Axis.horizontal,
            children: [
              Expanded(
                child: Column(
                  children: [
                    Expanded(
                      child: Center(
                        child: controller != null
                            ? _buildPreview(controller)
                            : _busy
                            ? const CircularProgressIndicator()
                            : Text(_message ?? ''),
                      ),
                    ),
                    if (_sheets.isNotEmpty) _buildSheets(),
                  ],
                ),
              ),
              SizedBox(
                width: narrow ? double.infinity : 200,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    mainAxisSize: narrow ? MainAxisSize.min : MainAxisSize.max,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisAlignment: MainAxisAlignment.center,
                    spacing: 12,
                    children: [
                      if (controller != null)
                        IconButton.filled(
                          iconSize: 48,
                          tooltip: 'Foto aufnehmen',
                          onPressed: _busy ? null : _shoot,
                          icon: const PhosphorIcon(PhosphorIconsLight.camera),
                        ),
                      OutlinedButton.icon(
                        onPressed: _busy ? null : _pick,
                        icon: const PhosphorIcon(PhosphorIconsLight.images),
                        label: const Text('Fotos wählen'),
                      ),
                      if (_sheets.isNotEmpty) ...[
                        const SizedBox(height: 24),
                        FilledButton(
                          onPressed: _busy ? null : () => _finish(true),
                          child: Text(
                            widget.pagesOnly
                                ? 'Weiter'
                                : _sheets.length == 1
                                ? 'Als neue Seite'
                                : 'Als ${_sheets.length} neue Seiten',
                            textAlign: TextAlign.center,
                          ),
                        ),
                        if (!widget.pagesOnly)
                          FilledButton.tonal(
                            onPressed: _busy ? null : () => _finish(false),
                            child: const Text('Auf diese Seite'),
                          ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSheets() => SizedBox(
    height: 120,
    child: SideFade(
      child: ReorderableListView.builder(
        scrollDirection: Axis.horizontal,
        itemCount: _sheets.length,
        onReorderItem: (from, to) =>
            setState(() => _sheets.insert(to, _sheets.removeAt(from))),
        itemBuilder: (context, index) => Padding(
          key: ObjectKey(_sheets[index]),
          padding: const EdgeInsets.all(6),
          child: Stack(
            children: [
              Tooltip(
                message: 'Ändern',
                child: InkWell(
                  onTap: _busy ? null : () => _change(index),
                  child: Image.memory(
                    _sheets[index].bytes,
                    height: 108,
                    cacheHeight: 216,
                  ),
                ),
              ),
              Positioned(
                right: 0,
                top: 0,
                child: IconButton.filledTonal(
                  iconSize: 16,
                  visualDensity: VisualDensity.compact,
                  tooltip: 'Entfernen',
                  onPressed: () => setState(() => _sheets.removeAt(index)),
                  icon: const PhosphorIcon(PhosphorIconsLight.x),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Opens the scanner and puts what comes back into the notebook.
Future<void> scanIntoNote(BuildContext context) async {
  final bloc = context.read<DocumentBloc>();
  final controller = context.read<EditorController>();
  final size = MediaQuery.sizeOf(context);
  final result = await Navigator.of(context, rootNavigator: true)
      .push<ScanResult>(
        MaterialPageRoute(
          fullscreenDialog: true,
          builder: (context) => const ScannerPage(),
        ),
      );
  final state = bloc.state;
  if (result == null || state is! DocumentLoadSuccess) return;
  if (result.asPages) {
    final first = state.data.getPages().length + 1;
    final index = state.data.getPageIndex(state.pageName);
    bloc.add(
      PagesAdded([
        for (final (i, sheet) in result.sheets.indexed)
          PageAddedDetails(
            name: 'Scan ${first + i}',
            index: index == null ? null : index + 1 + i,
            page: sheet.toPage('Scan ${first + i}'),
          ),
      ]),
    );
    return;
  }
  final transform = controller.transformCubit.state;
  final view = Rect.fromPoints(
    transform.localToGlobal(Offset(size.width * .15, size.height * .2)),
    transform.localToGlobal(Offset(size.width * .6, size.height * .85)),
  );
  bloc.add(
    ElementsCreated([
      for (final (i, sheet) in result.sheets.indexed)
        sheet.toElement(view.shift(Offset(24.0 * i, 24.0 * i))),
    ], pageName: state.pageName),
  );
}
