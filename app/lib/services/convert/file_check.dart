import 'dart:convert';
import 'dart:io' show GZipCodec, ZLibDecoder;
import 'dart:typed_data';

import 'package:butterfly_api/butterfly_api.dart';
import 'package:flutter/foundation.dart';

/// A file that is not let in. The message is meant for the person.
class ImportRefused implements Exception {
  final String message;
  const ImportRefused(this.message);

  @override
  String toString() => message;
}

const _mb = 1024 * 1024;

/// Looks at a file from outside before anything else touches it: what it really
/// is, however it is called, and whether it can be unpacked without filling the
/// memory. Returns what it has to be read as.
Future<AssetFileType> checkFile(Uint8List bytes, AssetFileType type) =>
    bytes.length < 256 * 1024 || kIsWeb
    ? Future.sync(() => checkFileNow(bytes, type))
    : compute((e) => checkFileNow(e.$1, e.$2), (bytes, type));

AssetFileType checkFileNow(Uint8List bytes, AssetFileType type) {
  if (bytes.isEmpty) throw const ImportRefused('Die Datei ist leer.');
  final found = _sniff(bytes);
  if (found == _Kind.program) {
    throw const ImportRefused(
      'Das ist ein Programm und keine Datei mit Inhalt. Es wurde nicht '
      'geöffnet.',
    );
  }
  if (found == _Kind.ole) {
    if (type == AssetFileType.oneNote || type == AssetFileType.oneNotePackage) {
      return type;
    }
    throw const ImportRefused(
      'Die Datei ist mit einem Kennwort geschützt oder stammt aus einem alten '
      'Office (.doc, .xls, .ppt). Öffne sie einmal in Office und speichere sie '
      'ohne Kennwort als .docx, .xlsx, .pptx oder PDF.',
    );
  }
  // The content decides, not the name.
  var real = switch (found) {
    _Kind.pdf => AssetFileType.pdf,
    _Kind.image => AssetFileType.image,
    _ => type,
  };
  if (found == _Kind.zip) {
    final zip = SafeZip(bytes);
    if (zip.isOffice) {
      real = AssetFileType.office;
    } else if (type == AssetFileType.office) {
      throw const ImportRefused(
        'Das ist kein gültiges Office-Dokument. Vielleicht ist die Datei '
        'beschädigt.',
      );
    } else {
      if (zip.foreignApp != null) real = AssetFileType.foreignNotes;
      zip.checkAll();
    }
  }
  // Notes of Xournal++ are packed without a list of what is in them.
  if (bytes.length > 2 && bytes[0] == 0x1F && bytes[1] == 0x8B && !kIsWeb) {
    var size = 0;
    try {
      GZipCodec().decoder.startChunkedConversion(
          _Counting((chunk) {
            if ((size += chunk.length) > 400 * _mb) {
              throw const ImportRefused(SafeZip._bomb);
            }
          }),
        )
        ..add(bytes)
        ..close();
    } on FormatException {
      throw const ImportRefused(SafeZip._broken);
    }
  }
  final limit = switch (real) {
    .pdf ||
    .note ||
    .textNote ||
    .page ||
    .archive ||
    .office ||
    .oneNotePackage ||
    .oneNote ||
    .foreignNotes => 500,
    .image => 150,
    .code => 4,
    _ => 40,
  };
  if (bytes.length > limit * _mb) {
    throw ImportRefused('Die Datei ist zu groß. Erlaubt sind hier $limit MB.');
  }
  switch (real) {
    case .pdf when found != _Kind.pdf:
      throw const ImportRefused('Das ist kein gültiges PDF.');
    case .image when found != _Kind.image:
      throw const ImportRefused('Das ist kein Bild, das ich lesen kann.');
    case .svg:
      final text = readText(bytes);
      if (!text.contains('<svg') || text.contains('<!ENTITY')) {
        throw const ImportRefused('Das ist keine gültige SVG-Datei.');
      }
    case .markdown || .rawText || .code:
      readText(bytes);
    case .office when found != _Kind.zip:
      // Tables as text and RTF have no container.
      readText(bytes);
    case .foreignNotes when found != _Kind.zip:
      throw const ImportRefused(
        'Dieses Heft kann ich nicht direkt lesen, vielleicht ist es in einem '
        'älteren Format. Teile es in der anderen App als PDF, das lässt sich '
        'immer übernehmen.',
      );
    default:
  }
  return real;
}

