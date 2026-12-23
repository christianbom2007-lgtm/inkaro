import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:xml/xml.dart';

import 'local_store.dart';
import 'remote.dart';

class _Entry {
  final String path, etag;
  final int? size;
  final bool folder;
  const _Entry(this.path, this.etag, this.size, this.folder);

  /// Servers mark a file that changed within the last moment as "weak".
  bool get weak => etag.isEmpty || etag.startsWith('W/');
}

/// The notes folder on a WebDAV server such as Nextcloud, ownCloud or a NAS.
///
/// WebDAV knows files only by their path, so the path is the id. Every write
/// names the state it is based on (If-Match), and the server refuses it when
/// the file was changed meanwhile. [connect] checks that the server does so.
class WebDavRemote implements RemoteStore {
  static const _trash = '.inkaro-papierkorb';
  static const _unknown = 'unbekannt:';

  final http.Client client;

  /// The notes folder. It is created by [connect] if it is missing.
  final Uri root;
  final String user, password;

  /// Remembers the MD5 of known states, so that nothing is loaded twice.
  final File? cache;
  final Duration retryDelay, timeout, transferTimeout;
  final Random _random = Random();

  /// Path to (etag, MD5).
  final _known = <String, (String, String)>{};
  bool _loaded = false;

  /// The etag that belongs to the last [stat] of a path.
  final _etags = <String, String>{};
  (String, String, Uint8List)? _last;

  final _tree = <String, (String, List<_Entry>)>{};
  int _listings = 0;
  List<_Entry>? _fresh;
  String? _signature;

  WebDavRemote({
    required this.client,
    required Uri root,
    required this.user,
    required this.password,
    this.cache,
    this.retryDelay = const Duration(seconds: 1),
    this.timeout = const Duration(seconds: 30),
    this.transferTimeout = const Duration(minutes: 5),
  }) : root = root.replace(
         pathSegments: root.pathSegments.where((e) => e.isNotEmpty),
       ) {
    if (!isSafe(root)) {
      throw const HttpException('Die Adresse muss mit https:// beginnen.');
    }
  }

  /// The password must not travel readable through the internet.
  static bool isSafe(Uri url) {
    if (url.host.isEmpty) return false;
    if (url.scheme == 'https') return true;
    return url.scheme == 'http' &&
        (url.host == 'localhost' ||
            RegExp(
              r'^(127\.|10\.|192\.168\.|172\.(1[6-9]|2\d|3[01])\.)[\d.]+$',
            ).hasMatch(url.host));
  }

  Uri _uri(String path, {bool folder = false}) => root.replace(
    pathSegments: [
      ...root.pathSegments,
      ...path.split('/').where((e) => e.isNotEmpty),
      if (folder) '',
    ],
  );

  Future<http.Response> _send(
    String method,
    Uri uri, {
    List<int>? body,
    Map<String, String> headers = const {},
    Set<int> accept = const {},
    bool transfer = false,
  }) async {
    for (var attempt = 0; ; attempt++) {
      try {
        final request = http.Request(method, uri)
          // The password goes to this server only.
          ..followRedirects = false
          ..headers['Authorization'] =
              'Basic ${base64Encode(utf8.encode('$user:$password'))}'
          ..headers.addAll(headers);
        if (body != null) request.bodyBytes = body;
        final limit = transfer ? transferTimeout : timeout;
        final response = await http.Response.fromStream(
          await client.send(request).timeout(limit),
        ).timeout(limit);
        final status = response.statusCode;
        if (status >= 200 && status < 300 || accept.contains(status)) {
          return response;
        }
        if (status == 401 || status == 403 && method == 'PROPFIND') {
          throw const RemoteAuthException(
            'Der Server nimmt Name oder Passwort nicht an.',
          );
        }
        if (status == 507) {
          throw const HttpException('Der Speicher auf dem Server ist voll.');
        }
        if (status == 413) {
          throw const HttpException('Die Datei ist dem Server zu groß.');
        }
        if (status >= 300 && status < 400) {
          throw HttpException(
            'Der Server leitet weiter. Bitte die Adresse prüfen.',
            uri: uri,
          );
        }
        final temporary =
            status == 408 || status == 423 || status == 429 || status >= 500;
        if (!temporary) {
          throw HttpException('Der Server meldet Fehler $status.', uri: uri);
        }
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
        throw const RemoteUnavailableException(
          'Der Server ist nicht erreichbar.',
        );
      }
      await Future<void>.delayed(
        retryDelay * (1 << attempt) * (0.75 + _random.nextDouble() / 2),
      );
    }
  }

