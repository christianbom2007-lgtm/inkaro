import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

import 'local_store.dart';
import 'remote.dart';
import 'steps.dart';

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

/// A file as Drive describes it, with the file that holds its newest changes.
class _Entry {
  final Map<String, dynamic> file;
  final Map<String, dynamic>? steps;
  const _Entry(this.file, this.steps);

  String get id => file['id'] as String;
  String get root => file['md5Checksum'] as String;
  Map<String, dynamic> get properties =>
      (file['appProperties'] as Map?)?.cast() ?? const {};
  Map<String, dynamic> get _stepProperties =>
      (steps?['appProperties'] as Map?)?.cast() ?? const {};

  /// The changes only count for the content they were made for.
  bool get isUnfinished => _stepProperties[DriveRemote._from] == root;
  String? get stepsTo => _stepProperties[DriveRemote._to] as String?;
  String get md5 => isUnfinished ? stepsTo! : root;

  /// That of the note alone. With its changes it would shrink when they are
  /// deleted.
  int get version => int.parse(file['version'] as String);

  DateTime? get unfinishedSince =>
      isUnfinished ? DateTime.parse(steps!['modifiedTime'] as String) : null;

  RemoteStat get stat =>
      RemoteStat(md5, version, root: isUnfinished ? root : null);
}

/// The notes folder in Google Drive.
///
/// Uses only the scope `drive.file`: the app sees the files it made itself and
/// nothing else in the person's Drive.
///
/// Drive takes a file only as a whole. With [workFolder] the changes to a large
/// note go into a small file of their own instead, in a second folder. It has
/// another mark, so that older versions of the app do not take it for a note:
/// they see the note as it was before the changes. If they write to it, the
/// changes no longer fit, and [contains] tells the devices that made them.
class DriveRemote implements StepwiseStore {
  static const scope = 'https://www.googleapis.com/auth/drive.file';
  static const _folderType = 'application/vnd.google-apps.folder';
  static const _fields =
      'id,name,mimeType,parents,md5Checksum,version,createdTime,modifiedTime,'
      'trashed,headRevisionId,appProperties';

  /// Marks the files with changes. In a note it holds the id of its own one,
  /// which is settled before there is any, so that two devices never make two.
  static const _stepsKey = 'schritte';
  static const _stepsFolderName = 'Inkaro Änderungen (bitte nicht löschen)';

  /// Which content the changes start from and lead to, and in a note and in its
  /// changes: which contents with changes are already part of it.
  static const _from = 'von', _to = 'zu', _chain = 'kette';

  /// A property holds 124 bytes with its name. The file has the whole chain.
  static const _chainInProperty = 13, _chainInFile = 3000;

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
    await _setProperties(id, properties);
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

  /// Keeps the large notes as Drive has them, to find out what changed. Null:
  /// every note is sent as a whole.
  final Directory? workFolder;

  /// Smaller notes are always sent as a whole.
  final int stepsFrom;

  /// If the changes grow beyond this part of the note, it is sent as a whole.
  final double stepsShare;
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
    this.workFolder,
    this.stepsFrom = 1000000,
    this.stepsShare = .25,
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

  static String _marked(String mark) =>
      "appProperties has { key='$mark' and value='1' }";

