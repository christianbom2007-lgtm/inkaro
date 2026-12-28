part of 'handler.dart';

class AssetHandler extends Handler<AssetTool> {
  AssetHandler(super.data);

  @override
  void onTapUp(TapUpDetails details, EventContext context) {
    final globalPos = context.getCameraTransform().localToGlobal(
      details.localPosition,
    );
    showImportAssetWizard(
      data.importType,
      context.buildContext,
      context.getDocumentBloc(),
      context.getImportService(),
      position: globalPos,
      advanced: data.advanced,
    );
  }
}

(AssetFileType, Uint8List, String) _picked((Uint8List, String, String) file) {
  final (bytes, extension, name) = file;
  final type =
      AssetFileTypeHelper.fromFileExtension(extension) ?? AssetFileType.note;
  // The language of source code is only told by its ending.
  return (type, bytes, type == AssetFileType.code ? '$name.$extension' : name);
}

/// Picks files and puts them right into the open note: pages of a PDF as they
/// are chosen, everything else where one is looking.
Future<void> importIntoNote(BuildContext context) async {
  final bloc = context.read<DocumentBloc>();
  final service = context.read<ImportService>();
  final screen = MediaQuery.sizeOf(context);
  final files = await importFiles(context, types: AssetFileType.values);
  final state = bloc.state;
  if (files.isEmpty || state is! DocumentLoadSuccess) return;
  final result = await service.importBatch(
    files.map(_picked),
    document: state.data,
  );
  if (result == null || bloc.isClosed) return;
  final camera = bloc.transformCubit.state;
  // A picture comes into the middle of what one sees of the sheet, and never
  // hangs over its edge.
  final view = camera.localToGlobalRect(Offset.zero & screen);
  final page = bloc.state.page;
  final sheet = page == null ? null : sheetOf(page);
  final room = sheet != null && sheet.overlaps(view)
      ? sheet.intersect(view)
      : view;
  var corner = camera.localToGlobal(
    Offset(screen.width * .12, screen.height * .2),
  );
  if (result.elements case [final ImageElement image]) {
    final (x, y) = switch (image.constraints) {
      ScaledElementConstraints(:final scaleX, :final scaleY) => (
        scaleX,
        scaleY,
      ),
      _ => (1.0, 1.0),
    };
    final size = Size(image.width * x, image.height * y);
    final fit = [
      1.0,
      room.width * .8 / size.width,
      room.height * .8 / size.height,
    ].reduce(min);
    result.elements[0] = image.copyWith(
      constraints: ElementConstraints.scaled(scaleX: x * fit, scaleY: y * fit),
    );
    corner = room.center - (size * fit).center(Offset.zero);
  }
  await result.submit(
    position: corner,
    viewportRotation: camera.rotation,
    place: true,
  );
}

Future<void> showImportAssetWizard(
  ImportType type,
  BuildContext context,
  DocumentBloc bloc,
  ImportService service, {
  Offset? position,
  bool advanced = true,
}) async {
  final viewportRotation = position == null
      ? 0.0
      : bloc.transformCubit.state.rotation;

  Future<void> importAsset(
    AssetFileType type,
    Uint8List bytes, {
    String? name,
  }) async {
    final state = bloc.state;
    if (state is! DocumentLoaded) return;
    await service
        .import(
          type,
          bytes,
          document: state.data,
          position: position,
          advanced: advanced,
          name: name,
        )
        .then(
          (e) =>
              e?.submit(position: position, viewportRotation: viewportRotation),
        );
  }

  Future<void> importWithDialog(
    List<AssetFileType> type, {
    bool multiple = false,
  }) async {
    final files = await importFiles(context, types: type, multiple: multiple);
    final state = bloc.state;
    if (state is! DocumentLoaded || files.isEmpty) return;
    final result = await service.importBatch(
      files.map(_picked),
      document: state.data,
      position: position,
      advanced: advanced,
    );
    await result?.submit(
      position: position,
      viewportRotation: viewportRotation,
    );
  }

  if (!await type.isAvailable()) return;

  switch (type) {
    case .file:
      return importWithDialog(AssetFileType.values, multiple: true);
    case .oneNote:
      return importWithDialog([
        AssetFileType.oneNote,
        AssetFileType.oneNotePackage,
      ]);
    case .image:
      return importWithDialog([AssetFileType.image], multiple: true);
    case .camera:
      return scanIntoNote(context);
    case .svg:
      return importWithDialog([AssetFileType.svg]);
    case .svgText:
      final controller = TextEditingController();
      final result = await openDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(AppLocalizations.of(context).import),
          scrollable: true,
          content: TextField(
            maxLines: null,
            minLines: 3,
            controller: controller,
            autocorrect: false,
            autofocus: true,
            decoration: InputDecoration(
              hintText: AppLocalizations.of(context).svgText,
              border: OutlineInputBorder(),
              suffixIcon: IconButton(
                icon: const PhosphorIcon(PhosphorIconsLight.clipboard),
                onPressed: () async {
                  final clipboard = await Clipboard.getData(
                    Clipboard.kTextPlain,
                  );
                  final data = clipboard?.text;
                  if (data != null) controller.text = data;
                },
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(AppLocalizations.of(context).import),
            ),
          ],
        ),
      );
      if (result != true) return;
      return importAsset(AssetFileType.svg, utf8.encode(controller.text));
    case .pdf:
      return importWithDialog([AssetFileType.pdf]);
    case .document:
      return importWithDialog([
        AssetFileType.note,
        AssetFileType.textNote,
        AssetFileType.oneNote,
        AssetFileType.oneNotePackage,
        AssetFileType.foreignNotes,
      ]);
    case .markdown:
      return importWithDialog([AssetFileType.markdown]);
    case .xopp:
      return importWithDialog([AssetFileType.xopp]);
  }
}
