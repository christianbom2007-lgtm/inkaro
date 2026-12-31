import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'local_store.dart';
import 'remote.dart';

/// Returns an access token. With [refresh] the last one was refused.
typedef AccessToken = Future<String> Function({bool refresh});

class _Response {
  final int status;
  final Uint8List bytes;
  final Map<String, String> headers;
  const _Response(this.status, this.bytes, this.headers);
  Map<String, dynamic> get json =>
      jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
}

/// The notes folder in Google Drive.
///
/// Uses only the scope `drive.file`: the app sees the files it made itself and
/// nothing else in the person's Drive.
class DriveRemote implements RemoteStore {
  static const scope = 'https://www.googleapis.com/auth/drive.file';
  static const _folderType = 'application/vnd.google-apps.folder';
  static const _fields =
      'id,name,mimeType,parents,md5Checksum,version,createdTime,trashed,'
      'headRevisionId,appProperties';

  /// Remembers in Drive which content a copy was made from, so that every
  /// device knows it.
  static const _source = 'quelle';
  final _sources = <String, String>{};

  /// What [putCopy] noted for the file, as of the last [list].
  String? sourceOf(String id) => _sources[id];

  /// Stores something that was made from a note with the content [source].
  /// Replaces [id], or makes a new file at [path].
  Future<void> putCopy(
    String path,
    Uint8List data,
    String source, {
    String? id,
  }) async {
    final properties = {..._marker, _source: source};
    if (id == null) {
      await create(await reserveId(path), path, data, properties: properties);
      return;
    }
    // The content first. If the second request gets lost, it is made again.
    await _checked((await _upload('PATCH', 'files/$id', {}, data)).json, data);
    await _send(
      'PATCH',
      _uri('files/$id', {'fields': 'id'}),
      contentType: 'application/json; charset=utf-8',
      body: utf8.encode(jsonEncode({'appProperties': properties})),
    );
  }

  /// Files above this size are sent as a resumable upload.
  static const _largeFile = 4 * 1024 * 1024;

  final http.Client client;
  final AccessToken token;
  final String rootName;

  /// Only files with this mark belong to this store. Two stores with different
  /// marks do not see each other's files.
  final String mark;
  Map<String, String> get _marker => {mark: '1'};
  final Duration retryDelay;
  final Duration timeout, transferTimeout;
  final Random _random = Random();

  String? _rootId;
  Map<String, String> _folders = {};
  String? _changesToken;

  DriveRemote({
    required this.client,
    required this.token,
    this.rootName = 'Notizen',
    this.mark = 'notiz',
    this.retryDelay = const Duration(seconds: 1),
    this.timeout = const Duration(seconds: 30),
    this.transferTimeout = const Duration(minutes: 5),
  });

  Uri _uri(String path, [Map<String, String>? query, bool upload = false]) =>
      Uri.https(
        'www.googleapis.com',
        '${upload ? '/upload' : ''}/drive/v3/$path',
        query,
      );

