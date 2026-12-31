import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:butterfly/services/note_map.dart';
import 'package:butterfly/services/tags.dart';
import 'package:butterfly/services/vault_canvas.dart';
import 'package:butterfly/services/vault_files.dart';
import 'package:butterfly/views/note_links.dart' show resolveNoteLink;
import 'package:notiz_sync/notiz_sync.dart';
import 'package:path/path.dart' as p;

class ObsidianTask {
  final String file, text, line;
  final int number;
  const ObsidianTask(this.file, this.number, this.line, this.text);
}

/// A card of a notebook. [draw] is only called if [look] changed.
class const VaultCard({
  required final String id,
  required final String look,

  /// What was typed. Empty if the question is a picture as well.
  final String question = '',
  required final Future<({Uint8List? question, Uint8List answer})> Function()
  draw,
});

/// What a notebook tells Obsidian beside its PDF.
class const VaultNote({
  required final List<(String page, String text)> pages,
  final NoteStar? star,
  final List<VaultCard> cards = const [],

  /// The terms that are explained in it, with the name of their page.
  final List<({String term, String page})> terms = const [],
});

/// What is remembered about a notebook, so that the overviews can be renewed
/// without opening it.
class _Known {
  final List<String> links, bonds;
  final List<({String term, String page})> terms;

  /// The cards with the look of their pictures.
  final Map<String, String> cards;
  const _Known({
    this.links = const [],
    this.bonds = const [],
    this.terms = const [],
    this.cards = const {},
  });

  _Known.fromJson(Map json)
    : links = (json['links'] as List).cast(),
      bonds = (json['bonds'] as List).cast(),
      terms = [
        for (final [term as String, page as String] in json['terms'] as List)
          (term: term, page: page),
      ],
      cards = (json['cards'] as Map).cast();

  Map<String, dynamic> toJson() => {
    'links': links,
    'bonds': bonds,
    'terms': [
      for (final (:term, :page) in terms) [term, page],
    ],
    'cards': cards,
  };
}

/// Puts every notebook into the folder "Inkaro" of an Obsidian vault: as a PDF
/// and as a note that shows this PDF. Its cards go into a note of their own,
/// in the form of the plugin "Spaced Repetition".
///
/// Only the marked part of a note belongs to the app. Whatever the person
/// writes around it stays. Nothing is deleted: what is no longer needed goes
/// to the vault's own ".trash".
class ObsidianVault {
  static const _start = '%% inkaro:anfang (wird automatisch erneuert) %%';
  static const _end = '%% inkaro:ende %%';

  static const _hub = '00 — Inkaro', _terms = '00 — Begriffe';
  static const _canvas = 'Inkaro/00 — Landkarte.canvas';
  static const _pdf = '.pdf', _md = '.md', _cards = ' — Karten.md';

  final VaultFiles vault;
  final File stateFile;
  final DateTime Function() now;

  ObsidianVault(this.vault, this.stateFile, {this.now = DateTime.now});

  String get _today => now().toIso8601String().substring(0, 10);

  Future<bool> get isVault => vault.exists('.obsidian');

  Map<String, String> _notes = {};
  Map<String, _Known> _known = {};
  Set<String> _placed = {};

  /// Whether the overviews show everything they should.
  bool _settled = false;

