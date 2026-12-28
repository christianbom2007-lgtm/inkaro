import 'package:butterfly/widgets/feel.dart';

import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:archive/archive.dart';
import 'package:butterfly/api/file_system.dart';
import 'package:butterfly/cubits/editor_controller.dart';
import 'package:butterfly/cubits/transform.dart';
import 'package:butterfly/services/convert/convert.dart';
import 'package:butterfly/dialogs/import/foreign_notes.dart';
import 'package:butterfly/services/convert/file_check.dart';
import 'package:butterfly/services/convert/notes/foreign_notes.dart';
import 'package:butterfly/services/convert/picture.dart';
import 'package:butterfly/services/asset.dart';
import 'package:butterfly/helpers/svg.dart';
import 'package:butterfly/helpers/pdf.dart';
import 'package:butterfly/handlers/handler.dart';
import 'package:butterfly_api/butterfly_text.dart' as text;
import 'package:flutter/foundation.dart';
import 'package:butterfly/bloc/document_bloc.dart';
import 'package:butterfly/dialogs/import/confirmation.dart';
import 'package:butterfly/dialogs/import/note.dart';
import 'package:butterfly/dialogs/load.dart';
import 'package:butterfly/dialogs/paper.dart' show inkedFor;
import 'package:butterfly/models/defaults.dart';
import 'package:butterfly/models/notes_column.dart';
import 'package:butterfly/models/paper.dart';
import 'package:butterfly/services/page_strip.dart' show sheetOf;
import 'package:butterfly/renderers/renderer.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:collection/collection.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:lw_file_system/lw_file_system.dart';
import 'package:lw_sysapi/lw_sysapi.dart';
import 'package:material_leap/material_leap.dart';
import 'package:butterfly/src/generated/i18n/app_localizations.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:meta/meta.dart';
import 'package:path/path.dart' as p;

import '../api/save.dart';
import '../cubits/settings.dart';
import '../dialogs/export/batch.dart';
import '../dialogs/import/pages.dart';
import '../helpers/element.dart';
import '../helpers/rect.dart';
import 'onenote.dart';

enum _OneNoteXpsFallback { manual, skipAll }

enum _OneNoteManualXpsAction { selectPdf, exportAgain, skipFile, skipAll }

Renderer<PadElement> placeImportedRenderer(
  Renderer<PadElement> renderer,
  CameraTransform placement,
) =>
    (placement.rotation == 0
        ? renderer.transform(position: placement.position)
        : renderer.transform(
            center: placement.localToGlobal(
              renderer.rect?.center ?? Offset.zero,
            ),
            rotation: -placement.rotation * 180 / pi,
          )) ??
    renderer;

PadElement placeImportedElement(
  Renderer<PadElement> renderer,
  CameraTransform placement,
) {
  final placed = placeImportedRenderer(renderer, placement);
  final element = placed.element;
  if (placed != renderer) placed.dispose();
  return element;
}

Area placeImportedArea(Area area, CameraTransform placement) {
  if (placement.rotation == 0) {
    return area.copyWith(
      position: area.position + placement.position.toPoint(),
    );
  }
  final bounds = placement.localToGlobalRect(area.rect);
  return area.copyWith(
    position: bounds.topLeft.toPoint(),
    width: bounds.width,
    height: bounds.height,
  );
}

/// Lays all pages of a PDF out on a sheet, as large as they fit but never
/// larger than they are. Nothing hangs over the edge.
List<PdfElement> fitOntoSheet(List<PdfElement> pages, Rect sheet) {
  if (pages.isEmpty) return pages;
  const gap = 5 * unitsPerMm;
  final room = sheet.deflate(min(15 * unitsPerMm, sheet.shortestSide * .06));
  final width = pages.map((e) => e.width).reduce(max);
  final height = pages.map((e) => e.height).reduce(max);
  var columns = 1, scale = 0.0;
  for (var i = 1; i <= pages.length; i++) {
    final rows = (pages.length / i).ceil();
    final fitting = min(
      (room.width - (i - 1) * gap) / i / width,
      (room.height - (rows - 1) * gap) / rows / height,
    );
    if (fitting > scale) (columns, scale) = (i, fitting);
  }
  // Hundreds of pages leave no room for gaps.
  final tight = scale <= 0;
  if (tight) {
    columns = sqrt(pages.length * room.width * height / room.height / width)
        .ceil()
        .clamp(1, pages.length);
    scale = min(
      room.width / columns / width,
      room.height / (pages.length / columns).ceil() / height,
    );
  }
  scale = min(1, scale);
  final space = tight ? 0.0 : gap;
  return [
    for (final (i, page) in pages.indexed)
      page.copyWith(
        width: page.width * scale,
        height: page.height * scale,
        position: Point(
          room.left + i % columns * (width * scale + space),
          room.top + i ~/ columns * (height * scale + space),
        ),
      ),
  ];
}

Future<void> prepareImportedRenderers(
  Iterable<Renderer<PadElement>> renderers,
  DocumentLoadSuccess state,
  TransformCubit camera,
) => Future.wait(
  renderers.whereType<GenericTextRenderer>().map(
    (renderer) =>
        renderer.setup(camera, state.data, state.assetService, state.page),
  ),
);

class ImportResult {
  final ImportService service;
  final NoteData? document;
  final NoteFile? file;
  final List<PadElement> elements;
  final Map<String, Uint8List>? _assets;
  final List<(String?, DocumentPage)>? _pages;
  final List<Area> areas;
  final List<NoteData>? _packs;
  final bool choosePosition;

  /// The sheet that the elements were laid out on. They stay in their place.
  final Rect? sheet;
  final bool documentReady;
  final List<ExportPreset> exportPresets;

  // A finished document only takes itself apart when somebody asks for its
  // parts. Opening a thick notebook must not read all of its pages.
  late final Map<String, Uint8List> assets =
      _assets ?? document?.getAllAssets() ?? const {};
  late final List<(String?, DocumentPage)> pages =
      _pages ??
      [
        for (final name in document?.getPages(true) ?? const <String>[])
          if (document?.getPage(name) case final page?)
            (NoteData.getPageNameFromRealName(name), page),
      ];
  late final List<NoteData> packs =
      _packs ??
      document
          ?.getBundledPacks()
          .map(document!.getBundledPack)
          .nonNulls
          .toList() ??
      const [];

  ImportResult({
    required this.service,
    required this.document,
    this.file,
    this.elements = const [],
    Map<String, Uint8List> this._assets = const {},
    List<(String?, DocumentPage)> this._pages = const [],
    this.areas = const [],
    List<NoteData> this._packs = const [],
    this.exportPresets = const [],
    this.choosePosition = false,
    this.sheet,
  }) : documentReady = false;
  ImportResult.ready({required this.service, required NoteData this.document})
    : file = null,
      elements = const [],
      _assets = null,
      _pages = null,
      _packs = null,
      areas = const [],
      exportPresets = const [],
      choosePosition = false,
      sheet = null,
      documentReady = true;
  ImportResult.file({required ImportService service, required NoteFile file})
    : this(service: service, document: null, file: file);

