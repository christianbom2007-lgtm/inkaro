import 'dart:async';
import 'dart:math';

import 'package:butterfly/models/paper.dart';
import 'package:butterfly/api/file_system.dart';
import 'package:butterfly/api/open.dart';
import 'package:butterfly/bloc/document_bloc.dart';
import 'package:butterfly/cubits/editor_controller.dart';
import 'package:butterfly/cubits/transform.dart';
import 'package:butterfly/helpers/brightness.dart';
import 'package:butterfly/models/defaults.dart';
import 'package:butterfly/models/viewport.dart';
import 'package:butterfly/dialogs/page_link.dart';
import 'package:butterfly/dialogs/terms.dart';
import 'package:butterfly/services/jump_back.dart';
import 'package:butterfly/services/logger.dart';
import 'package:butterfly/services/note_export.dart';
import 'package:butterfly/services/terms.dart';
import 'package:butterfly/views/main.dart';
import 'package:butterfly/views/page_peek.dart';
import 'package:butterfly/widgets/feel.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:butterfly_api/butterfly_text.dart' as text;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:lw_file_system/lw_file_system.dart';
import 'package:material_leap/material_leap.dart';
import 'package:material_ui/material_ui.dart';

const noteLinkKey = 'verknuepfung';

/// The page a link leads to, beside the notebook in [noteLinkKey]. It is a
/// name, because the id of a page changes when pages are moved.
const pageLinkKey = 'zu_seite';

/// The note a piece of text or a picture leads to, if it is a link.
String? noteLinkOf(PadElement element) => switch (element) {
  TextElement(:final extra) || ImageElement(:final extra)
      when extra[noteLinkKey] is String =>
    extra[noteLinkKey] as String,
  _ => null,
};

String? linkedPageOf(PadElement element) =>
    switch (element.extra[pageLinkKey]) {
      final String page when page.isNotEmpty => page,
      _ => null,
    };

String noteNameOf(String path) =>
    path.split('/').last.replaceFirst(RegExp(r'\.bfly$'), '');

PadElement createNoteLink(
  String path,
  Point<double> position, {
  required bool dark,
  String? term,
  String? page,
}) {
  final name = term ?? [noteNameOf(path), ?page].join(', ');
  final color = dark
      ? const SRGBColor(0xFF9DB8FF)
      : const SRGBColor(0xFF2F5FD0);
  return PadElement.text(
    id: createUniqueId(),
    position: position,
    foreground: color,
    extra: {noteLinkKey: path, termLinkKey: ?term, pageLinkKey: ?page},
    area: text.TextArea(
      paragraph: text.TextParagraph(
        textSpans: [
          text.InlineSpan.text(
            text: '→ $name',
            property: text.SpanProperty.defined(
              size: 16,
              color: color,
              underline: true,
            ),
          ),
        ],
      ),
    ),
  );
}

/// A link that shows its page. It keeps the picture of the day it was made.
Future<PadElement> createPictureLink(
  String path,
  String page,
  NoteData note,
  DocumentPage content,
  Point<double> position, {
  required bool dark,
}) async {
  final (:png, :size, :scale) = await drawPageLink(
    note,
    content,
    '${noteNameOf(path)}, $page',
    dark: dark,
  );
  return PadElement.image(
    id: createUniqueId(),
    position: position,
    width: size.width,
    height: size.height,
    constraints: ElementConstraints.scaled(scaleX: scale, scaleY: scale),
    source: UriData.fromBytes(png, mimeType: 'image/png').toString(),
    extra: {noteLinkKey: path, pageLinkKey: page},
  );
}

/// Finds the note again, also when it was moved to another folder.
String? resolveNoteLink(String path, Iterable<String> notes) {
  String clean(String value) => value.replaceFirst(RegExp('^/+'), '');
  final wanted = clean(path);
  final all = notes.map(clean).toList();
  if (all.contains(wanted)) return wanted;
  final sameName = all
      .where((e) => e.split('/').last == wanted.split('/').last)
      .toList();
  return sameName.length == 1 ? sameName.single : null;
}

