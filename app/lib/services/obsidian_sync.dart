import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:butterfly/api/file_system.dart';
import 'package:butterfly/models/flashcards.dart';
import 'package:butterfly/services/card_pictures.dart';
import 'package:butterfly/services/drive_sync.dart';
import 'package:butterfly/services/logger.dart';
import 'package:butterfly/services/note_export.dart';
import 'package:butterfly/services/note_map.dart';
import 'package:butterfly/services/obsidian.dart';
import 'package:butterfly/services/terms.dart';
import 'package:butterfly/services/trash.dart';
import 'package:butterfly/services/vault_files.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:lw_sysapi/lw_sysapi.dart' show SystemFileDialogs;
import 'package:shared_preferences/shared_preferences.dart';

class ObsidianState {
  final String? path;
  final bool running;
  final DateTime? lastUpdate;
  final String? message;
  final List<ObsidianTask> tasks;
  const ObsidianState({
    this.path,
    this.running = false,
    this.lastUpdate,
    this.message,
    this.tasks = const [],
  });

  ObsidianState copyWith({
    bool? running,
    DateTime? lastUpdate,
    String? Function()? message,
    List<ObsidianTask>? tasks,
  }) => ObsidianState(
    path: path,
    running: running ?? this.running,
    lastUpdate: lastUpdate ?? this.lastUpdate,
    message: message == null ? this.message : message(),
    tasks: tasks ?? this.tasks,
  );
}

/// What Obsidian shows of a notebook beside its PDF. [between] is awaited after
/// each picture that was drawn.
Future<VaultNote> describeNote(
  String path,
  Uint8List bytes,
  NoteData note, {
  Future<void> Function()? between,
}) async {
  final (cards, _) = await findCards(
    note,
    note.getInfo()?.extra ?? const {},
    dayNumber(DateTime.now()),
  );
  Future<Uint8List> picture(Flashcard card, bool answer) async {
    final image = await drawCard(note, card, answer: answer);
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    await between?.call();
    return png!.buffer.asUint8List();
  }

  return VaultNote(
    pages: typedText(note),
    star: await compute(readStar, (path, bytes)),
    terms: [
      for (final place in termsIn(note, path).meanings)
        (term: cleanTerm(place.term), page: place.pageName),
    ],
    cards: [
      for (final card in cards)
        VaultCard(
          id: card.id,
          look: cardLook(note, card),
          question: card.question,
          draw: () async => (
            question: card.question.isEmpty ? await picture(card, false) : null,
            answer: await picture(card, true),
          ),
        ),
    ],
  );
}

/// Keeps the folder "Inkaro" in the Obsidian vault up to date.
class ObsidianSync extends Cubit<ObsidianState> {
  static const _key = 'obsidian_vault';
  static bool get isComputer =>
      Platform.isWindows || Platform.isLinux || Platform.isMacOS;
  static bool get isAvailable => isComputer || Platform.isAndroid;

  /// Going through a whole vault takes longer on Android.
  static Duration get _pause =>
      isComputer ? const Duration(seconds: 45) : const Duration(minutes: 5);

  /// Asks for the vault. Null if nothing was chosen.
  static Future<String?> pick() =>
      isComputer ? SystemFileDialogs.getDirectoryPath() : PickedVault.pick();

  ObsidianVault? _vault;
  Timer? _timer;

  ObsidianSync() : super(const ObsidianState());

  Future<void> start() async {
    if (!isAvailable) return;
    final path = (await SharedPreferences.getInstance()).getString(_key);
    if (path != null) await _use(path);
  }

  Future<void> choose(String? path) async {
    final prefs = await SharedPreferences.getInstance();
    if (path == null) {
      await prefs.remove(_key);
      _timer?.cancel();
      _vault = null;
      emit(const ObsidianState());
      return;
    }
    await prefs.setString(_key, path);
    await _use(path);
  }

