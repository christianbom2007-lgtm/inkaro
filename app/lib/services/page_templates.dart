import 'dart:convert';

import 'package:butterfly/helpers/element.dart';
import 'package:butterfly/models/paper.dart';
import 'package:butterfly/services/day_page.dart';
import 'package:butterfly/services/task_text.dart';
import 'package:butterfly/views/note_links.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:lw_file_system/lw_file_system.dart';

/// Own templates are the pages of this notebook. That way they are synced,
/// sorted, changed and deleted like everything else.
const templateNote = 'Seitenvorlagen';

/// What stands in curly brackets in a typed text and is filled in later.
Map<String, String> templateFields({
  required String course,
  required DateTime now,
  required int number,
}) {
  final [weekday, date] = longDay(now).split(', ');
  return {
    '{datum}': dayName(now),
    '{tag}': '$date ${now.year}',
    '{wochentag}': weekday,
    '{fach}': course,
    '{seite}': '$number',
  };
}

Object? _fill(Object? json, Map<String, String> fields) => switch (json) {
  final Map map => {
    for (final MapEntry(:key, :value) in map.entries)
      key: key == 'text' && value is String
          ? value.replaceAllMapped(
              RegExp(r'\{\p{L}+\}', unicode: true),
              (e) => fields[e[0]!.toLowerCase()] ?? e[0]!,
            )
          : _fill(value, fields),
  },
  final List list => [for (final item in list) _fill(item, fields)],
  _ => json,
};

/// [page] with everything filled in that is known on [fields].
DocumentPage fillTemplate(DocumentPage page, Map<String, String> fields) =>
    page.mapLayers(
      (layer) => layer.copyWith(
        content: [
          for (final element in layer.content)
            element is TextElement || element is MarkdownElement
                ? PadElement.fromJson(
                    (_fill(jsonDecode(jsonEncode(element)), fields) as Map)
                        .cast<String, dynamic>(),
                  )
                : element,
        ],
      ),
    );

/// [page] with its pictures inside, so that it can go to another notebook.
DocumentPage packPage(NoteData note, DocumentPage page) =>
    DocumentPageDataExtension.fromDataJson(page.toDataJson(note));

/// Two small texts at the top of a sheet, to be filled in later.
DocumentPage withFields(
  DocumentPage page,
  Paper look, {
  required bool date,
  required bool course,
}) {
  if (!date && !course || page.layers.isEmpty) return page;
  final area = page.areas.firstOrNull;
  final (:ink, :soft, accent: _) = inksFor(look);
  final width = (area?.width ?? 210 * unitsPerMm) / unitsPerMm;
  final left = (area?.position.x ?? 0) / unitsPerMm;
  final top = (area?.position.y ?? 0) / unitsPerMm;
  final fields = [
    if (course)
      writeOnPage('{fach}', left + 12, top + 5, 18, ink, width: width / 2 - 14),
    if (date)
      writeOnPage('{datum}', left + width - 40, top + 5, 18, soft, width: 34),
  ];
  return page.copyWith(
    layers: [
      ...page.layers.take(page.layers.length - 1),
      page.layers.last.copyWith(
        content: [...page.layers.last.content, ...fields],
      ),
    ],
  );
}

/// Keeps [page] as the template [name]. Returns the name it got.
Future<String> saveTemplate(
  TypedDirectoryFileSystem<NoteFile> system,
  DocumentPage page,
  String name,
) async {
  var given = name;
  await changeNotebook(
    system,
    note: templateNote,
    paper: Paper.standardDark,
    change: (data) {
      final names = {for (final e in data.getPagesWithNames()) e.$1};
      for (var i = 2; names.contains(given); i++) {
        given = '$name $i';
      }
      final layers = <DocumentLayer>[];
      for (final layer in page.layers) {
        final List<PadElement> content;
        (data, content) = importAssets((
          data,
          layer.content,
          alreadyImported: null,
          assets: null,
          onInvalidate: null,
        ));
        layers.add(layer.copyWith(content: content));
      }
      return data
          .addPage(page.copyWith(layers: layers), given, addNumber: false)
          .$1;
    },
  );
  return given;
}

/// The notebook with all templates and where it lies, or null.
Future<({NoteData note, String path})?> readTemplates(
  TypedDirectoryFileSystem<NoteFile> system,
) async {
  final path = resolveNoteLink('$templateNote.bfly', await noteFiles(system));
  if (path == null) return null;
  final asset = await system.getAsset(path);
  final note = asset is FileSystemFile<NoteFile> ? asset.data?.load() : null;
  return note == null ? null : (note: note, path: path);
}
