import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:butterfly/models/flashcards.dart';
import 'package:butterfly/services/anki/sqlite_file.dart';
import 'package:crypto/crypto.dart';

/// A card as Anki gets it.
class AnkiCard {
  /// Stays the same, so that Anki replaces the card the next time.
  final String id;

  /// Empty: then [front] shows the page with the answer covered.
  final String question;
  final Uint8List? front;
  final Uint8List back;

  /// Where it stands, such as "Mathe, Seite 3".
  final String source;
  final Progress progress;
  const AnkiCard({
    required this.id,
    required this.back,
    this.question = '',
    this.front,
    this.source = '',
    this.progress = const Progress(),
  });
}

// Never change them: by these Anki recognises what it already knows.
const _model = 1766917600123;
const _fields = ['Frage', 'Antwort', 'Quelle', 'Verdeckt'];

const _css = '''
.card { font-family: sans-serif; font-size: 22px; text-align: center; color: black; background: white; }
img { max-width: 100%; border-radius: 8px; }
.quelle { margin-top: 16px; font-size: 13px; opacity: .6; }
''';

/// [pace] is how much longer than usual this person remembers.
typedef AnkiExport = ({
  String deck,
  List<AnkiCard> cards,
  double pace,
  DateTime now,
});

/// Everything in an .apkg: what Anki, AnkiDroid and AnkiMobile open. It is the
/// older of the two forms, which all of their versions read.
///
/// Heavy for many pictures, so better run it with `compute`.
Uint8List writeAnkiPackage(AnkiExport input) {
  final (:deck, :cards, :pace, :now) = input;
  final millis = now.millisecondsSinceEpoch, seconds = millis ~/ 1000;
  final today = dayNumber(now);
  // Anki counts the days from here, each beginning at four in the morning.
  final begin =
      DateTime(now.year, now.month, now.day, 4).millisecondsSinceEpoch ~/ 1000;
  // "::" would make one more level.
  final name = 'Inkaro::${deck.replaceAll(RegExp(r':{2,}'), ':').trim()}';
  final deckId =
      1000000000000 +
      int.parse(
        '${sha1.convert(utf8.encode(name))}'.substring(0, 8),
        radix: 16,
      );

  final pictures = <String, Uint8List>{};
  String picture(String id, Uint8List bytes) {
    // A changed picture gets another name. Anki would else keep the old one.
    final file =
        'inkaro-${'${sha1.convert(utf8.encode(id))}'.substring(0, 12)}'
        '-${'${sha1.convert(bytes)}'.substring(0, 10)}.jpg';
    pictures[file] = bytes;
    return '<img src="$file">';
  }

  final notes = <List<Object?>>[], rows = <List<Object?>>[];
  for (final (index, card) in cards.indexed) {
    final covered = card.question.isEmpty;
    final front = covered
        ? picture(card.id, card.front!)
        : _html(card.question);
    final id = millis + index;
    notes.add([
      id,
      card.id,
      _model,
      seconds,
      -1,
      ' inkaro ',
      [
        front,
        picture(card.id, card.back),
        _html(card.source),
        if (covered) '1' else '',
      ].join('\u001f'),
      front,
      int.parse(
        '${sha1.convert(utf8.encode(front))}'.substring(0, 8),
        radix: 16,
      ),
      0,
      '',
    ]);
    final progress = card.progress, memory = progress.memory;
    final pause = max(1, progress.due - progress.last);
    rows.add([
      id,
      id,
      deckId,
      0,
      seconds,
      -1,
      // New, or already learned.
      if (memory == null) ...[
        0,
        0,
        index + 1,
        0,
        0,
      ] else ...[
        2,
        2,
        progress.due - today,
        pause,
        2500,
      ],
      progress.step,
      progress.answers.where((e) => e.grade == 1).length,
      0,
      0,
      0,
      0,
      if (memory == null)
        '{}'
      else
        jsonEncode({
          's': (memory.stability * pace * 100).round() / 100,
          'd': (memory.difficulty * 100).round() / 100,
        }),
    ]);
  }

  final database = writeSqlite([
    SqliteTable('col', _colSql, [
      [
        1,
        begin,
        millis,
        millis,
        11,
        0,
        0,
        0,
        jsonEncode({
          'curDeck': 1,
          'activeDecks': [1],
          'curModel': _model,
          'nextPos': cards.length + 1,
          'schedVer': 2,
        }),
        jsonEncode({'$_model': _modelJson(seconds, deckId)}),
        jsonEncode({
          '1': _deckJson(1, 'Default', seconds),
          '$deckId': _deckJson(deckId, name, seconds),
        }),
        jsonEncode({'1': _deckOptions}),
        '{}',
      ],
    ]),
    SqliteTable('notes', _notesSql, notes),
    SqliteTable('cards', _cardsSql, rows),
    const SqliteTable('revlog', _revlogSql, []),
    const SqliteTable('graves', _gravesSql, []),
  ]);
  final archive = Archive()
    ..addFile(ArchiveFile.bytes('collection.anki2', database));
  final names = <String, String>{};
  for (final (index, MapEntry(:key, :value)) in pictures.entries.indexed) {
    names['$index'] = key;
    // Pictures do not get smaller.
    archive.addFile(ArchiveFile.noCompress('$index', value.length, value));
  }
  archive.addFile(ArchiveFile.string('media', jsonEncode(names)));
  return ZipEncoder().encodeBytes(archive);
}