  bool _isArchiveAssetPath(String path) =>
      validAssetPaths.any((e) => path.startsWith('$e/'));

  Map<String, Uint8List> get _archiveAssets => Map.fromEntries(
    assets.entries.where((entry) => _isArchiveAssetPath(entry.key)),
  );

  Map<String, Uint8List> get _importAssets => Map.fromEntries(
    assets.entries.where((entry) => !_isArchiveAssetPath(entry.key)),
  );

  Future<NoteData> export() async {
    final currentDocument = this.document;
    if (documentReady && currentDocument != null) {
      return currentDocument;
    }
    var document =
        currentDocument ??
        DocumentDefaults.createDocument(createDefaultPage: false);
    for (final MapEntry(key: path, value: data) in _archiveAssets.entries) {
      document = document.setAsset(path, data);
    }
    final importAssets = _importAssets;
    final state = service._getState();
    DocumentPage page =
        state?.page ?? document.getPage() ?? DocumentDefaults.createPage();
    List<PadElement> imported;
    (document, imported) = await importAssetsAsync(
      document,
      elements,
      assets: importAssets,
    );
    if (imported.isNotEmpty) {
      page = page.copyWith(
        layers: [
          DocumentLayer(
            content: [...page.content, ...imported],
            id: createUniqueId(),
          ),
        ],
      );
      document = document.setPage(page).$1;
    }
    for (final (name, page) in pages) {
      final layers = <DocumentLayer>[];
      for (final layer in page.layers) {
        List<PadElement> imported;
        (document, imported) = await importAssetsAsync(
          document,
          layer.content,
          assets: importAssets,
        );
        layers.add(layer.copyWith(content: imported));
      }
      (document, _) = document.addPage(
        page.copyWith(layers: layers),
        name ?? '',
      );
    }
    for (final pack in packs) {
      document = document.setBundledPack(pack);
    }
    return document;
  }

  Future<NoteFile> exportFile() async => file ?? (await export()).toFile();

  Future<void> submit({
    bool? choosePosition,
    String? pageName,
    String? layer,
    Offset? position,
    double viewportRotation = 0,
    // Puts everything at [position] at once, instead of asking for a place.
    bool place = false,
  }) async {
    if (place) choosePosition = false;
    choosePosition ??= this.choosePosition;
    final state = service._getState();
    final context = service.context;
    final bloc = service.bloc;
    for (final MapEntry(key: path, value: data) in _archiveAssets.entries) {
      bloc?.add(AssetUpdated(path, data));
    }
    if (choosePosition &&
        state != null &&
        (elements.isNotEmpty || areas.isNotEmpty)) {
      final controller = bloc!.editorController;
      controller.toolCubit.resetSelection();
      final tool = ImportTool(
        elements: elements,
        areas: areas,
        assets: _importAssets,
      );
      final handler = ImportHandler(tool);
      await handler.prepare(state, controller.transformCubit);
      if (bloc.isClosed) {
        handler.dispose(bloc);
        return;
      }
      await controller.toolCubit.changeTemporaryHandler(
        context,
        controller,
        tool,
        handler: handler,
        bloc: bloc,
        temporaryState: .removeAfterRelease,
      );
    } else {
      var placedElements = elements;
      var placedAreas = areas;
      if (position != null &&
          sheet == null &&
          (place || viewportRotation != 0) &&
          state != null &&
          bloc != null) {
        // Explicit-position imports already have their origin at the pointer.
        final placement = place
            ? CameraTransform(1, position, 1, viewportRotation)
            : const CameraTransform().withRotation(viewportRotation, position);
        final renderers = elements
            .map(Renderer<PadElement>.fromInstance)
            .toList();
        try {
          if (renderers.any((renderer) => renderer is GenericTextRenderer)) {
            await prepareImportedRenderers(
              renderers,
              state,
              bloc.transformCubit,
            );
          }
          placedElements = renderers
              .map((renderer) => placeImportedElement(renderer, placement))
              .toList();
        } finally {
          for (final renderer in renderers) {
            renderer.dispose();
          }
        }
        placedAreas = areas
            .map((area) => placeImportedArea(area, placement))
            .toList();
        if (bloc.isClosed) return;
      }
      bloc
        ?..add(
          AreasCreated(
            placedAreas
                .map(
                  (e) => AreaPreset(
                    page: pageName ?? state?.pageName ?? '',
                    area: e,
                  ),
                )
                .toList(),
          ),
        )
        ..add(
          ElementsCreated(
            placedElements,
            assets: _importAssets,
            pageName: pageName ?? state?.pageName,
            layer: layer ?? state?.currentLayer,
          ),
        );
    }
    if (pages.isNotEmpty) {
      // Sheets go behind the open one, like a scan or a new sheet.
      final current = state == null || !isPaper(pages.first.$2.backgrounds)
          ? null
          : state.data.getPageIndex(state.pageName);
      bloc?.add(
        PagesAdded([
          for (final (i, (name, page)) in pages.indexed)
            PageAddedDetails(
              page: page,
              name: name ?? '',
              index: current == null ? null : current + 1 + i,
            ),
        ]),
      );
    }
    for (final pack in packs) {
      bloc?.add(PackAdded(pack));
    }
    for (final preset in exportPresets) {
      bloc?.add(ExportPresetCreated(preset.name, preset.areas));
    }
  }
}

