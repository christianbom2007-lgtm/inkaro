import 'dart:async';
import 'dart:math';

import 'package:path/path.dart' as p;

import 'local_store.dart';
import 'remote.dart';

/// What both sides had in common after the last successful step.
class _Base {
  final String id, md5;
  final int version;
  const _Base(this.id, this.md5, this.version);

  _Base.fromJson(Map<String, dynamic> json)
    : id = json['id'] as String,
      md5 = json['md5'] as String,
      version = json['version'] as int;

  Map<String, dynamic> toJson() => {'id': id, 'md5': md5, 'version': version};
}

/// So many files are gone at once that this is more likely an accident, such as
/// a removed memory card. Nothing was deleted.
class MassDeletionException implements Exception {
  final int count;
  final bool local;
  const MassDeletionException(this.count, {required this.local});
  @override
  String toString() =>
      '$count Dateien fehlen ${local ? 'auf diesem Gerät' : 'in der Cloud'}. '
      'Zur Sicherheit wurde nichts gelöscht.';
}

class SyncReport {
  int uploaded = 0, downloaded = 0, moved = 0, trashed = 0;

  /// Paths of the copies made because two devices changed the same file.
  final conflicts = <String>[];

  /// Open files for which a newer version is waiting in the cloud.
  final waiting = <String>{};

  /// Files that could not be handled, with the reason. The others were synced.
  final problems = <String, String>{};
  bool _again = false;

  bool get changed => uploaded + downloaded + moved + trashed > 0;
}

/// Keeps a local folder and a cloud folder equal.
///
/// The rule behind every step: content is only replaced or removed when it is
/// known to exist elsewhere. If both sides changed, both versions stay. If one
/// side deleted and the other changed, the change wins.
class SyncEngine {
  final LocalStore local;
  final RemoteStore remote;

  /// Identifies the cloud account and folder. A state saved for another one is
  /// not used, so that changing the account never looks like deleted files.
  final String account;
  final String deviceName;

  /// Files that are open in an editor. They are uploaded, but never replaced.
  final bool Function(String path) isOpen;

  final _files = <String, _Base>{};
  final _reserved = <String, String>{};
  final _folders = <String>{};
  bool _loaded = false;
  Map<String, String>? _lastLocal;
  Set<String>? _lastLocalFolders;
  bool _incomplete = true;

  /// While somebody writes, the open note changes every few seconds. Sending it
  /// as a whole each time would cost battery and data, so it waits a little.
  final Duration Function(int size) openPause;
  final Stopwatch Function() _stopwatch;
  final _sent = <String, (Stopwatch, Duration)>{};
  bool _patient = false;
  Future<SyncReport>? _running;

  SyncEngine({
    required this.local,
    required this.remote,
    required this.account,
    required this.deviceName,
    bool Function(String path)? isOpen,
    this.openPause = _openPause,
    Stopwatch Function()? stopwatch,
  }) : isOpen = isOpen ?? ((_) => false),
       _stopwatch = stopwatch ?? Stopwatch.new;

  static Duration _openPause(int size) =>
      Duration(seconds: min(20 + size ~/ 250000, 120));

  bool _mayWait(String path) {
    final sent = _sent[path];
    return sent != null && isOpen(path) && sent.$1.elapsed < sent.$2;
  }

  void _wasSent(String path, int size) =>
      _sent[path] = (_stopwatch()..start(), openPause(size));

  /// Syncs only if something changed on either side. Cheap enough to call every
  /// few seconds. With [now], open notes do not wait either.
  Future<SyncReport> syncIfNeeded({bool now = false}) async {
    if (_running case final running?) {
      if (!now) return running;
      try {
        await running;
      } catch (_) {
        // Its caller hears about it. Here only the next try counts.
      }
    }
    if (!_incomplete) {
      final listing = await local.list();
      final same =
          _mapEquals(
            now
                ? listing.files
                : {
                    for (final MapEntry(:key, :value) in listing.files.entries)
                      key: _mayWait(key) ? _lastLocal![key] ?? value : value,
                  },
            _lastLocal,
          ) &&
          _setEquals(listing.folders, _lastLocalFolders);
      if (same && !await remote.hasChanges()) return SyncReport();
    }
    return _start(false, patient: !now);
  }

  /// Syncs everything. Calls while a sync is running share its result.
  Future<SyncReport> sync({bool allowMassDeletion = false}) =>
      _start(allowMassDeletion);