Future<List<String>> noteFiles(DocumentFileSystem system) async {
  final root = await system.getAsset(
    '',
    listLevel: allListLevel,
    readData: false,
  );
  final result = <String>[];
  void collect(FileSystemEntity<NoteFile> entity) {
    if (entity is FileSystemDirectory<NoteFile>) {
      entity.assets.forEach(collect);
    } else if (entity.path.toLowerCase().endsWith('.bfly')) {
      result.add(entity.path);
    }
  }

  if (root != null) collect(root);
  return result..sort();
}

String? _ownPath(BuildContext context) => context
    .read<EditorController?>()
    ?.saveCubit
    .state
    .location
    .pathWithoutLeadingSlash;

/// Opens the notebook at [path], at [page] if the link names one.
Future<void> openNoteLink(
  BuildContext context,
  String path, [
  String? page,
]) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    final system = context.read<ButterflyFileSystem>().buildDocumentSystem();
    final target = resolveNoteLink(path, await noteFiles(system));
    if (!context.mounted) return;
    if (target == null) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text('Die verknüpfte Notiz gibt es nicht mehr.'),
        ),
      );
      return;
    }
    if (page != null && target == _ownPath(context)) {
      final bloc = context.read<DocumentBloc>(), state = bloc.state;
      final id = state is DocumentLoadSuccess
          ? state.data.resolvePageId(page)
          : null;
      if (id == null) {
        messenger.showSnackBar(
          SnackBar(content: Text('Die Seite „$page“ gibt es nicht mehr.')),
        );
        return;
      }
      if (id != (state as DocumentLoadSuccess).pageName) rememberJump(bloc);
      bloc.add(PageChanged(id));
      return;
    }
    if (page != null) ProjectPage.openAt(target, page);
    final place = rememberJump(context.read<DocumentBloc>());
    await openFile(context, false, AssetLocation.local(target));
    // This notebook stayed below the other one, which is closed again.
    if (place != null) forgetJump(place);
  } catch (error, stackTrace) {
    talker.error('Verknüpfung öffnen', error, stackTrace);
  }
}

Future<NoteData?> _readNote(DocumentFileSystem system, String path) async {
  final asset = await system.getAsset(path);
  final file = asset is FileSystemFile<NoteFile> ? asset.data : null;
  return file == null || file.isEncrypted() ? null : file.load();
}

/// Shows what is behind a link without leaving the page. From there it opens,
/// or stays in the small window beside the paper.
Future<void> previewNoteLink(
  BuildContext context,
  String path, [
  String? page,
]) async {
  final system = context.read<ButterflyFileSystem>().buildDocumentSystem();
  final state = context.read<DocumentBloc>().state;
  final own = _ownPath(context);
  String? target;
  Future<LinkView?> find() async {
    final found = target = resolveNoteLink(path, await noteFiles(system));
    if (found == null) return null;
    final note = found == own && state is DocumentLoadSuccess
        ? await state.saveData()
        : await _readNote(system, found);
    if (note == null) return null;
    final id =
        (page == null ? null : note.resolvePageId(page)) ??
        note.getPages(true).firstOrNull;
    final content = id == null ? null : note.getPage(id);
    if (id == null || content == null) return null;
    final name = note
        .getPagesWithNames()
        .where((e) => e.$2 == id)
        .firstOrNull
        ?.$1;
    return (
      title: [noteNameOf(found), if (page != null) ?name].join(', '),
      image: await drawPage(
        note,
        content,
        scaleFor: (bounds) => min(2, 1400 / bounds.longestSide),
      ),
      page: id,
    );
  }

  final view = find();
  final action = await openDialog<LinkAction>(
    context: context,
    builder: (_) => LinkPreviewDialog(
      view: view.onError((error, stackTrace) {
        talker.error('Verknüpfung ansehen', error, stackTrace);
        return null;
      }),
    ),
  );
  unawaited(
    view.then<void>(
      // The dialog still shows it while it fades out.
      (e) =>
          Future.delayed(const Duration(seconds: 1), () => e?.image.dispose()),
      onError: (Object _) {},
    ),
  );
  if (action == null || !context.mounted) return;
  switch (action) {
    case LinkAction.open:
      await openNoteLink(context, path, page);
    case LinkAction.beside:
      final found = await view;
      pagePeek.value = PeekTarget(
        path: target == own ? null : target,
        page: found?.page,
      );
  }
}

