import 'dart:async';
import 'dart:io';

import 'package:butterfly/api/file_system.dart';
import 'package:butterfly/services/logger.dart';
import 'package:butterfly/services/open_tabs.dart';
import 'package:flutter/foundation.dart';
import 'package:lw_file_system/lw_file_system.dart'
    show AssetLocation, FileSystemFile;
import 'package:notiz_sync/notiz_sync.dart';

export 'package:notiz_sync/notiz_sync.dart' show TrashEntry, VersionEntry;

/// The notes on this device with their trash and their older versions.
Future<LocalStore> openNoteStore() async => LocalStore(
  Directory(await getButterflyDocumentsDirectory()),
  Directory('${await getButterflyDirectory()}/Sicherung'),
);

/// A folder for what only this device needs to know about the notes. Null
/// where nothing is kept on a disk.
Future<Directory?> openDeviceFolder(String name) async => kIsWeb || !trashOnDisk
    ? null
    : Directory('${await getButterflyDirectory()}/Sicherung/$name');

/// Tests keep their files in memory, where no trash can reach them.
@visibleForTesting
bool trashOnDisk = true;

String _relative(String path) => path.replaceFirst(RegExp('^/+'), '');

/// Keeps what a note held before it is saved again. A failure here must never
/// stop the saving itself.
Future<void> keepOlderVersion(String path) async {
  if (kIsWeb || !trashOnDisk) return;
  try {
    final store = await openNoteStore();
    await store.keepVersionEvery(_relative(path), const Duration(minutes: 10));
  } catch (error, stackTrace) {
    talker.error('Ältere Fassung nicht gesichert', error, stackTrace);
  }
}

final _moved = StreamController<({String from, String to})>.broadcast();

/// Tells about every note and folder that got another name or place, so that
/// whatever points to it can follow.
Stream<({String from, String to})> get movedNotes => _moved.stream;

Future<void> moveOlderVersions(
  String from,
  String to, {
  bool folder = false,
}) async {
  _moved.add((from: _relative(from), to: _relative(to)));
  if (kIsWeb || !trashOnDisk) return;
  try {
    final store = await openNoteStore();
    from = _relative(from);
    to = _relative(to);
    await (folder
        ? store.moveFolderVersions(from, to)
        : store.moveVersions(from, to));
  } catch (error, stackTrace) {
    talker.error('Ältere Fassungen nicht verschoben', error, stackTrace);
  }
}

/// Moves a note or a folder to the trash. Throws instead of deleting when the
/// trash cannot take it.
Future<void> trashAsset(DocumentFileSystem system, String path) async {
  if (system.storage != null || !trashOnDisk) {
    // Connected servers have their own trash.
    return system.deleteAsset(path);
  }
  final store = await openNoteStore();
  final relative = _relative(path);
  if (relative.isEmpty) throw ArgumentError.value(path, 'path');
  if (!await store.moveToTrash(relative) && await store.exists(relative)) {
    throw FileSystemException('Papierkorb nicht erreichbar', path);
  }
  await OpenTabs.removed(AssetLocation.local(path));
}

/// Adds the time of the last change to files of this device. The file system
/// only knows it for connected servers.
Future<List<FileSystemFile<T>>> withDiskDates<T>(
  List<FileSystemFile<T>> files, [
  String? root,
]) async {
  if (kIsWeb || !trashOnDisk) return files;
  try {
    final folder = root ?? await getButterflyDocumentsDirectory();
    return await Future.wait([
      for (final file in files)
        if (file.lastModified != null || file.isRemote)
          Future.value(file)
        else
          FileStat.stat('$folder/${_relative(file.path)}').then(
            (stat) => stat.type == FileSystemEntityType.notFound
                ? file
                : FileSystemFile(
                    file.location,
                    data: file.data,
                    cached: file.cached,
                    lastModified: stat.modified,
                    creationTime: file.creationTime,
                    size: file.size ?? stat.size,
                  ),
          ),
    ]);
  } catch (error, stackTrace) {
    talker.warning('Änderungsdatum nicht lesbar', error, stackTrace);
    return files;
  }
}
