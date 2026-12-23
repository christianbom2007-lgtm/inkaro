import 'package:butterfly/services/convert/code.dart';
import 'package:butterfly/services/convert/file_check.dart';
import 'package:butterfly/services/convert/model.dart';
import 'package:butterfly/services/convert/notebook.dart';
import 'package:butterfly/services/convert/open_document.dart';
import 'package:butterfly/services/convert/rich_text.dart';
import 'package:butterfly/services/convert/sheets.dart';
import 'package:butterfly/services/convert/slides.dart';
import 'package:butterfly/services/convert/typeset.dart';
import 'package:butterfly/services/convert/word.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:flutter/foundation.dart';

/// Turns an office document or source code into a PDF, all on this device.
/// Returns also what could not be taken over.
Future<(Uint8List, Set<String>)> convertToPdf(
  Uint8List bytes,
  AssetFileType type,
  String name, {
  void Function(double progress)? onProgress,
}) async {
  final pages = await compute(_read, (bytes, type, name));
  return (await typeset(pages, onProgress: onProgress), pages.missing);
}

Pages _read((Uint8List, AssetFileType, String) input) =>
    readDocument(input.$1, input.$2, input.$3);

Pages readDocument(Uint8List bytes, AssetFileType type, String name) {
  try {
    if (type == AssetFileType.code) {
      final text = readText(bytes);
      return name.toLowerCase().endsWith('.ipynb')
          ? readNotebook(text)
          : readCode(text, name);
    }
    if (bytes.length > 4 && bytes[0] == 0x50 && bytes[1] == 0x4B) {
      final zip = SafeZip(bytes);
      if (zip.has('word/document.xml')) return readWord(zip);
      if (zip.has('ppt/presentation.xml')) return readSlides(zip);
      if (zip.has('xl/workbook.xml')) return readExcel(zip);
      return readOpenDocument(zip);
    }
    if (String.fromCharCodes(bytes.take(200)).trimLeft().startsWith(r'{\rtf')) {
      return readRichText(bytes);
    }
    return readCsv(readText(bytes));
  } on ImportRefused {
    rethrow;
  } on StackOverflowError {
    throw const ImportRefused('Die Datei ist zu tief verschachtelt.');
  } catch (_) {
    throw const ImportRefused(
      'Die Datei ließ sich nicht umwandeln. Vielleicht ist sie beschädigt. '
      'Als PDF gespeichert klappt der Import auf jeden Fall.',
    );
  }
}
