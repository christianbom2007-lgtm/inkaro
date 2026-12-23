import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:archive/archive.dart';
import 'package:butterfly/services/convert/convert.dart';
import 'package:butterfly/services/convert/file_check.dart';
import 'package:butterfly/services/convert/picture.dart';
import 'package:butterfly/services/convert/sheets.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdfrx/pdfrx.dart';

Uint8List _file(String name) =>
    File('test/fixtures/import/$name').readAsBytesSync();

Uint8List _zip(Map<String, List<int>> files) {
  final archive = Archive();
  files.forEach(
    (name, bytes) => archive.addFile(ArchiveFile.bytes(name, bytes)),
  );
  return Uint8List.fromList(ZipEncoder().encode(archive));
}

final _refused = throwsA(isA<ImportRefused>());

/// The text of all pages, read back out of the finished PDF.
Future<(List<String>, Set<String>)> _convert(
  String name,
  Uint8List bytes,
  AssetFileType type,
) async {
  final real = await checkFile(bytes, type);
  final (pdf, missing) = await convertToPdf(bytes, real, name);
  if (Platform.environment['BILDER'] case final folder?) {
    File('$folder/${name.replaceAll('.', '_')}.pdf')
      ..createSync(recursive: true)
      ..writeAsBytesSync(pdf);
  }
  final document = await PdfDocument.openData(pdf);
  final texts = <String>[];
  for (final page in document.pages) {
    texts.add((await page.loadText())?.fullText ?? '');
  }
  await document.dispose();
  return (texts, missing);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    pdfrxInitialize();
    // Tests know no fonts of their own.
    final loader = FontLoader('Roboto');
    for (final name in ['Roboto-Variable', 'Roboto-Italic-Variable']) {
      loader.addFont(rootBundle.load('fonts/$name.ttf'));
    }
    await loader.load();
  });

  for (final name in ['word.docx', 'word.odt', 'word.rtf']) {
    test('$name becomes pages with everything in it', () async {
      final (pages, _) = await _convert(
        name,
        _file(name),
        AssetFileType.office,
      );
      final all = pages.join('\n');
      expect(pages.length, inInclusiveRange(3, 6));
      for (final part in [
        'Übungsblatt 3',
        'Schlüsselkandidaten',
        '„Größe“, Straße, €',
        'Zweite Normalform',
        'Unterpunkt',
        'Kunde 45',
        '133,50 €',
        'Blocksatz',
      ]) {
        expect(all.replaceAll(RegExp(r'\s+'), ' '), contains(part));
      }
      expect(all, contains('3.'), reason: 'numbers of the list');
    });
  }

  for (final name in ['folien.pptx', 'folien.odp']) {
    test('$name has one page for every slide', () async {
      final (pages, _) = await _convert(
        name,
        _file(name),
        AssetFileType.office,
      );
      expect(pages, hasLength(3));
      expect(pages[0], contains('Betriebssysteme'));
      expect(pages[1], contains('wartet auf Ein- und Ausgabe'));
      expect(pages[2], contains('Feld 9'));
      expect(pages[2], contains('Oval'));
    });
  }

  for (final name in ['tabelle.xlsx', 'tabelle.ods']) {
    test('$name keeps numbers as one sees them', () async {
      final (pages, _) = await _convert(
        name,
        _file(name),
        AssetFileType.office,
      );
      final all = pages.join('\n');
      expect(all, contains('Notenliste'));
      expect(all, contains('05.01.2026'));
      // LibreOffice stores its numbers as its own language shows them.
      expect(all, contains(name.endsWith('x') ? '6.172,50 €' : '6,172.50 €'));
      expect(all, contains('Spalte 39'), reason: 'wide tables are divided');
    });
  }

  test('numbers', () {
    expect(formatNumber('0.125', '0.0%'), '12,5 %');
    expect(formatNumber('1234567.891', '#,##0.00'), '1.234.567,89');
    expect(formatNumber('46023.5', 'dd/mm/yyyy hh:mm'), '01.01.2026 12:00');
    expect(formatNumber('3', ''), '3');
    expect(formatNumber('0.1', 'General'), '0,1');
    expect(formatNumber('1e400', '0'), '1e400');
  });

  test('tables as text in an old encoding', () async {
    final bytes = Uint8List.fromList(
      latin1.encode('Name;Wert;"a; b"\nMüller;1,5;"sagt ""ja"""\n'),
    );
    final (pages, _) = await _convert('d.csv', bytes, AssetFileType.office);
    expect(pages.single, contains('Müller'));
    expect(pages.single, contains('sagt "ja"'));
    expect(pages.single, contains('a; b'));
  });

  test('source code keeps its lines and is only text', () async {
    final code = [
      'import math',
      '# Größe <script>',
      for (var i = 0; i < 150; i++) 'print("$i")',
    ].join('\n');
    final (pages, _) = await _convert(
      'skript.py',
      utf8.encode(code),
      AssetFileType.code,
    );
    expect(pages.length, inInclusiveRange(2, 4));
    expect(pages.first, contains('skript.py'));
    expect(pages.first, contains('# Größe <script>'));
    expect(pages.last, contains('print("149")'));
    expect(pages.last, contains('152'));
  });

  test('a Jupyter notebook shows its results', () async {
    final (pages, _) = await _convert(
      'heft.ipynb',
      _file('heft.ipynb'),
      AssetFileType.code,
    );
    final all = pages.join('\n');
    expect(all, contains('Analyse'));
    expect(all, contains('import numpy as np'));
    expect(all, contains('array([0, 1, 2])'));
  });

  test('signs without a font are drawn instead', () async {
    final (pages, _) = await _convert(
      'a.txt.py',
      utf8.encode('x = "日本 ✓"'),
      AssetFileType.code,
    );
    expect(pages, hasLength(1));
  });

  test('TIFF pictures', () async {
    final image = await readPicture(_file('bild.tif'));
    expect((image.width, image.height), (600, 300));
    image.dispose();
  });

  test('large pictures are made smaller', () async {
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder).drawColor(const ui.Color(0xFF123456), .src);
    final large = await recorder.endRecording().toImage(900, 300);
    final png = (await large.toByteData(format: .png))!.buffer.asUint8List();
    final image = await readPicture(png, longest: 300);
    expect((image.width, image.height), (300, 100));
  });

  group('does not let in', () {
    Future<void> refuse(Uint8List bytes, AssetFileType type) async {
      await expectLater(checkFile(bytes, type), _refused);
    }

    Future<void> refuseDocument(Uint8List bytes) async {
      await expectLater(() async {
        final type = await checkFile(bytes, AssetFileType.office);
        await convertToPdf(bytes, type, 'x');
      }(), _refused);
    }

    test('programs with another name', () async {
      final program = Uint8List(400)..setAll(0, 'MZ'.codeUnits);
      await refuse(program, AssetFileType.pdf);
      await refuse(program, AssetFileType.office);
      await refuse(
        Uint8List.fromList([0x7F, 0x45, 0x4C, 0x46, 1, 1]),
        AssetFileType.image,
      );
    });

    test('empty, broken and wrongly named files', () async {
      final word = _file('word.docx');
      await refuse(Uint8List(0), AssetFileType.pdf);
      await refuse(utf8.encode('hallo'), AssetFileType.pdf);
      await refuse(utf8.encode('hallo'), AssetFileType.image);
      await refuse(Uint8List.fromList([1, 0, 2, 0]), AssetFileType.code);
      await refuse(Uint8List.sublistView(word, 0, 9000), AssetFileType.office);
      await refuse(
        Uint8List.fromList([0xD0, 0xCF, 0x11, 0xE0, 0, 0]),
        AssetFileType.office,
      );
    });

    test('files that fill the memory', () async {
      final room = Uint8List(200 * 1024 * 1024);
      await refuseDocument(_zip({'word/document.xml': room}));
      final many = _zip({for (var i = 0; i < 9; i++) '$i.bfly': room});
      await refuse(many, AssetFileType.archive);
      await refuse(many, AssetFileType.note);
      final packed = Uint8List.fromList(
        gzip.encode(Uint8List(450 * 1024 * 1024)),
      );
      await refuse(packed, AssetFileType.xopp);
    }, timeout: const Timeout(Duration(seconds: 90)));

    test('files that write somewhere else', () async {
      for (final name in ['../../x.bfly', '/etc/x', 'C:/x', r'a\..\..\x']) {
        await refuse(
          _zip({
            name: [1],
          }),
          AssetFileType.archive,
        );
      }
    });

    test('documents that reach for other files', () async {
      await refuseDocument(
        _zip({
          'word/document.xml': utf8.encode(
            '<!DOCTYPE a [<!ENTITY x SYSTEM "file:///etc/passwd">]><a>&x;</a>',
          ),
        }),
      );
      await refuse(
        utf8.encode('<!DOCTYPE s [<!ENTITY x "y">]><svg>&x;</svg>'),
        AssetFileType.svg,
      );
    });

    test('pictures larger than the memory', () async {
      List<int> chunk(String type, List<int> data) {
        final body = [...type.codeUnits, ...data];
        return [
          ...(ByteData(4)..setUint32(0, data.length)).buffer.asUint8List(),
          ...body,
          ...(ByteData(4)..setUint32(0, getCrc32(body))).buffer.asUint8List(),
        ];
      }

      final size =
          (ByteData(13)
                ..setUint32(0, 60000)
                ..setUint32(4, 60000)
                ..setUint8(8, 8)
                ..setUint8(9, 2))
              .buffer
              .asUint8List();
      final png = Uint8List.fromList([
        0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, //
        ...chunk('IHDR', size),
        ...chunk('IDAT', zlib.encode(Uint8List(1000))),
        ...chunk('IEND', const []),
      ]);
      await expectLater(readPicture(png), _refused);
    });
  });

  test('strange documents neither hang nor crash', () async {
    String word(String body) =>
        '<w:document xmlns:w="w"><w:body>$body</w:body></w:document>';
    for (final (name, text) in [
      (
        'word/document.xml',
        word(
          '${'<w:sdt><w:sdtContent>' * 20000}${'</w:sdtContent></w:sdt>' * 20000}',
        ),
      ),
      (
        'word/document.xml',
        word(
          '<w:tbl><w:tblGrid/><w:tr><w:tc><w:tcPr><w:gridSpan w:val="999999999"/>'
          '</w:tcPr><w:p><w:r><w:rPr><w:sz w:val="99999999"/></w:rPr>'
          '<w:t>A</w:t></w:r></w:p></w:tc></w:tr></w:tbl>'
          '<w:p><w:pPr><w:ind w:left="99999999" w:firstLine="-1e300"/>'
          '<w:spacing w:line="1e308" w:before="1e9"/></w:pPr>'
          '<w:r><w:t>B</w:t></w:r></w:p>'
          '<w:sectPr><w:pgSz w:w="0" w:h="1e300"/></w:sectPr>',
        ),
      ),
    ]) {
      final bytes = _zip({name: utf8.encode(text)});
      try {
        await convertToPdf(
          bytes,
          await checkFile(bytes, AssetFileType.office),
          'x',
        ).timeout(const Duration(seconds: 20));
      } on ImportRefused {
        // Also fine.
      }
    }
    // The end of a table is far away in LibreOffice.
    final (pages, _) = await _convert(
      'weit.ods',
      _zip({
        'mimetype': utf8.encode('x'),
        'META-INF/manifest.xml': utf8.encode('<a/>'),
        'content.xml': utf8.encode(
          '<d xmlns:o="o" xmlns:t="t" xmlns:x="x"><o:body><o:spreadsheet>'
          '<t:table t:name="T"><t:table-row t:number-rows-repeated="1000000000">'
          '<t:table-cell t:number-columns-repeated="1000000000"/></t:table-row>'
          '<t:table-row><t:table-cell t:number-columns-repeated="999999999">'
          '<x:p>Q</x:p></t:table-cell></t:table-row></t:table>'
          '</o:spreadsheet></o:body></d>',
        ),
      }),
      AssetFileType.office,
    );
    expect(pages.join(), contains('Q'));
  }, timeout: const Timeout(Duration(seconds: 80)));
}
