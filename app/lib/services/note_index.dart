import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:butterfly/services/asset.dart';
import 'package:butterfly/services/logger.dart';
import 'package:butterfly/services/trash.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

/// Where a text on a page comes from.
enum TextOrigin { typed, pdf }

typedef PageText = ({TextOrigin origin, String text});

/// Everything that can be read on one page.
class IndexedPage {
  final String id, name;
  final List<PageText> texts;
  const IndexedPage(this.id, this.name, this.texts);

  factory IndexedPage.fromJson(Map<String, dynamic> json) =>
      IndexedPage(json['id'] as String, json['name'] as String, [
        for (final [origin, text] in (json['texte'] as List).cast<List>())
          (origin: TextOrigin.values.byName(origin as String), text: '$text'),
      ]);

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'texte': [
      for (final (:origin, :text) in texts) [origin.name, text],
    ],
  };
}

/// One page with all words that were looked for.
typedef FoundPage = ({IndexedPage page, PageText text});

/// A notebook and its pages on which something was found.
typedef FoundNote = ({String path, List<FoundPage> pages});

typedef _Entry = ({String version, List<IndexedPage> pages});

/// The words of a query. A page has to contain all of them, in any order.
List<RegExp> queryWords(String query) => [
  for (final word in query.trim().split(RegExp(r'\s+')))
    if (word.isNotEmpty) RegExp(RegExp.escape(word), caseSensitive: false),
];

/// Matches any of the words, to make them stand out.
RegExp anyWord(String query) => RegExp(
  query
      .trim()
      .split(RegExp(r'\s+'))
      .where((e) => e.isNotEmpty)
      .map(RegExp.escape)
      .join('|'),
  caseSensitive: false,
);

/// What was typed on the pages, and which sheets of PDFs lie on them.
typedef _Read = List<(String, String, List<String>, List<(String, int)>)>;

_Read? _readNote(Uint8List bytes) {
  final file = NoteFile(bytes);
  // Its words must not lie readable beside it.
  final note = file.isEncrypted() ? null : file.load();
  if (note == null) return null;
  final result = <(String, String, List<String>, List<(String, int)>)>[];
  for (final (name, id) in note.getPagesWithNames()) {
    final page = note.getPage(id);
    if (page == null) continue;
    result.add((
      id,
      name,
      [
        for (final area in page.areas)
          if (!area.isInitial) area.name,
        for (final waypoint in page.waypoints) ?waypoint.name,
        for (final element in page.content) ...element.searchTexts,
      ].where((e) => e.trim().isNotEmpty).toList(),
      [
        for (final element in page.content)
          if (element is PdfElement) (element.source, element.page),
      ],
    ));
  }
  return result;
}

/// Reads the text of a PDF page.
typedef PdfReader = Future<String> Function(
  NoteData note,
  String source,
  int page,
);

/// Knows what is written in every notebook, so that all of them can be
/// searched at once. A notebook is only read again after it changed. What was
/// read lies on this device alone and is never synced.
class NoteIndex extends ChangeNotifier {
  // Raise this when more is read from the notes.
  static const _format = 1;

  final Future<Directory?> Function() openFolder;
  final PdfReader? readPdf;
  NoteIndex({this.openFolder = _defaultFolder, this.readPdf});

  static Future<Directory?> _defaultFolder() => openDeviceFolder('Suche');

  final _notes = <String, _Entry>{};
  Future<Directory?>? _folder;
  int _run = 0, _left = 0;
  bool _closed = false;

  /// How many notebooks are still to be read.
  int get left => _left;

  /// Reads what is new or has changed since the last time. A newer call ends
  /// an older one.
  Future<void> update(
    Iterable<({String path, String version})> files,
    Future<NoteFile?> Function(String path) read,
  ) async {
    final run = ++_run;
    bool over() => _closed || run != _run;
    final wanted = {for (final file in files) file.path: file.version};
    final folder = await (_folder ??= _load());
    if (over()) return;
    for (final path in _notes.keys.toList()) {
      if (wanted.containsKey(path)) continue;
      _notes.remove(path);
      await _forget(folder, path);
      if (over()) return;
    }
    final changed = [
      for (final MapEntry(key: path, value: version) in wanted.entries)
        if (_notes[path]?.version != version) path,
    ];
    _left = changed.length;
    notifyListeners();
    for (final path in changed) {
      final pages = await _pagesOf(path, read, over);
      if (over()) return;
      final entry = (version: wanted[path]!, pages: pages ?? const []);
      _notes[path] = entry;
      // What failed gets another chance after the next start.
      if (pages != null) await _store(folder, path, entry);
      if (over()) return;
      _left--;
      notifyListeners();
    }
  }

