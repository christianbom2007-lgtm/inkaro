import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:butterfly/services/drive_sync.dart';
import 'package:butterfly/services/logger.dart';
import 'package:butterfly/services/note_export.dart';
import 'package:butterfly/services/trash.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:notiz_sync/notiz_sync.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Something about sharing that did not work, in words for the person.
class ShareProblem implements Exception {
  final String message;
  const ShareProblem(this.message);
  @override
  String toString() => message;
}

/// The person changed their mind before anything was public.
class ShareCancelled implements Exception {
  const ShareCancelled();
}

/// Where a shared note is on this device.
class SharedPlace {
  final String path;

  /// It got this place here, and Drive does not know it yet.
  final bool moved;
  const SharedPlace(this.path, {this.moved = false});
}

/// A link together with the notebook it shows.
class SharedNote {
  final DriveLink link;

  /// Null if the notebook is no longer on this device.
  final String? path;

  /// Whether the notebook was saved after the copy was made.
  final bool newer;
  const SharedNote(this.link, {this.path, this.newer = false});

  String get title =>
      link.name.replaceFirst(RegExp(r'\.pdf$', caseSensitive: false), '');
}

/// Notebooks that others can look at with a link, also without this app.
///
/// Behind each link is a PDF in the person's own Google Drive. It is only made,
/// renewed and removed when they ask for it. Drive is the one place that knows
/// what is shared. The state is what this device last heard about it: the notes
/// by the id of their copy.
class NoteShares extends Cubit<Map<String, SharedPlace>> {
  static const _key = 'geteilte_hefte';

  final DriveSync drive;
  final Future<LocalStore> Function() openStore;
  final Future<void> Function(
    NoteData note,
    File target,
    Future<void> Function() between,
  )
  draw;

  NoteShares(this.drive, {this.openStore = openNoteStore, this.draw = _draw})
    : super(const {});

  static Future<void> _draw(
    NoteData note,
    File target,
    Future<void> Function() between,
  ) => renderPdf(note, target, between: between);

  StreamSubscription<void>? _moves;

  Future<void> start() async {
    _moves = movedNotes.listen((e) => _follow(clean(e.from), clean(e.to)));
    final prefs = await SharedPreferences.getInstance();
    try {
      final stored = jsonDecode(prefs.getString(_key) ?? '{}') as Map;
      if (isClosed) return;
      emit({
        for (final MapEntry(:key, :value) in stored.entries)
          key as String: SharedPlace(
            (value as Map)['path'] as String,
            moved: value['moved'] == true,
          ),
      });
    } catch (error, stackTrace) {
      talker.warning('Geteilte Notizbücher', error, stackTrace);
    }
  }

