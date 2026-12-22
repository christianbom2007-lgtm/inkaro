import 'dart:io';

import 'package:butterfly/api/file_system.dart';
import 'package:flutter/foundation.dart';
import 'package:notiz_sync/notiz_sync.dart';

export 'package:notiz_sync/notiz_sync.dart' show TrashEntry;

/// The notes on this device with their trash and their older versions.
Future<LocalStore> openNoteStore() async => LocalStore(
  Directory(await getButterflyDocumentsDirectory()),
  Directory('${await getButterflyDirectory()}/Sicherung'),
);

/// Tests keep their files in memory, where no trash can reach them.
@visibleForTesting
bool trashOnDisk = true;

/// Moves a note or a folder to the trash. Throws instead of deleting when the
/// trash cannot take it.
Future<void> trashAsset(DocumentFileSystem system, String path) async {
  if (system.storage != null || !trashOnDisk) {
    // Connected servers have their own trash.
    return system.deleteAsset(path);
  }
  final store = await openNoteStore();
  final relative = path.replaceFirst(RegExp('^/+'), '');
  if (relative.isEmpty) throw ArgumentError.value(path, 'path');
  if (!await store.moveToTrash(relative) && await store.exists(relative)) {
    throw FileSystemException('Papierkorb nicht erreichbar', path);
  }
}