  Future<SyncReport> _start(bool allowMassDeletion, {bool patient = false}) {
    if (_running case final running?) return running;
    _patient = patient;
    return _running = _syncAll(
      allowMassDeletion,
    ).whenComplete(() => _running = null);
  }

  Future<SyncReport> _syncAll(bool allowMassDeletion) async {
    _incomplete = true;
    final report = SyncReport();
    // Reading the marker first means that a change made during the sync is
    // noticed by the next call.
    await remote.hasChanges();
    for (var round = 0; round < 6; round++) {
      report._again = false;
      report.problems.clear();
      report.waiting.clear();
      await _round(report, allowMassDeletion);
      if (!report._again) break;
    }
    final listing = await local.list();
    _lastLocal = {
      for (final path in listing.files.keys) path: ?_files[path]?.md5,
    };
    _lastLocalFolders = listing.folders;
    _incomplete =
        report._again ||
        report.problems.isNotEmpty ||
        report.waiting.isNotEmpty;
    return report;
  }

  Future<void> _load() async {
    if (_loaded) return;
    final state = await local.loadState();
    if (state != null && state['account'] == account) {
      for (final MapEntry(:key, :value)
          in (state['files'] as Map<String, dynamic>).entries) {
        _files[key] = _Base.fromJson(value as Map<String, dynamic>);
      }
      _reserved.addAll((state['reserved'] as Map).cast<String, String>());
      _folders.addAll((state['folders'] as List).cast<String>());
    }
    _loaded = true;
  }

  Future<void> _save() => local.saveState({
    'account': account,
    'files': {for (final e in _files.entries) e.key: e.value.toJson()},
    'reserved': _reserved,
    'folders': _folders.toList(),
  });

  Future<void> _setBase(String path, _Base? base) async {
    if (base == null) {
      _files.remove(path);
    } else {
      _files[path] = base;
      _reserved.remove(path);
    }
    await _save();
  }

  Future<void> _round(SyncReport report, bool allowMassDeletion) async {
    await _load();
    if (!await local.root.exists()) {
      // The folder itself is gone. Fetch everything again.
      _files.clear();
      _folders.clear();
    }
    await _fixLocalNames(report);
    final here = await local.list();
    final there = await remote.list();
    final byPath = await _fixRemoteNames(there, report);
    if (report._again) return;
    final byId = {for (final file in byPath.values) file.id: file};

    if (!allowMassDeletion) await _checkMassDeletion(here.files, byPath, byId);

    final done = <String>{};
    await _followRemoteMoves(here.files, byPath, byId, done, report);
    await _followLocalMoves(here.files, byPath, byId, done, report);

    final paths = {...here.files.keys, ...byPath.keys, ..._files.keys}
      ..removeAll(done);
    for (final path in paths.toList()..sort()) {
      try {
        await _reconcile(path, here.files[path], byPath[path], report);
      } on RemoteChangedException {
        _reserved.remove(path);
        report._again = true;
      } on RemoteUnavailableException {
        rethrow;
      } on RemoteAuthException {
        rethrow;
      } on Exception catch (e) {
        report.problems[path] = '$e';
      }
    }
    _reserved.removeWhere((path, _) => !here.files.containsKey(path));
    await _syncFolders(here.folders, there.folders.keys.toSet());
    await _save();
  }

  Future<void> _checkMassDeletion(
    Map<String, String> here,
    Map<String, RemoteFile> byPath,
    Map<String, RemoteFile> byId,
  ) async {
    void check(int missing, {required bool local}) {
      if (missing >= 10 && missing * 2 > _files.length) {
        throw MassDeletionException(missing, local: local);
      }
    }

    // Moved files still exist with the same content.
    final contents = here.values.toSet();
    check(
      _files.entries
          .where(
            (e) => !here.containsKey(e.key) && !contents.contains(e.value.md5),
          )
          .length,
      local: true,
    );
    final added = {
      for (final file in byPath.values)
        if (file.size != null && !_files.containsKey(file.path))
          (p.posix.basename(file.path), file.size),
    };
    var missing = 0;
    for (final MapEntry(key: path, value: base) in _files.entries) {
      if (byId.containsKey(base.id)) continue;
      if (added.isNotEmpty &&
          added.contains((p.posix.basename(path), await local.sizeOf(path)))) {
        continue;
      }
      missing++;
    }
    check(missing, local: false);
  }