  // Reading

  static final _question = utf8.encode(
    '<?xml version="1.0" encoding="utf-8"?>'
    '<d:propfind xmlns:d="DAV:" xmlns:oc="http://owncloud.org/ns"><d:prop>'
    '<d:resourcetype/><d:getetag/><d:getcontentlength/><oc:id/>'
    '</d:prop></d:propfind>',
  );

  /// The entry itself and, with [children], what the folder contains. Null if
  /// there is nothing at [path].
  Future<({_Entry self, List<_Entry> children, bool cloud})?> _properties(
    String path, {
    required bool children,
  }) async {
    final uri = _uri(path, folder: children || path.isEmpty);
    final response = await _send(
      'PROPFIND',
      uri,
      headers: {
        'Depth': children ? '1' : '0',
        'Content-Type': 'application/xml; charset=utf-8',
      },
      body: _question,
      accept: {404},
    );
    if (response.statusCode == 404) return null;
    List<String> clean(Uri uri) =>
        uri.pathSegments.where((e) => e.isNotEmpty).toList();
    final own = clean(uri);
    _Entry? self;
    var cloud = false;
    final result = <_Entry>[];
    final Iterable<XmlElement> answers;
    try {
      answers = XmlDocument.parse(
        utf8.decode(response.bodyBytes),
      ).findAllElements('response', namespaceUri: 'DAV:').toList();
    } on FormatException {
      throw HttpException('Unter dieser Adresse ist kein WebDAV.', uri: uri);
    }
    for (final answer in answers) {
      final href = answer.getElement('href', namespaceUri: 'DAV:')?.innerText;
      if (href == null) continue;
      final segments = clean(root.resolve(href.trim()));
      final props = answer
          .findAllElements('propstat', namespaceUri: 'DAV:')
          .where(
            (e) =>
                e
                    .getElement('status', namespaceUri: 'DAV:')
                    ?.innerText
                    .contains(' 200') ??
                false,
          )
          .toList();
      XmlElement? prop(String name, [String space = 'DAV:']) => props
          .expand((e) => e.findAllElements(name, namespaceUri: space))
          .firstOrNull;
      final isSelf = segments.length <= own.length;
      if (isSelf && prop('id', 'http://owncloud.org/ns') != null) cloud = true;
      final name = segments.lastOrNull ?? '';
      final entry = _Entry(
        isSelf ? path : [if (path.isNotEmpty) path, name].join('/'),
        prop('getetag')?.innerText.trim() ?? '',
        int.tryParse(prop('getcontentlength')?.innerText.trim() ?? ''),
        prop(
              'resourcetype',
            )?.findElements('collection', namespaceUri: 'DAV:').isNotEmpty ??
            false,
      );
      isSelf ? self = entry : result.add(entry);
    }
    if (self == null) {
      throw HttpException('Unter dieser Adresse ist kein WebDAV.', uri: uri);
    }
    return (self: self, children: result, cloud: cloud);
  }

  Future<List<_Entry>> _readAll() async {
    // Nextcloud changes the mark of a folder when anything inside changes, so
    // that whole folders can be skipped. Look everywhere from time to time.
    final trust = ++_listings % 20 != 0;
    final result = <_Entry>[];
    var cloud = false;
    Future<void> read(String path, String? etag) async {
      final known = _tree[path];
      var entries = known?.$2;
      if (!(trust && cloud && etag != null && known?.$1 == etag)) {
        final found = await _properties(path, children: true);
        if (found == null) {
          if (path.isNotEmpty) return; // Gone since the folder above was read.
          await _send('MKCOL', _uri('', folder: true), accept: {405});
          return;
        }
        if (path.isEmpty) cloud = found.cloud;
        entries = [
          for (final entry in found.children)
            if (!entry.path.split('/').last.startsWith('.')) entry,
        ];
        if (!found.self.weak) _tree[path] = (found.self.etag, entries);
      }
      result.addAll(entries!);
      final folders = entries.where((e) => e.folder).toList();
      for (var i = 0; i < folders.length; i += 4) {
        await Future.wait([
          for (final folder in folders.skip(i).take(4))
            read(folder.path, folder.weak ? null : folder.etag),
        ]);
      }
    }

    await read('', null);
    return result;
  }