  /// Sends a request and repeats it on temporary errors. Every request used
  /// here can be repeated safely.
  Future<_Response> _send(
    String method,
    Uri uri, {
    List<int>? body,
    String? contentType,
    Map<String, String> headers = const {},
    Set<int> accept = const {},
    bool transfer = false,
  }) async {
    var refreshed = false;
    for (var attempt = 0; ; attempt++) {
      try {
        final request = http.Request(method, uri)
          ..headers['Authorization'] = 'Bearer ${await token()}'
          ..headers.addAll(headers);
        if (contentType != null) request.headers['Content-Type'] = contentType;
        if (body != null) request.bodyBytes = body;
        final limit = transfer ? transferTimeout : timeout;
        final response = await http.Response.fromStream(
          await client.send(request).timeout(limit),
        ).timeout(limit);
        final status = response.statusCode;
        final result = _Response(status, response.bodyBytes, response.headers);
        if (status >= 200 && status < 300 || accept.contains(status)) {
          return result;
        }
        if (status == 401) {
          if (refreshed) {
            throw const RemoteAuthException(
              'Bitte melde dich erneut bei Google an.',
            );
          }
          refreshed = true;
          await token(refresh: true);
          continue;
        }
        final text = utf8.decode(response.bodyBytes, allowMalformed: true);
        if (text.contains('storageQuotaExceeded')) {
          throw const HttpException('Dein Google-Speicher ist voll.');
        }
        if (status == 403) {
          if (text.contains('accessNotConfigured') ||
              text.contains('SERVICE_DISABLED')) {
            throw const HttpException(
              'Im Google-Projekt ist die „Google Drive API“ noch nicht '
              'eingeschaltet.',
            );
          }
          if (text.contains('insufficientPermissions') ||
              text.contains('ACCESS_TOKEN_SCOPE_INSUFFICIENT')) {
            throw const RemoteAuthException(
              'Der Zugriff auf Google Drive wurde nicht erlaubt.',
            );
          }
        }
        final temporary =
            status == 408 ||
            status == 429 ||
            status >= 500 ||
            status == 403 && text.contains('ateLimitExceeded');
        if (!temporary) {
          throw HttpException('Google Drive meldet Fehler $status.', uri: uri);
        }
        // Busy: wait and try again.
      } on SocketException {
        // No connection: wait and try again.
      } on http.ClientException {
        // Same.
      } on TimeoutException {
        // Same.
      } on HandshakeException {
        // Same.
      }
      if (attempt >= 4) {
        throw RemoteUnavailableException('Google Drive ist nicht erreichbar.');
      }
      await Future<void>.delayed(
        retryDelay * (1 << attempt) * (0.75 + _random.nextDouble() / 2),
      );
    }
  }

  Future<List<Map<String, dynamic>>> _listAll(
    String path,
    String key,
    Map<String, String> query,
  ) async {
    final result = <Map<String, dynamic>>[];
    String? page;
    do {
      final response = await _send(
        'GET',
        _uri(path, {...query, 'pageToken': ?page}),
      );
      result.addAll((response.json[key] as List).cast());
      page = response.json['nextPageToken'] as String?;
    } while (page != null);
    return result;
  }

  @override
  Future<RemoteListing> list() async {
    final items = await _listAll('files', 'files', {
      'q':
          "trashed = false and appProperties has { key='$mark' and value='1' }",
      'spaces': 'drive',
      'pageSize': '1000',
      'fields': 'nextPageToken,files($_fields)',
    });
    items.sort((a, b) {
      final byTime = (a['createdTime'] as String).compareTo(
        b['createdTime'] as String,
      );
      return byTime != 0
          ? byTime
          : (a['id'] as String).compareTo(b['id'] as String);
    });
    final folders = {
      for (final item in items)
        if (item['mimeType'] == _folderType) item['id'] as String: item,
    };
    bool isRoot(Map<String, dynamic> item) =>
        (item['appProperties'] as Map?)?['rolle'] == 'wurzel';
    // Two devices may both have made a main folder. The oldest is used for new
    // files, but the contents of all of them count.
    _rootId = folders.values.where(isRoot).firstOrNull?['id'] as String?;

    String? pathOf(Map<String, dynamic> item, [int depth = 0]) {
      if (isRoot(item)) return '';
      final parent = folders[(item['parents'] as List?)?.firstOrNull];
      if (parent == null || depth > 50) return null;
      final parentPath = pathOf(parent, depth + 1);
      if (parentPath == null) return null;
      final name = (item['name'] as String).replaceAll('/', '_');
      return parentPath.isEmpty ? name : '$parentPath/$name';
    }

    final folderPaths = <String, String>{};
    for (final folder in folders.values) {
      final path = pathOf(folder);
      if (path != null && path.isNotEmpty) {
        folderPaths.putIfAbsent(path, () => folder['id'] as String);
      }
    }
    _folders = {...folderPaths};
    _sources.clear();
    final files = <RemoteFile>[];
    for (final item in items) {
      final hash = item['md5Checksum'] as String?;
      if (item['mimeType'] == _folderType || hash == null) continue;
      final path = pathOf(item);
      if (path == null) continue;
      files.add(
        RemoteFile(
          id: item['id'] as String,
          path: path,
          md5: hash,
          version: int.parse(item['version'] as String),
          created: DateTime.parse(item['createdTime'] as String),
        ),
      );
      if ((item['appProperties'] as Map?)?[_source] case final String hash) {
        _sources[item['id'] as String] = hash;
      }
    }
    return RemoteListing(files, folderPaths);
  }