/// Text in the usual encodings. Refuses everything that is no text at all.
String readText(Uint8List bytes) {
  if (bytes.length >= 2 &&
      (bytes[0] == 0xFF && bytes[1] == 0xFE ||
          bytes[0] == 0xFE && bytes[1] == 0xFF)) {
    final data = ByteData.sublistView(bytes);
    final endian = bytes[0] == 0xFF ? Endian.little : Endian.big;
    return String.fromCharCodes([
      for (var i = 2; i + 1 < bytes.length; i += 2) data.getUint16(i, endian),
    ]);
  }
  if (bytes.take(64 * 1024).contains(0)) {
    throw const ImportRefused('Das ist keine Textdatei.');
  }
  try {
    final text = utf8.decode(bytes);
    return text.startsWith('\uFEFF') ? text.substring(1) : text;
  } on FormatException {
    return decodeWindows(bytes);
  }
}

/// Windows-1252, the encoding of old German files.
String decodeWindows(List<int> bytes) => String.fromCharCodes([
  for (final e in bytes)
    e >= 0x80 && e < 0xA0 ? _windows.codeUnitAt(e - 0x80) : e,
]);
const _windows = '€\u0081‚ƒ„…†‡ˆ‰Š‹Œ\u008dŽ\u008f\u0090‘’“”•–—˜™š›œ\u009džŸ';

enum _Kind { pdf, image, zip, ole, program, other }

_Kind _sniff(Uint8List b) {
  bool at(int offset, List<int> magic) {
    if (b.length < offset + magic.length) return false;
    for (var i = 0; i < magic.length; i++) {
      if (b[offset + i] != magic[i]) return false;
    }
    return true;
  }

  bool text(int offset, String magic) => at(offset, magic.codeUnits);
  if (at(0, [0x89, 0x50, 0x4E, 0x47]) ||
      at(0, [0xFF, 0xD8, 0xFF]) ||
      text(0, 'GIF8') ||
      text(0, 'BM') && b.length > 26 && at(6, [0, 0, 0, 0]) ||
      text(0, 'RIFF') && text(8, 'WEBP') ||
      at(0, [0, 0, 1, 0]) ||
      at(0, [0x49, 0x49, 0x2A, 0]) ||
      at(0, [0x4D, 0x4D, 0, 0x2A]) ||
      text(4, 'ftyphei') ||
      text(4, 'ftyphev') ||
      text(4, 'ftypmif1') ||
      text(4, 'ftypmsf1')) {
    return _Kind.image;
  }
  if (at(0, [0x50, 0x4B, 3, 4]) || at(0, [0x50, 0x4B, 5, 6])) return _Kind.zip;
  if (at(0, [0xD0, 0xCF, 0x11, 0xE0])) return _Kind.ole;
  if (text(0, 'MZ') && b.length > 64 && b.take(512).contains(0) ||
      at(0, [0x7F, 0x45, 0x4C, 0x46]) ||
      text(0, 'dex\n')) {
    return _Kind.program;
  }
  for (var i = 0; i < 1024 && i < b.length; i++) {
    if (b[i] == 0x25 && text(i, '%PDF-')) return _Kind.pdf;
  }
  return _Kind.other;
}

enum ForeignApp { goodnotes, notability, notabilityBundle, samsungNotes }

/// Reads a ZIP without trusting what it says about itself. Everything that is
/// unpacked is counted, so that a small file cannot blow up to gigabytes.
class SafeZip {
  static const maxEntries = 50000, maxTotal = 1500 * _mb, maxText = 48 * _mb;

  final Uint8List _bytes;
  final _entries =
      <String, ({int offset, int packed, int method, int flags})>{};
  int _unpacked = 0;

