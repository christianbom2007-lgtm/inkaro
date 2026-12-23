import 'package:butterfly/widgets/feel.dart';

import 'dart:math';

import 'package:butterfly/api/file_system.dart';
import 'package:butterfly/api/open.dart';
import 'package:butterfly/bloc/document_bloc.dart';
import 'package:butterfly/cubits/editor_controller.dart';
import 'package:butterfly/cubits/transform.dart';
import 'package:butterfly/helpers/brightness.dart';
import 'package:butterfly/models/defaults.dart';
import 'package:butterfly/models/viewport.dart';
import 'package:butterfly/services/logger.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:butterfly_api/butterfly_text.dart' as text;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:lw_file_system/lw_file_system.dart';
import 'package:material_leap/material_leap.dart';
import 'package:material_ui/material_ui.dart';
import 'package:butterfly/widgets/symbol.dart';

const noteLinkKey = 'verknuepfung';

/// The note a piece of text leads to, if it is a link.
String? noteLinkOf(PadElement element) => switch (element) {
  TextElement(:final extra) => extra[noteLinkKey] as String?,
  _ => null,
};

PadElement createNoteLink(
  String path,
  Point<double> position, {
  required bool dark,
}) {
  final name = path.split('/').last.replaceFirst(RegExp(r'\.bfly$'), '');
  final color = dark
      ? const SRGBColor(0xFF9DB8FF)
      : const SRGBColor(0xFF2F5FD0);
  return PadElement.text(
    id: createUniqueId(),
    position: position,
    foreground: color,
    extra: {noteLinkKey: path},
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

Future<void> openNoteLink(BuildContext context, String path) async {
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
    await openFile(context, false, AssetLocation.local(target));
  } catch (error, stackTrace) {
    talker.error('Verknüpfung öffnen', error, stackTrace);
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
  const fresh = '';
  var path = await openDialog<String>(
    context: context,
    builder: (context) => SimpleDialog(
      title: const Text('Verknüpfen mit'),
      children: [
        SimpleDialogOption(
          onPressed: () => Navigator.pop(context, fresh),
          child: const ListTile(
            leading: PhosphorIcon(PhosphorIconsLight.plus),
            title: Text('Neues Whiteboard'),
          ),
        ),
        for (final note in notes)
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, note),
            child: ListTile(
              leading: const PhosphorIcon(PhosphorIconsLight.notebook),
              title: Text(note.split('/').last.replaceFirst('.bfly', '')),
              subtitle: note.contains('/')
                  ? Text(note.substring(0, note.lastIndexOf('/')))
                  : null,
            ),
          ),
      ],
    ),
  );
  if (path == null) return;
  try {
    if (path == fresh) {
      final template = await DocumentDefaults.createTemplate(
        backgrounds: [
          Background.texture(texture: PatternTemplate.dottedDark.create()),
        ],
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
    bloc.add(
      ElementsCreated([
        createNoteLink(
          path,
          Point(position.dx, position.dy),
          dark: isDarkGround(state.page.backgrounds),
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
          if (renderer.rect case final rect?) (path, rect),
    ];
    if (links.isEmpty) return const SizedBox.shrink();
    return BlocBuilder<TransformCubit, CameraTransform>(
      builder: (context, transform) => Stack(
        children: [
          for (final (path, rect) in links)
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
                    onTap: () => openNoteLink(context, path),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
