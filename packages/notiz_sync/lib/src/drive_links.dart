import 'dart:typed_data';

import 'drive_remote.dart';

/// A copy of a note in Drive that others can open with a link.
class DriveLink {
  final String id, name;
  final Uri link;

  /// Whether really everybody with the link can open it. The person can also
  /// change that in Drive.
  final bool open;

  /// Which note it shows, and which content of it.
  final String? note, source;
  final DateTime? updated;
  const DriveLink({
    required this.id,
    required this.name,
    required this.link,
    required this.open,
    this.note,
    this.source,
    this.updated,
  });
}

/// Puts single files into a folder of their own in Drive and opens each one to
/// everybody who has its link. The folder itself stays closed.
class DriveLinks {
  static const _note = 'heft', _source = 'quelle';

  final DriveRemote remote;
  const DriveLinks(this.remote);

  static const _fields =
      'id,name,webViewLink,modifiedTime,appProperties,permissions(type)';

  static DriveLink? _read(Map<String, dynamic> json) {
    final link = json['webViewLink'];
    if (link is! String) return null;
    final properties = json['appProperties'] as Map? ?? const {};
    return DriveLink(
      id: json['id'] as String,
      name: json['name'] as String,
      link: Uri.parse(link),
      open: (json['permissions'] as List? ?? const []).any(
        (e) => (e as Map)['type'] == 'anyone',
      ),
      note: properties[_note] as String?,
      source: properties[_source] as String?,
      updated: DateTime.tryParse(json['modifiedTime'] as String? ?? ''),
    );
  }

  Future<List<DriveLink>> list() async {
    final result = <DriveLink>[];
    String? page;
    do {
      final json = await remote.ask(
        'GET',
        'files',
        query: {
          'q':
              "trashed = false and mimeType = 'application/pdf' and "
              "appProperties has { key='${remote.mark}' and value='1' }",
          'spaces': 'drive',
          'pageSize': '100',
          'fields': 'nextPageToken,files($_fields)',
          'pageToken': ?page,
        },
      );
      for (final file in json['files'] as List) {
        final link = _read(file as Map<String, dynamic>);
        if (link != null) result.add(link);
      }
      page = json['nextPageToken'] as String?;
    } while (page != null);
    return result;
  }

  /// Puts [pdf] into Drive, where only the person can see it for now.
  Future<String> put(
    String name,
    Uint8List pdf, {
    required String note,
    required String source,
  }) async {
    // Finds the folder, so that there is only one.
    await remote.list();
    final id = await remote.reserveId(name);
    await remote.create(
      id,
      name.replaceAll('/', '_'),
      pdf,
      properties: {remote.mark: '1', _note: note, _source: source},
    );
    return id;
  }

  /// From now on everybody with the link can look at it, but not change it.
  Future<DriveLink> open(String id) async {
    await remote.ask(
      'POST',
      'files/$id/permissions',
      query: {'fields': 'id'},
      body: {'type': 'anyone', 'role': 'reader', 'allowFileDiscovery': false},
    );
    final link = _read(
      await remote.ask('GET', 'files/$id', query: {'fields': _fields}),
    );
    if (link == null || !link.open) {
      throw StateError('Drive hat die Datei nicht freigegeben');
    }
    return link;
  }

  /// Shows [pdf] behind the same link.
  Future<void> replace(DriveLink link, Uint8List pdf, String source) =>
      remote.putCopy(link.name, pdf, source, id: link.id);

  /// Follows a note that got another name.
  Future<void> rename(String id, String name, String note) => remote.ask(
    'PATCH',
    'files/$id',
    query: {'fields': 'id'},
    body: {
      'name': name,
      'appProperties': {_note: note},
    },
  );

  /// Deletes the copy for good. Drive would still show a file from the trash
  /// to everybody with the link.
  Future<void> close(String id) =>
      remote.ask('DELETE', 'files/$id', accept: {404});
}
