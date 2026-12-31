import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

/// A table for [writeSqlite]. The first column has to be the INTEGER PRIMARY
/// KEY, and the rows have to be sorted by it.
class SqliteTable {
  final String name, sql;

  /// Only integers, texts, doubles and null.
  final List<List<Object?>> rows;
  const SqliteTable(this.name, this.sql, this.rows);
}

const _size = 4096;

/// A new SQLite database with [tables], without the native library: that one
/// would have to be built for every platform only to write a single file.
/// https://www.sqlite.org/fileformat2.html
Uint8List writeSqlite(List<SqliteTable> tables, {int userVersion = 0}) {
  final file = _File();
  // The first page lists the tables.
  file.add();
  final schema = [
    for (final (index, table) in tables.indexed)
      (
        index + 1,
        _record([
          'table',
          table.name,
          table.name,
          file.writeTable([
            for (final row in table.rows)
              // The key is not written twice.
              (row.first! as int, _record([null, ...row.skip(1)])),
          ]),
          table.sql,
        ]),
      ),
  ];
  final cells = [for (final (id, record) in schema) file.leafCell(id, record)];
  file.fill(0, 0x0d, cells);
  final head = ByteData.sublistView(file.pages.first);
  file.pages.first.setAll(0, ascii.encode('SQLite format 3\u0000'));
  head
    ..setUint16(16, _size)
    ..setUint8(18, 1)
    ..setUint8(19, 1)
    ..setUint8(21, 64)
    ..setUint8(22, 32)
    ..setUint8(23, 32)
    ..setUint32(24, 1)
    ..setUint32(28, file.pages.length)
    ..setUint32(40, 1)
    ..setUint32(44, 4)
    // Texts are UTF-8.
    ..setUint32(56, 1)
    ..setUint32(60, userVersion)
    ..setUint32(92, 1)
    ..setUint32(96, 3045000);
  final result = BytesBuilder(copy: false);
  file.pages.forEach(result.add);
  return result.takeBytes();
}

class _File {
  final pages = <Uint8List>[];

  /// Pages are counted from 1.
  int add() {
    pages.add(Uint8List(_size));
    return pages.length;
  }

  /// Returns the page where the table begins.
  int writeTable(List<(int, Uint8List)> rows) {
    // For every page its number and the last key on it.
    var level = _spread(
      [for (final (id, record) in rows) (id, leafCell(id, record))],
      (cells) {
        final page = add();
        fill(page - 1, 0x0d, [for (final (_, cell) in cells) cell]);
        return page;
      },
      8,
    );
    while (level.length > 1) {
      level = _spread(
        [
          for (final (key, page) in level)
            (
              key,
              (BytesBuilder()
                    ..add(_int32(page))
                    ..add(_varint(key)))
                  .toBytes(),
            ),
        ],
        (cells) {
          final page = add();
          // The last one stands in the head of the page.
          fill(page - 1, 0x05, [
            for (final (_, cell) in cells.take(cells.length - 1)) cell,
          ], last: ByteData.sublistView(cells.last.$2).getUint32(0));
          return page;
        },
        12,
      );
    }
    return level.single.$2;
  }

  /// Puts as many cells on a page as fit.
  List<(int, int)> _spread(
    List<(int, Uint8List)> cells,
    int Function(List<(int, Uint8List)> cells) write,
    int head,
  ) {
    final result = <(int, int)>[];
    var open = <(int, Uint8List)>[], used = head;
    void close() {
      result.add((open.lastOrNull?.$1 ?? 0, write(open)));
      open = [];
      used = head;
    }

    for (final cell in cells) {
      final needed = cell.$2.length + 2;
      if (used + needed > _size && open.isNotEmpty) close();
      open.add(cell);
      used += needed;
    }
    if (open.isNotEmpty || result.isEmpty) close();
    return result;
  }

  void fill(int index, int kind, List<Uint8List> cells, {int? last}) {
    final page = pages[index], data = ByteData.sublistView(page);
    final start = index == 0 ? 100 : 0;
    var end = _size;
    var pointer = start + (last == null ? 8 : 12);
    for (final cell in cells) {
      end -= cell.length;
      if (end < pointer + 2) throw StateError('Seite zu klein');
      page.setAll(end, cell);
      data.setUint16(pointer, end);
      pointer += 2;
    }
    data
      ..setUint8(start, kind)
      ..setUint16(start + 3, cells.length)
      ..setUint16(start + 5, end);
    if (last != null) data.setUint32(start + 8, last);
  }

  /// What does not fit on a page goes on on pages of its own.
  Uint8List leafCell(int id, Uint8List record) {
    const most = _size - 35, least = (_size - 12) * 32 ~/ 255 - 23;
    var here = record.length;
    if (here > most) {
      here = least + (record.length - least) % (_size - 4);
      if (here > most) here = least;
    }
    final cell = BytesBuilder()
      ..add(_varint(record.length))
      ..add(_varint(id))
      ..add(Uint8List.sublistView(record, 0, here));
    if (here < record.length) {
      var page = add();
      cell.add(_int32(page));
      for (var from = here; from < record.length;) {
        final to = min(from + _size - 4, record.length);
        final target = pages[page - 1];
        target.setAll(4, Uint8List.sublistView(record, from, to));
        from = to;
        if (from < record.length) {
          page = add();
          target.setAll(0, _int32(page));
        }
      }
    }
    return cell.toBytes();
  }
}

Uint8List _int32(int value) =>
    Uint8List(4)..buffer.asByteData().setUint32(0, value);

/// Seven bits in every byte, the highest first. Written without 64 bit
/// operations, which the web does not have.
List<int> _varint(int value) {
  final result = [value % 128];
  for (var rest = value ~/ 128; rest > 0; rest ~/= 128) {
    result.insert(0, rest % 128 + 128);
  }
  return result;
}

Uint8List _record(List<Object?> values) {
  final types = BytesBuilder(), body = BytesBuilder();
  for (final value in values) {
    switch (value) {
      case null:
        types.addByte(0);
      case final int value:
        types.addByte(6);
        final high = (value / 0x100000000).floor();
        body
          ..add(_int32(high))
          ..add(_int32(value - high * 0x100000000));
      case final double value:
        types.addByte(7);
        body.add(Uint8List(8)..buffer.asByteData().setFloat64(0, value));
      case final String value:
        final bytes = utf8.encode(value);
        types.add(_varint(bytes.length * 2 + 13));
        body.add(bytes);
      default:
        throw ArgumentError.value(value);
    }
  }
  // The length of the head counts itself. More than 126 bytes take one more.
  final head = types.length + 1;
  return (BytesBuilder()
        ..add(_varint(head > 127 ? head + 1 : head))
        ..add(types.takeBytes())
        ..add(body.takeBytes()))
      .toBytes();
}
