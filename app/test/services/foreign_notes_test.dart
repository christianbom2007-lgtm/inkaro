import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:butterfly/api/file_system.dart';
import 'package:butterfly/dialogs/import/foreign_notes.dart';
import 'package:butterfly/models/defaults.dart';
import 'package:butterfly/models/paper.dart';
import 'package:butterfly/services/convert/file_check.dart';
import 'package:butterfly/services/convert/notes/build.dart';
import 'package:butterfly/services/convert/notes/foreign_notes.dart';
import 'package:butterfly/services/convert/notes/goodnotes.dart';
import 'package:butterfly/services/import.dart';
import 'package:butterfly/services/note_export.dart';
import 'package:butterfly/src/generated/i18n/app_localizations.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';

import '../helpers/mocks.dart';

Uint8List _file(String name) =>
    File('test/fixtures/import/$name').readAsBytesSync();

Uint8List _zip(Map<String, List<int>> files) {
  final archive = Archive();
  files.forEach(
    (name, bytes) => archive.addFile(ArchiveFile.bytes(name, bytes)),
  );
  return Uint8List.fromList(ZipEncoder().encode(archive));
}

/// Checks and reads a notebook like the app does, and draws it if asked to.
Future<BuiltNotes> _read(
  String name,
  Uint8List bytes, [
  AssetFileType type = AssetFileType.foreignNotes,
]) async {
  expect(await checkFile(bytes, type), AssetFileType.foreignNotes);
  final built = await convertForeignNotes(bytes);
  if (Platform.environment['BILDER'] case final folder?) {
    var note = DocumentDefaults.createDocument(createDefaultPage: false);
    built.assets.forEach((path, e) => note = note.setAsset(path, e));
    for (final (i, page) in built.pages.indexed) {
      note = note.addPage(page, 'Seite ${i + 1}').$1;
      final image = await renderPage(note, note.getPages(true).last);
      File('$folder/$name-${i + 1}.jpg')
        ..createSync(recursive: true)
        ..writeAsBytesSync(image!.jpeg);
    }
  }
  return built;
}

/// Writes a property list the way Apple's NSKeyedArchiver does.
Uint8List _archived(Map<String, Object?> root) {
  final objects = <Object>[r'$null'];
  _Uid put(Object? value) {
    if (value == null) return const _Uid(0);
    final at = objects.length;
    objects.add(value);
    objects[at] = switch (value) {
      final Map<String, Object?> map => {
        'NS.keys': [for (final key in map.keys) put(key)],
        'NS.objects': [for (final e in map.values) put(e)],
      },
      final List<Object?> list when list is! Uint8List => {
        'NS.objects': [for (final e in list) put(e)],
      },
      _ => value,
    };
    return _Uid(at);
  }

  final top = put(root);
  final flat = <List<int>>[];
  int write(Object value) {
    final at = flat.length;
    flat.add(const []);
    List<int> head(int kind, int length) => length < 15
        ? [kind << 4 | length]
        : [kind << 4 | 15, 0x12, ..._big(length, 4)];
    flat[at] = switch (value) {
      final int number => [0x13, ..._big(number, 8)],
      final double number => [
        0x23,
        ...(ByteData(8)..setFloat64(0, number)).buffer.asUint8List(),
      ],
      final String text => [...head(5, text.length), ...text.codeUnits],
      final Uint8List data => [...head(4, data.length), ...data],
      final _Uid uid => [0x81, ..._big(uid.index, 2)],
      final List<Object?> list => [
        ...head(10, list.length),
        for (final e in list) ..._big(write(e!), 2),
      ],
      final Map<String, Object?> map => [
        ...head(13, map.length),
        for (final key in map.keys) ..._big(write(key), 2),
        for (final e in map.values) ..._big(write(e!), 2),
      ],
      _ => throw ArgumentError.value(value),
    };
    return at;
  }

  final start = write({
    r'$top': {'root': top},
    r'$objects': objects,
  });
  final out = BytesBuilder()..add('bplist00'.codeUnits);
  final offsets = <int>[];
  for (final object in flat) {
    offsets.add(out.length);
    out.add(object);
  }
  final table = out.length;
  for (final offset in offsets) {
    out.add(_big(offset, 4));
  }
  out.add([0, 0, 0, 0, 0, 0, 4, 2]);
  for (final number in [flat.length, start, table]) {
    out.add(_big(number, 8));
  }
  return out.toBytes();
}

class _Uid {
  final int index;
  const _Uid(this.index);
}

