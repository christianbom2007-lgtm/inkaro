import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:notiz_sync/notiz_sync.dart';

class FakeFile {
  final String id, created;
  String name, mimeType;
  String? parent;
  Map<String, dynamic> properties;
  bool trashed = false;

  /// Everybody with the link can read it.
  bool open = false;
  int version;
  DateTime modified = DateTime.now();
  final revisions = <(String, Uint8List)>[];
  FakeFile(
    this.id,
    this.created,
    this.name,
    this.mimeType,
    this.parent,
    this.properties,
    this.version,
  );
}

/// A service in memory with everything that can go wrong on the way to it.
abstract class FakeCloud {
  final Random random;
  double failBefore = 0, failAfter = 0, busy = 0, truncate = 0, stale = 0;
  bool offline = false;
  int requests = 0;

  /// Runs between two requests, to let another device act in between.
  Future<void> Function(http.Request request)? before;

  FakeCloud([int seed = 1]) : random = Random(seed);

  http.Client client();
  RemoteStore remote(Directory folder);
}

/// Behaves like the parts of the Drive v3 API that the app uses, including lost
/// answers, busy servers and listings that lag behind.
class FakeDrive extends FakeCloud {
  final files = <String, FakeFile>{};
  final changes = <String>[];
  int _version = 0, _ids = 0;
  List<Map<String, dynamic>>? _oldListing;

  final _sessions = <String, http.Request>{};

  /// Whether the app sends only the changes, and from which size on.
  final bool steps;
  final int stepsFrom;
  final double stepsShare;

  /// Bytes of content that went up.
  int sent = 0;

  FakeDrive([
    super.seed,
    this.steps = false,
    this.stepsFrom = 0,
    this.stepsShare = 1000,
  ]);

  Iterable<FakeFile> get notes => files.values.where(
    (e) => e.properties['notiz'] == '1' && e.revisions.isNotEmpty,
  );

  /// Schools and companies can forbid links for everybody.
  bool canShare = true;

  @override
  RemoteStore remote(Directory folder) => DriveRemote(
    client: client(),
    token: ({refresh = false}) async => 'gut',
    retryDelay: Duration.zero,
    workFolder: steps ? Directory('${folder.path}/Schritte') : null,
    stepsFrom: stepsFrom,
    stepsShare: stepsShare,
  );

  @override
  http.Client client() => MockClient((request) async {
    requests++;
    await before?.call(request);
    if (offline || random.nextDouble() < failBefore) {
      throw http.ClientException('keine Verbindung');
    }
    if (random.nextDouble() < busy) return http.Response('{}', 503);
    if (request.headers['Authorization'] != 'Bearer gut') {
      return http.Response('{}', 401);
    }
    final response = _handle(request);
    if (random.nextDouble() < failAfter) {
      throw http.ClientException('Antwort verloren');
    }
    return response;
  });

  bool isTrashed(FakeFile file) =>
      file.trashed ||
      (files[file.parent] != null && isTrashed(files[file.parent]!));

  Map<String, dynamic> _json(FakeFile f) => {
    'id': f.id,
    'name': f.name,
    'mimeType': f.mimeType,
    'parents': [?f.parent],
    'version': '${f.version}',
    'createdTime': f.created,
    'modifiedTime': f.modified.toUtc().toIso8601String(),
    'trashed': isTrashed(f),
    'appProperties': f.properties,
    'webViewLink': 'https://drive.google.com/file/d/${f.id}/view',
    'permissions': [
      {'type': 'user'},
      if (f.open) {'type': 'anyone'},
    ],
    if (f.revisions.isNotEmpty) ...{
      'md5Checksum': md5Of(f.revisions.last.$2),
      'headRevisionId': f.revisions.last.$1,
    },
  };

  http.Response _ok(Object json) => http.Response.bytes(
    utf8.encode(jsonEncode(json)),
    200,
    headers: {'content-type': 'application/json; charset=utf-8'},
  );

  void _touch(FakeFile file) {
    for (final MapEntry(:key, :value) in file.properties.entries) {
      if (utf8.encode('$key$value').length > 124) throw StateError('zu lang');
    }
    file.version = ++_version;
    file.modified = DateTime.now();
    changes.add(file.id);
  }