  Future<void> _reconcile(
    String path,
    String? here,
    RemoteFile? there,
    SyncReport report,
  ) async {
    final base = _files[path];
    if (base != null && there != null && there.id != base.id) {
      // Another file took this place. Compare the contents anew.
      if (await remote.stat(base.id) == null) {
        await _setBase(path, null);
        report._again = true;
      }
      return;
    }

    if (there == null) {
      if (base == null) {
        if (here != null) await _create(path, report);
        return;
      }
      // Listings can lag behind. Only the file itself tells that it is gone.
      if (await remote.stat(base.id) != null) return;
      if (here == null) return _setBase(path, null);
      if (here != base.md5) {
        // Deleted there, changed here: the change wins.
        await _setBase(path, null);
        return _create(path, report);
      }
      if (isOpen(path)) {
        report.waiting.add(path);
        return;
      }
      if (await local.moveToTrash(path, expected: here)) report.trashed++;
      return _setBase(path, null);
    }

    final hereChanged = here != base?.md5;
    final maybeThereChanged = there.md5 != base?.md5;
    if (!hereChanged && !maybeThereChanged) return;

    final stat = await remote.stat(there.id);
    if (stat == null) return; // Deleted since the listing. Next time.
    if (base != null && stat.version < base.version) return;
    final current = _Base(there.id, stat.md5, stat.version);

    if (here == stat.md5) return _setBase(path, current);
    final thereChanged = stat.md5 != base?.md5;

    if (here == null) {
      if (base != null && !thereChanged) {
        await remote.trash(there.id);
        report.trashed++;
        return _setBase(path, null);
      }
      // New there, or deleted here but changed there.
      return _download(path, current, null, report);
    }
    if (base != null && !thereChanged) {
      if (_patient && _mayWait(path)) return;
      return _update(path, base, report);
    }
    if (base != null && !hereChanged) {
      if (isOpen(path)) {
        report.waiting.add(path);
        return;
      }
      return _download(path, current, here, report);
    }
    return _conflict(path, here, current, report);
  }

  Future<void> _create(String path, SyncReport report) async {
    final data = await local.read(path);
    if (data == null) return;
    var id = _reserved[path];
    if (id == null) {
      id = _reserved[path] = await remote.reserveId(path);
      await _save();
    }
    final stat = await remote.create(id, path, data);
    await _setBase(path, _Base(id, stat.md5, stat.version));
    if (stat.md5 != await md5OfNote(data)) report._again = true;
    report.uploaded++;
    _wasSent(path, data.length);
    await _keepRegularVersion(path);
  }

  Future<void> _update(String path, _Base base, SyncReport report) async {
    final data = await local.read(path);
    if (data == null) return;
    if (data.isEmpty) {
      report.problems[path] =
          'Die Datei ist leer und wurde deshalb nicht hochgeladen.';
      return;
    }
    final result = await remote.update(base.id, data, base.md5);
    if (result.overwritten case final other?) {
      // Save the other device's version before anything else.
      final copy = await _conflictName(path);
      await local.replace(copy, other, null);
      report.conflicts.add(copy);
      report._again = true;
    }
    await _setBase(path, _Base(base.id, result.stat.md5, result.stat.version));
    report.uploaded++;
    _wasSent(path, data.length);
    await _keepRegularVersion(path);
  }

  Future<void> _download(
    String path,
    _Base current,
    String? here,
    SyncReport report,
  ) async {
    final data = await remote.download(current.id);
    if (await md5OfNote(data) != current.md5) {
      // Changed in between or cut off. Never store it.
      report._again = true;
      return;
    }
    if (isOpen(path) || !await local.replace(path, data, here)) {
      report._again = true;
      return;
    }
    await _setBase(path, current);
    report.downloaded++;
  }

  Future<void> _conflict(
    String path,
    String here,
    _Base current,
    SyncReport report,
  ) async {
    final data = await remote.download(current.id);
    report._again = true;
    if (await md5OfNote(data) != current.md5) return;
    final copy = await _conflictName(path);
    if (isOpen(path)) {
      // The open file keeps its name, the other version becomes the copy.
      if (!await local.replace(copy, data, null)) return;
    } else {
      if (!await local.move(path, copy, here)) return;
      if (!await local.replace(path, data, null)) return;
    }
    await _setBase(path, current);
    report.conflicts.add(copy);
    report.downloaded++;
  }

