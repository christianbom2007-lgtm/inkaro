import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import 'local_store.dart';
import 'remote.dart';

/// A second notes folder on a drive, in the home network or in the folder of
/// another cloud program.
///
/// The folder carries a mark of its own. While the mark cannot be found, the
/// drive counts as unplugged, so that an empty place never looks like deleted
/// notes.
class FolderRemote implements RemoteStore {
  static const _hidden = '.inkaro';
  static final _queues = <String, Future<void>>{};

  final Directory root;

  /// The mark of the folder, as returned by [connect].
  final String mark;
  final LocalStore _store;
  final _seen = <String, String>{};
  String? _signature;

  FolderRemote(this.root, this.mark)
    : _store = LocalStore(root, Directory(p.join(root.path, _hidden)));

  /// Prepares the notes folder within [chosen] and returns it with its mark.
  /// [own] is the folder in which the app keeps its notes.
  static Future<({Directory folder, String mark})> connect(
    Directory chosen,
    Directory own,
  ) async {
    if (!await chosen.exists()) {
      throw const FileSystemException('Diesen Ordner gibt es nicht.');
    }
    // Other files in the chosen folder are none of the app's business.
    final isNotes =
        p.basename(chosen.path) == 'Inkaro' ||
        await _markOf(chosen).then((e) => e != null);
    final folder = isNotes ? chosen : Directory(p.join(chosen.path, 'Inkaro'));
    final a = p.canonicalize(folder.path), b = p.canonicalize(own.path);
    if (a == b || p.isWithin(a, b) || p.isWithin(b, a)) {
      throw const FileSystemException(
        'Hier liegen die Notizen schon. Bitte einen anderen Ordner wählen.',
      );
    }
    var mark = await _markOf(folder);
    if (mark == null) {
      final random = Random.secure();
      mark = [
        for (var i = 0; i < 4; i++)
          random.nextInt(1 << 32).toRadixString(16).padLeft(8, '0'),
      ].join();
      final file = File(p.join(folder.path, _hidden, 'ordner.json'));
      await file.parent.create(recursive: true);
      await file.writeAsString(jsonEncode({'id': mark}), flush: true);
    }
    return (folder: folder, mark: mark);
  }

  static Future<String?> _markOf(Directory folder) async {
    try {
      final file = File(p.join(folder.path, _hidden, 'ordner.json'));
      return (jsonDecode(await file.readAsString()) as Map)['id'] as String?;
    } on FileSystemException {
      return null;
    } on FormatException {
      return null;
    }
  }

  Future<void> _check() async {
    if (await _markOf(root) == mark) return;
    throw const RemoteUnavailableException('Der Ordner ist nicht erreichbar.');
  }

  /// One write at a time, also between computers that share the folder.
  Future<T> _alone<T>(Future<T> Function() action) async {
    final key = p.canonicalize(root.path);
    final before = _queues[key];
    final done = Completer<void>();
    _queues[key] = done.future;
    RandomAccessFile? lock;
    try {
      await before;
      await _check();
      try {
        lock = await File(
          p.join(root.path, _hidden, 'sperre'),
        ).open(mode: FileMode.append);
        await lock.lock(FileLock.blockingExclusive);
      } on FileSystemException {
        // Not every drive can do this. Contents are compared anyway.
      }
      try {
        return await action();
      } on FileSystemException {
        await _check(); // Unplugged meanwhile?
        rethrow;
      }
    } finally {
      try {
        await lock?.close();
      } on FileSystemException {
        // The drive is gone, and the lock with it.
      }
      if (_queues[key] == done.future) unawaited(_queues.remove(key));
      done.complete();
    }
  }

  static bool _isNote(String path) => !const {
    'desktop.ini',
    'thumbs.db',
  }.contains(p.posix.basename(path).toLowerCase());

  Future<LocalListing> _read() async {
    await _check();
    try {
      final result = await _store.list();
      // Unplugged while reading: what is missing then was not deleted.
      await _check();
      return result;
    } on FileSystemException {
      throw const RemoteUnavailableException(
        'Der Ordner ist gerade nicht lesbar.',
      );
    }
  }

  @override
  Future<RemoteListing> list() async {
    final listing = await _read();
    return RemoteListing(
      [
        for (final MapEntry(key: path, value: md5) in listing.files.entries)
          if (_isNote(path))
            RemoteFile(
              id: path,
              path: path,
              md5: md5,
              size: await _store.sizeOf(path) ?? 0,
              version: 0,
              created: DateTime.utc(2000),
            ),
      ],
      {for (final path in listing.folders) path: path},
    );
  }

  @override
  Future<bool> hasChanges() async {
    final listing = await _read();
    final signature = ([
      for (final e in listing.files.entries) '${e.key}\n${e.value}',
      ...listing.folders,
    ]..sort()).join('\n');
    if (signature == _signature) return false;
    _signature = signature;
    return true;
  }

  @override
  Future<RemoteStat?> stat(String id) async {
    await _check();
    final md5 = await _store.hashOf(id);
    if (md5 == null) {
      await _check();
      _seen.remove(id);
      return null;
    }
    _seen[id] = md5;
    return RemoteStat(md5, 0);
  }

  @override
  Future<Uint8List> download(String id) async {
    await _check();
    return await _store.read(id) ?? (throw const RemoteChangedException());
  }

  @override
  Future<String> reserveId(String path) async => path;

  @override
  Future<RemoteStat> create(String id, String path, Uint8List data) =>
      _alone(() async {
        final md5 = await md5OfNote(data);
        if (!await _store.replace(path, data, null) &&
            await _store.hashOf(path) != md5) {
          throw const RemoteChangedException();
        }
        return RemoteStat(md5, 0);
      });

  @override
  Future<RemoteWrite> update(String id, Uint8List data, String expectedMd5) =>
      _alone(() async {
        if (!await _store.replace(id, data, expectedMd5)) {
          throw const RemoteChangedException();
        }
        return RemoteWrite(RemoteStat(await md5OfNote(data), 0));
      });

  @override
  Future<String> move(String id, String newPath) => _alone(() async {
    final md5 = await _store.hashOf(id);
    if (md5 == null) throw const RemoteChangedException();
    var from = id;
    if (id != newPath && id.toLowerCase() == newPath.toLowerCase()) {
      // Windows sees the same file in both names.
      from = await _store.freeName('$newPath.umbenannt');
      if (!await _store.move(id, from, md5)) {
        throw const RemoteChangedException();
      }
    }
    if (!await _store.move(from, newPath, md5)) {
      throw const RemoteChangedException();
    }
    return newPath;
  });

  /// Removes only the state that the last [stat] has seen.
  @override
  Future<void> trash(String id) => _alone(() async {
    if (!await _store.moveToTrash(id, expected: _seen.remove(id)) &&
        await _store.exists(id)) {
      throw const RemoteChangedException();
    }
  });

  @override
  Future<void> createFolder(String path) =>
      _alone(() => _store.createFolder(path));

  @override
  Future<void> trashFolder(String path) =>
      _alone(() => _store.removeEmptyFolder(path));
}