  Future<void> _remember(Map<String, SharedPlace> places) async {
    if (isClosed) return;
    emit(places);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _key,
      jsonEncode({
        for (final MapEntry(:key, :value) in places.entries)
          key: {'path': value.path, 'moved': value.moved},
      }),
    );
  }

  static String clean(String path) =>
      path.split('/').where((e) => e.isNotEmpty).join('/');

  /// Names in Drive are short, and nobody else needs to know the folders.
  static String keyOf(String path) =>
      md5.convert(utf8.encode(clean(path))).toString();

  static String titleOf(String path) =>
      clean(path)
          .split('/')
          .last
          .replaceFirst(RegExp(r'\.bfly$', caseSensitive: false), '');

  /// How many of [paths], notes or whole folders, are open to others as far as
  /// this device knows.
  int countIn(Iterable<String> paths) {
    final places = paths.map(clean).toList();
    return state.values
        .where(
          (e) => places.any((p) => e.path == p || e.path.startsWith('$p/')),
        )
        .length;
  }

  void _follow(String from, String to) {
    var changed = false;
    final places = state.map((id, place) {
      if (place.path != from && !place.path.startsWith('$from/')) {
        return MapEntry(id, place);
      }
      changed = true;
      return MapEntry(
        id,
        SharedPlace(to + place.path.substring(from.length), moved: true),
      );
    });
    if (changed) unawaited(_remember(places));
  }

  DriveLinks get _links {
    final remote = drive.shareRemote();
    if (remote == null) {
      throw const ShareProblem(
        'Zum Teilen musst du mit Google Drive verbunden sein.',
      );
    }
    return DriveLinks(remote);
  }

  /// Everything that is shared, asked from Drive.
  Future<List<SharedNote>> load() async {
    final links = _links;
    final found = await links.list();
    final here = (await (await openStore()).list()).files;
    final byKey = {for (final path in here.keys) keyOf(path): path};
    final places = <String, SharedPlace>{};
    final result = <SharedNote>[];
    for (final link in found) {
      final known = state[link.id];
      var path = byKey[link.note];
      if (known != null && known.moved && here.containsKey(known.path)) {
        path = known.path;
        if (keyOf(path) != link.note) {
          await links.rename(link.id, '${titleOf(path)}.pdf', keyOf(path));
        }
      }
      if (path != null) places[link.id] = SharedPlace(path);
      result.add(
        SharedNote(
          link,
          path: path,
          newer: path != null && here[path] != link.source,
        ),
      );
    }
    await _remember({
      for (final note in result)
        if (note.link.open)
          note.link.id:
              places[note.link.id] ??
              // In the trash, but still open to others.
              state[note.link.id] ??
              SharedPlace(note.link.name),
    });
    return result;
  }

  Future<(Uint8List, String)> _pdfOf(
    String path,
    void Function(double done)? onProgress,
    bool Function()? cancelled,
  ) async {
    final store = await openStore();
    final bytes = await store.read(clean(path));
    if (bytes == null) {
      throw const ShareProblem('Das Notizbuch ist nicht auf diesem Gerät.');
    }
    final file = NoteFile(bytes);
    if (file.isEncrypted()) {
      throw const ShareProblem(
        'Dieses Notizbuch ist mit einem Passwort geschützt und wird deshalb '
        'nicht geteilt.',
      );
    }
    final note = file.load();
    if (note == null) {
      throw const ShareProblem('Das Notizbuch ließ sich nicht lesen.');
    }
    final count = note.getPages(true).length;
    var drawn = 0;
    await store.data.create(recursive: true);
    final folder = await store.data.createTemp('teilen');
    try {
      final target = File('${folder.path}/heft.pdf');
      await draw(note, target, () async {
        if (cancelled?.call() ?? false) throw const ShareCancelled();
        if (count > 0) onProgress?.call(++drawn / count);
      });
      return (await target.readAsBytes(), await md5OfNote(bytes));
    } finally {
      await folder.delete(recursive: true);
    }
  }

  /// Makes a link that everybody can open. Until the very end nobody else sees
  /// the copy, and if something goes wrong on the way it is removed again.
  Future<SharedNote> share(
    String path, {
    void Function(double done)? onProgress,
    bool Function()? cancelled,
  }) async {
    path = clean(path);
    final links = _links;
    final (pdf, source) = await _pdfOf(path, onProgress, cancelled);
    final id = await links.put(
      '${titleOf(path)}.pdf',
      pdf,
      note: keyOf(path),
      source: source,
    );
    try {
      if (cancelled?.call() ?? false) throw const ShareCancelled();
      final link = await links.open(id);
      await _remember({...state, id: SharedPlace(path)});
      return SharedNote(link, path: path);
    } catch (error, stackTrace) {
      try {
        await links.close(id);
      } catch (_) {
        // Perhaps it is public by now, without anybody having seen the link.
        throw const ShareProblem(
          'Die Verbindung ist mittendrin abgerissen. Sieh gleich noch einmal '
          'nach, ob das Notizbuch als geteilt erscheint.',
        );
      }
      if (error is HttpException) {
        talker.warning('Teilen', error, stackTrace);
        throw const ShareProblem(
          'Google hat den Link abgelehnt. Bei Konten einer Schule oder Firma '
          'ist das Teilen nach außen oft gesperrt.',
        );
      }
      rethrow;
    }
  }

  /// Puts the present state of the notebook behind the same link.
  Future<void> update(
    SharedNote shared, {
    void Function(double done)? onProgress,
    bool Function()? cancelled,
  }) async {
    final path = shared.path!;
    final links = _links;
    final (pdf, source) = await _pdfOf(path, onProgress, cancelled);
    if (cancelled?.call() ?? false) throw const ShareCancelled();
    await links.replace(shared.link, pdf, source);
  }

  /// The link stops working for everybody. The notebook stays as it is.
  Future<void> stop(DriveLink link) async {
    await _links.close(link.id);
    await _remember({...state}..remove(link.id));
  }

  @override
  Future<void> close() {
    _moves?.cancel();
    return super.close();
  }
}