  static RemoteStat _statOf(Map<String, dynamic> json) => RemoteStat(
    json['md5Checksum'] as String,
    int.parse(json['version'] as String),
  );

  Future<Map<String, dynamic>?> _get(String id) async {
    final response = await _send(
      'GET',
      _uri('files/$id', {'fields': _fields}),
      accept: {404},
    );
    if (response.status == 404 || response.json['trashed'] == true) return null;
    return response.json;
  }

  @override
  Future<RemoteStat?> stat(String id) async {
    final file = await _get(id);
    return file == null ? null : _statOf(file);
  }

  @override
  Future<Uint8List> download(String id) async => (await _send(
    'GET',
    _uri('files/$id', {'alt': 'media'}),
    transfer: true,
  )).bytes;

  @override
  Future<String> reserveId(String path) async {
    final response = await _send(
      'GET',
      _uri('files/generateIds', {'count': '1', 'space': 'drive'}),
    );
    return (response.json['ids'] as List).first as String;
  }

  Future<String> _ensureFolder(String path) async {
    if (path.isEmpty) {
      return _rootId ??= await _createFolder(rootName, null, {
        ..._marker,
        'rolle': 'wurzel',
      });
    }
    if (_folders[path] case final id?) return id;
    final split = path.lastIndexOf('/');
    final parent = await _ensureFolder(
      split < 0 ? '' : path.substring(0, split),
    );
    return _folders[path] = await _createFolder(
      path.substring(split + 1),
      parent,
      _marker,
    );
  }

  Future<String> _createFolder(
    String name,
    String? parent,
    Map<String, String> properties,
  ) async {
    final id = await reserveId(name);
    await _send(
      'POST',
      _uri('files', {'fields': 'id'}),
      contentType: 'application/json; charset=utf-8',
      body: utf8.encode(
        jsonEncode({
          'id': id,
          'name': name,
          'mimeType': _folderType,
          'appProperties': properties,
          if (parent != null) 'parents': [parent],
        }),
      ),
      accept: {409},
    );
    return id;
  }

  @override
  Future<void> createFolder(String path) => _ensureFolder(path);

  @override
  Future<void> trashFolder(String path) async {
    final id = _folders[path];
    if (id == null) return;
    // Trashing a folder takes its contents along, so it has to be empty.
    final children = await _listAll('files', 'files', {
      'q': "trashed = false and '$id' in parents",
      'fields': 'nextPageToken,files(id)',
    });
    if (children.isNotEmpty) return;
    await trash(id);
    _folders.remove(path);
  }

