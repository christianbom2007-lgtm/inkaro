import 'dart:convert';

import 'package:butterfly/api/file_system.dart';
import 'package:butterfly/bloc/document_bloc.dart';
import 'package:butterfly/services/logger.dart';
import 'package:butterfly/views/note_links.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:flutter/foundation.dart';
import 'package:lw_file_system/lw_file_system.dart';

/// Marks an element as the place where a term is explained.
const termKey = 'begriff';

/// The term a link leads to, beside the notebook in [noteLinkKey].
const termLinkKey = 'zum_begriff';

String? termOf(PadElement element) => switch (element.extra[termKey]) {
  final String term when term.isNotEmpty => term,
  _ => null,
};

/// A term also becomes a heading in Obsidian, where some signs end a link.
String cleanTerm(String value) => value
    .replaceAll(RegExp(r'[\[\]|#^\\\x00-\x1f]'), ' ')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

/// Whether two names mean the same term.
bool sameTerm(String a, String b) =>
    cleanTerm(a).toLowerCase() == cleanTerm(b).toLowerCase();

/// A place in a notebook that explains a term or leads to one.
class const TermPlace({
  required final String term,
  required final String path,

  /// The id of the page, and its name.
  required final String page,
  required final String pageName,
}) {
  String get note => path.split('/').last.replaceFirst(RegExp(r'\.bfly$'), '');
}

typedef Terms = ({List<TermPlace> meanings, List<TermPlace> links});

RegExp _find(String key) => RegExp('"$key"\\s*:\\s*("(?:[^"\\\\]|\\\\.)*")');
final _meaning = _find(termKey), _links = _find(termLinkKey);

/// Looks through the raw pages. Strokes are never decoded for this.
Terms termsIn(NoteData note, String path) {
  final meanings = <TermPlace>[], links = <TermPlace>[];
  for (final (name, id) in note.getPagesWithNames()) {
    final raw = note.getRawPage(id);
    if (raw == null) continue;
    final text = utf8.decode(raw, allowMalformed: true);
    for (final (pattern, list) in [(_meaning, meanings), (_links, links)]) {
      final here = <String>{};
      for (final match in pattern.allMatches(text)) {
        final String term;
        try {
          term = jsonDecode(match.group(1)!) as String;
        } on FormatException {
          continue;
        }
        if (term.isEmpty || !here.add(term)) continue;
        list.add(TermPlace(term: term, path: path, page: id, pageName: name));
      }
    }
  }
  return (meanings: meanings, links: links);
}

Terms _read((String, Uint8List) input) {
  final (path, bytes) = input;
  final file = NoteFile(bytes);
  final note = file.isEncrypted() ? null : file.load();
  return note == null
      ? (meanings: const [], links: const [])
      : termsIn(note, path);
}

String _folder(String path) =>
    path.contains('/') ? path.substring(0, path.lastIndexOf('/')) : '';

/// The terms of a subject: of all notebooks in the folder of the open one,
/// which is taken as it is now and not as it was saved.
Future<Terms> termsOfSubject(
  DocumentFileSystem system,
  List<String> files,
  String own,
  NoteData open,
) async {
  final meanings = <TermPlace>[], links = <TermPlace>[];
  void add(Terms terms) {
    meanings.addAll(terms.meanings);
    links.addAll(terms.links);
  }

  add(termsIn(open, own));
  for (final file in files) {
    final path = file.replaceFirst(RegExp('^/+'), '');
    if (path == own || _folder(path) != _folder(own)) continue;
    try {
      final asset = await system.getAsset(path);
      final data = asset is FileSystemFile<NoteFile> ? asset.data?.data : null;
      if (data == null) continue;
      add(
        data.length < 500000
            ? _read((path, data))
            : await compute(_read, (path, data)),
      );
    } catch (error, stackTrace) {
      // One broken notebook must not hide the terms of the others.
      talker.warning('Begriffe in $path', error, stackTrace);
    }
  }
  meanings.sort((a, b) => a.term.toLowerCase().compareTo(b.term.toLowerCase()));
  return (meanings: meanings, links: links);
}

/// Where the open notebook lies.
String pathOfOpen(DocumentBloc bloc) =>
    bloc.editorController.saveCubit.state.location.pathWithoutLeadingSlash;
