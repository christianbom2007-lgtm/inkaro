import 'package:butterfly/services/asset.dart';
import 'package:butterfly/services/logger.dart';
import 'package:butterfly_api/butterfly_api.dart';

final _bullet = RegExp(r'^([•▪◦‣●○■□➢➔→*–—-]|\d{1,3}[.)]|[a-z]\))\s');
final _sentenceEnd = RegExp(r'[.!?:;…]["“”»)]?$');
final _small = RegExp(r'^[a-zäöüß]');

/// The lines of a printed page as paragraphs. A PDF only knows lines, and on a
/// narrow screen every one of them would break twice.
List<String> toParagraphs(String text) {
  final lines = [
    for (final line in text.split(RegExp(r'\r\n?|\n')))
      line.replaceAll(RegExp(r'[\s\u00a0]+'), ' ').trim(),
  ];
  final lengths = [
    for (final line in lines)
      if (line.isNotEmpty) line.length,
  ]..sort();
  if (lengths.isEmpty) return const [];
  // Lines that reach the right edge go on below. One long line alone does not
  // decide where that is.
  final full = lengths[(lengths.length * .8).floor()] * .75;
  final result = <String>[];
  var last = '';
  for (final line in lines) {
    if (line.isEmpty) {
      last = '';
      continue;
    }
    final goesOn =
        last.isNotEmpty &&
        !_bullet.hasMatch(line) &&
        !(_sentenceEnd.hasMatch(last) && last.length < full) &&
        (last.length >= full && lengths.length > 2 || _small.hasMatch(line));
    if (!goesOn) {
      result.add(line);
    } else if (RegExp(r'[A-Za-zÄÖÜäöüß][-\u00ad\u2010]$').hasMatch(last) &&
        _small.hasMatch(line) &&
        !RegExp(r'^(und|oder|bzw)\b').hasMatch(line)) {
      result.last = result.last.substring(0, result.last.length - 1) + line;
    } else {
      result.last = '${result.last} $line';
    }
    last = line;
  }
  return result;
}

/// What there is to read on a page.
class PageText {
  final List<String> paragraphs;

  /// Something is on the page that text does not tell.
  final bool hasPicture;
  const PageText(this.paragraphs, {this.hasPicture = false});
}

/// The typed text of a page and that of the PDF on it.
Future<PageText> readPageText(
  AssetService assets,
  NoteData note,
  String pageId,
) async {
  final content = note.getPage(pageId)?.content ?? const <PadElement>[];
  final paragraphs = <String>[];
  var drawn = false;
  final sheets = content.whereType<PdfElement>().toList()
    ..sort((a, b) => a.position.y.compareTo(b.position.y));
  for (final sheet in sheets) {
    try {
      final document = await assets.getPdfDocument(sheet.source, note);
      final page = document?.pages.elementAtOrNull(sheet.page);
      final found = toParagraphs((await page?.loadText())?.fullText ?? '');
      paragraphs.addAll(found);
      // A scanned page has no text at all.
      drawn |= found.isEmpty;
    } catch (error, stackTrace) {
      talker.warning('Text im PDF', error, stackTrace);
      drawn = true;
    }
  }
  for (final element in content) {
    final typed = typedOn(element).trim();
    if (typed.isNotEmpty) paragraphs.addAll(typed.split(RegExp(r'\n{2,}')));
    drawn |=
        element is! PdfElement &&
        element is! TextElement &&
        element is! MarkdownElement;
  }
  return PageText(paragraphs, hasPicture: drawn);
}

/// What was typed into [element].
String typedOn(PadElement element) => switch (element) {
  TextElement e => e.area.paragraph.text,
  MarkdownElement e => e.text,
  MindmapElement e => e.root.toOutline(),
  DiagramElement e => e.content.toOutline(),
  _ => '',
};