  Future<_Response> _upload(
    String method,
    String path,
    Map<String, dynamic> metadata,
    Uint8List data, {
    Set<int> accept = const {},
  }) async {
    final type = switch (data.length < 4
        ? ''
        : ascii.decode(data.sublist(0, 4), allowInvalid: true)) {
      '%PDF' => 'application/pdf',
      // The readable copies start with their properties.
      '---\n' => 'text/markdown; charset=UTF-8',
      _ => 'application/octet-stream',
    };
    if (data.length <= _largeFile) {
      const boundary = 'notiz-7f3c1b9ad2e84c55';
      final body = BytesBuilder(copy: false)
        ..add(
          utf8.encode(
            '--$boundary\r\nContent-Type: application/json; charset=UTF-8\r\n'
            '\r\n${jsonEncode(metadata)}\r\n'
            '--$boundary\r\nContent-Type: $type\r\n\r\n',
          ),
        )
        ..add(data)
        ..add(utf8.encode('\r\n--$boundary--'));
      return _send(
        method,
        _uri(path, {'uploadType': 'multipart', 'fields': _fields}, true),
        contentType: 'multipart/related; boundary=$boundary',
        body: body.takeBytes(),
        accept: accept,
        transfer: true,
      );
    }
    final start = await _send(
      method,
      _uri(path, {'uploadType': 'resumable', 'fields': _fields}, true),
      contentType: 'application/json; charset=UTF-8',
      headers: {
        'X-Upload-Content-Type': type,
        'X-Upload-Content-Length': '${data.length}',
      },
      body: utf8.encode(jsonEncode(metadata)),
      accept: accept,
    );
    if (accept.contains(start.status)) return start;
    return _send(
      'PUT',
      Uri.parse(start.headers['location']!),
      contentType: type,
      body: data,
      accept: accept,
      transfer: true,
    );
  }

  @override
  Future<RemoteStat> create(
    String id,
    String path,
    Uint8List data, {
    Map<String, String>? properties,
  }) async {
    final split = path.lastIndexOf('/');
    final parentPath = split < 0 ? '' : path.substring(0, split);
    var parent = await _ensureFolder(parentPath);
    if (await _get(parent) == null) {
      // The folder was deleted on another device in the meantime.
      if (parentPath.isEmpty) {
        _rootId = null;
      } else {
        _folders.removeWhere(
          (key, _) => key == parentPath || key.startsWith('$parentPath/'),
        );
      }
      parent = await _ensureFolder(parentPath);
    }
    final response = await _upload(
      'POST',
      'files',
      {
        'id': id,
        'name': path.substring(split + 1),
        'parents': [parent],
        'appProperties': properties ?? _marker,
      },
      data,
      accept: {409},
    );
    if (response.status == 409) {
      // An earlier attempt did arrive, only its answer was lost.
      final existing = await stat(id);
      if (existing == null) throw const RemoteChangedException();
      return existing;
    }
    if (response.json['trashed'] == true) throw const RemoteChangedException();
    return _checked(response.json, data);
  }

  Future<RemoteStat> _checked(Map<String, dynamic> json, Uint8List data) async {
    final result = _statOf(json);
    if (result.md5 != await md5OfNote(data)) {
      throw const HttpException('Die Datei kam beschädigt in Google Drive an.');
    }
    return result;
  }

  @override
  Future<RemoteWrite> update(
    String id,
    Uint8List data,
    String expectedMd5,
  ) async {
    if ((await stat(id))?.md5 != expectedMd5) {
      throw const RemoteChangedException();
    }
    final response = await _upload('PATCH', 'files/$id', {}, data);
    final result = await _checked(response.json, data);
    // Drive cannot refuse an upload when the file changed a moment before. It
    // keeps the replaced content as a revision, though, so look there.
    final revisions = await _listAll('files/$id/revisions', 'revisions', {
      'fields': 'nextPageToken,revisions(id,md5Checksum)',
      'pageSize': '1000',
    });
    var index = revisions.indexWhere(
      (e) => e['id'] == response.json['headRevisionId'],
    );
    while (index >= 0 && revisions[index]['md5Checksum'] == result.md5) {
      index--;
    }
    if (index < 0 || revisions[index]['md5Checksum'] == expectedMd5) {
      return RemoteWrite(result);
    }
    final lost = await _send(
      'GET',
      _uri('files/$id/revisions/${revisions[index]['id']}', {'alt': 'media'}),
      transfer: true,
    );
    return RemoteWrite(result, lost.bytes);
  }

