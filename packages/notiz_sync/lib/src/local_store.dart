import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

String md5Of(List<int> data) => md5.convert(data).toString();

/// Large notes are counted elsewhere, so that writing does not stutter.
Future<String> md5OfNote(Uint8List data) async =>
    data.length < 200000 ? md5Of(data) : await Isolate.run(() => md5Of(data));

class LocalListing {
  /// Path to MD5.
  final Map<String, String> files;
  final Set<String> folders;
  const LocalListing(this.files, this.folders);
}

class TrashEntry {
  final String id;
  final String path;
  final DateTime deleted;
  final bool isFolder;
  const TrashEntry(this.id, this.path, this.deleted, this.isFolder);
}

class VersionEntry {
  final DateTime time;
  final File file;
  const VersionEntry(this.time, this.file);
}

class _HashEntry {
  final int size, modified, hashedAt;
  final String md5;
  const _HashEntry(this.size, this.modified, this.hashedAt, this.md5);
}

/// The notes folder on this device, with its trash and its older versions.
///
/// [root] holds the notes. [data] is a folder beside it on the same volume,
/// so that moving a file between the two is a single, atomic step.
class LocalStore {
  final Directory root, data;
  final DateTime Function() now;
  final _hashes = <String, _HashEntry>{};
  int _counter = 0;

  LocalStore(this.root, this.data, {DateTime Function()? now})
    : now = now ?? DateTime.now;

  Directory get _trash => Directory(p.join(data.path, 'Papierkorb'));
  Directory get _versions => Directory(p.join(data.path, 'Versionen'));
  Directory get _temp => Directory(p.join(data.path, 'tmp'));

  String absolute(String path) {
    final result = p.normalize(p.joinAll([root.path, ...path.split('/')]));
    if (!p.isWithin(root.path, result)) {
      throw ArgumentError.value(path, 'path', 'liegt außerhalb des Ordners');
    }
    return result;
  }

  File _file(String path) => File(absolute(path));

  static bool _isInternal(String name) =>
      name.startsWith('.') || name.endsWith('.tmp');

  Future<LocalListing> list() async {
    final files = <String, String>{};
    final folders = <String>{};
    if (!await root.exists()) await root.create(recursive: true);
    await for (final entity in root.list(recursive: true, followLinks: false)) {
      final path = p.split(p.relative(entity.path, from: root.path)).join('/');
      if (path.split('/').any(_isInternal)) continue;
      if (entity is Directory) {
        folders.add(path);
      } else if (entity is File) {
        final hash = await hashOf(path);
        if (hash != null) files[path] = hash;
      }
    }
    _hashes.removeWhere((path, _) => !files.containsKey(path));
    return LocalListing(files, folders);
  }

  Future<String?> hashOf(String path) async {
    final file = _file(path);
    final stat = await file.stat();
    if (stat.type != FileSystemEntityType.file) return null;
    final modified = stat.modified.microsecondsSinceEpoch;
    final known = _hashes[path];
    // A file that changed just before it was hashed could change again without
    // a new time stamp. Only trust hashes taken well after the last change.
    if (known != null &&
        known.size == stat.size &&
        known.modified == modified &&
        known.hashedAt - modified > 3000000) {
      return known.md5;
    }
    final hashedAt = DateTime.now().microsecondsSinceEpoch;
    final Uint8List bytes;
    try {
      bytes = await file.readAsBytes();
    } on PathNotFoundException {
      return null;
    }
    final hash = await md5OfNote(bytes);
    _hashes[path] = _HashEntry(stat.size, modified, hashedAt, hash);
    return hash;
  }

  Future<int?> sizeOf(String path) async {
    final stat = await _file(path).stat();
    return stat.type == FileSystemEntityType.file ? stat.size : null;
  }

  Future<Uint8List?> read(String path) async {
    try {
      return await _file(path).readAsBytes();
    } on PathNotFoundException {
      return null;
    }
  }

  Future<bool> exists(String path) async =>
      await FileSystemEntity.type(absolute(path)) !=
      FileSystemEntityType.notFound;

  /// Writes the whole file or nothing, even if the device loses power.
  Future<void> _writeAtomic(File target, List<int> bytes) async {
    await target.parent.create(recursive: true);
    await _temp.create(recursive: true);
    final temp = File(
      p.join(_temp.path, '${now().microsecondsSinceEpoch}-${_counter++}.tmp'),
    );
    await temp.writeAsBytes(bytes, flush: true);
    await temp.rename(target.path);
  }