  @override
  Future<RemoteListing> list() async {
    await _load();
    final entries = _fresh ?? await _readAll();
    _fresh = null;
    return RemoteListing(
      [
        for (final entry in entries)
          if (!entry.folder)
            RemoteFile(
              id: entry.path,
              path: entry.path,
              md5: _md5(entry) ?? '$_unknown${entry.etag}',
              size: entry.size,
              version: 0,
              created: DateTime.utc(2000),
            ),
      ],
      {
        for (final entry in entries)
          if (entry.folder) entry.path: entry.path,
      },
    );
  }

  @override
  Future<bool> hasChanges() async {
    final entries = await _readAll();
    final signature =
        (entries.map((e) => '${e.path}\n${e.etag}').toList()..sort()).join(
          '\n',
        );
    _fresh = entries;
    if (signature == _signature) return false;
    _signature = signature;
    return true;
  }

  String? _md5(_Entry entry) {
    final known = _known[entry.path];
    return !entry.weak && known?.$1 == entry.etag ? known!.$2 : null;
  }

  @override
  Future<RemoteStat?> stat(String id) async {
    await _load();
    for (var attempt = 0; attempt < 3; attempt++) {
      final before = (await _properties(id, children: false))?.self;
      if (before == null || before.folder) return null;
      final known = _md5(before);
      if (known != null) {
        _etags[id] = before.etag;
        return RemoteStat(known, 0);
      }
      final response = await _send(
        'GET',
        _uri(id),
        accept: {404},
        transfer: true,
      );
      if (response.statusCode == 404) return null;
      final data = response.bodyBytes;
      if (before.size != null && before.size != data.length) continue;
      // Only if nothing changed meanwhile do mark and content belong together.
      final after = (await _properties(id, children: false))?.self;
      if (after?.etag != before.etag) continue;
      final md5 = await md5OfNote(data);
      _etags[id] = before.etag;
      _last = (id, md5, data);
      if (!before.weak) await _remember(id, before.etag, md5);
      return RemoteStat(md5, 0);
    }
    throw const RemoteChangedException();
  }

  @override
  Future<Uint8List> download(String id) async {
    if (_last case (final last, _, final data) when last == id) {
      _last = null;
      return data;
    }
    final response = await _send(
      'GET',
      _uri(id),
      accept: {404},
      transfer: true,
    );
    if (response.statusCode == 404) throw const RemoteChangedException();
    return response.bodyBytes;
  }

  // Writing

  @override
  Future<String> reserveId(String path) async => path;

  @override
  Future<RemoteStat> create(String id, String path, Uint8List data) async {
    final md5 = await md5OfNote(data);
    Future<http.Response> put() => _send(
      'PUT',
      _uri(path),
      body: data,
      headers: const {'If-None-Match': '*'},
      accept: {404, 409, 412},
      transfer: true,
    );
    var response = await put();
    if (response.statusCode == 404 || response.statusCode == 409) {
      await createFolder(_parent(path));
      response = await put();
    }
    if (response.statusCode >= 400) {
      // Either an earlier attempt did arrive and only its answer was lost, or
      // another device was faster.
      if ((await stat(path))?.md5 != md5) throw const RemoteChangedException();
      return RemoteStat(md5, 0);
    }
    await _written(path, response, md5, data.length);
    return RemoteStat(md5, 0);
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
    final md5 = await md5OfNote(data);
    final response = await _send(
      'PUT',
      _uri(id),
      body: data,
      headers: {'If-Match': _etags[id]!},
      accept: {404, 409, 412},
      transfer: true,
    );
    if (response.statusCode >= 400) {
      if ((await stat(id))?.md5 != md5) throw const RemoteChangedException();
    } else {
      await _written(id, response, md5, data.length);
    }
    return RemoteWrite(RemoteStat(md5, 0));
  }