  /// Brings the vault up to date and returns the number of renewed notebooks.
  /// [render] is only called for notebooks that changed. It writes the PDF to
  /// the given file and returns the rest, or null to leave it for later.
  Future<int> update(
    LocalStore store,
    Future<VaultNote?> Function(String path, File pdf) render, {
    void Function(String path, Object error)? onError,
  }) async {
    // A drive that is not connected must not look like an empty vault.
    if (!await vault.exists('')) {
      throw FileSystemException('Obsidian-Ordner nicht gefunden', vault.path);
    }
    final listing = await store.list();
    final notes = {
      for (final entry in listing.files.entries)
        if (entry.key.toLowerCase().endsWith('.bfly')) entry.key: entry.value,
    };
    await _readState();
    final gone = {
      for (final entry in _notes.entries)
        if (!notes.containsKey(entry.key)) entry.key: entry.value,
    };
    final renamed = <String, String>{};
    if (gone.isNotEmpty) _settled = false;
    var count = 0;
    for (final MapEntry(key: path, value: hash) in notes.entries) {
      if (_notes[path] == hash &&
          _known.containsKey(path) &&
          await vault.exists(_file(path, _pdf))) {
        continue;
      }
      try {
        final moved = _notes.containsKey(path)
            ? null
            : gone.entries.where((e) => e.value == hash).firstOrNull?.key;
        if (moved != null) {
          await _move(moved, path);
          gone.remove(moved);
          _notes.remove(moved);
          // Known already, but not as it is now.
          _notes[path] = '';
          renamed[moved] = path;
          if (_known.remove(moved) case final known?) _known[path] = known;
        }
        if (moved == null && !_notes.containsKey(path)) {
          await _bringBack(_file(path, _md));
          await _bringBack(_file(path, _cards));
        }
        final temp = File('${stateFile.path}.pdf');
        await temp.parent.create(recursive: true);
        final VaultNote? note;
        try {
          note = await render(path, temp);
          if (note == null) continue;
          await vault.take(temp, _file(path, _pdf));
        } finally {
          if (await temp.exists()) await temp.delete();
        }
        final cards = await _writeCards(path, note.cards);
        await _writeNote(path, note, notes.keys);
        _known[path] = _Known(
          links: note.star?.links ?? const [],
          bonds: note.star?.bonds ?? const [],
          terms: note.terms,
          cards: cards,
        );
        _notes[path] = hash;
        _settled = false;
        count++;
        await _saveState();
      } catch (error) {
        onError?.call(path, error);
      }
    }
    for (final path in gone.keys) {
      try {
        for (final ending in [_pdf, _md, _cards]) {
          await _toTrash(_file(path, ending));
        }
        for (final id in _known[path]?.cards.keys ?? const <String>[]) {
          await _trashCard(path, id);
        }
        _notes.remove(path);
        _known.remove(path);
        await _saveState();
      } catch (error) {
        onError?.call(path, error);
      }
    }
    if (_settled) return count;
    var settled = true;
    for (final (name, write) in [
      (_hub, _writeHub),
      (_terms, _writeTerms),
      (_canvas, () => _writeCanvas(renamed)),
    ]) {
      try {
        await write();
      } catch (error) {
        settled = false;
        onError?.call(name, error);
      }
    }
    _settled = settled;
    return count;
  }

  String pdfOf(String path) => _file(path, _pdf);

  String _file(String path, String ending) =>
      'Inkaro/${p.url.withoutExtension(path)}$ending';

  String _picture(String path, String id, {bool question = false}) =>
      'Inkaro/Anhang/${p.url.withoutExtension(path)}/'
      '$id${question ? '-frage' : ''}.png';

  Future<void> _moveIfFree(String from, String to) async {
    if (!await vault.exists(from) || await vault.exists(to)) return;
    await vault.move(from, to);
  }

  Future<void> _move(String from, String to) async {
    for (final ending in [_pdf, _md, _cards]) {
      await _moveIfFree(_file(from, ending), _file(to, ending));
    }
    for (final id in _known[from]?.cards.keys ?? const <String>[]) {
      for (final question in [false, true]) {
        await _moveIfFree(
          _picture(from, id, question: question),
          _picture(to, id, question: question),
        );
      }
    }
  }

  /// A link to the note of a notebook. Some signs would end it early.
  String _link(String path, {String heading = '', String? name}) {
    final note = p.url.withoutExtension(path);
    name ??= p.url.basename(note);
    return RegExp(r'[\[\]|#^]').hasMatch(note)
        ? name
        : '[[Inkaro/$note${heading.isEmpty ? '' : '#$heading'}|$name]]';
  }

  List<String> get _sorted => _notes.keys.toList()..sort();

  /// One overview that links to every notebook, so they belong together in
  /// the graph.
  Future<void> _writeHub() => _writeBlock(
    'Inkaro/$_hub.md',
    [
      if (_known.values.any((e) => e.terms.isNotEmpty)) '- [[$_terms]]',
      for (final path in _sorted)
        '- ${_link(path, name: p.url.withoutExtension(path))}',
    ].join('\n'),
    '---\ntags: [inkaro, index]\nerstellt: $_today\n---\n\n# Inkaro\n\n'
        'Alle Notizbücher aus der App.',
  );

  /// Every term that is explained somewhere, by subject and alphabet.
  Future<void> _writeTerms() async {
    final subjects =
        <String, List<({String term, String page, String path})>>{};
    for (final path in _sorted) {
      for (final (:term, :page) in (_known[path] ?? const _Known()).terms) {
        final folder = path.contains('/') ? p.url.dirname(path) : '';
        (subjects[folder] ??= []).add((term: term, page: page, path: path));
      }
    }
    if (subjects.isEmpty && !await vault.exists('Inkaro/$_terms.md')) return;
    final text = StringBuffer();
    for (final folder in subjects.keys.toList()..sort()) {
      if (folder.isNotEmpty) text.write('## $folder\n\n');
      final terms = subjects[folder]!
        ..sort((a, b) => a.term.toLowerCase().compareTo(b.term.toLowerCase()));
      for (final (:term, :page, :path) in terms) {
        text.writeln(
          '- ${_link(path, heading: term, name: term)} '
          '(${p.url.basenameWithoutExtension(path)}, $page)',
        );
      }
      text.writeln();
    }
    await _writeBlock(
      'Inkaro/$_terms.md',
      '$text'.trimRight(),
      '---\ntags: [inkaro, begriffe]\nerstellt: $_today\n---\n\n# Begriffe\n\n'
          'Alle Begriffe aus deinen Notizbüchern.',
    );
  }