String _html(String text) =>
    const HtmlEscape(HtmlEscapeMode.element)
        .convert(text)
        .replaceAll('\n', '<br>');

Map<String, dynamic> _modelJson(int seconds, int deck) => {
  'id': _model,
  'name': 'Inkaro',
  'type': 0,
  'mod': seconds,
  'usn': -1,
  'sortf': 0,
  'did': deck,
  'tmpls': [
    {
      'name': 'Karte',
      'ord': 0,
      'qfmt': '{{Frage}}',
      // A covered page is replaced by the open one instead of standing twice.
      'afmt':
          '{{^Verdeckt}}{{Frage}}<hr id=answer>{{/Verdeckt}}{{Antwort}}'
          '<div class="quelle">{{Quelle}}</div>',
      'did': null,
      'bqfmt': '',
      'bafmt': '',
    },
  ],
  'flds': [
    for (final (index, field) in _fields.indexed)
      {
        'name': field,
        'ord': index,
        'sticky': false,
        'rtl': false,
        'font': 'Arial',
        'size': 20,
        'media': <String>[],
      },
  ],
  'css': _css,
  'latexPre': '',
  'latexPost': '',
  'tags': <String>[],
  'vers': <int>[],
  'req': [
    [
      0,
      'any',
      [0],
    ],
  ],
};

Map<String, dynamic> _deckJson(int id, String name, int seconds) => {
  'id': id,
  'name': name,
  'mod': seconds,
  'usn': -1,
  'desc': '',
  'dyn': 0,
  'conf': 1,
  'collapsed': false,
  'browserCollapsed': false,
  'extendNew': 0,
  'extendRev': 0,
  'newToday': [0, 0],
  'revToday': [0, 0],
  'lrnToday': [0, 0],
  'timeToday': [0, 0],
};

const _deckOptions = {
  'id': 1,
  'name': 'Default',
  'mod': 0,
  'usn': 0,
  'maxTaken': 60,
  'autoplay': true,
  'timer': 0,
  'replayq': true,
  'dyn': false,
  'new': {
    'bury': false,
    'delays': [1, 10],
    'initialFactor': 2500,
    'ints': [1, 4, 7],
    'order': 1,
    'perDay': 20,
  },
  'rev': {
    'bury': false,
    'ease4': 1.3,
    'ivlFct': 1,
    'maxIvl': 36500,
    'perDay': 200,
    'hardFactor': 1.2,
  },
  'lapse': {
    'delays': [10],
    'leechAction': 1,
    'leechFails': 8,
    'minInt': 1,
    'mult': 0,
  },
};

const _colSql =
    'CREATE TABLE col (id integer primary key, crt integer not null, '
    'mod integer not null, scm integer not null, ver integer not null, '
    'dty integer not null, usn integer not null, ls integer not null, '
    'conf text not null, models text not null, decks text not null, '
    'dconf text not null, tags text not null)';
const _notesSql =
    'CREATE TABLE notes (id integer primary key, guid text not null, '
    'mid integer not null, mod integer not null, usn integer not null, '
    'tags text not null, flds text not null, sfld integer not null, '
    'csum integer not null, flags integer not null, data text not null)';
const _cardsSql =
    'CREATE TABLE cards (id integer primary key, nid integer not null, '
    'did integer not null, ord integer not null, mod integer not null, '
    'usn integer not null, type integer not null, queue integer not null, '
    'due integer not null, ivl integer not null, factor integer not null, '
    'reps integer not null, lapses integer not null, left integer not null, '
    'odue integer not null, odid integer not null, flags integer not null, '
    'data text not null)';
const _revlogSql =
    'CREATE TABLE revlog (id integer primary key, cid integer not null, '
    'usn integer not null, ease integer not null, ivl integer not null, '
    'lastIvl integer not null, factor integer not null, '
    'time integer not null, type integer not null)';
const _gravesSql =
    'CREATE TABLE graves (id integer primary key, usn integer not null, '
    'oid integer not null, type integer not null)';
