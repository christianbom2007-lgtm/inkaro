import 'package:butterfly/services/convert/file_check.dart';
import 'package:butterfly/services/convert/notes/build.dart';
import 'package:butterfly/services/convert/notes/goodnotes.dart';
import 'package:butterfly/services/convert/notes/model.dart';
import 'package:butterfly/services/convert/notes/notability.dart';
import 'package:butterfly/services/convert/notes/samsung.dart';
import 'package:flutter/foundation.dart';
import 'package:pdfrx/pdfrx.dart';

/// Reads a notebook of Goodnotes, Samsung Notes or Notability and makes sheets
/// out of it. What it is, is decided by its content.
Future<BuiltNotes> convertForeignNotes(
  Uint8List bytes, {
  void Function(double progress)? onProgress,
}) async {
  final sizes = <String, List<(double, double)>>{};
  for (final (name, pdf) in await compute(_pdfs, bytes)) {
    try {
      final document = await PdfDocument.openData(pdf);
      sizes[name] = [for (final e in document.pages) (e.width, e.height)];
      await document.dispose();
    } on PdfException {
      // The page stays empty and it is said so.
    }
  }
  final note = await compute(_read, (bytes, sizes));
  return buildForeignNote(note, onProgress: onProgress);
}

SafeZip _open(Uint8List bytes) {
  if (bytes.length < 4 || bytes[0] != 0x50 || bytes[1] != 0x4B) {
    throw const ImportRefused(
      'Das ist kein Heft aus Goodnotes, Notability oder Samsung Notes, das '
      'ich lesen kann. Teile es in der anderen App als PDF, das lässt sich '
      'immer übernehmen.',
    );
  }
  return SafeZip(bytes);
}

List<(String, Uint8List)> _pdfs(Uint8List bytes) {
  final zip = _open(bytes);
  return [
    for (final name in notabilityPdfs(zip))
      if (zip.read(name) case final pdf?) (name, pdf),
  ];
}

ForeignNote _read((Uint8List, PdfSizes) input) =>
    readForeignNotes(input.$1, input.$2);

ForeignNote readForeignNotes(Uint8List bytes, [PdfSizes sizes = const {}]) {
  final zip = _open(bytes);
  return switch (zip.foreignApp) {
    ForeignApp.goodnotes => readGoodnotes(zip),
    ForeignApp.samsungNotes => readSamsungNotes(zip),
    ForeignApp.notability => readNotability(zip, sizes),
    ForeignApp.notabilityBundle => readNotabilityBundle(zip),
    null => throw const ImportRefused(
      'Dieses Heft ist in einem Format, das ich noch nicht kenne, oder es ist '
      'gesperrt. Teile es in der anderen App als PDF, das lässt sich immer '
      'übernehmen.',
    ),
  };
}