  /// Replaces [path] only if it still has the content [expected] (null: it does
  /// not exist). Keeps what was there as an older version.
  Future<bool> replace(String path, Uint8List bytes, String? expected) async {
    _hashes.remove(path);
    if (await hashOf(path) != expected) return false;
    if (expected != null) await keepVersion(path);
    if (await hashOf(path) != expected) return false;
    await _writeAtomic(_file(path), bytes);
    _hashes.remove(path);
    return true;
  }

  Future<bool> move(String from, String to, String expected) async {
    _hashes.remove(from);
    if (await hashOf(from) != expected || await exists(to)) return false;
    await _file(to).parent.create(recursive: true);
    await _file(from).rename(absolute(to));
    _hashes.remove(from);
    return true;
  }

  Future<void> createFolder(String path) =>
      Directory(absolute(path)).create(recursive: true);

  /// Removes a folder only if it is empty.
  Future<void> removeEmptyFolder(String path) async {
    final folder = Directory(absolute(path));
    if (await folder.exists() && await folder.list().isEmpty) {
      await folder.delete();
    }
  }

  Future<String> freeName(String path) async {
    final base = p.posix.withoutExtension(path);
    final extension = p.posix.extension(path);
    var result = path;
    for (var i = 2; await exists(result); i++) {
      result = '$base ($i)$extension';
    }
    return result;
  }

  // Trash

  /// Moves a file or a whole folder to the trash. If [expected] is given, only
  /// if the file still has that content.
  Future<bool> moveToTrash(String path, {String? expected}) async {
    if (expected != null) {
      _hashes.remove(path);
      if (await hashOf(path) != expected) return false;
    }
    final source = absolute(path);
    final type = await FileSystemEntity.type(source);
    if (type == FileSystemEntityType.notFound) return false;
    final id = '${now().microsecondsSinceEpoch}-${_counter++}';
    final entry = Directory(p.join(_trash.path, id));
    final isFolder = type == FileSystemEntityType.directory;
    await _writeAtomic(
      File(p.join(entry.path, 'info.json')),
      utf8.encode(
        jsonEncode({
          'path': path,
          'deleted': now().toUtc().toIso8601String(),
          'folder': isFolder,
        }),
      ),
    );
    final target = p.join(entry.path, 'inhalt');
    if (isFolder) {
      await Directory(source).rename(target);
    } else {
      await File(source).rename(target);
    }
    _hashes.remove(path);
    return true;
  }

  Future<List<TrashEntry>> trashEntries() async {
    if (!await _trash.exists()) return [];
    final result = <TrashEntry>[];
    await for (final entity in _trash.list()) {
      if (entity is! Directory) continue;
      final content = p.join(entity.path, 'inhalt');
      if (await FileSystemEntity.type(content) ==
          FileSystemEntityType.notFound) {
        continue;
      }
      try {
        final info = jsonDecode(
          await File(p.join(entity.path, 'info.json')).readAsString(),
        );
        result.add(
          TrashEntry(
            p.basename(entity.path),
            info['path'] as String,
            DateTime.parse(info['deleted'] as String),
            info['folder'] == true,
          ),
        );
      } catch (_) {
        // The content is safe even if its description cannot be read.
        result.add(
          TrashEntry(
            p.basename(entity.path),
            'Wiederhergestellt ${p.basename(entity.path)}.bfly',
            (await entity.stat()).modified,
            await FileSystemEntity.isDirectory(content),
          ),
        );
      }
    }
    return result..sort((a, b) => b.deleted.compareTo(a.deleted));
  }

  /// Puts an entry back and returns the path it now has.
  Future<String> restore(TrashEntry entry) async {
    final path = await freeName(entry.path);
    final target = absolute(path);
    final source = p.join(_trash.path, entry.id, 'inhalt');
    await Directory(p.dirname(target)).create(recursive: true);
    if (entry.isFolder) {
      await Directory(source).rename(target);
    } else {
      await File(source).rename(target);
    }
    await Directory(p.join(_trash.path, entry.id)).delete(recursive: true);
    return path;
  }

  /// Deletes an entry for good. Only call this when the person asked for it.
  Future<void> deleteForever(TrashEntry entry) =>
      Directory(p.join(_trash.path, entry.id)).delete(recursive: true);

  File trashContent(TrashEntry entry) =>
      File(p.join(_trash.path, entry.id, 'inhalt'));

  // Older versions

