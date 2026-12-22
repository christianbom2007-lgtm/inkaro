import 'dart:convert';
import 'dart:io';

import 'package:notiz_sync/notiz_sync.dart';
import 'package:path/path.dart' as p;

class ObsidianTask {
  final String file, text, line;
  final int number;
  const ObsidianTask(this.file, this.number, this.line, this.text);
}

/// Puts every notebook into the folder "Inkaro" of an Obsidian vault: as a PDF
/// and as a note that shows this PDF.
///
/// Only the marked part of a note belongs to the app. Whatever the person
/// writes around it stays. Nothing is deleted: what is no longer needed goes
/// to the vault's own ".trash".
class ObsidianVault {
  static const _start = '%% inkaro:anfang (wird automatisch erneuert) %%';
  static const _end = '%% inkaro:ende %%';

  static const _hub = '00 — Inkaro';

  final Directory vault;
  final File stateFile;
  final DateTime Function() now;

  ObsidianVault(this.vault, this.stateFile, {this.now = DateTime.now});

  String get _today => now().toIso8601String().substring(0, 10);

  Directory get _folder => Directory(p.join(vault.path, 'Inkaro'));

  Future<bool> get isVault =>
      Directory(p.join(vault.path, '.obsidian')).exists();

  /// Brings the vault up to date and returns the number of renewed notebooks.
  /// [render] is only called for notebooks that changed. It writes the PDF to
  /// the given file and returns what was typed, or null to leave it for later.
  Future<int> update(
    LocalStore store,
    Future<List<(String page, String text)>?> Function(String path, File pdf)
    render, {
    void Function(String path, Object error)? onError,
  }) async {
    // A drive that is not connected must not look like an empty vault.
    if (!await vault.exists()) {
      throw FileSystemException('Obsidian-Ordner nicht gefunden', vault.path);
    }
    final listing = await store.list();
    final notes = {
      for (final entry in listing.files.entries)
        if (entry.key.toLowerCase().endsWith('.bfly')) entry.key: entry.value,
    };
    final state = await _readState();
    final gone = {
      for (final entry in state.entries)
        if (!notes.containsKey(entry.key)) entry.key: entry.value,
    };
    var count = 0;
    for (final MapEntry(key: path, value: hash) in notes.entries) {
      if (state[path] == hash && await _file(path, 'pdf').exists()) continue;
      try {
        final moved = state.containsKey(path)
            ? null
            : gone.entries.where((e) => e.value == hash).firstOrNull?.key;
        if (moved != null) {
          await _move(moved, path);
          gone.remove(moved);
          state.remove(moved);
        }
        if (moved == null && !state.containsKey(path)) {
          await _bringBack(_file(path, 'md'));
        }
        final pdf = _file(path, 'pdf');
        await pdf.parent.create(recursive: true);
        final temp = File('${pdf.path}.inkaro-tmp');
        try {
          final pages = await render(path, temp);
          if (pages == null) continue;
          await temp.rename(pdf.path);
          await _writeNote(path, pages);
        } finally {
          if (await temp.exists()) await temp.delete();
        }
        state[path] = hash;
        count++;
        await _saveState(state);
      } catch (error) {
        onError?.call(path, error);
      }
    }
    for (final path in gone.keys) {
      try {
        await _toTrash(_file(path, 'pdf'));
        await _toTrash(_file(path, 'md'));
        state.remove(path);
        await _saveState(state);
      } catch (error) {
        onError?.call(path, error);
      }
    }
    try {
      await _writeHub(state.keys.toList()..sort());
    } catch (error) {
      onError?.call('$_hub.md', error);
    }
    return count;
  }

  File pdfOf(String path) => _file(path, 'pdf');

  File _file(String path, String extension) => File(
    p.joinAll([
      _folder.path,
      ...'${p.url.withoutExtension(path)}.$extension'.split('/'),
    ]),
  );

  Future<void> _move(String from, String to) async {
    for (final extension in ['pdf', 'md']) {
      final source = _file(from, extension), target = _file(to, extension);
      if (!await source.exists() || await target.exists()) continue;
      await target.parent.create(recursive: true);
      await source.rename(target.path);
    }
  }

  /// One overview that links to every notebook, so they belong together in
  /// the graph.
  Future<void> _writeHub(List<String> notes) => _writeBlock(
    File(p.join(_folder.path, '$_hub.md')),
    [
      for (final path in notes)
        '- [[Inkaro/${p.url.withoutExtension(path)}|'
            '${p.url.withoutExtension(path)}]]',
    ].join('\n'),
    '---\ntags: [inkaro, index]\nerstellt: $_today\n---\n\n# Inkaro\n\n'
    'Alle Notizbücher aus der App.',
  );