  Future<List<IndexedPage>?> _pagesOf(
    String path,
    Future<NoteFile?> Function(String path) read,
    bool Function() over,
  ) async {
    try {
      final file = await read(path);
      if (file == null || over()) return null;
      final pages = file.data.length < 200000
          ? _readNote(file.data)
          : await compute(_readNote, file.data);
      if (pages == null || over()) return const [];
      final result = <IndexedPage>[];
      final assets = AssetService();
      final note = pages.any((e) => e.$4.isNotEmpty) ? file.load() : null;
      try {
        for (final (id, name, typed, sheets) in pages) {
          final texts = <PageText>[
            for (final text in typed) (origin: TextOrigin.typed, text: text),
          ];
          for (final (source, page) in sheets) {
            if (note == null || over()) break;
            final text =
                await (readPdf?.call(note, source, page) ??
                    _pdfText(assets, note, source, page));
            if (text.trim().isEmpty) continue;
            texts.add((origin: TextOrigin.pdf, text: text));
          }
          result.add(IndexedPage(id, name, texts));
        }
      } finally {
        await assets.dispose();
      }
      return result;
    } catch (error, stackTrace) {
      // The other notebooks can be searched all the same.
      talker.warning('$path für die Suche lesen', error, stackTrace);
      return null;
    }
  }

  static Future<String> _pdfText(
    AssetService assets,
    NoteData note,
    String source,
    int page,
  ) async {
    final document = await assets.getPdfDocument(source, note);
    final sheet = document?.pages.elementAtOrNull(page);
    return (await sheet?.loadText())?.fullText ?? '';
  }

  static File _fileOf(Directory folder, String path) =>
      File('${folder.path}/${md5.convert(utf8.encode(path))}.json');

  Future<Directory?> _load() async {
    try {
      final folder = await openFolder();
      if (folder == null) return null;
      await folder.create(recursive: true);
      await for (final file in folder.list()) {
        if (file is! File || !file.path.endsWith('.json')) continue;
        try {
          final json = jsonDecode(await file.readAsString()) as Map;
          if (json['format'] != _format) throw const FormatException();
          _notes[json['pfad'] as String] = (
            version: json['stand'] as String,
            pages: [
              for (final page in json['seiten'] as List)
                IndexedPage.fromJson((page as Map).cast()),
            ],
          );
        } catch (_) {
          // Cut off or from another version. The note is just read again.
          await file.delete();
        }
      }
      return folder;
    } catch (error, stackTrace) {
      talker.warning('Verzeichnis der Suche', error, stackTrace);
      return null;
    }
  }

  Future<void> _store(Directory? folder, String path, _Entry entry) async {
    if (folder == null) return;
    try {
      await _fileOf(folder, path).writeAsString(
        jsonEncode({
          'format': _format,
          'pfad': path,
          'stand': entry.version,
          'seiten': entry.pages,
        }),
      );
    } catch (error, stackTrace) {
      talker.warning('Verzeichnis der Suche', error, stackTrace);
    }
  }

  Future<void> _forget(Directory? folder, String path) async {
    if (folder == null) return;
    try {
      await _fileOf(folder, path).delete();
    } on FileSystemException {
      // It is gone already.
    }
  }

  /// All pages with every word of [query], the notebooks with the most of them
  /// first. Null if [over] became true meanwhile.
  Future<List<FoundNote>?> find(String query, bool Function() over) async {
    final words = queryWords(query);
    if (words.isEmpty) return const [];
    final result = <FoundNote>[];
    final watch = Stopwatch()..start();
    for (final MapEntry(key: path, value: entry) in [..._notes.entries]) {
      if (watch.elapsedMilliseconds > 6) {
        // Typing goes on while many notebooks are looked through.
        await Future<void>.delayed(Duration.zero);
        if (_closed || over()) return null;
        watch.reset();
      }
      final pages = <FoundPage>[];
      for (final page in entry.pages) {
        final texts = [
          if (page.name.isNotEmpty) (origin: TextOrigin.typed, text: page.name),
          ...page.texts,
        ];
        if (!words.every((word) => texts.any((e) => word.hasMatch(e.text)))) {
          continue;
        }
        // The text with the most of the words tells best what it is about.
        var best = texts.first, most = -1;
        for (final text in texts) {
          final count = words.where((e) => e.hasMatch(text.text)).length;
          if (count > most) (best, most) = (text, count);
        }
        pages.add((page: page, text: best));
      }
      if (pages.isNotEmpty) result.add((path: path, pages: pages));
    }
    return result..sort((a, b) {
      final more = b.pages.length.compareTo(a.pages.length);
      return more != 0 ? more : a.path.compareTo(b.path);
    });
  }

  @override
  void dispose() {
    _closed = true;
    super.dispose();
  }
}