  Future<void> _use(String path) async {
    _vault = ObsidianVault(
      VaultFiles.at(path),
      File('${await getButterflyDirectory()}/Sicherung/obsidian.json'),
    );
    emit(ObsidianState(path: path));
    unawaited(updateNow());
  }

  Future<void> updateNow() async {
    final vault = _vault;
    if (vault == null || state.running) return;
    _timer?.cancel();
    emit(state.copyWith(running: true));
    String? message;
    try {
      final store = await openNoteStore();
      final pictures = await _readPictures();
      final count = await vault.update(
        store,
        (path, target) async {
          // An open notebook is still changing. It follows once it is closed.
          if (DriveSync.isOpen(path)) return null;
          final bytes = await store.read(path);
          if (bytes == null) return null;
          final file = NoteFile(bytes);
          final note = file.isEncrypted() ? null : file.load();
          if (note == null) return null;
          final old = pictures[path];
          final copy = File('${target.path}.alt');
          try {
            final before = old == null
                ? null
                : await vault.vault.onDevice(vault.pdfOf(path), copy);
            pictures[path] = await renderPdf(
              note,
              target,
              before: before == null ? null : (before, old!),
              between: _giveWay,
            );
          } finally {
            if (await copy.exists()) await copy.delete();
          }
          return describeNote(path, bytes, note, between: _giveWay);
        },
        onError: (path, error) {
          message = '$path konnte nicht nach Obsidian gebracht werden.';
          talker.warning('Obsidian, $path: $error');
        },
      );
      if (count > 0) await _keepPictures(pictures);
    } catch (error, stackTrace) {
      message = 'Der Obsidian-Ordner ist gerade nicht erreichbar.';
      talker.warning('Obsidian', error, stackTrace);
    }
    if (isClosed || vault != _vault) return;
    emit(
      state.copyWith(
        running: false,
        lastUpdate: message == null ? DateTime.now() : null,
        message: () => message,
      ),
    );
    await reloadTasks();
    if (isClosed || vault != _vault) return;
    _timer?.cancel();
    _timer = Timer(_pause, updateNow);
  }

  /// Whoever writes meanwhile should not notice: the vault waits until the
  /// open note is closed.
  Future<void> _giveWay() async {
    do {
      await Future<void>.delayed(const Duration(milliseconds: 200));
    } while (DriveSync.anyOpen && !isClosed);
  }

  Future<File> get _pictures async =>
      File('${await getButterflyDirectory()}/Sicherung/obsidian-seiten.json');

  /// Only saves drawing. Without it every page is drawn once more.
  Future<Map<String, NotebookPictures>> _readPictures() async {
    try {
      final json = jsonDecode(await (await _pictures).readAsString()) as Map;
      return {
        for (final MapEntry(:key, :value) in json.entries)
          key as String: ?NotebookPictures.fromJson(value),
      };
    } catch (_) {
      return {};
    }
  }

  Future<void> _keepPictures(Map<String, NotebookPictures> pictures) async {
    final file = await _pictures;
    await file.parent.create(recursive: true);
    await file.writeAsString(
      jsonEncode({
        for (final MapEntry(:key, :value) in pictures.entries)
          key: value.toJson(),
      }),
    );
  }

  Future<void> reloadTasks() async {
    final vault = _vault;
    if (vault == null) return;
    try {
      final tasks = await vault.tasks();
      if (!isClosed && vault == _vault) emit(state.copyWith(tasks: tasks));
    } catch (error, stackTrace) {
      talker.warning('Aufgaben nicht lesbar', error, stackTrace);
    }
  }

  Future<bool> complete(ObsidianTask task) async {
    var done = false;
    try {
      done = await _vault?.complete(task) ?? false;
    } catch (error, stackTrace) {
      talker.error('Aufgabe nicht abgehakt', error, stackTrace);
    }
    await reloadTasks();
    return done;
  }

  @override
  Future<void> close() {
    _timer?.cancel();
    return super.close();
  }
}