  @override
  Future<String> move(String id, String newPath) async {
    final file = await _get(id);
    if (file == null) throw const RemoteChangedException();
    final split = newPath.lastIndexOf('/');
    final parent = await _ensureFolder(
      split < 0 ? '' : newPath.substring(0, split),
    );
    final parents = (file['parents'] as List? ?? []).cast<String>();
    await _send(
      'PATCH',
      _uri('files/$id', {
        'fields': 'id',
        if (!parents.contains(parent)) ...{
          'addParents': parent,
          'removeParents': parents.join(','),
        },
      }),
      contentType: 'application/json; charset=utf-8',
      body: utf8.encode(jsonEncode({'name': newPath.substring(split + 1)})),
    );
    return id;
  }

  @override
  Future<void> trash(String id) => _send(
    'PATCH',
    _uri('files/$id', {'fields': 'id'}),
    contentType: 'application/json; charset=utf-8',
    body: utf8.encode(jsonEncode({'trashed': true})),
    accept: {404},
  );

  static const _documentType = 'application/vnd.google-apps.document';

  /// A Google document that the app made, for others to write into. Other
  /// programs may not change the notes, but a document they may. It carries
  /// [docMark] instead of the mark of the notes, so the sync leaves it alone.
  Future<({String id, String version})?> findDocument(String docMark) async {
    final items = await _listAll('files', 'files', {
      'q':
          "trashed = false and mimeType = '$_documentType' and "
          "appProperties has { key='$docMark' and value='1' }",
      'spaces': 'drive',
      // Two devices may both have made one. Everybody takes the oldest.
      'orderBy': 'createdTime',
      'fields': 'nextPageToken,files(id,version)',
    });
    return switch (items.firstOrNull) {
      final item? => (
        id: item['id'] as String,
        version: item['version'] as String,
      ),
      null => null,
    };
  }

  Future<void> createDocument(String docMark, String name) async {
    await _send(
      'POST',
      _uri('files', {'fields': 'id'}),
      contentType: 'application/json; charset=utf-8',
      body: utf8.encode(
        jsonEncode({
          'name': name,
          'mimeType': _documentType,
          'appProperties': {docMark: '1'},
          'parents': [?_rootId],
        }),
      ),
    );
  }

  Future<String> readDocument(String id) async => utf8.decode(
    (await _send(
      'GET',
      _uri('files/$id/export', {'mimeType': 'text/plain'}),
    )).bytes,
    allowMalformed: true,
  );

  /// Anything else about a file of this app, asked and answered in JSON.
  /// Repeated on temporary errors, so it must be safe to do twice.
  Future<Map<String, dynamic>> ask(
    String method,
    String path, {
    Map<String, String>? query,
    Object? body,
    Set<int> accept = const {},
  }) async {
    final response = await _send(
      method,
      _uri(path, query),
      contentType: body == null ? null : 'application/json; charset=utf-8',
      body: body == null ? null : utf8.encode(jsonEncode(body)),
      accept: accept,
    );
    return response.bytes.isEmpty ? const {} : response.json;
  }

  @override
  Future<bool> hasChanges() async {
    if (_changesToken == null) {
      final response = await _send('GET', _uri('changes/startPageToken'));
      _changesToken = response.json['startPageToken'] as String;
      return true;
    }
    var changed = false;
    String? page = _changesToken;
    while (page != null) {
      final response = await _send(
        'GET',
        _uri('changes', {
          'pageToken': page,
          'pageSize': '1000',
          'fields': 'nextPageToken,newStartPageToken,changes(fileId)',
        }),
      );
      changed |= (response.json['changes'] as List).isNotEmpty;
      page = response.json['nextPageToken'] as String?;
      if (response.json['newStartPageToken'] case final String next) {
        _changesToken = next;
      }
    }
    return changed;
  }
}