  Future<String> _conflictName(String path) {
    final now = local.now();
    String two(int value) => value.toString().padLeft(2, '0');
    final time =
        '${now.year}-${two(now.month)}-${two(now.day)} '
        '${two(now.hour)}.${two(now.minute)}';
    return local.freeName(
      '${p.posix.withoutExtension(path)} '
      '(Konflikt ${_safeName(deviceName)} $time)${p.posix.extension(path)}',
    );
  }

  /// One version every ten minutes is enough while someone is writing.
  Future<void> _keepRegularVersion(String path) async {
    final versions = await local.versions(path);
    if (versions.isEmpty ||
        local.now().difference(versions.first.time).inMinutes >= 10) {
      await local.keepVersion(path);
    }
  }

  // Moves

  Future<void> _followRemoteMoves(
    Map<String, String> here,
    Map<String, RemoteFile> byPath,
    Map<String, RemoteFile> byId,
    Set<String> done,
    SyncReport report,
  ) async {
    for (final MapEntry(key: path, value: base) in _files.entries.toList()) {
      final file = byId[base.id];
      if (file == null) {
        await _followByContent(path, base, here, byPath, done, report);
        continue;
      }
      if (file.path == path || file.version < base.version) continue;
      final hash = here[path];
      if (hash == null) {
        // Also gone or moved here. The cloud file counts as new.
        await _setBase(path, null);
        report._again = true;
        continue;
      }
      if (isOpen(path) || here.containsKey(file.path)) {
        if (isOpen(path)) report.waiting.add(path);
        done.addAll([path, file.path]);
        if (!isOpen(path)) {
          // Both places are taken: treat them as separate files.
          await _setBase(path, null);
          report._again = true;
        }
        continue;
      }
      done.addAll([path, file.path]);
      if (await local.move(path, file.path, hash)) {
        _files.remove(path);
        await _setBase(file.path, base);
        report.moved++;
      }
      report._again = true;
    }
  }

  /// For services without ids: the same content turned up at a new place.
  Future<void> _followByContent(
    String path,
    _Base base,
    Map<String, String> here,
    Map<String, RemoteFile> byPath,
    Set<String> done,
    SyncReport report,
  ) async {
    if (here[path] != base.md5 || isOpen(path)) return;
    final size = await local.sizeOf(path);
    final candidates =
        byPath.values
            .where(
              (e) =>
                  e.size != null &&
                  e.size == size &&
                  !_files.containsKey(e.path) &&
                  !here.containsKey(e.path) &&
                  !done.contains(e.path),
            )
            .toList()
          ..sort((a, b) {
            int other(RemoteFile e) =>
                p.posix.basename(e.path) == p.posix.basename(path) ? 0 : 1;
            return other(a) - other(b);
          });
    if (candidates.isEmpty) return;
    try {
      if (await remote.stat(base.id) != null) return;
      for (final file in candidates) {
        final stat = await remote.stat(file.id);
        if (stat?.md5 != base.md5) continue;
        done.addAll([path, file.path]);
        if (await local.move(path, file.path, base.md5)) {
          _files.remove(path);
          await _setBase(file.path, _Base(file.id, stat!.md5, stat.version));
          report.moved++;
        }
        report._again = true;
        return;
      }
    } on RemoteChangedException {
      report._again = true;
    }
  }

  Future<void> _followLocalMoves(
    Map<String, String> here,
    Map<String, RemoteFile> byPath,
    Map<String, RemoteFile> byId,
    Set<String> done,
    SyncReport report,
  ) async {
    final candidates = {
      for (final entry in here.entries)
        if (!_files.containsKey(entry.key) &&
            !byPath.containsKey(entry.key) &&
            !_reserved.containsKey(entry.key))
          entry.key: entry.value,
    };
    if (candidates.isEmpty) return;
    for (final MapEntry(key: path, value: base) in _files.entries.toList()) {
      if (here.containsKey(path) || done.contains(path)) continue;
      final file = byId[base.id];
      if (file == null || file.path != path || file.md5 != base.md5) continue;
      final matches = candidates.entries
          .where((e) => e.value == base.md5)
          .map((e) => e.key)
          .toList();
      if (matches.isEmpty) continue;
      final target = matches.firstWhere(
        (e) => p.posix.basename(e) == p.posix.basename(path),
        orElse: () => matches.first,
      );
      candidates.remove(target);
      final String id;
      try {
        final stat = await remote.stat(base.id);
        if (stat == null || stat.md5 != base.md5) continue;
        id = await remote.move(base.id, target);
      } on RemoteChangedException {
        report._again = true;
        continue;
      }
      _files.remove(path);
      await _setBase(target, _Base(id, base.md5, base.version));
      done.addAll([path, target]);
      report.moved++;
      report._again = true;
    }
  }