List<int> _big(int value, int size) => [
  for (var i = size - 1; i >= 0; i--) value >> (8 * i) & 255,
];

Uint8List _floats(List<double> values) =>
    Float32List.fromList(values).buffer.asUint8List();

Uint8List _ints(List<int> values) =>
    Int32List.fromList(values).buffer.asUint8List();

/// Nobody publishes notes in this format, so this one follows its description.
Uint8List _notability() => _zip({
  'Mathe/Session.plist': _archived({
    'richText': {
      'formatVersion': 4,
      'reflowState': {'pageWidthInDocumentCoordsKey': 574.0},
      'attributedString': {
        'stringKey': 'Getippter Text',
        'subRangesKey': <Object?>[],
      },
      'Handwriting Overlay': {
        'SpatialHash': {
          'numcurves': 3,
          'curvesnumpoints': _ints([4, 2, 2]),
          'curvespoints': _floats([
            100, 100, 150, 120, 200, 100, 250, 140, //
            100, 200, 300, 200, //
            100, 900, 300, 900,
          ]),
          'curveswidth': _floats([2, 14, 3]),
          'curvescolors': Uint8List.fromList([
            0, 0, 200, 255, 255, 230, 0, 120, 200, 0, 0, 255, //
          ]),
          'curvesstyles': Uint8List.fromList([3, 4, 3]),
        },
      },
      'mediaObjects': [
        {
          'documentContentOrigin': '{50, 300}',
          'unscaledContentSize': '{200, 100}',
          'contentSnapshot': {'relativePath': 'Images/bild.png'},
          'zIndex': 1,
        },
      ],
      'pageLayoutArray': [
        {
          'kPageLayoutDocumentPageNumberKey': 1,
          'kPageLayoutPDFFileNameKey': 'skript.pdf',
          'kPageLayoutPDFPageNumberKey': 1,
        },
      ],
    },
  }),
  'Mathe/PDFs/skript.pdf': _pdf(),
  'Mathe/Images/bild.png': File('images/logo.png').readAsBytesSync(),
  'Mathe/Recordings/ton.m4a': [1, 2, 3],
});

