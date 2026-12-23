import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:notiz_sync/notiz_sync.dart';

import 'fake_drive.dart';

class _Node {
  Uint8List? data;
  int mark;
  int age = 0;
  _Node(this.data, this.mark);
}

/// A WebDAV server in memory. As [nextcloud] it gives folders a mark that
/// changes with their contents, otherwise it behaves like Apache: new files
/// are "weak" at first and an upload is answered without the mark.
class FakeWebDav extends FakeCloud {
  final bool nextcloud;
  bool ignoresConditions = false;

  /// Another upload that is accepted at the same instant and wins.
  Uint8List? rival;
  final nodes = <String, _Node>{'': _Node(null, 0)};
  int _mark = 0;

  FakeWebDav([super.seed, this.nextcloud = false]);

  static final root = Uri.parse('https://wolke.test/dav/Meine%20Notizen');

  @override
  RemoteStore remote(Directory folder) => WebDavRemote(
    client: client(),
    root: root,
    user: 'ich',
    password: 'gut',
    cache: File('${folder.path}/webdav.json'),
    retryDelay: Duration.zero,
  );

  @override
  http.Client client() => MockClient((request) async {
    requests++;
    await before?.call(request);
    if (offline || random.nextDouble() < failBefore) {
      throw http.ClientException('keine Verbindung');
    }
    if (random.nextDouble() < busy) return http.Response('', 503);
    if (request.headers['Authorization'] !=
        'Basic ${base64Encode(utf8.encode('ich:gut'))}') {
      return http.Response('', 401);
    }
    for (final node in nodes.values) {
      node.age++;
    }
    final response = _handle(request);
    if (random.nextDouble() < failAfter) {
      throw http.ClientException('Antwort verloren');
    }
    return response;
  });

  String _path(Uri uri) =>
      uri.pathSegments.where((e) => e.isNotEmpty).skip(2).join('/');
  String _parent(String path) =>
      path.contains('/') ? path.substring(0, path.lastIndexOf('/')) : '';
  Iterable<String> _children(String path) =>
      nodes.keys.where((e) => e.isNotEmpty && e != path && _parent(e) == path);

  String _etag(String path) {
    final node = nodes[path]!;
    return !nextcloud && node.data != null && node.age < 2
        ? 'W/"${node.mark}"'
        : '"${node.mark}"';
  }

  void _touch(String path) {
    nodes[path]?.mark = ++_mark;
    if (!nextcloud) return;
    for (var p = path; p.isNotEmpty;) {
      p = _parent(p);
      nodes[p]?.mark = ++_mark;
    }
  }

  void _remove(String path) =>
      nodes.removeWhere((key, _) => key == path || key.startsWith('$path/'));

  http.Response _handle(http.Request request) {
    final path = _path(request.url);
    final node = nodes[path];
    if (!ignoresConditions) {
      final match = request.headers['If-Match'];
      if (match != null &&
          (node == null || match.startsWith('W/') || match != _etag(path))) {
        return http.Response('', 412);
      }
      if (request.headers['If-None-Match'] == '*' && node != null) {
        return http.Response('', 412);
      }
    }
    switch (request.method) {
      case 'PROPFIND':
        if (node == null) return http.Response('', 404);
        String answer(String path) {
          final node = nodes[path]!;
          final href = root
              .replace(
                pathSegments: [
                  ...root.pathSegments,
                  ...path.split('/').where((e) => e.isNotEmpty),
                  if (node.data == null) '',
                ],
              )
              .path;
          return '<D:response><D:href>$href</D:href><D:propstat><D:prop>'
              '<D:resourcetype>${node.data == null ? '<D:collection/>' : ''}'
              '</D:resourcetype>'
              '<D:getetag>${const HtmlEscape().convert(_etag(path))}</D:getetag>'
              '${node.data == null ? '' : '<D:getcontentlength>'
                        '${node.data!.length}</D:getcontentlength>'}'
              '${nextcloud ? '<o:id>1</o:id>' : ''}'
              '</D:prop><D:status>HTTP/1.1 200 OK</D:status></D:propstat>'
              '<D:propstat><D:prop><D:quota/></D:prop>'
              '<D:status>HTTP/1.1 404 Not Found</D:status></D:propstat>'
              '</D:response>';
        }
        return http.Response.bytes(
          utf8.encode(
            '<?xml version="1.0"?><D:multistatus xmlns:D="DAV:" '
            'xmlns:o="http://owncloud.org/ns">${answer(path)}'
            '${request.headers['Depth'] == '1' ? _children(path).map(answer).join() : ''}'
            '</D:multistatus>',
          ),
          207,
        );
      case 'GET':
        if (node?.data == null) return http.Response('', 404);
        final data = node!.data!;
        return http.Response.bytes(
          random.nextDouble() < truncate && data.isNotEmpty
              ? data.sublist(0, data.length ~/ 2)
              : data,
          200,
        );
      case 'PUT':
        if (!nodes.containsKey(_parent(path))) return http.Response('', 409);
        nodes[path] = _Node(rival ?? request.bodyBytes, 0);
        rival = null;
        _touch(path);
        return http.Response(
          '',
          node == null ? 201 : 204,
          headers: {if (nextcloud) 'oc-etag': _etag(path)},
        );
      case 'MKCOL':
        if (node != null) return http.Response('', 405);
        if (!nodes.containsKey(_parent(path))) return http.Response('', 409);
        nodes[path] = _Node(null, 0);
        _touch(path);
        return http.Response('', 201);
      case 'MOVE':
        if (node == null) return http.Response('', 404);
        final target = _path(Uri.parse(request.headers['Destination']!));
        if (nodes.containsKey(target)) return http.Response('', 412);
        if (!nodes.containsKey(_parent(target))) return http.Response('', 409);
        for (final key in nodes.keys.toList()) {
          if (key == path || key.startsWith('$path/')) {
            nodes['$target${key.substring(path.length)}'] = nodes.remove(key)!;
          }
        }
        _touch(path);
        _touch(target);
        return http.Response('', 201);
      case 'DELETE':
        if (node == null) return http.Response('', 404);
        _remove(path);
        _touch(path);
        return http.Response('', 204);
    }
    return http.Response('', 405);
  }
}