  // Names

  static final _illegal = RegExp(r'[<>:"\\|?*\x00-\x1f]');
  static final _reservedNames = RegExp(
    r'^(con|prn|aux|nul|com\d|lpt\d)(\..*)?$',
    caseSensitive: false,
  );

  /// A name that Windows and Android both accept.
  static String _safeName(String name) {
    var result = name.replaceAll(_illegal, '_').replaceAll('/', '_');
    result = result.replaceAll(RegExp(r'[. ]+$'), '');
    if (result.isEmpty || _reservedNames.hasMatch(result)) result = '_$result';
    return result;
  }

  static String safePath(String path) =>
      path.split('/').map(_safeName).join('/');

  Future<void> _fixLocalNames(SyncReport report) async {
    final here = await local.list();
    for (final MapEntry(key: path, value: hash) in here.files.entries) {
      final safe = safePath(path);
      if (safe == path || isOpen(path)) continue;
      await local.move(path, await local.freeName(safe), hash);
    }
  }

  /// Two devices can create the same name at the same moment, and Windows does
  /// not tell upper and lower case apart. All devices solve this the same way:
  /// the oldest file keeps the name.
  Future<Map<String, RemoteFile>> _fixRemoteNames(
    RemoteListing listing,
    SyncReport report,
  ) async {
    final files = listing.files.toList()
      ..sort((a, b) {
        final byTime = a.created.compareTo(b.created);
        return byTime != 0 ? byTime : a.id.compareTo(b.id);
      });
    final taken = <String, RemoteFile>{};
    final all = files.map((e) => e.path.toLowerCase()).toSet();
    final result = <String, RemoteFile>{};
    for (final file in files) {
      final safe = safePath(file.path);
      final first = taken[safe.toLowerCase()];
      if (first == null && safe == file.path) {
        taken[safe.toLowerCase()] = file;
        result[file.path] = file;
        continue;
      }
      if (first != null && first.path == file.path && first.md5 == file.md5) {
        final a = await remote.stat(first.id), b = await remote.stat(file.id);
        if (a != null && b != null && a.md5 == b.md5) {
          await remote.trash(file.id);
          report._again = true;
          continue;
        }
      }
      final base = p.posix.withoutExtension(safe);
      final extension = p.posix.extension(safe);
      var target = safe;
      for (var i = 2; all.contains(target.toLowerCase()); i++) {
        target = '$base ($i)$extension';
      }
      all.add(target.toLowerCase());
      try {
        if (await remote.stat(file.id) != null) {
          await remote.move(file.id, target);
        }
      } on RemoteChangedException {
        // Looked at again in the next round.
      }
      report._again = true;
    }
    return result;
  }

  // Folders

  Future<void> _syncFolders(Set<String> here, Set<String> there) async {
    bool usedBy(Iterable<String> paths, String folder) =>
        paths.any((path) => path.startsWith('$folder/'));

    final all = {...here, ...there, ..._folders}.toList()
      ..sort((a, b) => b.length.compareTo(a.length));
    for (final folder in all) {
      final isHere = here.contains(folder), isThere = there.contains(folder);
      final known = _folders.contains(folder);
      if (isHere && isThere) {
        _folders.add(folder);
      } else if (!isHere && !isThere) {
        _folders.remove(folder);
      } else if (usedBy(_files.keys, folder)) {
        continue; // Follows from its files.
      } else if (known) {
        if (isHere) await local.removeEmptyFolder(folder);
        if (isThere) await remote.trashFolder(folder);
        _folders.remove(folder);
      } else {
        if (isHere) await remote.createFolder(folder);
        if (isThere) await local.createFolder(folder);
        _folders.add(folder);
      }
    }
  }
}

bool _mapEquals(Map<String, String> a, Map<String, String>? b) =>
    b != null &&
    a.length == b.length &&
    a.entries.every((e) => b[e.key] == e.value);

bool _setEquals(Set<String> a, Set<String>? b) =>
    b != null && a.length == b.length && a.containsAll(b);
