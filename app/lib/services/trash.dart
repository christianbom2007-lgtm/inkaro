import 'dart:io';

import 'package:butterfly/api/file_system.dart';
import 'package:butterfly/services/logger.dart';
import 'package:flutter/foundation.dart';
import 'package:notiz_sync/notiz_sync.dart';

export 'package:notiz_sync/notiz_sync.dart' show TrashEntry, VersionEntry;

/// The notes on this device with their trash and their older versions.
Future<LocalStore> openNoteStore() async => LocalStore(
  Directory(await getButterflyDocumentsDirectory()),
  Directory('${await getButterflyDirectory()}/Sicherung'),
);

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

Future<void> moveOlderVersions(
  String from,
  String to, {
  bool folder = false,
}) async {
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
}
