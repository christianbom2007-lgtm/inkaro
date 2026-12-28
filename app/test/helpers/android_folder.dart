import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const pickedFolder = 'content://tree/Vault';

/// Answers like the Android side of lw_file_system would for a folder that was
/// picked, with the files of [root].
void pretendAndroid(Directory root) {
  const channel = MethodChannel('linwood.dev/lw_file_system/saf');
  final reads = <int, List<Uint8List>>{};
  final writes = <int, (String, BytesBuilder)>{};
  var id = 0;
  String at(String path) => path.isEmpty ? root.path : '${root.path}/$path';
  Map<String, Object?>? entity(String path, {bool children = true}) {
    final kind = FileSystemEntity.typeSync(at(path));
    if (kind == FileSystemEntityType.notFound) return null;
    final folder = kind == FileSystemEntityType.directory;
    return {
      'path': path,
      'isDirectory': folder,
      if (!folder) 'size': File(at(path)).lengthSync(),
      if (folder && children)
        'assets': [
          for (final child in Directory(at(path)).listSync())
            entity(child.path.substring(root.path.length + 1), children: false),
        ],
    };
  }

  Object? answer(MethodCall call) {
    final data = call.arguments as Map;
    if (data['rootUri'] case final uri?) expect(uri, pickedFolder);
    final path = data['path'] as String? ?? '';
    switch (call.method) {
      case 'safExists':
        return entity(path, children: false) != null;
      case 'safReadAsset':
        return entity(path);
      case 'safOpenRead':
        reads[++id] = [File(at(path)).readAsBytesSync()];
        return id;
      case 'safReadChunk':
        final left = reads[data['id']]!;
        return left.isEmpty ? null : left.removeAt(0);
      case 'safCloseRead':
        reads.remove(data['id']);
      case 'safWriteFile':
        File(at(path))
          ..parent.createSync(recursive: true)
          ..writeAsBytesSync(data['data'] as Uint8List);
      case 'safOpenWrite':
        writes[++id] = (path, BytesBuilder());
        return id;
      case 'safWriteChunk':
        writes[data['id']]!.$2.add(data['data'] as Uint8List);
      case 'safCloseWrite':
        final (target, bytes) = writes.remove(data['id'])!;
        if (data['commit'] == true) {
          File(at(target))
            ..parent.createSync(recursive: true)
            ..writeAsBytesSync(bytes.takeBytes());
        }
      case 'safMoveAsset':
        if (entity(path) == null) return false;
        final target = File(at(data['newPath'] as String));
        target.parent.createSync(recursive: true);
        File(at(path)).renameSync(target.path);
        return true;
      default:
        fail('Unbekannt: ${call.method}');
    }
    return null;
  }

  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(channel, (call) async => answer(call));
  addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
}