  /// The map of the app, to go on working with it in Obsidian.
  Future<void> _writeCanvas(Map<String, String> renamed) async {
    final old = await vault.read(_canvas);
    final sky = arrangeSky([
      for (final path in _sorted)
        NoteStar(
          path: path,
          links: _known[path]?.links ?? const [],
          bonds: _known[path]?.bonds ?? const [],
        ),
    ]);
    // Emptied by Obsidian itself it holds nothing at all.
    final json = old == null
        ? null
        : old.trim().isEmpty
        ? <String, dynamic>{}
        : jsonDecode(old) as Map<String, dynamic>;
    final (:canvas, :placed) = renewCanvas(
      json,
      sky,
      fileOf: (path) => _file(path, _md),
      placed: _placed,
      moved: renamed,
    );
    if (json == null || jsonEncode(canvas) != jsonEncode(json)) {
      await _replace(
        _canvas,
        old,
        const JsonEncoder.withIndent('\t').convert(canvas),
      );
    }
    _placed = placed;
    await _saveState();
  }

  Future<void> _writeNote(
    String path,
    VaultNote note,
    Iterable<String> all,
  ) async {
    final name = p.url.basenameWithoutExtension(path);
    final star = note.star;
    final bonds = {
      for (final bond in star?.bonds ?? const <String>[])
        ?resolveNoteLink(bond, all),
    };
    final text = StringBuffer('![[$name.pdf]]');
    if (star != null && star.ownTags > 0) {
      text.write(
        '\n\n${star.tags.take(star.ownTags).map((e) => '#$e').join(' ')}',
      );
    }
    if (bonds.isNotEmpty) {
      text.write('\n\nVerbunden mit ${bonds.map(_link).join(', ')}');
    }
    if (note.cards.isNotEmpty) {
      final file = '$name — Karten';
      text.write('\n\n[[$file|Karteikarten: ${note.cards.length}]]');
    }
    for (final (page, typed) in note.pages) {
      if (typed.isNotEmpty) text.write('\n\n## $page\n\n$typed');
    }
    await _writeBlock(
      _file(path, _md),
      '$text',
      '---\ntags: [inkaro]\nerstellt: $_today\n---\n\n# $name\n\n'
          'Handschriftliches Notizbuch, siehe [[$_hub]].',
    );
  }

  /// The plugin notes below a card when it is due. That must survive.
  static final _learned = RegExp(
    r'!\[\[[^\]]*/([^/\]]+)\.png\]\][ \t]*\r?\n?[ \t]*(<!--SR:.*?-->)',
  );

  /// Writes the cards and returns them with the look of their pictures.
  Future<Map<String, String>> _writeCards(
    String path,
    List<VaultCard> cards,
  ) async {
    final file = _file(path, _cards);
    final before = _known[path]?.cards ?? const <String, String>{};
    final old = await vault.read(file);
    if (cards.isEmpty && old == null) return const {};
    final learned = {
      for (final match in _learned.allMatches(old ?? ''))
        match.group(1)!: match.group(2)!,
    };
    final deck = [
      'flashcards',
      for (final part in p.url.withoutExtension(path).split('/'))
        if (cleanTag(part) case final tag when tag.isNotEmpty) tag,
    ].join('/');
    final text = StringBuffer(cards.isEmpty ? 'Keine Karten' : '#$deck');
    final looks = <String, String>{};
    for (final card in cards) {
      final id = card.id.replaceAll(RegExp('[^A-Za-z0-9_-]'), '');
      final answer = _picture(path, id);
      final question = _picture(path, id, question: true);
      if (before[id] != card.look || !await vault.exists(answer)) {
        final pictures = await card.draw();
        if (pictures.question case final bytes?) {
          await vault.write(question, bytes);
        }
        await vault.write(answer, pictures.answer);
      }
      looks[id] = card.look;
      // An empty line would end the card, "::" would begin another one.
      final typed = card.question
          .replaceAll(RegExp(r'\s+'), ' ')
          .replaceAll('::', ': :')
          .trim();
      text.write(
        '\n\n${typed.isEmpty ? '![[$question]]' : typed}\n?\n![[$answer]]',
      );
      if (learned[id] case final note?) text.write('\n$note');
    }
    final name = p.url.basenameWithoutExtension(path);
    // Without the empty lines the marks would belong to a card.
    await _writeBlock(
      file,
      '\n$text\n',
      '---\ntags: [inkaro, karteikarten]\nerstellt: $_today\n---\n\n'
          '# $name: Karteikarten\n\n'
          'Zum Lernen mit dem Plugin „Spaced Repetition“, aus ${_link(path)}.',
    );
    for (final id in before.keys) {
      if (!looks.containsKey(id)) await _trashCard(path, id);
    }
    return looks;
  }