/// Lets the person pick a note or start a whiteboard, and puts a link to it
/// on the visible part of the page.
Future<void> insertNoteLink(BuildContext context) async {
  final bloc = context.read<DocumentBloc>();
  final controller = context.read<EditorController>();
  final system = context.read<ButterflyFileSystem>().buildDocumentSystem();
  final size = MediaQuery.sizeOf(context);
  final own = controller.saveCubit.state.location.pathWithoutLeadingSlash;
  final notes = (await noteFiles(system))
      .where((e) => e.replaceFirst(RegExp('^/+'), '') != own)
      .toList();
  if (!context.mounted) return;
  final start = bloc.state;
  if (start is! DocumentLoadSuccess) return;
  final target = await showLinkDialog(
    context,
    notes: notes,
    own: start.data.getPages(true).length > 1 ? own : null,
    terms: start.saveData().then(
      (open) => termsOfSubject(system, notes, own, open),
    ),
  );
  if (target == null) return;
  var path = target.path;
  try {
    PageChoice? choice;
    NoteData? linked;
    if (path != null && target.term == null) {
      final here = path == own;
      linked = here ? await start.saveData() : await _readNote(system, path);
      if (!context.mounted) return;
      // A protected notebook or one with a single page needs no question.
      if (linked != null && (here || linked.getPages(true).length > 1)) {
        choice = await showPageChoice(
          context,
          name: noteNameOf(path),
          note: linked,
          current: here ? start.pageName : null,
        );
        if (choice == null || !context.mounted) return;
      }
    }
    if (path == null) {
      final template = await DocumentDefaults.createTemplate(
        backgrounds: [Background.texture(texture: whiteboardPaper())],
      );
      final parts = own.split('/');
      final title = parts.last.replaceFirst('.bfly', '');
      final name = title.isEmpty ? 'Whiteboard' : '$title Whiteboard';
      final file = await system.createFileWithName(
        directory: parts.sublist(0, parts.length - 1).join('/'),
        name: name,
        suffix: '.bfly',
        template.createDocument(name: name, createdAt: DateTime.now()).toFile(),
      );
      path = file.pathWithoutLeadingSlash;
    }
    final state = bloc.state;
    if (state is! DocumentLoadSuccess) return;
    final position = controller.transformCubit.state.localToGlobal(
      Offset(size.width * .3, size.height * .3),
    );
    final page = choice?.page;
    final dark = isDarkGround(state.page.backgrounds);
    final shown = page == null || choice?.picture != true
        ? null
        : linked?.getPage(page);
    bloc.add(
      ElementsCreated([
        shown == null
            ? createNoteLink(
                path,
                Point(position.dx, position.dy),
                dark: dark,
                term: target.term,
                page: page,
              )
            : await createPictureLink(
                path,
                page!,
                linked!,
                shown,
                Point(position.dx, position.dy),
                dark: dark,
              ),
      ], pageName: state.pageName),
    );
  } catch (error, stackTrace) {
    talker.error('Verknüpfung anlegen', error, stackTrace);
  }
}

/// Makes the links on the page react to a single tap, whatever pen is active.
class NoteLinkLayer extends StatelessWidget {
  final CameraViewport viewport;
  const NoteLinkLayer(this.viewport, {super.key});

  @override
  Widget build(BuildContext context) {
    final links = [
      for (final renderer in viewport.visibleElements)
        if (noteLinkOf(renderer.element) case final path?)
          if (renderer.rect case final rect?)
            (
              path,
              renderer.element.extra[termLinkKey],
              linkedPageOf(renderer.element),
              rect,
            ),
    ];
    if (links.isEmpty) return const SizedBox.shrink();
    return BlocBuilder<TransformCubit, CameraTransform>(
      builder: (context, transform) => Stack(
        children: [
          for (final (path, term, page, rect) in links)
            Positioned.fromRect(
              rect: Rect.fromPoints(
                transform.globalToLocal(rect.topLeft),
                transform.globalToLocal(rect.bottomRight),
              ),
              child: Semantics(
                link: true,
                child: MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => term is String && term.isNotEmpty
                        ? showTerm(context, path, term)
                        : openNoteLink(context, path, page),
                    onLongPress: term is String && term.isNotEmpty
                        ? null
                        : () => previewNoteLink(context, path, page),
                    onSecondaryTap: term is String && term.isNotEmpty
                        ? null
                        : () => previewNoteLink(context, path, page),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