/// The smallest PDF there is, with one page in A4.
Uint8List _pdf() => Uint8List.fromList(
  '%PDF-1.4\n'
          '1 0 obj<</Type/Catalog/Pages 2 0 R>>endobj\n'
          '2 0 obj<</Type/Pages/Kids[3 0 R]/Count 1>>endobj\n'
          '3 0 obj<</Type/Page/Parent 2 0 R/MediaBox[0 0 595 842]>>endobj\n'
          'trailer<</Root 1 0 R>>\n%%EOF'
      .codeUnits,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    pdfrxInitialize();
    final loader = FontLoader('Roboto');
    for (final name in ['Roboto-Variable', 'Roboto-Italic-Variable']) {
      loader.addFont(rootBundle.load('fonts/$name.ttf'));
    }
    await loader.load();
  });

  test('Goodnotes keeps strokes, shapes and paper', () async {
    final built = await _read('goodnotes', _file('goodnotes.goodnotes'));
    final content = built.pages.single.content;
    // The paper lies below everything else.
    expect(content.first, isA<PdfElement>());
    expect(built.assets, hasLength(1));
    final pens = content.whereType<PenElement>();
    expect(pens.length, greaterThan(5));
    expect(content.whereType<PolygonElement>(), hasLength(1));
    // Pressure, the pencil and the see-through marker.
    expect(pens.any((e) => e.property.thinning == 1), isTrue);
    expect(pens.any((e) => e.property.tip is BrushTip), isTrue);
    final area = built.pages.single.areas.single;
    for (final point in pens.expand((e) => e.points)) {
      expect(point.x, inInclusiveRange(0, area.width));
      expect(point.y, inInclusiveRange(0, area.height));
    }
  });

  test('Samsung Notes keeps both pages', () async {
    final built = await _read('samsung', _file('samsung.sdocx'));
    expect(built.pages, hasLength(2));
    for (final page in built.pages) {
      expect(page.content.whereType<PenElement>(), hasLength(2));
    }
  });

  test('the new Notability gives its strokes and says what is lost', () async {
    final built = await _read('notability-neu', _file('notability.ntb'));
    expect(built.pages.single.content.whereType<PenElement>(), hasLength(4));
    expect(built.missing, isNotEmpty);
  });

  test('the old Notability gives strokes, text, pictures and PDFs', () async {
    final built = await _read('notability-alt', _notability());
    expect(built.pages, hasLength(2));
    final [first, second] = built.pages;
    expect(first.content.whereType<PdfElement>(), hasLength(1));
    expect(first.content.whereType<ImageElement>(), hasLength(1));
    expect(first.content.whereType<TextElement>(), hasLength(1));
    final [pen, marker] = first.content.whereType<PenElement>().toList();
    expect(pen.points, hasLength(4));
    expect(pen.property.paint, isNot(marker.property.paint));
    expect(second.content.whereType<PenElement>(), hasLength(1));
    expect(built.missing, {'Tonaufnahmen'});
  });

  test('a notebook is found by what is in it, not by its name', () async {
    for (final type in [AssetFileType.note, AssetFileType.archive]) {
      expect(
        await checkFile(_file('samsung.sdocx'), type),
        AssetFileType.foreignNotes,
      );
    }
  });

  test('damaged and unknown notebooks are refused', () async {
    final refused = throwsA(isA<ImportRefused>());
    await expectLater(
      checkFile(
        Uint8List.fromList('noteSN_FILE_VER_20230015'.codeUnits),
        AssetFileType.foreignNotes,
      ),
      refused,
    );
    for (final files in [
      {
        'noteBundle': [1, 2, 3, 4, 5, 6, 7, 8],
      },
      {'a/Session.plist': List.filled(60, 7)},
      {
        'note.note': [1, 2, 3],
      },
      {
        'index.notes.pb': [255, 255],
      },
    ]) {
      await expectLater(convertForeignNotes(_zip(files)), refused);
    }
  });

  test('damaged strokes do not take the notebook with them', () async {
    // Every file cut or bent somewhere either opens or is refused.
    for (final name in ['goodnotes.goodnotes', 'samsung.sdocx']) {
      final archive = ZipDecoder().decodeBytes(_file(name));
      for (var seed = 1; seed <= 12; seed++) {
        final bent = _zip({
          for (final file in archive.files.where((e) => e.isFile))
            file.name: [
              for (final (i, byte) in file.readBytes()!.indexed)
                (i + seed) % 397 == 0 ? (byte + seed * 31) & 255 : byte,
            ],
        });
        try {
          final read = readForeignNotes(bent);
          expect(read.pages, isNotEmpty);
        } on ImportRefused catch (_) {}
      }
    }
  });

  test('packed data must keep to its size', () {
    Uint8List packed(List<int> block, int size) => Uint8List.fromList([
      ...'bv41'.codeUnits, size, 0, 0, 0, block.length, 0, 0, 0, //
      ...block, ...r'bv4$'.codeUnits,
    ]);
    // Three letters, then seven more from three places back.
    expect(
      String.fromCharCodes(
        unpackAppleLz4(packed([0x33, 97, 98, 99, 3, 0, 0x10, 33], 11)),
      ),
      'abcabcabca!',
    );
    expect(
      () => unpackAppleLz4(packed([0x33, 97, 98, 99, 9, 0], 10)),
      throwsFormatException,
    );
  });

  testWidgets('opened, it becomes a notebook that begins with its own page', (
    tester,
  ) async {
    late BuildContext context;
    await tester.pumpWidget(
      RepositoryProvider<ButterflyFileSystem>.value(
        value: MockButterflyFileSystem(),
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (value) {
              context = value;
              return const SizedBox();
            },
          ),
        ),
      ),
    );
    ImportResult? result;
    var done = false;
    final importing = ImportService(context, useDefaultStorage: false)
        .load(
          type: 'goodnotes',
          data: _file('goodnotes.goodnotes'),
          document: DocumentDefaults.createDocument(name: 'Analysis'),
        )
        .then((value) {
          result = value;
          done = true;
        });
    for (var i = 0; i < 200 && !done; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    await importing;
    final note = (await tester.runAsync(() => result!.export()))!;
    expect(note.name, 'Analysis');
    final page = note.getPage(note.getPages(true).single)!;
    final pdf = page.content.whereType<PdfElement>().single;
    expect(note.getAsset(pdf.source), isNotNull);
    expect(page.content.whereType<PenElement>(), isNotEmpty);
    expect(isPaper(page.backgrounds), isTrue);
  });

  testWidgets('the dialog names what is missing', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: ForeignNotesDialog(missing: {'Tonaufnahmen'})),
    );
    expect(find.text('• Tonaufnahmen'), findsOneWidget);
    expect(find.textContaining('als PDF'), findsOneWidget);
  });
}
