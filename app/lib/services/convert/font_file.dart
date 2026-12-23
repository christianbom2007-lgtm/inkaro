import 'dart:math';
import 'dart:typed_data';

/// The parts of a TrueType font that a PDF needs.
class FontFile {
  final ByteData _data;
  final _tables = <String, (int, int)>{};
  final _glyphs = <int, int>{};
  late final int unitsPerEm = _data.getUint16(_tables['head']!.$1 + 18);
  late final int _count = _data.getUint16(_tables['maxp']!.$1 + 4);
  late final int _metrics = _data.getUint16(_tables['hhea']!.$1 + 34);
  late final bool _long = _data.getInt16(_tables['head']!.$1 + 50) == 1;

  FontFile(this._data) {
    final count = _data.getUint16(4);
    for (var i = 0; i < count; i++) {
      final at = 12 + i * 16;
      _tables[String.fromCharCodes([
        for (var j = 0; j < 4; j++) _data.getUint8(at + j),
      ])] = (
        _data.getUint32(at + 8),
        _data.getUint32(at + 12),
      );
    }
    final cmap = _tables['cmap']!.$1;
    for (var i = 0; i < _data.getUint16(cmap + 2); i++) {
      _readCmap(cmap + _data.getUint32(cmap + 4 + i * 8 + 4));
    }
  }

  void _readCmap(int at) {
    switch (_data.getUint16(at)) {
      case 4:
        final twice = _data.getUint16(at + 6);
        for (var i = 0; i < twice; i += 2) {
          final end = _data.getUint16(at + 14 + i);
          final start = _data.getUint16(at + 16 + twice + i);
          final delta = _data.getUint16(at + 16 + 2 * twice + i);
          final place = at + 16 + 3 * twice + i;
          final offset = _data.getUint16(place);
          for (var c = start; c <= end && c != 0xFFFF; c++) {
            var glyph = c;
            if (offset != 0) {
              glyph = _data.getUint16(place + offset + 2 * (c - start));
              if (glyph == 0) continue;
            }
            glyph = (glyph + delta) & 0xFFFF;
            if (glyph != 0) _glyphs[c] = glyph;
          }
        }
      case 12:
        for (var i = 0; i < _data.getUint32(at + 12); i++) {
          final group = at + 16 + i * 12;
          final start = _data.getUint32(group);
          final end = _data.getUint32(group + 4);
          for (var c = start; c <= end; c++) {
            _glyphs[c] = _data.getUint32(group + 8) + c - start;
          }
        }
    }
  }

  int? glyph(int rune) => _glyphs[rune];

  /// In thousandths of the size.
  double advance(int glyph) =>
      _data.getUint16(_tables['hmtx']!.$1 + 4 * min(glyph, _metrics - 1)) *
      1000 /
      unitsPerEm;

  int _offset(int glyph) {
    final loca = _tables['loca']!.$1;
    return _long
        ? _data.getUint32(loca + 4 * glyph)
        : 2 * _data.getUint16(loca + 2 * glyph);
  }

  /// The font with nothing but the outlines of these glyphs.
  Uint8List subset(Set<int> used) {
    final keep = {0, ...used};
    final glyf = _tables['glyf']!.$1;
    final open = [...keep];
    while (open.isNotEmpty) {
      final glyph = open.removeLast();
      final from = _offset(glyph), to = _offset(glyph + 1);
      if (to <= from || _data.getInt16(glyf + from) >= 0) continue;
      // Put together from others, such as an umlaut.
      var at = glyf + from + 10;
      while (true) {
        final flags = _data.getUint16(at);
        final part = _data.getUint16(at + 2);
        if (keep.add(part)) open.add(part);
        at +=
            4 +
            (flags & 1 != 0 ? 4 : 2) +
            (flags & 8 != 0
                ? 2
                : flags & 0x40 != 0
                ? 4
                : flags & 0x80 != 0
                ? 8
                : 0);
        if (flags & 0x20 == 0) break;
      }
    }
    final outlines = BytesBuilder();
    final loca = ByteData(4 * (_count + 1));
    for (var glyph = 0; glyph < _count; glyph++) {
      loca.setUint32(4 * glyph, outlines.length);
      if (!keep.contains(glyph)) continue;
      final from = _offset(glyph), to = _offset(glyph + 1);
      outlines.add(Uint8List.sublistView(_data, glyf + from, glyf + to));
      while (outlines.length % 4 != 0) {
        outlines.addByte(0);
      }
    }
    loca.setUint32(4 * _count, outlines.length);
    final head = Uint8List.fromList(_table('head')!);
    ByteData.sublistView(head).setInt16(50, 1);
    final parts = <String, Uint8List>{
      for (final name in ['cvt ', 'fpgm']) name: ?_table(name),
      'glyf': outlines.takeBytes(),
      'head': head,
      'hhea': _table('hhea')!,
      'hmtx': _table('hmtx')!,
      'loca': loca.buffer.asUint8List(),
      'maxp': _table('maxp')!,
      'prep': ?_table('prep'),
    };
    final header = ByteData(12 + 16 * parts.length)
      ..setUint32(0, 0x00010000)
      ..setUint16(4, parts.length)
      ..setUint16(6, 128)
      ..setUint16(8, 3)
      ..setUint16(10, parts.length * 16 - 128);
    final body = BytesBuilder();
    for (final (i, MapEntry(:key, :value)) in parts.entries.indexed) {
      final at = 12 + i * 16;
      for (var j = 0; j < 4; j++) {
        header.setUint8(at + j, key.codeUnitAt(j));
      }
      header
        ..setUint32(at + 8, header.lengthInBytes + body.length)
        ..setUint32(at + 12, value.length);
      body.add(value);
      while (body.length % 4 != 0) {
        body.addByte(0);
      }
    }
    return (BytesBuilder()
          ..add(header.buffer.asUint8List())
          ..add(body.takeBytes()))
        .takeBytes();
  }

  Uint8List? _table(String name) => switch (_tables[name]) {
    (final at, final length) => Uint8List.sublistView(_data, at, at + length),
    null => null,
  };
}
