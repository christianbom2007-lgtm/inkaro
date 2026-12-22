import 'dart:async';
import 'dart:io';

import 'package:butterfly/api/file_system.dart';
import 'package:butterfly/services/drive_sync.dart';
import 'package:butterfly/services/logger.dart';
import 'package:butterfly/services/note_export.dart';
import 'package:butterfly/services/obsidian.dart';
import 'package:butterfly/services/trash.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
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

/// Keeps the folder "Inkaro" in the Obsidian vault up to date (on a computer).
class ObsidianSync extends Cubit<ObsidianState> {
  static const _key = 'obsidian_vault';
  static bool get isAvailable =>
      Platform.isWindows || Platform.isLinux || Platform.isMacOS;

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
      Directory(path),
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
      await vault.update(
        store,
        (path) async {
          // An open notebook is still changing. It follows once it is closed.
          if (DriveSync.isOpen(path)) return null;
          final bytes = await store.read(path);
          if (bytes == null) return null;
          final file = NoteFile(bytes);
          final note = file.isEncrypted() ? null : file.load();
          if (note == null) return null;
          return ObsidianNote(await renderPdf(note), typedText(note));
        },
        onError: (path, error) {
          message = '$path konnte nicht nach Obsidian gebracht werden.';
          talker.warning('Obsidian, $path: $error');
        },
      );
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
    _timer = Timer(const Duration(seconds: 45), updateNow);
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
