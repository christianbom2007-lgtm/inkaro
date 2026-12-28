import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:lw_file_system/lw_file_system.dart';
import 'package:path/path.dart' as p;

const _temp = '.inkaro-tmp';

/// How to call a vault. Android names a folder "content://…/tree/primary%3AA%2FB".
String vaultName(String path) =>
    AndroidSafDirectoryFileSystem.isSafStorage(path)
    ? Uri.decodeComponent(path.split('/').last).split(':').last
    : path;

/// The files of an Obsidian vault. A computer reaches them directly, Android
/// only through the folder that was picked. All paths start in the vault and
/// have "/" between the folders.
abstract class VaultFiles {
  factory VaultFiles.at(String path) =>
      AndroidSafDirectoryFileSystem.isSafStorage(path)
      ? PickedVault(path)
      : DiskVault(Directory(path));

  VaultFiles();

  /// Names the vault and never changes.
  String get path;

  /// An empty [path] asks for the vault itself.
  Future<bool> exists(String path);

  /// Null if there is no such file.
  Future<String?> read(String path);

  /// Writes the whole file or nothing.
  Future<void> write(String path, List<int> bytes);

  /// Puts a copy of [source] into the vault.
  Future<void> take(File source, String path);

  /// [to] must be free.
  Future<void> move(String from, String to);

  /// The file as one on this device, to read it bit by bit. It may be a copy
  /// at [copy].
  Future<File?> onDevice(String path, File copy);

  /// All notes outside of hidden folders.
  Future<List<String>> notes();
}

class DiskVault extends VaultFiles {
  final Directory folder;
  DiskVault(this.folder);

  @override
  String get path => folder.path;

  File _file(String path) => File(p.joinAll([folder.path, ...path.split('/')]));

  @override
  Future<bool> exists(String path) =>
      path.isEmpty ? folder.exists() : _file(path).exists();

  @override
  Future<String?> read(String path) async {
    final file = _file(path);
    return await file.exists() ? file.readAsString() : null;
  }

  @override
  Future<void> write(String path, List<int> bytes) async {
    final file = _file(path);
    await file.parent.create(recursive: true);
    final temp = File('${file.path}$_temp');
    await temp.writeAsBytes(bytes, flush: true);
    await temp.rename(file.path);
  }

  @override
  Future<void> take(File source, String path) async {
    final file = _file(path);
    await file.parent.create(recursive: true);
    final temp = await source.copy('${file.path}$_temp');
    await temp.rename(file.path);
  }

  @override
  Future<void> move(String from, String to) async {
    final target = _file(to);
    await target.parent.create(recursive: true);
    await _file(from).rename(target.path);
  }

  @override
  Future<File?> onDevice(String path, File copy) async {
    final file = _file(path);
    return await file.exists() ? file : null;
  }

  @override
  Future<List<String>> notes() async {
    final result = <String>[];
    Future<void> visit(Directory folder) async {
      await for (final entity in folder.list(followLinks: false)) {
        final name = p.basename(entity.path);
        if (name.startsWith('.')) continue;
        if (entity is Directory) {
          await visit(entity);
        } else if (entity is File && name.toLowerCase().endsWith('.md')) {
          result.add(
            p.split(p.relative(entity.path, from: this.folder.path)).join('/'),
          );
        }
      }
    }

    await visit(folder);
    return result;
  }
}

/// A folder that was picked on Android.
class PickedVault extends VaultFiles {
  @override
  final String path;
  final AndroidSafDirectoryFileSystem _system;

  PickedVault(this.path)
    : _system = AndroidSafDirectoryFileSystem(
        config: FileSystemConfig(
          storeName: 'obsidian',
          getDirectory: (_) async => path,
          database: 'obsidian',
          databaseVersion: 1,
          keySuffix: '',
        ),
      );

  static Future<String?> pick() =>
      AndroidSafDirectoryFileSystem.pickDirectory();

  @override
  Future<bool> exists(String path) => _system.hasAsset(path);

  Future<Uint8List?> _bytes(String path) async =>
      switch (await _system.readAsset(path)) {
        RawFileSystemFile(:final data) => data,
        _ => null,
      };

  @override
  Future<String?> read(String path) async {
    // Stopped between the two steps of [write]? Then only the copy is left.
    final bytes = await _bytes(path) ?? await _bytes('$path$_temp');
    return bytes == null ? null : utf8.decode(bytes);
  }

  @override
  Future<void> write(String path, List<int> bytes) async {
    // The folder has no safe way to overwrite a file that is written by hand.
    await _system.updateFile('$path$_temp', Uint8List.fromList(bytes));
    await _move('$path$_temp', path);
  }

  @override
  Future<void> take(File source, String path) =>
      _system.saveFileStream(path, source.openRead());

  Future<void> _move(String from, String to) async {
    if (await _system.moveAsset(from, to) == null) {
      throw FileSystemException('Nicht verschoben', to);
    }
  }

  @override
  Future<void> move(String from, String to) => _move(from, to);

  @override
  Future<File?> onDevice(String path, File copy) async {
    final bytes = await _bytes(path);
    if (bytes == null) return null;
    await copy.parent.create(recursive: true);
    return copy.writeAsBytes(bytes);
  }

  @override
  Future<List<String>> notes() async {
    final result = <String>[];
    Future<void> visit(String folder) async {
      final entity = await _system.readAsset(folder, readData: false);
      if (entity is! RawFileSystemDirectory) return;
      for (final child in entity.assets) {
        final path = child.pathWithoutLeadingSlash;
        final name = path.split('/').last;
        if (name.startsWith('.')) continue;
        if (child is RawFileSystemDirectory) {
          await visit(path);
        } else if (name.toLowerCase().endsWith('.md')) {
          result.add(path);
        }
      }
    }

    await visit('');
    return result;
  }
}
