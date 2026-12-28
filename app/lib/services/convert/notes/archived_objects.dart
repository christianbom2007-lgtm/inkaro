import 'dart:convert';
import 'dart:typed_data';

class _Reference {
  final int index;
  const _Reference(this.index);
}

/// A binary property list of Apple, holding objects that point to each other
/// (NSKeyedArchiver). Nothing is followed before somebody asks for it, so that
/// objects may point in circles.
class ArchivedObjects {
  final Uint8List _bytes;
  final ByteData _data;
  final int _offsetSize, _referenceSize, _count, _table;
  late final List<int> _objects;
  final _read = <int, Object?>{};

  ArchivedObjects._(
    this._bytes,
    this._offsetSize,
    this._referenceSize,
    this._count,
    this._table,
  ) : _data = ByteData.sublistView(_bytes);

  static bool isOne(Uint8List bytes) =>
      bytes.length > 40 && String.fromCharCodes(bytes.take(6)) == 'bplist';

  /// The object everything else hangs on. Throws a [RangeError] if damaged.
  static Archived open(Uint8List bytes) {
    final end = ByteData.sublistView(bytes, bytes.length - 32);
    // JavaScript knows no 64 bit numbers, the upper half is always empty.
    final archive = ArchivedObjects._(
      bytes,
      end.getUint8(6),
      end.getUint8(7),
      end.getUint32(12),
      end.getUint32(28),
    );
    final top = archive._object(end.getUint32(20));
    if (top is! Map<String, int>) throw RangeError('plist');
    final objects = archive._object(top[r'$objects'] ?? -1);
    final roots = archive._object(top[r'$top'] ?? -1);
    if (objects is! List<int> || roots is! Map<String, int>) {
      throw RangeError('plist');
    }
    archive._objects = objects;
    return Archived._(
      archive,
      archive._follow(archive._object(roots['root'] ?? roots.values.first)),
    );
  }

  int _number(int at, int size) {
    if (at < 0 || size < 1 || at + size > _bytes.length) {
      throw RangeError.value(at);
    }
    var result = 0;
    for (var i = 0; i < size; i++) {
      result = result << 8 | _bytes[at + i];
    }
    return result;
  }

  Object? _follow(Object? object) {
    for (var i = 0; object is _Reference; i++) {
      if (i > 16) return null;
      object = _object(_objects[object.index]);
    }
    return object == r'$null' ? null : object;
  }

  Object? _object(int index) {
    if (index < 0 || index >= _count) throw RangeError.value(index);
    return _read.putIfAbsent(index, () {
      var at = _number(_table + index * _offsetSize, _offsetSize);
      final mark = _number(at++, 1), kind = mark >> 4;
      var length = mark & 15;
      if (length == 15 && kind > 3 && kind != 8) {
        final size = 1 << (_number(at++, 1) & 15);
        length = _number(at, size);
        at += size;
      }
      Uint8List bytes(int length) =>
          Uint8List.sublistView(_bytes, at, at + length);
      List<int> references(int from) {
        final start = at + from * _referenceSize;
        if (start + length * _referenceSize > _bytes.length) {
          throw RangeError.value(length);
        }
        return [
          for (var i = 0; i < length; i++)
            _number(start + i * _referenceSize, _referenceSize),
        ];
      }

      switch (kind) {
        case 0:
          return length == 9 ? true : (length == 8 ? false : null);
        case 1:
          final size = 1 << length;
          // The largest number stands for "none".
          return size > 8 ? null : _number(at, size).toSigned(64);
        case 2 || 3:
          return length == 2 ? _data.getFloat32(at) : _data.getFloat64(at);
        case 4:
          return bytes(length);
        case 5:
          return latin1.decode(bytes(length));
        case 6:
          if (at + length * 2 > _bytes.length) throw RangeError.value(length);
          return String.fromCharCodes([
            for (var i = 0; i < length; i++) _data.getUint16(at + i * 2),
          ]);
        case 8:
          return _Reference(_number(at, length + 1));
        case 10 || 12:
          return references(0);
        case 13:
          final keys = references(0), values = references(length);
          return <String, int>{
            for (var i = 0; i < length; i++)
              if (_object(keys[i]) case final String key) key: values[i],
          };
        default:
          return null;
      }
    });
  }
}

/// One value out of [ArchivedObjects]. Asking for something that is not there
/// gives an empty value.
class Archived {
  final ArchivedObjects _archive;
  final Object? _raw;
  const Archived._(this._archive, this._raw);

  Archived _at(int index) =>
      Archived._(_archive, _archive._follow(_archive._object(index)));

  bool get exists => _raw != null;

  Archived operator [](String key) => fields[key] ?? Archived._(_archive, null);

  /// Objects have fields, dictionaries keep keys and values in two lists. Old
  /// versions of the app numbered both.
  Map<String, Archived> get fields {
    final raw = _raw;
    if (raw is! Map<String, int>) return const {};
    if (raw['NS.keys'] case final keys?) {
      final names = _at(keys).items, values = _list('NS.objects');
      return {
        for (final (i, name) in names.indexed)
          if (i < values.length && name.text != null) name.text!: values[i],
      };
    }
    if (raw.containsKey('NS.key.0')) {
      return {
        for (var i = 0; raw.containsKey('NS.key.$i'); i++)
          if (_at(raw['NS.key.$i']!).text case final name?
              when raw.containsKey('NS.object.$i'))
            name: _at(raw['NS.object.$i']!),
      };
    }
    return {for (final entry in raw.entries) entry.key: _at(entry.value)};
  }

  List<Archived> _list(String key) => switch (_raw) {
    final Map<String, int> raw when raw.containsKey(key) => _at(
      raw[key]!,
    ).items,
    _ => const [],
  };

  List<Archived> get items {
    final raw = _raw;
    if (raw is List<int>) return raw.map(_at).toList();
    if (raw is! Map<String, int>) return const [];
    if (raw.containsKey('NS.objects')) return _list('NS.objects');
    return [
      for (var i = 0; raw.containsKey('NS.object.$i'); i++)
        _at(raw['NS.object.$i']!),
    ];
  }

  Uint8List? get data => switch (_raw) {
    final Uint8List data => data,
    final Map<String, int> raw => switch (raw['NS.data'] ?? raw['NS.bytes']) {
      final index? => _at(index).data,
      null => null,
    },
    _ => null,
  };

  String? get text => switch (_raw) {
    final String text => text,
    final Map<String, int> raw => switch (raw['NS.string'] ?? raw['NS.bytes']) {
      final index? => _at(index).text,
      null => null,
    },
    final Uint8List data => utf8.decode(data, allowMalformed: true),
    _ => null,
  };

  double? get number => switch (_raw) {
    final int value => value.toDouble(),
    final double value when value.isFinite => value,
    _ => null,
  };

  int? get integer => switch (_raw) {
    final int value => value,
    final double value when value.isFinite => value.round(),
    _ => null,
  };

  /// Numbers written as text, such as "{12, 30.5}" or "0,0,0,1".
  List<double> get numbers => [
    for (final match in RegExp(
      r'-?\d+(\.\d+)?([eE][-+]?\d+)?',
    ).allMatches(text ?? ''))
      double.parse(match.group(0)!),
  ];
}