  SafeZip(this._bytes) {
    final data = ByteData.sublistView(_bytes);
    var end = -1;
    for (
      var i = _bytes.length - 22;
      i >= 0 && i > _bytes.length - 22 - 65536;
      i--
    ) {
      if (data.getUint32(i, Endian.little) == 0x06054b50) {
        end = i;
        break;
      }
    }
    if (end < 0) throw const ImportRefused(_broken);
    final count = data.getUint16(end + 10, Endian.little);
    if (count > maxEntries) throw const ImportRefused(_broken);
    var at = data.getUint32(end + 16, Endian.little);
    try {
      for (var i = 0; i < count; i++) {
        if (data.getUint32(at, Endian.little) != 0x02014b50) {
          throw const ImportRefused(_broken);
        }
        final flags = data.getUint16(at + 8, Endian.little);
        final method = data.getUint16(at + 10, Endian.little);
        final packed = data.getUint32(at + 20, Endian.little);
        final nameLength = data.getUint16(at + 28, Endian.little);
        final extra = data.getUint16(at + 30, Endian.little);
        final comment = data.getUint16(at + 32, Endian.little);
        final offset = data.getUint32(at + 42, Endian.little);
        final name = utf8
            .decode(
              Uint8List.sublistView(_bytes, at + 46, at + 46 + nameLength),
              allowMalformed: true,
            )
            .replaceAll('\\', '/');
        if (name.startsWith('/') ||
            name.contains('\u0000') ||
            RegExp(r'^[A-Za-z]:').hasMatch(name) ||
            name.split('/').contains('..')) {
          throw const ImportRefused(
            'Die Datei will außerhalb ihres Ordners schreiben. Sie wurde '
            'nicht geöffnet.',
          );
        }
        _entries[name] = (
          offset: offset,
          packed: packed,
          method: method,
          flags: flags,
        );
        at += 46 + nameLength + extra + comment;
      }
    } on RangeError {
      throw const ImportRefused(_broken);
    }
  }

  static const _broken = 'Die Datei ist beschädigt oder unvollständig.';
  static const _bomb =
      'Die Datei würde beim Entpacken den Speicher füllen. Sie wurde nicht '
      'geöffnet.';

  Iterable<String> get names => _entries.keys;
  bool has(String name) => _entries.containsKey(name);

  bool get isOffice =>
      has('word/document.xml') ||
      has('ppt/presentation.xml') ||
      has('xl/workbook.xml') ||
      has('content.xml') && has('mimetype') && has('META-INF/manifest.xml');

  /// Whose notebook this is, if it comes from another app.
  ForeignApp? get foreignApp {
    if (has('index.notes.pb') ||
        has('index.events.pb') && names.any((e) => e.startsWith('notes/'))) {
      return ForeignApp.goodnotes;
    }
    if (has('note.note') || has('pageIdInfo.dat')) {
      return ForeignApp.samsungNotes;
    }
    if (has('noteBundle')) return ForeignApp.notabilityBundle;
    if (names.any(
      (e) => e == 'Session.plist' || e.endsWith('/Session.plist'),
    )) {
      return ForeignApp.notability;
    }
    return null;
  }

  /// Unpacks everything once and keeps nothing of it.
  void checkAll() {
    for (final MapEntry(:key, :value) in _entries.entries) {
      // Notes with a password can only be unpacked with it.
      if (value.flags & 1 != 0) continue;
      _read(key, maxTotal, (_) {});
    }
  }

  Uint8List? read(String name, {int limit = 80 * _mb}) {
    if (!has(name)) return null;
    final out = BytesBuilder(copy: false);
    _read(name, limit, out.add);
    return out.takeBytes();
  }

  String? readXml(String name) {
    final bytes = read(name, limit: maxText);
    if (bytes == null) return null;
    final text = readText(bytes);
    if (text.contains('<!DOCTYPE') || text.contains('<!ENTITY')) {
      throw const ImportRefused(_broken);
    }
    return text;
  }

  void _read(String name, int limit, void Function(List<int>) add) {
    final entry = _entries[name]!;
    if (entry.flags & 1 != 0) {
      throw const ImportRefused('Die Datei ist mit einem Kennwort geschützt.');
    }
    final Uint8List packed;
    try {
      final data = ByteData.sublistView(_bytes);
      final start =
          entry.offset +
          30 +
          data.getUint16(entry.offset + 26, Endian.little) +
          data.getUint16(entry.offset + 28, Endian.little);
      packed = Uint8List.sublistView(_bytes, start, start + entry.packed);
    } on RangeError {
      throw const ImportRefused(_broken);
    }
    var size = 0;
    void count(List<int> chunk) {
      size += chunk.length;
      _unpacked += chunk.length;
      if (size > limit || _unpacked > maxTotal) {
        throw const ImportRefused(_bomb);
      }
      add(chunk);
    }

    switch (entry.method) {
      case 0:
        count(packed);
      case 8:
        try {
          ZLibDecoder(raw: true).startChunkedConversion(_Counting(count))
            ..add(packed)
            ..close();
        } on FormatException {
          throw const ImportRefused(_broken);
        }
      default:
        throw const ImportRefused(_broken);
    }
  }
}

class _Counting implements Sink<List<int>> {
  final void Function(List<int>) onChunk;
  _Counting(this.onChunk);

  @override
  void add(List<int> data) => onChunk(data);

  @override
  void close() {}
}