  http.Response _handle(http.Request request) {
    final segments = request.url.pathSegments;
    final query = request.url.queryParameters;
    if (request.url.path == '/session') {
      final start = _sessions[query['id']]!;
      final metadata = jsonDecode(start.body) as Map<String, dynamic>;
      return start.method == 'POST'
          ? _create(metadata, request.bodyBytes)
          : _write(start.url.pathSegments.last, metadata, request.bodyBytes);
    }
    final upload = segments.first == 'upload';
    final path = segments.skip(upload ? 3 : 2).toList();
    if (upload) {
      if (query['uploadType'] == 'resumable') {
        final id = '${_ids++}';
        _sessions[id] = request;
        return http.Response(
          '',
          200,
          headers: {'location': 'https://www.googleapis.com/session?id=$id'},
        );
      }
      final (metadata, data) = _multipart(request);
      return request.method == 'POST'
          ? _create(metadata, data)
          : _write(path.last, metadata, data);
    }
    if (path[0] == 'changes') {
      if (path.length > 1) return _ok({'startPageToken': '${changes.length}'});
      final from = int.parse(query['pageToken']!);
      return _ok({
        'newStartPageToken': '${changes.length}',
        'changes': [
          for (final id in changes.skip(from)) {'fileId': id},
        ],
      });
    }
    if (path.length == 1) {
      if (request.method == 'POST') {
        return _create(jsonDecode(request.body) as Map<String, dynamic>, null);
      }
      final type = RegExp(r"mimeType = '(.+?)'").firstMatch(query['q']!);
      final parent = RegExp(r"'(.+)' in parents").firstMatch(query['q']!);
      final marks = [
        for (final mark in RegExp(r"key='(\w+)'").allMatches(query['q']!))
          mark.group(1)!,
      ];
      final result = [
        for (final file in files.values)
          if (!isTrashed(file) &&
              (marks.isEmpty || marks.any((e) => file.properties[e] == '1')) &&
              (type == null || file.mimeType == type.group(1)) &&
              (parent == null || file.parent == parent.group(1)))
            _json(file),
      ];
      // A device that does not know the second mark must not see its files.
      if (parent != null || marks.firstOrNull != 'notiz') {
        return _ok({'files': result});
      }
      final old = _oldListing;
      if (old != null && random.nextDouble() < stale) {
        return _ok({
          'files': [
            for (final file in old)
              if (marks.any((e) => (file['appProperties'] as Map)[e] == '1'))
                file,
          ],
        });
      }
      _oldListing = result;
      return _ok({'files': result});
    }
    if (path[1] == 'generateIds') {
      return _ok({
        'ids': ['id${(_ids++).toString().padLeft(6, '0')}'],
      });
    }
    final file = files[path[1]];
    if (file == null) return http.Response('{}', 404);
    if (request.method == 'DELETE') {
      files.remove(file.id);
      return http.Response('', 204);
    }
    if (path.length == 3 && path[2] == 'permissions') {
      if (!canShare) return http.Response('{}', 403);
      final json = jsonDecode(request.body) as Map<String, dynamic>;
      if (json['type'] != 'anyone' || json['role'] != 'reader') {
        return http.Response('{}', 400);
      }
      file.open = true;
      return _ok({'id': 'anyoneWithLink'});
    }
    if (path.length > 2) {
      if (path.length == 3) {
        return _ok({
          'revisions': [
            for (final (id, data) in file.revisions)
              {'id': id, 'md5Checksum': md5Of(data)},
          ],
        });
      }
      return http.Response.bytes(
        file.revisions.firstWhere((e) => e.$1 == path[3]).$2,
        200,
      );
    }
    if (request.method == 'PATCH') {
      final json = jsonDecode(request.body) as Map<String, dynamic>;
      if (json['trashed'] == true) file.trashed = true;
      if (json['name'] case final String name) file.name = name;
      if (json['appProperties'] case final Map<String, dynamic> properties) {
        file.properties = {...file.properties, ...properties};
      }
      if (query['addParents'] case final parent?) file.parent = parent;
      _touch(file);
      return _ok(_json(file));
    }
    if (query['alt'] == 'media') {
      final data = file.revisions.last.$2;
      return http.Response.bytes(
        random.nextDouble() < truncate && data.isNotEmpty
            ? data.sublist(0, data.length ~/ 2)
            : data,
        200,
      );
    }
    return _ok(_json(file));
  }

  http.Response _create(Map<String, dynamic> metadata, Uint8List? data) {
    final id = metadata['id'] as String;
    if (files.containsKey(id)) return http.Response('{}', 409);
    final file = files[id] = FakeFile(
      id,
      DateTime.utc(
        2026,
      ).add(Duration(milliseconds: _version)).toIso8601String(),
      metadata['name'] as String,
      metadata['mimeType'] as String? ?? 'application/octet-stream',
      (metadata['parents'] as List?)?.first as String?,
      metadata['appProperties'] as Map<String, dynamic>,
      0,
    );
    if (data != null &&
        data.length > 4 &&
        ascii.decode(data.sublist(0, 4), allowInvalid: true) == '%PDF') {
      file.mimeType = 'application/pdf';
    }
    if (data != null) {
      sent += data.length;
      file.revisions.add(('r${_ids++}', data));
    }
    _touch(file);
    return _ok(_json(file));
  }

  http.Response _write(
    String id,
    Map<String, dynamic> metadata,
    Uint8List data,
  ) {
    final file = files[id];
    if (file == null) return http.Response('{}', 404);
    if (metadata['appProperties'] case final Map<String, dynamic> properties) {
      file.properties = {...file.properties, ...properties};
    }
    sent += data.length;
    file.revisions.add(('r${_ids++}', data));
    _touch(file);
    return _ok(_json(file));
  }

  (Map<String, dynamic>, Uint8List) _multipart(http.Request request) {
    final body = latin1.decode(request.bodyBytes);
    final boundary = request.headers['Content-Type']!.split('boundary=').last;
    final parts = body.split('--$boundary');
    final json = parts[1].split('\r\n\r\n')[1].trim();
    final start = parts[2].indexOf('\r\n\r\n') + 4;
    return (
      jsonDecode(utf8.decode(latin1.encode(json))) as Map<String, dynamic>,
      latin1.encode(parts[2].substring(start, parts[2].length - 2)),
    );
  }
}