  Directory _versionFolder(String path) => Directory(
    p.join(_versions.path, md5Of(utf8.encode(path)).substring(0, 16)),
  );

  /// Copies the current content of [path] to its older versions.
  Future<void> keepVersion(String path) async {
    final bytes = await read(path);
    if (bytes != null) await keepBytes(path, bytes);
  }

  /// Puts [bytes] among the older versions of [path].
  Future<void> keepBytes(String path, Uint8List bytes) async {
    final hash = await md5OfNote(bytes);
    final existing = await versions(path);
    if (existing.isNotEmpty && existing.first.file.path.contains(hash)) return;
    await _writeAtomic(
      File(
        p.join(
          _versionFolder(path).path,
          '${now().toUtc().microsecondsSinceEpoch}-$hash.bfly',
        ),
      ),
      bytes,
    );
    await _thinOutVersions(path);
  }

  /// Like [keepVersion], but only if the newest version is older than [age].
  /// Autosave would otherwise fill the history within minutes.
  Future<void> keepVersionEvery(String path, Duration age) async {
    final existing = await versions(path);
    if (existing.isNotEmpty &&
        now().toUtc().difference(existing.first.time) < age) {
      return;
    }
    await keepVersion(path);
  }

  /// Lets the older versions follow a note that was moved or renamed.
  Future<void> moveVersions(String from, String to) async {
    final source = _versionFolder(from), target = _versionFolder(to);
    if (from == to || !await source.exists()) return;
    await target.create(recursive: true);
    await for (final file in source.list()) {
      if (file is File) {
        await file.rename(p.join(target.path, p.basename(file.path)));
      }
    }
    await source.delete();
  }

  /// The same for all notes in a folder that already has its new place.
  Future<void> moveFolderVersions(String from, String to) async {
    final folder = Directory(absolute(to));
    if (!await folder.exists()) return;
    await for (final file in folder.list(recursive: true, followLinks: false)) {
      if (file is! File) continue;
      final path = p.split(p.relative(file.path, from: folder.path)).join('/');
      await moveVersions('$from/$path', '$to/$path');
    }
  }

  /// Puts an older version back. What is there now becomes a version itself.
  Future<bool> restoreVersion(String path, VersionEntry version) async {
    final bytes = await version.file.readAsBytes();
    _hashes.remove(path);
    return replace(path, bytes, await hashOf(path));
  }

  /// The older version with the content [md5], if there is one.
  Future<Uint8List?> versionWith(String path, String md5) async {
    for (final version in await versions(path)) {
      if (!p.basename(version.file.path).contains(md5)) continue;
      final bytes = await version.file.readAsBytes();
      if (await md5OfNote(bytes) == md5) return bytes;
    }
    return null;
  }

  /// Removes an older version that was only kept for the sync.
  Future<void> forgetVersion(String path, String md5) async {
    for (final version in await versions(path)) {
      if (p.basename(version.file.path).contains(md5)) {
        await version.file.delete();
      }
    }
  }

  /// Newest first.
  Future<List<VersionEntry>> versions(String path) async {
    final folder = _versionFolder(path);
    if (!await folder.exists()) return [];
    final result = <VersionEntry>[];
    await for (final file in folder.list()) {
      final time = int.tryParse(p.basename(file.path).split('-').first);
      if (file is! File || time == null) continue;
      result.add(
        VersionEntry(
          DateTime.fromMicrosecondsSinceEpoch(time, isUtc: true),
          file,
        ),
      );
    }
    return result..sort((a, b) => b.time.compareTo(a.time));
  }

  /// Keeps the 20 newest versions, then one per day for 60 days.
  Future<void> _thinOutVersions(String path) async {
    final all = await versions(path);
    final days = <String>{};
    for (final (index, version) in all.indexed) {
      final day = version.time.toIso8601String().substring(0, 10);
      final isNewDay = days.add(day);
      if (index < 20) continue;
      final age = now().toUtc().difference(version.time).inDays;
      if (!isNewDay || age > 60) await version.file.delete();
    }
  }

  // State of the sync

  File get _state => File(p.join(data.path, 'sync.json'));

  Future<Map<String, dynamic>?> loadState() async {
    try {
      return jsonDecode(await _state.readAsString()) as Map<String, dynamic>;
    } on PathNotFoundException {
      return null;
    } on FormatException {
      // Without a state the engine compares contents and deletes nothing.
      return null;
    }
  }

  Future<void> saveState(Map<String, dynamic> state) =>
      _writeAtomic(_state, utf8.encode(jsonEncode(state)));
}
