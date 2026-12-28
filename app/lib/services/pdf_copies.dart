import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:butterfly/services/drive_sync.dart';
import 'package:butterfly/services/logger.dart';
import 'package:butterfly/services/note_export.dart';
import 'package:butterfly/services/readable_text.dart';
import 'package:butterfly/services/trash.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:notiz_sync/notiz_sync.dart';
import 'package:shared_preferences/shared_preferences.dart';

class PdfCopiesState {
  final bool on, running;
  final DateTime? lastUpdate;
  final String? message;
  const PdfCopiesState({
    this.on = false,
    this.running = false,
    this.lastUpdate,
    this.message,
  });

  PdfCopiesState copyWith({
    bool? running,
    DateTime? lastUpdate,
    String? Function()? message,
  }) => PdfCopiesState(
    on: on,
    running: running ?? this.running,
    lastUpdate: lastUpdate ?? this.lastUpdate,
    message: message == null ? this.message : message(),
  );
}

/// Puts a PDF and a text of every notebook into the folder "Inkaro PDF" in
/// Google Drive, so that people and programs can read it without this app.
///
/// On unless somebody turned it off. The files belong to the account alone,
/// nothing here ever shares them.
class PdfCopies extends Cubit<PdfCopiesState> {
  static const _key = 'drive_pdfs';

  final DriveSync drive;
  final Duration interval;
  final Future<LocalStore> Function() openStore;

  /// Draws the note into the file. Null if it is encrypted.
  final Future<bool> Function(
    Uint8List note,
    File target,
    Future<void> Function() between,
  )?
  draw;

  /// What the note says. Null if it is encrypted.
  final Future<String?> Function(Uint8List note, String title)? describe;

  PdfCopies(
    this.drive, {
    this.interval = const Duration(minutes: 2),
    this.openStore = openNoteStore,
    this.draw,
    this.describe,
  }) : super(const PdfCopiesState());

  Timer? _timer;
  Future<void>? _running;

  Future<void> start() async {
    final prefs = await SharedPreferences.getInstance();
    if (isClosed || prefs.getBool(_key) == false) return;
    emit(const PdfCopiesState(on: true));
    // The notes themselves come first.
    _schedule(const Duration(seconds: 30));
  }

  Future<void> turn(bool on) async {
    await (await SharedPreferences.getInstance()).setBool(_key, on);
    if (isClosed) return;
    _timer?.cancel();
    emit(PdfCopiesState(on: on));
    if (on) unawaited(updateNow());
  }

  void _schedule([Duration? wait]) {
    _timer?.cancel();
    if (state.on && !isClosed) _timer = Timer(wait ?? interval, updateNow);
  }

  bool get _hidden => switch (WidgetsBinding.instance.lifecycleState) {
    AppLifecycleState.paused || AppLifecycleState.hidden => true,
    _ => false,
  };

  Future<void> updateNow() =>
      _running ??= _update().whenComplete(() => _running = null);

  Future<void> _update() async {
    final remote = drive.pdfRemote();
    // Only after everything has arrived. Otherwise a new device would think
    // that the other notebooks are gone.
    if (!state.on ||
        remote == null ||
        drive.state.status != DriveStatus.idle ||
        drive.state.lastSync == null ||
        DriveSync.anyOpen ||
        _hidden) {
      return _schedule(
        state.lastUpdate == null ? const Duration(seconds: 15) : null,
      );
    }
    String? message;
    try {
      final store = await openStore();
      final folder = Directory('${store.data.path}/pdf');
      await folder.create(recursive: true);
      final notes = {
        for (final MapEntry(key: path, value: hash)
            in (await store.list()).files.entries)
          if (path.toLowerCase().endsWith('.bfly')) path: hash,
      };
      final known = _drawn(store);
      final ready = await _readList(known);
      // The same content again does not have to be asked about.
      final look = 'pdf,md\n${drive.state.email}\n${jsonEncode(notes)}';
      if (ready == look) return;
      var complete = true;
      await DriveCopies(remote, extensions: const ['pdf', 'md']).update(
        notes,
        (path, extension) async {
          if (!isClosed) emit(state.copyWith(running: true));
          final bytes = DriveSync.isOpen(path) ? null : await store.read(path);
          if (bytes == null || !state.on) {
            complete = false;
            return null;
          }
          if (extension == 'md') {
            final text = await (describe ?? _describe)(bytes, _titleOf(path));
            return text == null ? Uint8List(0) : utf8.encode(text);
          }
          final target = File(
            '${folder.path}/${sha1.convert(utf8.encode(path))}.pdf',
          );
          try {
            final drawn = await (draw ?? _draw)(bytes, target, _giveWay);
            return drawn ? await target.readAsBytes() : Uint8List(0);
          } finally {
            if (await target.exists()) await target.delete();
          }
        },
        onError: (path, error) {
          complete = false;
          message = '$path konnte nicht als PDF abgelegt werden.';
          talker.warning('PDF in Drive, $path: $error');
        },
      );
      if (complete) await known.writeAsString(look);
    } on RemoteUnavailableException {
      message = 'Google Drive ist gerade nicht erreichbar.';
    } catch (error, stackTrace) {
      message = 'Die PDFs konnten nicht abgelegt werden.';
      talker.warning('PDF in Drive', error, stackTrace);
    } finally {
      if (!isClosed) {
        emit(
          state.copyWith(
            running: false,
            lastUpdate: message == null ? DateTime.now() : null,
            message: () => message,
          ),
        );
        _schedule();
      }
    }
  }

  static File _drawn(LocalStore store) =>
      File('${store.data.path}/pdf-in-drive.txt');

  static Future<String?> _readList(File file) async {
    try {
      return await file.readAsString();
    } on FileSystemException {
      return null;
    }
  }

  static Future<bool> _draw(
    Uint8List bytes,
    File target,
    Future<void> Function() between,
  ) async {
    final file = NoteFile(bytes);
    final note = file.isEncrypted() ? null : file.load();
    if (note == null) return false;
    await renderPdf(note, target, between: between);
    return true;
  }

  static String _titleOf(String path) => path
      .split('/')
      .last
      .replaceFirst(RegExp(r'\.bfly$', caseSensitive: false), '');

  Future<String?> _describe(Uint8List bytes, String title) async {
    final file = NoteFile(bytes);
    final note = file.isEncrypted() ? null : file.load();
    return note == null
        ? null
        : notebookMarkdown(note, title, between: _giveWay);
  }

  /// Whoever starts to write meanwhile should not notice.
  Future<void> _giveWay() async {
    do {
      await Future<void>.delayed(const Duration(milliseconds: 200));
    } while ((DriveSync.anyOpen || _hidden) && !isClosed);
  }

  @override
  Future<void> close() {
    _timer?.cancel();
    return super.close();
  }
}