  /// Nextcloud does not check the condition and write in one step. Of two
  /// uploads at the same instant both can be accepted, and the loser is even
  /// told the mark of the winner's file. So look at what is there now.
  Future<void> _written(
    String path,
    http.Response response,
    String md5,
    int size,
  ) async {
    _last = null;
    final now = (await _properties(path, children: false))?.self;
    if (now == null || now.size != null && now.size != size) {
      _known.remove(path);
      throw const RemoteChangedException();
    }
    final etag = response.headers['oc-etag'] ?? response.headers['etag'] ?? '';
    // Without the mark in the answer, the one seen now could belong to another
    // device's file. The content is then compared the next time.
    if (etag.startsWith('"') && now.etag == etag) {
      await _remember(path, etag, md5);
    }
  }

  /// Moves only the state that the last [stat] has seen.
  Future<bool> _move(String from, Uri to, {bool folder = false}) async {
    final etag = _etags.remove(from);
    final response = await _send(
      'MOVE',
      _uri(from, folder: folder),
      headers: {
        'Destination': '$to',
        'Overwrite': 'F',
        if (!folder && etag != null) 'If-Match': etag,
      },
      accept: {404, 409, 412},
    );
    if (response.statusCode == 404) return false;
    if (response.statusCode >= 400) throw const RemoteChangedException();
    return true;
  }

  @override
  Future<String> move(String id, String newPath) async {
    final stat = await this.stat(id);
    if (stat == null) throw const RemoteChangedException();
    await createFolder(_parent(newPath));
    // Not there any more: an earlier attempt may have arrived.
    if (!await _move(id, _uri(newPath)) &&
        (await this.stat(newPath))?.md5 != stat.md5) {
      throw const RemoteChangedException();
    }
    return newPath;
  }

  /// Not every server has a trash of its own, so the app brings one.
  Future<Uri> _trashPlace(String path) async {
    await _send('MKCOL', _uri(_trash, folder: true), accept: {405});
    final time = DateTime.now().toUtc().toIso8601String().replaceAll(':', '.');
    final number = _random.nextInt(1 << 32).toRadixString(16);
    return _uri('$_trash/$time $number ${path.split('/').last}');
  }

  @override
  Future<void> trash(String id) async => _move(id, await _trashPlace(id));

  @override
  Future<void> createFolder(String path) async {
    if (path.isEmpty) return;
    Future<int> make(String path) async => (await _send(
      'MKCOL',
      _uri(path, folder: true),
      accept: {404, 405, 409},
    )).statusCode;
    final status = await make(path);
    if (status != 404 && status != 409) return;
    await createFolder(_parent(path));
    await make(path);
  }

  @override
  Future<void> trashFolder(String path) async {
    final found = await _properties(path, children: true);
    if (found == null || found.children.isNotEmpty) return;
    final place = await _trashPlace(path);
    if (!await _move(path, place, folder: true)) return;
    // Nobody can put anything in there now, so an empty folder may go.
    final moved = '$_trash/${place.pathSegments.last}';
    final left = await _properties(moved, children: true);
    if (left != null && left.children.isEmpty) {
      await _send('DELETE', _uri(moved, folder: true), accept: {404});
    }
  }

  static String _parent(String path) {
    final index = path.lastIndexOf('/');
    return index < 0 ? '' : path.substring(0, index);
  }

  /// Creates the folder and makes sure that the server refuses to overwrite
  /// changes of another device. Without that, notes could get lost.
  Future<void> connect() async {
    if (await _properties('', children: false) == null) {
      final made = await _send(
        'MKCOL',
        _uri('', folder: true),
        accept: {404, 405, 409},
      );
      if (made.statusCode == 404 || made.statusCode == 409) {
        throw const HttpException(
          'Diesen Ordner gibt es auf dem Server nicht.',
        );
      }
    }
    final name = '.inkaro-probe-${_random.nextInt(1 << 32).toRadixString(16)}';
    Future<bool> put(Map<String, String> condition) async =>
        (await _send(
          'PUT',
          _uri(name),
          body: utf8.encode('Probe ${_random.nextDouble()}'),
          headers: condition,
          accept: {412},
        )).statusCode !=
        412;
    try {
      await put(const {});
      var works =
          !await put(const {'If-None-Match': '*'}) &&
          !await put(const {'If-Match': '"inkaro-falsch"'});
      if (works) {
        works = false;
        for (var i = 0; i < 6 && !works; i++) {
          if (i > 0) await Future<void>.delayed(retryDelay);
          final etag = (await _properties(name, children: false))?.self.etag;
          works = (etag ?? '').isNotEmpty && await put({'If-Match': etag!});
        }
      }
      if (!works) {
        throw const HttpException(
          'Dieser Server kann gleichzeitige Änderungen nicht auseinanderhalten. '
          'Damit nichts verloren geht, wird er nicht verwendet.',
        );
      }
    } finally {
      await _send('DELETE', _uri(name), accept: {404});
    }
  }

