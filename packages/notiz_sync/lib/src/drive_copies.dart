import 'dart:typed_data';

import 'drive_remote.dart';
import 'remote.dart';

/// Keeps a readable copy of every note in a second folder in Drive, for people
/// and programs that do not know the notes themselves.
///
/// The copies are only ever written, never read back. Every copy carries the
/// hash of the note it was made from. That way the first device that finds a
/// changed note makes the copy, and the others see that there is nothing to do.
class DriveCopies {
  final DriveRemote remote;

  /// "Physik/Heft.bfly" becomes "Physik/Heft.pdf" and so on.
  final List<String> extensions;
  const DriveCopies(this.remote, {this.extensions = const ['pdf']});

  static String nameOf(String note, String extension) {
    final dot = note.lastIndexOf('.');
    final base = dot > note.lastIndexOf('/') ? note.substring(0, dot) : note;
    return '$base.$extension';
  }

  /// [notes] are all notes with their hashes. [make] returns the copy, or null
  /// to leave it for later, or nothing at all if there must not be one, such as
  /// for an encrypted note. Returns the number of new copies.
  Future<int> update(
    Map<String, String> notes,
    Future<Uint8List?> Function(String path, String extension) make, {
    void Function(String path, Object error)? onError,
  }) async {
    final wanted = {
      for (final MapEntry(key: path, value: hash) in notes.entries)
        for (final extension in extensions)
          nameOf(path, extension): (
            path: path,
            hash: hash,
            extension: extension,
          ),
    };
    final there = <String, RemoteFile>{};
    final extra = <RemoteFile>[];
    for (final file in (await remote.list()).files) {
      // Two devices may have made the same one at the same time.
      if (wanted.containsKey(file.path) && !there.containsKey(file.path)) {
        there[file.path] = file;
      } else {
        extra.add(file);
      }
    }
    var count = 0;
    for (final MapEntry(key: name, value: note) in wanted.entries) {
      final file = there[name];
      if (file != null && remote.sourceOf(file.id) == note.hash) continue;
      try {
        if (file == null) {
          // Moved or renamed: the content is still the same.
          final old = extra
              .where((e) => remote.sourceOf(e.id) == note.hash)
              .where((e) => e.path.endsWith('.${note.extension}'))
              .firstOrNull;
          if (old != null) {
            await remote.move(old.id, name);
            extra.remove(old);
            count++;
            continue;
          }
        }
        final data = await make(note.path, note.extension);
        if (data == null) continue;
        if (data.isEmpty) {
          if (file != null) await remote.trash(file.id);
          continue;
        }
        await remote.putCopy(name, data, note.hash, id: file?.id);
        count++;
      } on RemoteUnavailableException {
        rethrow;
      } on RemoteAuthException {
        rethrow;
      } catch (error) {
        onError?.call(note.path, error);
      }
    }
    // A device without any notes is more likely new than tidied up.
    if (notes.isEmpty) return count;
    for (final file in extra) {
      await remote.trash(file.id);
    }
    return count;
  }
}
