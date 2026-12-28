import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:butterfly/services/chapters.dart';
import 'package:butterfly/services/drive_sync.dart';
import 'package:butterfly/services/logger.dart';
import 'package:butterfly/services/trash.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:notiz_sync/notiz_sync.dart';

class ClaudeChaptersState {
  /// Whether there is a document to read from.
  final bool found;
  final Map<String, List<ChapterLine>> notes;

  /// Names that somebody removed or took over, on this device.
  final Map<String, Set<String>> hidden;
  const ClaudeChaptersState({
    this.found = false,
    this.notes = const {},
    this.hidden = const {},
  });
}

/// Chapters that Claude chose, read from one document in Google Drive.
///
/// Claude may read the notes there but not change them, and the app sees only
/// files it made itself. So the app makes a document, Claude writes into it, and
/// the app shows what it says next to the chapters of the notebook. The notebook
/// stays as it is until somebody takes a chapter over.
class ClaudeChapters extends Cubit<ClaudeChaptersState> {
  static const title = 'Inkaro Kapitel', mark = 'inkarokapitel';

  final DriveSync drive;
  final Duration pause;
  final Future<LocalStore> Function() openStore;

  ClaudeChapters(
    this.drive, {
    this.pause = const Duration(minutes: 2),
    this.openStore = openNoteStore,
  }) : super(const ClaudeChaptersState());

  StreamSubscription<DriveState>? _syncs;
  String? _version, _account;
  final _sinceLook = Stopwatch();
  Future<void>? _running;

  bool get possible => drive.googleRemote() != null;

  /// Notes without their ending, in lower case as Windows sees them.
  static String _key(String path) => path
      .split('/')
      .where((e) => e.isNotEmpty)
      .join('/')
      .replaceFirst(RegExp(r'\.bfly$', caseSensitive: false), '')
      .toLowerCase();

  List<ChapterLine> of(String path) {
    final key = _key(path), hidden = state.hidden[key] ?? const {};
    return [
      for (final line in state.notes[key] ?? const <ChapterLine>[])
        if (!hidden.contains(line.name)) line,
    ];
  }

  static final _note = RegExp(r'^\s*Notizbuch:\s*(.+?)\s*$');

  static Map<String, List<ChapterLine>> parse(String text) {
    final parts = <String, StringBuffer>{};
    StringBuffer? part;
    for (final line in const LineSplitter().convert(text)) {
      if (_note.firstMatch(line) case final match?) {
        part = parts[_key(match[1]!)] = StringBuffer();
      } else {
        part?.writeln(line);
      }
    }
    return {
      for (final MapEntry(:key, :value) in parts.entries)
        key: parseChapters('$value'),
    };
  }

  /// What was read last is there at once, also without a connection.
  Future<void> start() async {
    try {
      final file = await _file();
      if (await file.exists()) {
        final json = jsonDecode(await file.readAsString()) as Map;
        final text = json['text'] as String?;
        if (isClosed) return;
        _account = json['account'] as String?;
        emit(
          ClaudeChaptersState(
            found: text != null,
            notes: parse(_text = text ?? ''),
            hidden: {
              for (final MapEntry(:key, :value)
                  in (json['hidden'] as Map? ?? {}).entries)
                key as String: {...(value as List).cast<String>()},
            },
          ),
        );
      }
    } catch (error, stackTrace) {
      talker.warning('Kapitel von Claude', error, stackTrace);
    }
    if (isClosed) return;
    _syncs = drive.stream
        .where((e) => e.status == DriveStatus.idle)
        .listen((_) => unawaited(look()));
  }

  String _text = '';

  Future<File> _file() async =>
      File('${(await openStore()).data.path}/kapitel-von-claude.json');

  Future<void> _save() async {
    try {
      final file = await _file();
      await file.parent.create(recursive: true);
      await file.writeAsString(
        jsonEncode({
          'account': _account,
          'text': state.found ? _text : null,
          'hidden': {
            for (final MapEntry(:key, :value) in state.hidden.entries)
              key: [...value],
          },
        }),
      );
    } on FileSystemException catch (error, stackTrace) {
      talker.warning('Kapitel von Claude merken', error, stackTrace);
    }
  }

  /// Looks for news, but not each time the sync has a look.
  Future<void> look() {
    if (_sinceLook.isRunning && _sinceLook.elapsed < pause) {
      return _running ?? Future.value();
    }
    return _running ??= _look().whenComplete(() => _running = null);
  }

  Future<void> _look() async {
    final remote = drive.googleRemote();
    if (remote == null || isClosed) return;
    _sinceLook
      ..reset()
      ..start();
    try {
      final account = drive.state.email;
      final document = await remote.findDocument(mark);
      if (isClosed) return;
      if (document == null) {
        // Another account, or the document was thrown away.
        if (!state.found) return;
        _version = null;
        _text = '';
        emit(ClaudeChaptersState(hidden: state.hidden));
        return await _save();
      }
      if (state.found && document.version == _version && account == _account) {
        return;
      }
      final text = await remote.readDocument(document.id);
      if (isClosed) return;
      _version = document.version;
      _account = account;
      _text = text;
      emit(
        ClaudeChaptersState(
          found: true,
          notes: parse(text),
          hidden: state.hidden,
        ),
      );
      await _save();
    } on RemoteUnavailableException {
      // The next sync tries again.
    } on RemoteAuthException {
      // The sync already says so.
    } catch (error, stackTrace) {
      talker.warning('Kapitel von Claude', error, stackTrace);
    }
  }

  /// Makes the document. False if that did not work.
  Future<bool> create() async {
    final remote = drive.googleRemote();
    if (remote == null) return false;
    try {
      if (await remote.findDocument(mark) == null) {
        await remote.createDocument(mark, title);
      }
      await _running;
      await (_running = _look().whenComplete(() => _running = null));
      return state.found;
    } catch (error, stackTrace) {
      talker.warning('Kapitel von Claude anlegen', error, stackTrace);
      return false;
    }
  }

  Future<void> hide(String path, String name) async {
    final key = _key(path);
    emit(
      ClaudeChaptersState(
        found: state.found,
        notes: state.notes,
        hidden: {
          ...state.hidden,
          key: {...?state.hidden[key], name},
        },
      ),
    );
    await _save();
  }

  @override
  Future<void> close() {
    unawaited(_syncs?.cancel());
    return super.close();
  }
}