  // Memory

  Future<void> _load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final json = jsonDecode(await cache!.readAsString()) as Map;
      if (json['root'] != '$root') return;
      for (final MapEntry(:key, :value) in (json['files'] as Map).entries) {
        _known[key as String] = (value[0] as String, value[1] as String);
      }
    } catch (_) {
      // Missing or damaged: the contents are compared anew.
      _known.clear();
    }
  }

  Future<void> _remember(String path, String etag, String md5) async {
    _known[path] = (etag, md5);
    final file = cache;
    if (file == null) return;
    await file.parent.create(recursive: true);
    final temp = File('${file.path}.tmp');
    await temp.writeAsString(
      jsonEncode({
        'root': '$root',
        'files': {
          for (final e in _known.entries) e.key: [e.value.$1, e.value.$2],
        },
      }),
    );
    await temp.rename(file.path);
  }
}

/// Signing in to a Nextcloud in the browser. The app gets its own password,
/// which can be withdrawn in the settings of the Nextcloud.
class NextcloudLogin {
  final http.Client client;
  final Duration interval, limit;
  const NextcloudLogin(
    this.client, {
    this.interval = const Duration(seconds: 2),
    this.limit = const Duration(minutes: 10),
  });

  Future<({Uri files, String user, String password})> signIn(
    Uri server,
    Future<bool> Function(Uri url) open, {
    bool Function()? cancelled,
  }) async {
    if (!WebDavRemote.isSafe(server)) {
      throw const HttpException('Die Adresse muss mit https:// beginnen.');
    }
    final base = server.pathSegments
        .where((e) => e.isNotEmpty && e != 'index.php')
        .toList();
    final start = await client
        .post(
          server.replace(pathSegments: [...base, 'index.php', 'login', 'v2']),
          headers: const {'User-Agent': 'Inkaro'},
        )
        .timeout(const Duration(seconds: 30));
    final Map<String, dynamic> answer;
    try {
      if (start.statusCode != 200) throw const FormatException();
      answer = jsonDecode(start.body) as Map<String, dynamic>;
    } on FormatException {
      throw const HttpException('Unter dieser Adresse ist keine Nextcloud.');
    }
    final poll = answer['poll'] as Map<String, dynamic>;
    final endpoint = Uri.parse(poll['endpoint'] as String);
    final page = Uri.parse(answer['login'] as String);
    if (endpoint.host != server.host || page.host != server.host) {
      throw const HttpException('Die Nextcloud nennt eine fremde Adresse.');
    }
    if (!await open(page)) {
      throw const HttpException('Der Browser ließ sich nicht öffnen.');
    }
    final end = DateTime.now().add(limit);
    while (DateTime.now().isBefore(end)) {
      await Future<void>.delayed(interval);
      if (cancelled?.call() ?? false) break;
      final http.Response response;
      try {
        response = await client
            .post(endpoint, body: {'token': poll['token'] as String})
            .timeout(const Duration(seconds: 30));
      } on Exception {
        continue; // The person is still signing in, the network may return.
      }
      if (response.statusCode != 200) continue;
      final result = jsonDecode(response.body) as Map<String, dynamic>;
      final user = result['loginName'] as String;
      return (
        files: server.replace(
          pathSegments: [...base, 'remote.php', 'dav', 'files', user, 'Inkaro'],
        ),
        user: user,
        password: result['appPassword'] as String,
      );
    }
    throw const HttpException('Die Anmeldung wurde nicht abgeschlossen.');
  }
}
