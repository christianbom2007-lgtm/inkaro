import 'dart:typed_data';

/// A file in the cloud. [version] only ever grows for one [id].
class RemoteFile {
  final String id;
  final String path;
  final String md5;
  final int version;
  final DateTime created;

  /// Set by services that know a file only by its path. A moved file is then
  /// recognised by its size and content instead of its id.
  final int? size;

  const RemoteFile({
    required this.id,
    required this.path,
    required this.md5,
    required this.version,
    required this.created,
    this.size,
  });
}

class RemoteListing {
  final List<RemoteFile> files;

  /// Folder path to folder id. The root folder is not included.
  final Map<String, String> folders;

  const RemoteListing(this.files, this.folders);
}

/// The state of one file, read directly rather than from a listing.
class RemoteStat {
  final String md5;
  final int version;
  const RemoteStat(this.md5, this.version);
}

class RemoteWrite {
  final RemoteStat stat;

  /// Content of another device that this upload replaced unseen. It must be
  /// kept as a separate file.
  final Uint8List? overwritten;
  const RemoteWrite(this.stat, [this.overwritten]);
}

/// The file no longer has the content the caller expected.
class RemoteChangedException implements Exception {
  const RemoteChangedException();
  @override
  String toString() =>
      'Die Datei wurde inzwischen auf einem anderen Gerät geändert.';
}

/// No connection, or the service is busy. Trying again later is safe.
class RemoteUnavailableException implements Exception {
  final String message;
  const RemoteUnavailableException(this.message);
  @override
  String toString() => message;
}

/// The person has to sign in again.
class RemoteAuthException implements Exception {
  final String message;
  const RemoteAuthException(this.message);
  @override
  String toString() => message;
}

abstract class RemoteStore {
  Future<RemoteListing> list();

  /// Returns null if the file is deleted or in the cloud's trash.
  Future<RemoteStat?> stat(String id);
  Future<Uint8List> download(String id);

  /// Reserves an id, so that a repeated [create] cannot make a duplicate.
  Future<String> reserveId(String path);
  Future<RemoteStat> create(String id, String path, Uint8List data);

  /// Throws [RemoteChangedException] if the content is not [expectedMd5].
  Future<RemoteWrite> update(String id, Uint8List data, String expectedMd5);

  /// Returns the id that the file has now.
  Future<String> move(String id, String newPath);

  /// Moves the file to the cloud's trash. Nothing is deleted for good.
  Future<void> trash(String id);
  Future<void> createFolder(String path);
  Future<void> trashFolder(String path);

  /// True if anything may have changed since the last call.
  Future<bool> hasChanges();
}
