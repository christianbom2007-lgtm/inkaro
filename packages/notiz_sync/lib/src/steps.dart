import 'dart:convert';
import 'dart:typed_data';

/// The way from one content of a note to the next, without what stayed the
/// same. A saved note is a ZIP in which every page is packed on its own, so a
/// few new strokes leave nearly all of its bytes as they were.
///
/// Knows nothing about notes. It names pieces of the old content and brings
/// along whatever is not in there.
class NoteSteps {
  /// The content they start from and the one they lead to, both as MD5.
  final String from, to;

  /// Which contents are already part of [to], oldest first, each shortened with
  /// [short]. Tells a newer version from one that somebody else made.
  final List<String> chain;

  /// Pairs of start and length in the old content. A start of -1 takes the next
  /// bytes from [added].
  final List<int> pieces;
  final Uint8List added;

  const NoteSteps(this.from, this.to, this.chain, this.pieces, this.added);

  static String short(String md5) => md5.substring(0, 8);

  static const _kind = 'inkaro-schritte', _format = 1;
  static const _block = 64, _factor = 1000003, _mask = 0xffffffff;

  factory NoteSteps.between(
    Uint8List before,
    Uint8List after, {
    required String from,
    required String to,
    List<String> chain = const [],
  }) {
    final pieces = <int>[];
    final added = BytesBuilder();
    var open = 0; // Start of what is not described yet.

    void addNew(int end) {
      if (end == open) return;
      pieces.addAll([-1, end - open]);
      added.add(Uint8List.sublistView(after, open, end));
    }

    if (before.length >= _block && after.length >= _block) {
      var bits = 10;
      while (1 << bits < before.length ~/ _block * 2) {
        bits++;
      }
      final places = Int32List(1 << bits);
      int slot(int hash) => (hash ^ (hash >> 15)) & ((1 << bits) - 1);
      int hashAt(Uint8List data, int start) {
        var hash = 0;
        for (var i = start; i < start + _block; i++) {
          hash = (hash * _factor + data[i]) & _mask;
        }
        return hash;
      }

      for (
        var i = before.length ~/ _block * _block - _block;
        i >= 0;
        i -= _block
      ) {
        places[slot(hashAt(before, i))] = i + 1;
      }
      var leaving = 1;
      for (var i = 1; i < _block; i++) {
        leaving = (leaving * _factor) & _mask;
      }

      var at = 0;
      var hash = hashAt(after, 0);
      while (true) {
        final place = places[slot(hash)] - 1;
        if (place >= 0) {
          var length = 0;
          while (place + length < before.length &&
              at + length < after.length &&
              before[place + length] == after[at + length]) {
            length++;
          }
          if (length >= _block) {
            var back = 0;
            while (at - back > open &&
                place - back > 0 &&
                before[place - back - 1] == after[at - back - 1]) {
              back++;
            }
            addNew(at - back);
            pieces.addAll([place - back, length + back]);
            at = open = at + length;
            if (at + _block > after.length) break;
            hash = hashAt(after, at);
            continue;
          }
        }
        if (at + _block >= after.length) break;
        hash = (hash - after[at] * leaving) & _mask;
        hash = (hash * _factor + after[at + _block]) & _mask;
        at++;
      }
    }
    addNew(after.length);
    return NoteSteps(from, to, chain, pieces, added.takeBytes());
  }

  /// Throws a [FormatException] if [data] is something else or cut off.
  factory NoteSteps.decode(Uint8List data) {
    final end = data.indexOf(10);
    if (end < 0) throw const FormatException('Kein Anfang');
    final json = jsonDecode(utf8.decode(Uint8List.sublistView(data, 0, end)));
    if (json case {
      'art': _kind,
      'format': _format,
      'von': final String from,
      'zu': final String to,
      'kette': final List chain,
      'teile': final List pieces,
      'neu': final int length,
    } when data.length == end + 1 + length) {
      return NoteSteps(
        from,
        to,
        chain.cast<String>().toList(),
        pieces.cast<int>().toList(),
        Uint8List.sublistView(data, end + 1),
      );
    }
    throw const FormatException('Keine Schritte');
  }

  Uint8List encode() =>
      (BytesBuilder(copy: false)
            ..add(
              utf8.encode(
                jsonEncode({
                  'art': _kind,
                  'format': _format,
                  'von': from,
                  'zu': to,
                  'kette': chain,
                  'teile': pieces,
                  'neu': added.length,
                }),
              ),
            )
            ..addByte(10)
            ..add(added))
          .takeBytes();

  /// The new content. The caller compares its MD5 with [to].
  Uint8List applyTo(Uint8List before) {
    if (pieces.length.isOdd) throw const FormatException('Unvollständig');
    var size = 0, taken = 0;
    for (var i = 0; i < pieces.length; i += 2) {
      final start = pieces[i], length = pieces[i + 1];
      final end = (start < 0 ? taken : start) + length;
      if (length < 0 || end > (start < 0 ? added : before).length) {
        throw const FormatException('Passt nicht zum alten Inhalt');
      }
      if (start < 0) taken = end;
      size += length;
    }
    final result = Uint8List(size);
    var at = 0, next = 0;
    for (var i = 0; i < pieces.length; i += 2) {
      final start = pieces[i], length = pieces[i + 1];
      if (start < 0) {
        result.setRange(at, at + length, added, next);
        next += length;
      } else {
        result.setRange(at, at + length, before, start);
      }
      at += length;
    }
    return result;
  }
}