  Future<void> _trashCard(String path, String id) async {
    await _toTrash(_picture(path, id));
    await _toTrash(_picture(path, id, question: true));
  }

  /// Renews the marked part. [intro] is only used for a new file.
  Future<void> _writeBlock(String file, String text, String intro) async {
    final block = '$_start\n$text\n$_end';
    final old = await vault.read(file);
    String content;
    if (old == null) {
      content = '$intro\n\n$block\n';
    } else {
      final start = old.indexOf(_start);
      final end = start < 0 ? -1 : old.indexOf(_end, start);
      content = end < 0
          // The person removed the marks. Add the part again, keep the rest.
          ? '${old.trimRight()}\n\n$block\n'
          : old.replaceRange(start, end + _end.length, block);
    }
    if (content != old) await _replace(file, old, content);
  }

  Future<void> _replace(String file, String? old, String content) async {
    // Written in Obsidian in the meantime? Then the next run does it.
    if (old != null && await vault.read(file) != old) {
      throw FileSystemException('Wird gerade bearbeitet', file);
    }
    await vault.write(file, utf8.encode(content));
  }

  Future<void> _toTrash(String file) async {
    if (!await vault.exists(file)) return;
    final target = '.trash/${p.url.withoutExtension(file)}';
    final extension = p.url.extension(file);
    var free = '$target$extension';
    for (var i = 2; await vault.exists(free); i++) {
      free = '$target $i$extension';
    }
    await vault.move(file, free);
  }

  /// A restored notebook gets its note back, with everything written in it.
  Future<void> _bringBack(String file) async {
    if (await vault.exists(file)) return;
    final trashed = await vault.read('.trash/$file');
    if (trashed == null || !trashed.contains(_start)) return;
    await vault.move('.trash/$file', file);
  }

  Future<void> _readState() async {
    _notes = {};
    _known = {};
    _placed = {};
    try {
      final json = jsonDecode(await stateFile.readAsString());
      if (json['vault'] != vault.path) return;
      _notes = (json['notes'] as Map).cast<String, String>();
      _placed = {...(json['landkarte'] as List? ?? const []).cast<String>()};
      _known = {
        for (final MapEntry(:key, :value)
            in (json['bekannt'] as Map? ?? const {}).entries)
          key as String: _Known.fromJson(value as Map),
      };
    } catch (_) {
      // Then everything is written once more.
    }
  }

  Future<void> _saveState() async {
    await stateFile.parent.create(recursive: true);
    final temp = File('${stateFile.path}.inkaro-tmp');
    await temp.writeAsString(
      jsonEncode({
        'vault': vault.path,
        'notes': _notes,
        'bekannt': _known,
        'landkarte': _placed.toList(),
      }),
      flush: true,
    );
    await temp.rename(stateFile.path);
  }

  static final _open = RegExp(r'^\s*(?:[-*+]|\d+[.)]) \[ \] (.*\S)');

  /// All open tasks of the vault, in the usual form "- [ ] Text".
  Future<List<ObsidianTask>> tasks() async {
    final result = <ObsidianTask>[];
    if (!await vault.exists('')) return result;
    for (final file in await vault.notes()) {
      try {
        final lines = const LineSplitter().convert(
          await vault.read(file) ?? '',
        );
        var code = false;
        for (final (index, line) in lines.indexed) {
          if (line.trimLeft().startsWith('```')) code = !code;
          final match = code ? null : _open.firstMatch(line);
          if (match == null) continue;
          result.add(ObsidianTask(file, index, line, match.group(1)!));
        }
      } catch (_) {
        // Not readable as text. Other files still count.
      }
    }
    return result..sort((a, b) {
      final file = a.file.toLowerCase().compareTo(b.file.toLowerCase());
      return file != 0 ? file : a.number.compareTo(b.number);
    });
  }

  /// Ticks a task off. Returns false if the line is not there any more.
  Future<bool> complete(ObsidianTask task) async {
    final content = await vault.read(task.file);
    if (content == null) return false;
    // Keep the line endings of the file.
    final lines = content.split('\n');
    bool fits(int i) =>
        i < lines.length &&
        lines[i].replaceFirst(RegExp(r'\r$'), '') == task.line;
    var index = task.number;
    if (!fits(index)) {
      final others = [
        for (var i = 0; i < lines.length; i++)
          if (fits(i)) i,
      ];
      if (others.length != 1) return false;
      index = others.single;
    }
    lines[index] = lines[index].replaceFirst('[ ]', '[x]');
    await vault.write(task.file, utf8.encode(lines.join('\n')));
    return true;
  }
}