  Future<void> _writeNote(String path, List<(String, String)> pages) async {
    final name = p.url.basenameWithoutExtension(path);
    final text = StringBuffer('![[$name.pdf]]');
    for (final (page, typed) in pages) {
      if (typed.isNotEmpty) text.write('\n\n## $page\n\n$typed');
    }
    await _writeBlock(
      _file(path, 'md'),
      '$text',
      '---\ntags: [inkaro]\nerstellt: $_today\n---\n\n# $name\n\n'
          'Handschriftliches Notizbuch, siehe [[$_hub]].',
    );
  }

  /// Renews the marked part. [intro] is only used for a new file.
  Future<void> _writeBlock(File file, String text, String intro) async {
    final block = '$_start\n$text\n$_end';
    final old = await file.exists() ? await file.readAsString() : null;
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
    if (content == old) return;
    // Written in Obsidian in the meantime? Then the next run does it.
    if (old != null && await file.readAsString() != old) {
      throw FileSystemException('Wird gerade bearbeitet', file.path);
    }
    await _write(file, utf8.encode(content));
  }

  Future<void> _write(File file, List<int> bytes) async {
    await file.parent.create(recursive: true);
    final temp = File('${file.path}.inkaro-tmp');
    await temp.writeAsBytes(bytes, flush: true);
    await temp.rename(file.path);
  }

  Future<void> _toTrash(File file) async {
    if (!await file.exists()) return;
    final target = p.join(
      vault.path,
      '.trash',
      p.relative(p.withoutExtension(file.path), from: vault.path),
    );
    final extension = p.extension(file.path);
    var free = '$target$extension';
    for (var i = 2; await File(free).exists(); i++) {
      free = '$target $i$extension';
    }
    await File(free).parent.create(recursive: true);
    await file.rename(free);
  }

  /// A restored notebook gets its note back, with everything written in it.
  Future<void> _bringBack(File file) async {
    final trashed = File(
      p.join(vault.path, '.trash', p.relative(file.path, from: vault.path)),
    );
    if (await file.exists() || !await trashed.exists()) return;
    if (!(await trashed.readAsString()).contains(_start)) return;
    await file.parent.create(recursive: true);
    await trashed.rename(file.path);
  }

  Future<Map<String, String>> _readState() async {
    try {
      final json = jsonDecode(await stateFile.readAsString());
      if (json['vault'] != vault.path) return {};
      return (json['notes'] as Map).cast<String, String>();
    } catch (_) {
      return {};
    }
  }

  Future<void> _saveState(Map<String, String> notes) => _write(
    stateFile,
    utf8.encode(jsonEncode({'vault': vault.path, 'notes': notes})),
  );

  static final _open = RegExp(r'^\s*(?:[-*+]|\d+[.)]) \[ \] (.*\S)');

  /// All open tasks of the vault, in the usual form "- [ ] Text".
  Future<List<ObsidianTask>> tasks() async {
    final result = <ObsidianTask>[];
    Future<void> visit(Directory folder) async {
      await for (final entity in folder.list(followLinks: false)) {
        final name = p.basename(entity.path);
        if (name.startsWith('.')) continue;
        if (entity is Directory) {
          await visit(entity);
        } else if (entity is File && name.toLowerCase().endsWith('.md')) {
          try {
            final lines = const LineSplitter().convert(
              await entity.readAsString(),
            );
            var code = false;
            for (final (index, line) in lines.indexed) {
              if (line.trimLeft().startsWith('```')) code = !code;
              final match = code ? null : _open.firstMatch(line);
              if (match == null) continue;
              result.add(
                ObsidianTask(
                  p.relative(entity.path, from: vault.path),
                  index,
                  line,
                  match.group(1)!,
                ),
              );
            }
          } catch (_) {
            // Not readable as text. Other files still count.
          }
        }
      }
    }

    if (await vault.exists()) await visit(vault);
    return result..sort((a, b) {
      final file = a.file.toLowerCase().compareTo(b.file.toLowerCase());
      return file != 0 ? file : a.number.compareTo(b.number);
    });
  }

  /// Ticks a task off. Returns false if the line is not there any more.
  Future<bool> complete(ObsidianTask task) async {
    final file = File(p.join(vault.path, task.file));
    if (!await file.exists()) return false;
    final content = await file.readAsString();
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
    await _write(file, utf8.encode(lines.join('\n')));
    return true;
  }
}