  @override
  Future<RemoteListing> list() async {
    final items = await _listAll('files', 'files', {
      'q': workFolder == null
          ? 'trashed = false and ${_marked(mark)}'
          : 'trashed = false and (${_marked(mark)} or ${_marked(_stepsKey)})',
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
    final steps = <String, Map<String, dynamic>>{};
    _stepsFolder = null;
    items.removeWhere((item) {
      if ((item['appProperties'] as Map?)?[mark] == '1') return false;
      final id = item['id'] as String;
      if (item['mimeType'] == _folderType) {
        _stepsFolder ??= id;
      } else {
        steps[id] = item;
      }
      return true;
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
      if (item['mimeType'] == _folderType || item['md5Checksum'] == null) {
        continue;
      }
      final path = pathOf(item);
      if (path == null) continue;
      final entry = _Entry(
        item,
        steps[(item['appProperties'] as Map?)?[_stepsKey]],
      );
      files.add(
        RemoteFile(
          id: entry.id,
          path: path,
          md5: entry.md5,
          version: entry.version,
          created: DateTime.parse(item['createdTime'] as String),
          unfinishedSince: entry.unfinishedSince,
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

  Future<_Entry?> _entry(String id) async {
    final file = await _get(id);
    if (file == null) return null;
    final steps = (file['appProperties'] as Map?)?[_stepsKey] as String?;
    return _Entry(
      file,
      steps == null || workFolder == null ? null : await _get(steps),
    );
  }

  @override
  Future<RemoteStat?> stat(String id) async => (await _entry(id))?.stat;

  Future<Uint8List> _content(String id) async => (await _send(
    'GET',
    _uri('files/$id', {'alt': 'media'}),
    transfer: true,
  )).bytes;

  @override
  Future<Uint8List> download(String id) async {
    if (workFolder == null) return _content(id);
    final entry = await _entry(id);
    if (entry == null) throw const RemoteChangedException();
    final root = await _kept(entry.root) ?? await _content(id);
    if (await md5OfNote(root) != entry.root) return root;
    await _keep(entry.root, root);
    if (!entry.isUnfinished) return root;
    final steps = await _stepsOf(entry);
    return await _apply(root, steps) ?? Uint8List(0);
  }

  @override
  Future<String> reserveId(String path) async {
    final response = await _send(
      'GET',
      _uri('files/generateIds', {'count': '1', 'space': 'drive'}),
    );
    return (response.json['ids'] as List).first as String;
  }

  // Changes beside a note

  String? _stepsFolder;

  File _workFile(String md5, String kind) =>
      File(p.join(workFolder!.path, '$md5.$kind'));

  /// The content [md5] of a note, if this device still has it.
  Future<Uint8List?> _kept(String md5, [String kind = 'heft']) async {
    final file = _workFile(md5, kind);
    try {
      final bytes = await file.readAsBytes();
      if (kind == 'heft' && await md5OfNote(bytes) != md5) return null;
      // The one used last is thrown out last.
      await file.setLastModified(DateTime.now());
      return bytes;
    } on FileSystemException {
      return null;
    }
  }

  /// Only saves work later on, so a failure here must not stop anything.
  Future<void> _keep(String md5, Uint8List data, [String kind = 'heft']) async {
    if (workFolder == null || kind == 'heft' && data.length < stepsFrom) return;
    final file = _workFile(md5, kind);
    try {
      if (await file.exists()) return;
      await workFolder!.create(recursive: true);
      final temp = File('${file.path}.${_random.nextInt(1 << 32)}.tmp');
      await temp.writeAsBytes(data);
      await temp.rename(file.path);
      await _tidyUp();
    } on FileSystemException {
      // No room left, for example.
    }
  }

  Future<void> _tidyUp() async {
    final files = <(File, FileStat)>[
      await for (final file in workFolder!.list())
        if (file is File) (file, await file.stat()),
    ]..sort((a, b) => b.$2.modified.compareTo(a.$2.modified));
    var count = 0, size = 0;
    for (final (file, stat) in files) {
      size += stat.size;
      if (++count <= 4 || count <= 40 && size <= 300000000) continue;
      await file.delete();
    }
  }

  Future<NoteSteps> _stepsOf(_Entry entry) async {
    final to = entry.stepsTo!;
    if (await _kept(to, 'schritte') case final kept?) {
      try {
        final steps = NoteSteps.decode(kept);
        if (steps.to == to && steps.from == entry._stepProperties[_from]) {
          return steps;
        }
      } on FormatException {
        // Ask Drive.
      }
    }
    final data = await _content(entry.steps!['id'] as String);
    final NoteSteps steps;
    try {
      steps = NoteSteps.decode(data);
    } on FormatException {
      throw const RemoteChangedException();
    }
    if (steps.to != to) throw const RemoteChangedException();
    await _keep(to, data, 'schritte');
    return steps;
  }

  /// Large notes are worked on elsewhere, so that writing does not stutter.
  static Future<T> _aside<T>(int size, T Function() work) =>
      size < 200000 ? Future.sync(work) : Isolate.run(work);

  static Future<Uint8List?> _apply(Uint8List root, NoteSteps steps) =>
      _aside(root.length, () {
        try {
          return steps.applyTo(root);
        } on FormatException {
          return null;
        }
      });

  static List<String> _split(Object? chain) => [
    if (chain is String)
      for (var i = 0; i + 8 <= chain.length; i += 8) chain.substring(i, i + 8),
  ];

  static String _joined(List<String> chain) =>
      chain.skip(max(0, chain.length - _chainInProperty)).join();

  /// The contents with changes that are part of what is there now.
  Future<List<String>> _chainOf(_Entry entry) async {
    final finished = _split(entry.properties[_chain]);
    if (entry.stepsTo == null) return finished;
    final List<String> all;
    try {
      final steps = await _stepsOf(entry);
      all = [...steps.chain, NoteSteps.short(steps.to)];
    } on RemoteChangedException {
      if (entry.isUnfinished) rethrow;
      return finished;
    }
    if (entry.isUnfinished) return all;
    final last = all.lastIndexWhere(finished.contains);
    return last < 0 ? finished : all.sublist(0, last + 1);
  }

  @override
  Future<bool> contains(String id, String md5) async {
    final entry = await _entry(id);
    if (entry == null) throw const RemoteChangedException();
    if (entry.md5 == md5) return true;
    final short = NoteSteps.short(md5);
    if (_split(entry.properties[_chain]).contains(short) ||
        entry.isUnfinished &&
            _split(entry._stepProperties[_chain]).contains(short)) {
      return true;
    }
    return (await _chainOf(entry)).contains(short);
  }

  @override
  Future<Uint8List?> earlier(String id, String md5) async {
    if (workFolder != null) {
      if (await _kept(md5) case final kept?) return kept;
      if (await _kept(md5, 'schritte') case final data?) {
        try {
          final steps = NoteSteps.decode(data);
          final root =
              await _kept(steps.from) ?? await _revision(id, steps.from);
          if (root != null) return await _apply(root, steps);
        } on FormatException {
          return null;
        }
      }
    }
    return _revision(id, md5);
  }

  Future<Uint8List?> _revision(String id, String md5) async {
    final revision = (await _revisions(
      id,
    )).where((e) => e['md5Checksum'] == md5).firstOrNull;
    return revision == null ? null : _revisionContent(id, revision);
  }

  Future<List<Map<String, dynamic>>> _revisions(String id) => _listAll(
    'files/$id/revisions',
    'revisions',
    {'fields': 'nextPageToken,revisions(id,md5Checksum)', 'pageSize': '1000'},
  );

  Future<Uint8List> _revisionContent(
    String id,
    Map<String, dynamic> revision,
  ) async {
    for (var attempt = 1; ; attempt++) {
      final response = await _send(
        'GET',
        _uri('files/$id/revisions/${revision['id']}', {'alt': 'media'}),
        transfer: true,
      );
      // It may be the last trace of what somebody wrote. Not half of it.
      if (attempt == 4 ||
          await md5OfNote(response.bytes) == revision['md5Checksum']) {
        return response.bytes;
      }
    }
  }

  Future<String> _ensureStepsFolder() async {
    final known = _stepsFolder;
    if (known != null && await _get(known) != null) return known;
    return _stepsFolder = await _createFolder(_stepsFolderName, null, {
      _stepsKey: '1',
    });
  }

  /// Returns null if the whole note has to be sent.
  Future<RemoteWrite?> _updateBySteps(_Entry entry, Uint8List data) async {
    final id = entry.properties[_stepsKey] as String?;
    if (workFolder == null || id == null || data.length < stepsFrom) {
      return null;
    }
    final root = await _kept(entry.root);
    if (root == null) return null;
    final from = entry.root, to = await md5OfNote(data);
    final whole = await _chainOf(entry);
    final chain = whole.sublist(max(0, whole.length - _chainInFile));
    final bytes = await _aside(
      data.length,
      () => NoteSteps.between(
        root,
        data,
        from: from,
        to: to,
        chain: chain,
      ).encode(),
    );
    if (bytes.length > data.length * stepsShare) return null;
    final properties = {
      _stepsKey: '1',
      _from: from,
      _to: to,
      _chain: _joined(chain),
    };
    // Content and properties arrive together or not at all.
    var response = entry.steps == null
        ? await _upload(
            'POST',
            'files',
            {
              'id': id,
              'name': '${entry.file['name']} (Änderungen)',
              'parents': [await _ensureStepsFolder()],
              'appProperties': properties,
            },
            bytes,
            accept: {409},
          )
        : null;
    if (response == null || response.status == 409) {
      if (response != null && await _get(id) == null) {
        // Thrown away by hand. Get a new one along with the whole note.
        return null;
      }
      response = await _upload('PATCH', 'files/$id', {
        'appProperties': properties,
      }, bytes);
    }
    await _checked(response.json, bytes);
    await _keep(to, bytes, 'schritte');
    // The note may have been replaced meanwhile. Then the changes do not count.
    // If another device sent changes at the same moment, it will notice itself
    // that they are not part of these.
    final now = await _entry(entry.id);
    if (now == null || !now.isUnfinished || now.md5 != to) {
      throw const RemoteChangedException();
    }
    return RemoteWrite(now.stat, null, bytes.length);
  }

  /// What a note needs to know when it is sent as a whole.
  Future<Map<String, String>> _wholeProperties(
    _Entry entry,
    Uint8List data,
  ) async {
    if (workFolder == null) return const {};
    final known = entry.properties[_stepsKey] as String?;
    if (known == null && data.length < stepsFrom) return const {};
    return {
      ...entry.properties.cast<String, String>(),
      // Without changes there may have been some that were deleted by hand.
      _stepsKey: known == null || entry.steps == null
          ? await reserveId('')
          : known,
      if (entry.isUnfinished) _chain: _joined(await _chainOf(entry)),
    };
  }

  /// The note goes back to a content that the changes in Drive start from.
  /// They would count again, so they are taken out of use.
  Future<void> _dropSteps(_Entry entry) async {
    if (entry.isUnfinished) {
      await _setProperties(entry.id, {
        ...entry.properties.cast<String, String>(),
        _chain: _joined(await _chainOf(entry)),
      });
    }
    await _setProperties(entry.steps!['id'] as String, {
      ...entry._stepProperties.cast<String, String>(),
      _from: '',
    });
  }

  Future<void> _setProperties(String id, Map<String, String> properties) =>
      _send(
        'PATCH',
        _uri('files/$id', {'fields': 'id'}),
        contentType: 'application/json; charset=utf-8',
        body: utf8.encode(jsonEncode({'appProperties': properties})),
      );

  @override
  Future<RemoteWrite> finish(String id, Uint8List data) async {
    final entry = await _entry(id);
    if (entry == null || entry.md5 != await md5OfNote(data)) {
      throw const RemoteChangedException();
    }
    return entry.isUnfinished
        ? await _updateWhole(entry, data)
        : RemoteWrite(entry.stat);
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
        'appProperties': {
          ...properties ?? _marker,
          if (properties == null &&
              workFolder != null &&
              data.length >= stepsFrom)
            _stepsKey: await reserveId(path),
        },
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
    final result = await _checked(response.json, data);
    await _keep(result.md5, data);
    return result;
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
    final entry = await _entry(id);
    if (entry == null || entry.md5 != expectedMd5) {
      throw const RemoteChangedException();
    }
    return await _updateBySteps(entry, data) ?? await _updateWhole(entry, data);
  }

  Future<RemoteWrite> _updateWhole(_Entry entry, Uint8List data) async {
    final id = entry.id;
    final md5 = await md5OfNote(data);
    if (entry._stepProperties[_from] == md5) {
      await _dropSteps(entry);
      final now = await _entry(id);
      if (now == null || now.root != entry.root || now.isUnfinished) {
        throw const RemoteChangedException();
      }
      if (now.root == md5) return RemoteWrite(now.stat, null, 0);
      entry = now;
    }
    final properties = await _wholeProperties(entry, data);
    final response = await _upload('PATCH', 'files/$id', {
      if (properties.isNotEmpty) 'appProperties': properties,
    }, data);
    final sent = await _checked(response.json, data);
    await _keep(sent.md5, data);
    final result = _Entry(response.json, entry.steps).stat;
    // Drive cannot refuse an upload when the file changed a moment before. It
    // keeps the replaced content as a revision, though, so look there.
    final revisions = await _revisions(id);
    var index = revisions.indexWhere(
      (e) => e['id'] == response.json['headRevisionId'],
    );
    while (index >= 0 && revisions[index]['md5Checksum'] == sent.md5) {
      index--;
    }
    if (index < 0 || revisions[index]['md5Checksum'] == entry.root) {
      return RemoteWrite(result);
    }
    return RemoteWrite(result, await _revisionContent(id, revisions[index]));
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
  Future<void> trash(String id) async {
    final steps = workFolder == null
        ? null
        : ((await _get(id))?['appProperties'] as Map?)?[_stepsKey] as String?;
    await _trash(id);
    if (steps != null) await _trash(steps);
  }

  Future<void> _trash(String id) => _send(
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
