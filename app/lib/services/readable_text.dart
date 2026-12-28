import 'package:butterfly/services/asset.dart';
import 'package:butterfly/services/logger.dart';
import 'package:butterfly/services/note_export.dart';
import 'package:butterfly_api/butterfly_api.dart';

/// The notebook as Markdown, for people and programs that read text better
/// than pictures. The PDF of a notebook consists of pictures of its pages.
///
/// It has everything that was typed and the text of imported PDFs. Where
/// somebody wrote by hand it points to the page of the PDF.
Future<String> notebookMarkdown(
  NoteData note,
  String title, {
  Future<void> Function()? between,
}) async {
  final assets = AssetService();
  final text = StringBuffer()
    ..writeln('---')
    ..writeln('quelle: Inkaro')
    ..writeln('---')
    ..writeln()
    ..writeln('# ${_line(title)}');
  try {
    final typed = typedText(note);
    for (final (index, (name, id)) in note.getPagesWithNames().indexed) {
      final number = index + 1;
      text
        ..writeln()
        ..writeln(
          name.trim().isEmpty
              ? '## Seite $number'
              : '## Seite $number: ${_line(name)}',
        );
      final content = note.getPage(id)?.content ?? const <PadElement>[];
      var empty = true;
      if (typed[index].$2.trim() case final words when words.isNotEmpty) {
        empty = false;
        text
          ..writeln()
          ..writeln(words);
      }
      for (final element in content.whereType<PdfElement>()) {
        final words = await _imported(assets, note, element);
        if (words.isEmpty) continue;
        empty = false;
        text
          ..writeln()
          ..writeln('Text aus dem eingefügten PDF, Blatt ${element.page + 1}:')
          ..writeln()
          ..writeln(
            words.split('\n').map((e) => '> $e'.trimRight()).join('\n'),
          );
      }
      final drawn = [
        if (content.any((e) => e is PenElement)) 'Handschrift',
        if (content.any((e) => e is ImageElement)) 'Bilder',
      ];
      if (drawn.isNotEmpty) {
        text
          ..writeln()
          ..writeln(
            '*${drawn.join(' und ')}: siehe Seite $number der PDF-Datei '
            'mit demselben Namen.*',
          );
      } else if (empty) {
        text
          ..writeln()
          ..writeln('*Leere Seite.*');
      }
      await between?.call();
    }
  } finally {
    await assets.dispose();
  }
  return '$text';
}

String _line(String text) => text.replaceAll(RegExp(r'\s+'), ' ').trim();

Future<String> _imported(
  AssetService assets,
  NoteData note,
  PdfElement element,
) async {
  try {
    final document = await assets.getPdfDocument(element.source, note);
    final page = document?.pages.elementAtOrNull(element.page);
    final text = (await page?.loadText())?.fullText ?? '';
    return text.replaceAll('\r\n', '\n').replaceAll('\r', '\n').trim();
  } catch (error, stackTrace) {
    talker.warning('Text im PDF', error, stackTrace);
    return '';
  }
}