class ImportService(
  final BuildContext context, {
  final DocumentBloc? bloc,
  final ExternalStorage? storage,
  final String? path,
  final bool useDefaultStorage = true,
  // The import finished without a document and needs no further error UI.
  final VoidCallback? onImportHandled,
  final bool rethrowImportErrors = false,
}) {
  /// Looks at a file from outside before it is opened, and turns documents and
  /// source code into a PDF. Null if the file is not let in.
  Future<(AssetFileType, Uint8List, Set<String>)?> _letIn(
    AssetFileType type,
    Uint8List bytes,
    String? name,
  ) async {
    // Pages are only passed on inside of the app.
    if (type == AssetFileType.page) return (type, bytes, const <String>{});
    LoadingDialogHandler? dialog;
    try {
      final real = await checkFile(bytes, type);
      if (real != AssetFileType.office && real != AssetFileType.code) {
        return (real, bytes, const <String>{});
      }
      if (!context.mounted) return null;
      dialog = showLoadingDialog(context);
      final (pdf, missing) = await convertToPdf(
        bytes,
        real,
        name ?? '',
        onProgress: (progress) => dialog?.setProgress(progress),
      );
      return (AssetFileType.pdf, pdf, missing);
    } catch (error, stackTrace) {
      dialog?.close();
      dialog = null;
      await _showImportError(error, stackTrace);
      return null;
    } finally {
      dialog?.close();
    }
  }

  Future<void> _showImportError(Object error, StackTrace stackTrace) {
    if (rethrowImportErrors) Error.throwWithStackTrace(error, stackTrace);
    if (!context.mounted) return Future.value();
    return openDialog<void>(
      context: context,
      // Nothing went wrong in the app, so there is nothing to report either.
      builder: (context) => UnknownImportConfirmationDialog(
        message: error.toString(),
        stackTrace: error is ImportRefused ? null : stackTrace,
        report: error is! ImportRefused,
      ),
    );
  }

  ImportResult? _handled() {
    onImportHandled?.call();
    return null;
  }

  static final clipboardTypes = List<String>.unmodifiable(
    AssetFileType.values.expand((type) => type.getMimeTypes()).toSet(),
  );

  DocumentLoadSuccess? _getState() => bloc?.state is DocumentLoadSuccess
      ? (bloc?.state as DocumentLoadSuccess)
      : null;
  EditorController? get editorController => bloc?.editorController;
  SettingsCubit getSettingsCubit() => context.read<SettingsCubit>();
  ButterflySettings getSettings() => getSettingsCubit().state;
  ButterflyFileSystem getFileSystem() => context.read<ButterflyFileSystem>();
  DocumentFileSystem getDocumentSystem() => useDefaultStorage
      ? getFileSystem().buildDefaultDocumentSystem()
      : getFileSystem().buildDocumentSystem(storage);
  TemplateFileSystem getTemplateFileSystem() => useDefaultStorage
      ? getFileSystem().buildDefaultTemplateSystem()
      : getFileSystem().buildTemplateSystem(storage);
  PackFileSystem getPackFileSystem() => useDefaultStorage
      ? getFileSystem().buildDefaultPackSystem()
      : getFileSystem().buildPackSystem(storage);
  ExternalStorage? get effectiveStorage =>
      useDefaultStorage ? getSettings().getDefaultRemote() : storage;
  Future<NamedItem<text.TextStyleSheet>?> findStyleSheet() async {
    return (await getFileSystem().findDefaultStyleSheet(effectiveStorage))
        ?.toNamed();
  }

  @useResult
  Future<ImportResult?> load({
    String type = '',
    Object? data,
    NoteData? document,
    bool preserveEncrypted = false,
    // Whether to ask how the pages of a PDF should become sheets.
    bool ask = false,
  }) async {
    final location = bloc?.editorController.saveCubit.state.location;
    Uint8List? bytes;
    final fs = getDocumentSystem();
    if (data is Uint8List) {
      bytes = data;
    } else if (data is String) {
      bytes = Uint8List.fromList(utf8.encode(data));
    } else if (data is FileSystemFile<NoteData>) {
      bytes = Uint8List.fromList(data.data?.exportAsBytes() ?? []);
    } else if (data is FileSystemFile<NoteFile>) {
      bytes = data.data?.data;
    } else if (location != null) {
      bytes = await fs.loadAbsolute(location.path);
    } else if (data is List) {
      bytes = Uint8List.fromList(List<int>.from(data));
    } else if (data is NoteData) {
      if (data.getMetadata()?.type == NoteFileType.pack) {
        return _importPack(data);
      }
      return _importDocument(data, document: document, advanced: false);
    } else if (data is NoteFile) {
      bytes = data.data;
    }
    if (type.isEmpty) type = 'note';
    final normalizedType = type.toLowerCase();
    var fileType = AssetFileType.values.firstWhereOrNull(
      (element) =>
          element.isMimeType(normalizedType) ||
          element.getFileExtensions().contains(normalizedType) ||
          element.name.toLowerCase() == normalizedType,
    );
    if (fileType == null) {
      await openDialog(
        context: context,
        builder: (context) => UnknownImportConfirmationDialog(
          message: AppLocalizations.of(context).unknownImportType,
        ),
      );
      return null;
    }
    if (bytes == null) return null;
    var missing = const <String>{};
    // Own notebooks were let in long ago.
    if (data is Uint8List || data is String || data is List) {
      final name = (document ?? bloc?.state.data)?.name ?? '';
      final checked = await _letIn(
        fileType,
        bytes,
        fileType == AssetFileType.code ? '$name.$normalizedType' : name,
      );
      if (checked == null) return null;
      (fileType, bytes, missing) = checked;
    }
    // Standalone packs belong in the library, even when a template is supplied.
    if (fileType == AssetFileType.note || fileType == AssetFileType.textNote) {
      return importBfly(
        bytes,
        advanced: false,
        preserveEncrypted: preserveEncrypted,
      );
    }
    if (fileType == AssetFileType.pdf) {
      final target =
          document ?? bloc?.state.data ?? DocumentDefaults.createDocument();
      final name = target.name;
      return importPdf(
        bytes,
        target,
        advanced: ask,
        name: (name?.isEmpty ?? true) ? null : name,
        ownNotebook: true,
        missing: missing,
      );
    }
    if (fileType == AssetFileType.foreignNotes) {
      return importForeignNotes(
        bytes,
        document ?? bloc?.state.data ?? DocumentDefaults.createDocument(),
        ownNotebook: true,
      );
    }
    return _import(
      fileType,
      bytes,
      document: document,
      advanced: false,
      preserveEncrypted: preserveEncrypted,
    );
  }

  @useResult
  Future<ImportResult?> import(
    AssetFileType type,
    Uint8List bytes, {
    NoteData? document,
    Offset? position,
    bool advanced = true,
    DocumentFileSystem? fileSystem,
    TemplateFileSystem? templateSystem,
    PackFileSystem? packSystem,
    String? name,
    bool preserveEncrypted = false,
  }) async {
    final checked = await _letIn(type, bytes, name);
    if (checked == null) return null;
    final (real, content, missing) = checked;
    return _import(
      real,
      content,
      document: document,
      position: position,
      advanced: advanced,
      fileSystem: fileSystem,
      templateSystem: templateSystem,
      packSystem: packSystem,
      name: name,
      preserveEncrypted: preserveEncrypted,
      missing: missing,
    );
  }

  Future<ImportResult?> _import(
    AssetFileType type,
    Uint8List bytes, {
    NoteData? document,
    Offset? position,
    bool advanced = true,
    DocumentFileSystem? fileSystem,
    TemplateFileSystem? templateSystem,
    PackFileSystem? packSystem,
    String? name,
    bool preserveEncrypted = false,
    Set<String> missing = const {},
  }) async {
    final realDocument =
        document ?? bloc?.state.data ?? DocumentDefaults.createDocument();
    return switch (type) {
      .note || AssetFileType.textNote => importBfly(
        bytes,
        document: document,
        position: position,
        advanced: advanced,
        templateSystem: templateSystem,
        packSystem: packSystem,
        name: name,
        preserveEncrypted: preserveEncrypted,
      ),
      .image => importImage(bytes, realDocument, position: position),
      .svg => importSvg(bytes, realDocument, position: position),
      .markdown => importText(
        bytes,
        realDocument,
        position: position,
        isMarkdown: true,
      ),
      .office || .code => throw StateError('Not converted'),
      .pdf => importPdf(
        bytes,
        realDocument,
        position: position,
        advanced: advanced,
        name: name,
        missing: missing,
      ),
      .page => importPage(bytes, realDocument, position: position),
      .xopp => importXopp(bytes, realDocument, position: position),
      .oneNote => importOneNote(
        bytes,
        isPackage: false,
        document: document,
        advanced: advanced,
        name: name,
      ),
      .oneNotePackage => importOneNote(
        bytes,
        isPackage: true,
        document: document,
        advanced: advanced,
        name: name,
      ),
      .foreignNotes => importForeignNotes(bytes, realDocument, name: name),
      .archive => importArchive(
        bytes,
        fileSystem: fileSystem,
      ).then((success) => success ? _handled() : null),
      .rawText => importText(
        bytes,
        realDocument,
        position: position,
        isMarkdown: false,
      ),
    };
  }

  @useResult
  Future<ImportResult?> importContents(
    Iterable<NamedClipboardContent> contents, {
    required NoteData document,
    Offset? position,
    bool advanced = true,
    void Function(Object)? onError,
  }) async {
    final files = <(AssetFileType, Uint8List, String?)>[];
    for (final item in contents) {
      final type = item.content.type == ClipboardMimeTypes.html
          ? null
          : AssetFileTypeHelper.fromFileExtension(
                  p.extension(item.name ?? ''),
                ) ??
                (item.name != null &&
                        item.content.type == 'application/octet-stream'
                    ? null
                    : AssetFileTypeHelper.fromMime(item.content.type));
      if (type == null) {
        onError?.call(
          FormatException('Unsupported import type: ${item.content.type}'),
        );
      } else {
        files.add((
          type,
          item.content.data,
          switch (item.name) {
            null => null,
            final name when type == AssetFileType.code => p.basename(name),
            final name => p.basenameWithoutExtension(name),
          },
        ));
      }
    }
    return importBatch(
      files,
      document: document,
      position: position,
      advanced: advanced,
    );
  }

  @useResult
  Future<ImportResult?> importClipboard(
    NoteData document, {
    Offset? position,
    bool advanced = true,
  }) async {
    final clipboard = context.read<ClipboardManager>();
    final content = await clipboard.getContent(types: clipboardTypes);
    if (content == null) return null;
    return importContents(
      [(name: null, content: content)],
      document: document,
      position: position,
      advanced: advanced,
    );
  }

  @useResult
  Future<ImportResult?> importBfly(
    Uint8List bytes, {
    NoteData? document,
    Offset? position,
    bool advanced = true,
    TemplateFileSystem? templateSystem,
    PackFileSystem? packSystem,
    String? name,
    bool preserveEncrypted = false,
  }) async {
    try {
      final file = NoteFile(bytes);
      final encrypted = file.isEncrypted();
      if (encrypted && preserveEncrypted) {
        return ImportResult.file(service: this, file: file);
      }
      var password = readConnectionEncryptionPassword(effectiveStorage);
      NoteData? data;
      if (encrypted) {
        data = file.load(password: password);
        if (!(data?.isValid ?? false)) {
          password = await openDialog<String>(
            context: context,
            builder: (context) => NameDialog(
              title: AppLocalizations.of(context).encrypted,
              hint: AppLocalizations.of(context).password,
              button: AppLocalizations.of(context).open,
              obscureText: true,
            ),
          );
          if (password == null) return _handled();
          data = null;
        }
      }
      data ??= file.load(password: encrypted ? password : null);
      if (data == null || !data.isValid) {
        if (!encrypted && data != null) {
          final archive = ZipDecoder().decodeBytes(bytes);
          return await _importArchive(archive) ? _handled() : null;
        }
        await openDialog(
          context: context,
          builder: (context) => UnknownImportConfirmationDialog(
            message: AppLocalizations.of(context).unknownImportType,
          ),
        );
        return _handled();
      }
      final type = data.getMetadata()?.type;
      return await switch (type) {
        .document => _importDocument(
          data,
          document: document,
          advanced: advanced,
        ),
        .template => _importTemplate(data, templateSystem),
        .pack => _importPack(data, document, packSystem, name),
        _ => openDialog(
          context: context,
          builder: (context) => UnknownImportConfirmationDialog(
            message: AppLocalizations.of(context).unknownImportType,
          ),
        ).then((value) => null),
      };
    } catch (e, stackTrace) {
      await _showImportError(e, stackTrace);
    }
    return null;
  }

  Future<ImportResult?> _importDocument(
    NoteData data, {
    NoteData? document,
    bool advanced = true,
  }) async {
    var pages = data.getPages();
    var packs = data.getBundledPacks().toList();
    if (advanced) {
      final callback = await openDialog<NoteDialogCallback>(
        context: context,
        builder: (context) => NoteImportDialog(pages: pages, packs: packs),
      );
      if (callback == null) return null;
      pages = callback.pages;
      packs = callback.packs;
    }
    return ImportResult.ready(service: this, document: data);
  }

  @useResult
  Future<ImportResult?> importPage(
    Uint8List bytes,
    NoteData document, {
    Offset? position,
  }) async {
    try {
      final page = DocumentPageDataExtension.fromDataJson(
        json.decode(utf8.decode(bytes)),
      );
      return await _importPage(page, document, position);
    } catch (e, stackTrace) {
      await _showImportError(e, stackTrace);
    }
    return null;
  }

  Future<ImportResult?> _importPage(
    DocumentPage? page,
    NoteData document, [
    Offset? position,
  ]) async {
    final firstPos = position ?? Offset.zero;
    if (page == null) return null;
    final areas = page.areas
        .map((e) => e.copyWith(position: e.position + firstPos.toPoint()))
        .toList();

    final renderers = page.content
        .map((e) => e.copyWith(id: createUniqueId()))
        .map((e) => Renderer.fromInstance(e))
        .toList();
    final transformCubit = TransformCubit(1, position);
    final assetService = AssetService();
    await Future.wait(
      renderers.map(
        (e) async =>
            await e.setup(transformCubit, document, assetService, page),
      ),
    );
    assetService.dispose();
    final content = renderers
        .map(
          (e) =>
              e.transform(position: firstPos, relative: true)?.element ??
              e.element,
        )
        .toList();
    return ImportResult(
      service: this,
      document: document,
      elements: content,
      areas: areas,
      choosePosition: position == null,
    );
  }

  Future<ImportResult?> _importTemplate(
    NoteData template, [
    TemplateFileSystem? templateSystem,
  ]) async {
    final metadata = template.getMetadata();
    templateSystem ??= getTemplateFileSystem();
    if (metadata == null) return null;
    final result = await openDialog<bool>(
      context: context,
      builder: (context) =>
          TemplateImportConfirmationDialog(template: metadata),
    );
    if (context.mounted && result == true) {
      templateSystem.createFile(template.name ?? '', template);
    }
    return ImportResult(service: this, document: template.createDocument());
  }

  Future<ImportResult?> _importPack(
    NoteData pack, [
    NoteData? document,
    PackFileSystem? packSystem,
    String? name,
  ]) async {
    final metadata = pack.getMetadata();
    if (metadata == null) return null;
    final result = await openDialog<bool>(
      context: context,
      builder: (context) => PackImportConfirmationDialog(pack: metadata),
    );
    if (!context.mounted) return null;
    if (result == true) {
      if (document != null) {
        return ImportResult(service: this, document: document, packs: [pack]);
      }
      final fallback = metadata.name.trim().isEmpty ? 'pack' : metadata.name;
      final fileName = sanitizeExportFileName(
        name?.trim().isNotEmpty == true ? name : fallback,
      );
      if (packSystem == null) {
        await getFileSystem().createPack(
          pack,
          name: fileName,
          storage: effectiveStorage,
        );
      } else {
        await packSystem.initialize();
        await packSystem.createFile(
          fileName.endsWith('.bfly') ? fileName : '$fileName.bfly',
          pack,
        );
      }
    }
    return _handled();
  }

  @useResult
  Future<ImportResult?> importBatch(
    Iterable<(AssetFileType, Uint8List, String?)> files, {
    required NoteData document,
    Offset? position,
    bool advanced = true,
  }) async {
    final results = <ImportResult>[];
    for (final (type, bytes, name) in files) {
      final result = await import(
        type,
        bytes,
        document: document,
        position: position,
        advanced: advanced,
        name: name,
      );
      if (result != null) results.add(result);
    }
    if (results.length <= 1) return results.firstOrNull;

    final elements = <PadElement>[];
    final areas = <Area>[];
    var y = 0.0;
    // Several PDFs for the same sheet share its room.
    final sheet = results.map((e) => e.sheet).nonNulls.firstOrNull;
    if (sheet != null) {
      elements.addAll(
        fitOntoSheet([
          for (final result in results)
            if (result.sheet != null) ...result.elements.cast<PdfElement>(),
        ], sheet),
      );
    }
    for (final result in results) {
      if (result.sheet != null) continue;
      final renderers = result.elements.map(Renderer.fromInstance).toList();
      final bounds = [
        ...renderers.map((e) => e.rect).nonNulls,
        ...result.areas.map((e) => e.rect),
      ].fold<Rect?>(null, (rect, next) => rect?.expandToInclude(next) ?? next);
      final offset = Offset(0, y);
      elements.addAll(
        renderers.map(
          (e) => e.transform(position: offset)?.element ?? e.element,
        ),
      );
      areas.addAll(
        result.areas.map(
          (e) => e.copyWith(position: e.position + offset.toPoint()),
        ),
      );
      y += bounds?.height ?? 0;
    }
    return ImportResult(
      service: this,
      document: document,
      elements: elements,
      areas: areas,
      assets: {for (final result in results) ...result.assets},
      pages: results.expand((e) => e.pages).toList(),
      packs: results.expand((e) => e.packs).toList(),
      exportPresets: results.expand((e) => e.exportPresets).toList(),
      choosePosition: sheet == null && results.any((e) => e.choosePosition),
      sheet: sheet,
    );
  }

  @useResult
  Future<ImportResult?> importImage(
    Uint8List bytes,
    NoteData document, {
    Offset? position,
  }) async {
    try {
      final screen = MediaQuery.sizeOf(context);
      final firstPos = position ?? Offset.zero;
      final image = await readPicture(bytes);

      final double height, width;
      final ByteData? newBytes;
      try {
        height = image.height.toDouble();
        width = image.width.toDouble();
        newBytes = await image.toByteData(format: ui.ImageByteFormat.png);
      } finally {
        image.dispose();
      }
      if (newBytes == null) return null;
      final state = _getState();
      final newData = newBytes.buffer.asUint8List();
      final dataPath = Uri.dataFromBytes(
        newData,
        mimeType: 'image/png',
      ).toString();
      final settingsScale = getSettingsCubit().state.imageScale;
      ElementConstraints? constraints;
      if (position == null && editorController != null && settingsScale > 0) {
        final scale = calculateImportAssetScale(
          assetWidth: width,
          assetHeight: height,
          viewportWidth: screen.width,
          viewportHeight: screen.height,
          viewportScale:
              editorController!.rendererCubit.state.cameraViewport.scale,
          maxViewportFraction: settingsScale,
        );
        constraints = ElementConstraints.scaled(scaleX: scale, scaleY: scale);
      }
      return ImportResult(
        service: this,
        document: document,
        elements: [
          ImageElement(
            height: height,
            width: width,
            collection: state?.currentCollection ?? '',
            source: dataPath,
            constraints: constraints,
            position: firstPos.toPoint(),
          ),
        ],
        choosePosition: position == null,
      );
    } catch (e, stackTrace) {
      unawaited(_showImportError(e, stackTrace));
    }
    return null;
  }

  @useResult
  Future<ImportResult?> importXopp(
    Uint8List bytes,
    NoteData document, {
    Offset? position,
  }) async {
    try {
      final data = xoppMigrator(bytes);
      return await _importDocument(data, document: document);
    } catch (e, stackTrace) {
      unawaited(_showImportError(e, stackTrace));
    }
    return null;
  }

  @useResult
  Future<ImportResult?> importOneNote(
    Uint8List bytes, {
    required bool isPackage,
    NoteData? document,
    bool advanced = true,
    String? name,
  }) async {
    LoadingDialogHandler? loadingDialog;

    Future<void> showLoading() async {
      if (!context.mounted || loadingDialog != null) return;
      loadingDialog = showLoadingDialog(context);
      await Future<void>.delayed(Duration.zero);
    }

    void hideLoading() {
      loadingDialog?.close();
      loadingDialog = null;
    }

    try {
      await showLoading();
      var manuallyConvertXps = false;
      var skipRemainingXps = false;

      Future<Uint8List?> convertXps(Uint8List data, String fileName) async {
        if (skipRemainingXps) return null;
        if (!manuallyConvertXps) {
          late Object conversionError;
          try {
            return await convertXpsToPdf(data);
          } catch (error) {
            conversionError = error;
          }
          if (!context.mounted) return null;
          final executableMissing =
              conversionError is XpsToPdfNotInstalledException;
          hideLoading();
          final fallback = await openDialog<_OneNoteXpsFallback>(
            context: context,
            builder: (context) => AlertDialog(
              title: Text(
                executableMissing
                    ? 'XPS converter not found'
                    : 'Automatic XPS conversion failed',
              ),
              content: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: Text(
                  '${executableMissing ? 'The xpstopdf command is not installed or cannot be started.' : 'xpstopdf could not convert “$fileName”.'}\n\n'
                  'OneNote stores printed documents as XPS files. Butterfly '
                  'needs a PDF version to display these printouts.\n\n'
                  'Choose “Convert manually” to:\n'
                  '1. Export the original XPS file.\n'
                  '2. Convert it to PDF with an application of your choice.\n'
                  '3. Select the converted PDF and continue importing.\n\n'
                  'You can also skip every XPS printout and import the rest '
                  'of the notebook.',
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () =>
                      Navigator.pop(context, _OneNoteXpsFallback.skipAll),
                  child: const Text('Skip all XPS files'),
                ),
                FilledButton(
                  onPressed: () =>
                      Navigator.pop(context, _OneNoteXpsFallback.manual),
                  child: const Text('Convert manually'),
                ),
              ],
            ),
          );
          await showLoading();
          manuallyConvertXps = fallback == _OneNoteXpsFallback.manual;
          if (!manuallyConvertXps) {
            skipRemainingXps = true;
            return null;
          }
        }

        final baseName = p
            .basenameWithoutExtension(fileName)
            .replaceAll(RegExp(r'[^\w.-]'), '_');
        final safeName = baseName.isEmpty ? 'printout' : baseName;
        var exported = false;
        String? message;
        while (context.mounted) {
          hideLoading();
          final action = await openDialog<_OneNoteManualXpsAction>(
            context: context,
            barrierDismissible: false,
            builder: (context) => AlertDialog(
              title: Text('Convert “$fileName” to PDF'),
              content: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: Text(
                  '${message == null ? '' : '$message\n\n'}'
                  '${exported ? 'The XPS export has been opened.' : 'Start by exporting the original XPS file.'}\n\n'
                  '1. Save “$safeName.xps” somewhere you can find it.\n'
                  '2. Convert that file to PDF outside Butterfly.\n'
                  '3. Return here and choose “Select converted PDF”.\n\n'
                  'Canceling a file picker returns you to this dialog. '
                  'Skipping this file does not cancel the rest of the '
                  'OneNote import.',
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () =>
                      Navigator.pop(context, _OneNoteManualXpsAction.skipAll),
                  child: const Text('Skip all XPS files'),
                ),
                TextButton(
                  onPressed: () =>
                      Navigator.pop(context, _OneNoteManualXpsAction.skipFile),
                  child: const Text('Skip this file'),
                ),
                OutlinedButton(
                  onPressed: () => Navigator.pop(
                    context,
                    _OneNoteManualXpsAction.exportAgain,
                  ),
                  child: Text(exported ? 'Export XPS again' : 'Export XPS'),
                ),
                FilledButton(
                  onPressed: exported
                      ? () => Navigator.pop(
                          context,
                          _OneNoteManualXpsAction.selectPdf,
                        )
                      : null,
                  child: const Text('Select converted PDF'),
                ),
              ],
            ),
          );
          switch (action) {
            case _OneNoteManualXpsAction.exportAgain:
              await exportFile(
                context: context,
                bytes: data,
                fileName: safeName,
                fileExtension: 'xps',
                mimeType: 'application/oxps',
                uniformTypeIdentifier: 'com.microsoft.xps',
                label: 'Export XPS for manual conversion',
              );
              exported = true;
              message = null;
              continue;
            case _OneNoteManualXpsAction.selectPdf:
              final converted = await SystemFileDialogs.pickFile(
                dialogTitle: 'Select the PDF converted from $fileName',
                extensions: const ['pdf'],
              );
              if (converted == null) {
                message = 'No PDF was selected.';
                continue;
              }
              Uint8List convertedData;
              try {
                convertedData = await converted.readAsBytes();
              } catch (error) {
                message =
                    'Butterfly could not read “${converted.name}”: $error';
                continue;
              }
              if (!isPdfData(convertedData)) {
                message =
                    'The selected file does not appear to be a valid PDF. '
                    'A PDF header was not found in the first 1024 bytes. '
                    'Please choose the converted PDF file.';
                continue;
              }
              await showLoading();
              return convertedData;
            case _OneNoteManualXpsAction.skipFile:
              await showLoading();
              return null;
            case _OneNoteManualXpsAction.skipAll:
            case null:
              skipRemainingXps = true;
              await showLoading();
              return null;
          }
        }
        return null;
      }

      isPackage =
          isPackage ||
          (bytes.length >= 4 &&
              bytes[0] == 0x4D &&
              bytes[1] == 0x53 &&
              bytes[2] == 0x43 &&
              bytes[3] == 0x46);
      final data = await parseOneNoteData(
        bytes,
        name: name?.trim().isNotEmpty == true ? name!.trim() : 'OneNote',
        isPackage: isPackage,
        convertXps: convertXps,
      );
      hideLoading();
      return await _importDocument(
        data,
        document: document,
        advanced: advanced,
      );
    } catch (e, stackTrace) {
      hideLoading();
      await _showImportError(e, stackTrace);
    } finally {
      hideLoading();
    }
    return null;
  }

  @useResult
  Future<ImportResult?> importSvg(
    Uint8List bytes,
    NoteData document, {
    Offset? position,
  }) async {
    try {
      final screen = MediaQuery.sizeOf(context);
      final firstPos = position ?? Offset.zero;
      final contentString = normalizeSvgBytes(bytes);
      var info = await vg.loadPicture(SvgStringLoader(contentString), null);
      try {
        final size = info.size;
        var height = size.height, width = size.width;
        if (!height.isFinite) height = 0;
        if (!width.isFinite) width = 0;
        final state = _getState();
        String dataPath;
        if (state != null) {
          dataPath = Uri.dataFromBytes(
            bytes,
            mimeType: 'image/svg+xml',
          ).toString();
        } else {
          dataPath = UriData.fromBytes(
            bytes,
            mimeType: 'image/svg+xml',
          ).toString();
        }
        final settingsScale = getSettingsCubit().state.imageScale;
        ElementConstraints? constraints;
        if (position == null && editorController != null && settingsScale > 0) {
          final scale = calculateImportAssetScale(
            assetWidth: width,
            assetHeight: height,
            viewportWidth: screen.width,
            viewportHeight: screen.height,
            viewportScale:
                editorController!.rendererCubit.state.cameraViewport.scale,
            maxViewportFraction: settingsScale,
          );
          constraints = ElementConstraints.scaled(scaleX: scale, scaleY: scale);
        }
        return ImportResult(
          service: this,
          document: document,
          elements: [
            SvgElement(
              width: width,
              height: height,
              source: dataPath,
              constraints: constraints,
              position: firstPos.toPoint(),
            ),
          ],
          choosePosition: position == null,
        );
      } finally {
        info.picture.dispose();
      }
    } catch (e, stackTrace) {
      unawaited(_showImportError(e, stackTrace));
    }
    return null;
  }

  @useResult
  Future<ImportResult?> importText(
    Uint8List bytes,
    NoteData document, {
    Offset? position,
    required bool isMarkdown,
  }) async {
    try {
      final firstPos = position ?? Offset.zero;
      String contentString;
      try {
        contentString = utf8.decode(bytes);
      } on FormatException {
        contentString = String.fromCharCodes(bytes);
      }
      final state = _getState();
      final background =
          state?.page.backgrounds.firstOrNull?.defaultColor ?? SRGBColor.white;
      final foreground = background.toColor().isDark()
          ? SRGBColor.white
          : SRGBColor.black;
      final styleSheet = await findStyleSheet();
      return ImportResult(
        service: this,
        document: document,
        elements: [
          isMarkdown
              ? MarkdownElement(
                  position: firstPos.toPoint(),
                  text: contentString,
                  foreground: foreground,
                  styleSheet: styleSheet,
                )
              : TextElement(
                  position: firstPos.toPoint(),
                  area: text.TextArea(
                    paragraph: text.TextParagraph(
                      textSpans: [text.TextSpan(text: contentString)],
                    ),
                  ),
                  styleSheet: styleSheet,
                  foreground: foreground,
                ),
        ],
        choosePosition: position == null,
      );
    } catch (e, stackTrace) {
      unawaited(_showImportError(e, stackTrace));
    }
    return null;
  }

  @useResult
  Future<ImportResult?> importPdf(
    Uint8List bytes,
    NoteData document, {
    Offset? position,
    String? name,
    bool advanced = true,
    // The PDF becomes a notebook of its own.
    bool ownNotebook = false,
    // What a converted document lost on its way.
    Set<String> missing = const {},
  }) async {
    LoadingDialogHandler? dialog;
    PdfDocument? pdfDocument;
    PagePictures? thumbnails;
    try {
      if (!context.mounted) return null;
      dialog = showLoadingDialog(context);
      final firstPos = position ?? Offset.zero;
      final localizations = AppLocalizations.of(context);
      try {
        pdfDocument = await PdfDocument.openData(bytes);
      } on PdfPasswordException {
        throw const ImportRefused(
          'Das PDF ist mit einem Kennwort geschützt. Speichere es einmal ohne '
          'Kennwort, dann klappt der Import.',
        );
      } on PdfException {
        throw const ImportRefused('Das PDF ist beschädigt oder unvollständig.');
      }
      final elements = pdfDocument.pages;
      if (!context.mounted) return null;
      List<int> pages = .generate(elements.length, (index) => index);
      final settings = getSettingsCubit();
      // A sheet ends at its edge. Everything below it would be cut off, so
      // every page of the PDF gets a sheet of its own.
      final target = _getState()?.page ?? document.getPage();
      final onSheet = ownNotebook || target != null && sheetOf(target) != null;
      var column = NotesColumn.last(settings.state);
      bool spreadToPages = onSheet || settings.state.spreadPages,
          createAreas = true,
          createExportPreset = true,
          invert = false;
      var importScale = 1.0;
      SRGBColor background = BasicColors.whiteTransparent;
      if (advanced) {
        // Selection only needs thumbnails, not full-resolution page images.
        // The pictures of a long script would fill the memory.
        final side = elements.length > 40 ? 256 : 512;
        final pictures = thumbnails = PagePictures(elements.length, (i) async {
          final raster = elements[i];
          final scale = min(1.0, side / max(raster.width, raster.height));
          final width = max(1, (raster.width * scale).round());
          final height = max(1, (raster.height * scale).round());
          final pdfImage = await raster.render(
            width: width,
            height: height,
            fullWidth: width.toDouble(),
            fullHeight: height.toDouble(),
          );
          if (pdfImage == null) {
            throw StateError('Failed to render PDF page ${i + 1}');
          }
          try {
            return await pdfImage.createImage();
          } finally {
            pdfImage.dispose();
          }
        });
        // A document that cannot be drawn at all says so before the choice.
        if (elements.isNotEmpty) await pictures.of(0);
        if (!context.mounted) return null;
        dialog?.close();
        dialog = null;
        final callback = await openDialog<PageDialogCallback>(
          context: context,
          builder: (context) => ImportPagesDialog(
            pages: pictures,
            name: name,
            spreadToPages: spreadToPages,
            onSheet: onSheet,
            ownNotebook: ownNotebook,
            column: column,
            missing: missing,
          ),
        );
        if (callback == null || !context.mounted) return null;
        pages = callback.pages;
        spreadToPages = callback.spreadToPages;
        createAreas = callback.createAreas;
        createExportPreset = callback.createExportPreset;
        invert = callback.invert;
        background = callback.background;
        name = callback.name;
        importScale = callback.scale;
        if (spreadToPages) {
          column = callback.column;
          unawaited(settings.setFlags(column.flags));
        }
      }
      String getPageName(int index) {
        if (name?.isEmpty ?? true) return localizations.pageIndex(index + 1);
        return '$name ${index + 1}';
      }

      dialog ??= showLoadingDialog(context);
      final selectedElements = <PdfElement>[];
      final areas = <Area>[];
      final documentPages = <(String?, DocumentPage)>[];
      final exportPresetAreas = <AreaPreset>[];
      var y = firstPos.dy;
      var current = 0;
      final state = bloc?.state;
      final pdfSource = spreadToPages
          ? document.importPdf(bytes).$2
          : '$kAssetScheme://${createUniqueId()}';

      for (var i = 0; i < pages.length; i++) {
        var raster = elements[pages[i]];
        try {
          await Future.delayed(const Duration(milliseconds: 1));
          dialog?.setProgress(current / pages.length);
          current++;
          final height = pdfPointsToCanvasUnits(raster.height) * importScale;
          final width = pdfPointsToCanvasUnits(raster.width) * importScale;
          final pageName = getPageName(i);
          final element = PdfElement(
            height: height,
            width: width,
            source: pdfSource,
            page: pages[i],
            position: spreadToPages ? const Point(0, 0) : Point(firstPos.dx, y),
            invert: invert,
            background: background,
          );
          final area = Area(
            height: height,
            width: width,
            position: Point(firstPos.dx, y),
            name: pageName,
          );
          if (spreadToPages) {
            documentPages.add((
              pageName,
              DocumentPage(
                layers: [
                  DocumentLayer(content: [element], id: createUniqueId()),
                ],
                areas: [column.areaFor(Size(width, height), pageName)],
                backgrounds: [
                  column.backgroundFor(Size(width, height), dark: invert),
                ],
              ),
            ));
            exportPresetAreas.add(AreaPreset(name: pageName, page: pageName));
          } else {
            selectedElements.add(element);
            areas.add(area);
            exportPresetAreas.add(
              AreaPreset(
                name: pageName,
                page:
                    (state as DocumentLoadSuccess?)?.pageName ??
                    document.getPages(true).firstOrNull ??
                    '',
              ),
            );
            y += height;
          }
        } catch (e, stackTrace) {
          openDialog(
            context: context,
            builder: (context) => UnknownImportConfirmationDialog(
              message: e.toString(),
              stackTrace: stackTrace,
            ),
          );
        }
      }
      dialog?.close();
      final sheet = spreadToPages || ownNotebook || target == null
          ? null
          : sheetOf(target);
      final onOnePage = sheet == null
          ? selectedElements
          : fitOntoSheet(selectedElements, sheet);
      if (sheet != null) createAreas = false;
      final notebook = ownNotebook && documentPages.isNotEmpty
          ? _beginAnew(document, dark: invert)
          : document;
      return ImportResult(
        service: this,
        document: notebook,
        elements: onOnePage,
        sheet: sheet,
        pages: documentPages,
        areas: spreadToPages || !createAreas ? [] : areas,
        choosePosition: position == null && sheet == null,
        assets: {pdfSource: bytes},
        exportPresets: [
          if (exportPresetAreas.isNotEmpty &&
              createExportPreset &&
              (spreadToPages || createAreas))
            ExportPreset(
              name: (name?.isEmpty ?? true) ? localizations.pdf : name!,
              areas: exportPresetAreas,
            ),
        ],
      );
    } catch (e, stackTrace) {
      dialog?.close();
      dialog = null;
      if (!context.mounted) return null;
      await _showImportError(e, stackTrace);
    } finally {
      dialog?.close();
      await thumbnails?.dispose();
      await pdfDocument?.dispose();
    }
    return null;
  }

  /// The notebook begins with what is imported, not with an empty sheet.
  static NoteData _beginAnew(NoteData document, {required bool dark}) {
    var notebook = document;
    for (final page in document.getPages(true)) {
      if (document.getPage(page)?.content.isEmpty ?? false) {
        notebook = notebook.removePage(page);
      }
    }
    // It may come from a dark sheet with white pens.
    if (notebook.getInfo() case final info?) {
      notebook = notebook.setInfo(
        info.copyWith(
          tools: [for (final tool in info.tools) inkedFor(tool, dark: dark)],
        ),
      );
    }
    return notebook;
  }

  /// A notebook of Goodnotes, Notability or Samsung Notes, with strokes that
  /// stay strokes.
  @useResult
  Future<ImportResult?> importForeignNotes(
    Uint8List bytes,
    NoteData document, {
    String? name,
    // It becomes a notebook of its own.
    bool ownNotebook = false,
  }) async {
    if (!context.mounted) return null;
    LoadingDialogHandler? dialog = showLoadingDialog(context);
    final localizations = AppLocalizations.of(context);
    try {
      final (:pages, :assets, :missing) = await convertForeignNotes(
        bytes,
        onProgress: (progress) => dialog?.setProgress(progress),
      );
      dialog?.close();
      dialog = null;
      if (missing.isNotEmpty && context.mounted) {
        await openDialog<void>(
          context: context,
          builder: (context) => ForeignNotesDialog(missing: missing),
        );
      }
      final prefix = ownNotebook ? '' : name?.trim() ?? '';
      return ImportResult(
        service: this,
        document: ownNotebook
            ? _beginAnew(document, dark: isDarkPaper(pages.first.backgrounds))
            : document,
        assets: assets,
        pages: [
          for (final (i, page) in pages.indexed)
            if (prefix.isEmpty
                    ? localizations.pageIndex(i + 1)
                    : '$prefix ${i + 1}'
                case final title)
              (
                title,
                page.copyWith(
                  areas: [for (final e in page.areas) e.copyWith(name: title)],
                ),
              ),
        ],
      );
    } catch (e, stackTrace) {
      dialog?.close();
      dialog = null;
      await _showImportError(e, stackTrace);
    } finally {
      dialog?.close();
    }
    return null;
  }

  Future<void> export() async {
    final bloc = this.bloc;
    final state = bloc?.state;
    if (state is! DocumentLoadSuccess) return;
    final fileType = bloc?.editorController.saveCubit.state.location.fileType;
    final editorController = bloc!.editorController;
    final viewport = editorController.rendererCubit.state.cameraViewport;
    switch (fileType) {
      case .note:
      case .textNote:
        exportData(context, await state.saveData());
        break;
      case .image:
        return showExportDialog(
          context,
          bloc: bloc,
          options: ImageExportOptions(
            height: viewport.height?.toDouble() ?? 1000.0,
            width: viewport.width?.toDouble() ?? 1000.0,
            scale: viewport.scale,
            x: viewport.x,
            y: viewport.y,
          ),
        );
      case .pdf:
        return showExportDialog(
          context,
          bloc: bloc,
          format: .pdf,
          areas: state.page.areas
              .map((e) => AreaPreset(name: e.name, area: e))
              .toList(),
        );
      case .svg:
        return showExportDialog(
          context,
          bloc: bloc,
          options: SvgExportOptions(
            width: (viewport.width ?? 1000) / viewport.scale,
            height: (viewport.height ?? 1000) / viewport.scale,
            x: viewport.x,
            y: viewport.y,
          ),
        );
      default:
        return;
    }
  }

  Future<bool> importArchive(
    Uint8List bytes, {
    DocumentFileSystem? fileSystem,
  }) async {
    final archive = ZipDecoder().decodeBytes(bytes);
    final data = NoteData.fromArchive(archive);
    if (data.isValid) {
      fileSystem ??= getDocumentSystem();
      var document = await (await importBfly(bytes))?.export();
      if (document != null) {
        document = addConnectionPasswordToNoteData(
          fileSystem.storage,
          document,
        );
        await fileSystem.createFile(
          p.join(path ?? '', sanitizeExportFileName(document.name)),
          document.toFile(),
        );
      }
      return document != null;
    }
    return _importArchive(archive, fileSystem: fileSystem);
  }

  Future<bool> _importArchive(
    Archive archive, {
    DocumentFileSystem? fileSystem,
  }) async {
    try {
      fileSystem ??= getDocumentSystem();
      final files = archive
          .where(
            (file) => file.isFile && file.name.toLowerCase().endsWith('.bfly'),
          )
          .toList();
      if (files.isEmpty) return false;
      // Validate the complete batch before importing any documents. ZIP paths
      // must remain relative on every platform, including Windows.
      for (final file in files) {
        final name = file.name.replaceAll('\\', '/');
        if (file.isSymbolicLink ||
            name.contains('\u0000') ||
            p.posix.isAbsolute(name) ||
            name.contains(':') ||
            name.split('/').contains('..')) {
          throw FormatException('Unsafe archive entry', file.name);
        }
      }
      for (final file in files) {
        final bytes = file.readBytes();
        if (bytes == null) continue;
        final noteFile = await (await importBfly(
          bytes,
          advanced: false,
          preserveEncrypted: true,
        ))?.exportFile();
        if (noteFile != null) {
          await fileSystem.createFile(
            p.join(path ?? '', file.name.replaceAll('\\', '/')),
            noteFile,
          );
        }
      }
      return true;
    } catch (e, stackTrace) {
      unawaited(_showImportError(e, stackTrace));
      return false;
    }
  }
}
