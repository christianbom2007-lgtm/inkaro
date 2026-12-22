import 'dart:convert';

import 'package:butterfly/services/logger.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:shared_preferences/shared_preferences.dart';

class OwnTask {
  final String id, title, notes;
  final DateTime? due;
  const OwnTask(this.id, this.title, {this.due, this.notes = ''});

  OwnTask.fromJson(Map<String, dynamic> json)
    : id = json['id'] as String,
      title = json['title'] as String,
      notes = json['notes'] as String? ?? '',
      due = DateTime.tryParse(json['due'] as String? ?? '');

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    if (notes.isNotEmpty) 'notes': notes,
    if (due != null) 'due': due!.toIso8601String(),
  };
}

/// Something that was ticked off today, wherever it is kept.
class DoneTask {
  final String key, title;
  final DateTime at;

  /// Everything about it, if it was a task of this device.
  final OwnTask? own;
  const DoneTask(this.key, this.title, this.at, [this.own]);

  Map<String, dynamic> toJson() => {
    'key': key,
    'title': title,
    'at': at.toIso8601String(),
    if (own != null) 'own': own!.toJson(),
  };
}

class OwnTasksState {
  final List<OwnTask> open;
  final List<DoneTask> done;
  const OwnTasksState([this.open = const [], this.done = const []]);
}

/// Tasks that only live on this device and need no account. Also remembers what
/// was done today, so that it can be seen and taken back.
class OwnTasks extends Cubit<OwnTasksState> {
  static const _open = 'own_tasks', _done = 'tasks_done';
  final DateTime Function() now;
  OwnTasks({this.now = DateTime.now}) : super(const OwnTasksState());

  Future<void> _last = Future.value();

  Future<void> load() => _change((state) => state);

  /// One change after the other, always on top of what is stored. The widget
  /// changes the same list from a part of the app that runs on its own.
  Future<void> _change(OwnTasksState Function(OwnTasksState state) change) =>
      _last = _last.then((_) async {
        try {
          final prefs = await SharedPreferences.getInstance();
          await prefs.reload();
          List<T> read<T>(
            String key,
            T Function(Map<String, dynamic>) make,
          ) => [
            for (final e in jsonDecode(prefs.getString(key) ?? '[]') as List)
              make(e as Map<String, dynamic>),
          ];
          final today = DateTime(now().year, now().month, now().day);
          final before = OwnTasksState(
            read(_open, OwnTask.fromJson),
            read(
              _done,
              (e) => DoneTask(
                e['key'] as String,
                e['title'] as String,
                DateTime.parse(e['at'] as String),
                e['own'] == null
                    ? null
                    : OwnTask.fromJson(e['own'] as Map<String, dynamic>),
              ),
            ).where((e) => !e.at.isBefore(today)).toList(),
          );
          final after = change(before);
          if (!identical(before, after)) {
            await prefs.setString(_open, jsonEncode(after.open));
            await prefs.setString(_done, jsonEncode(after.done));
          }
          if (!isClosed) emit(after);
        } catch (error, stackTrace) {
          talker.warning('Eigene Aufgaben', error, stackTrace);
        }
      });

  static int _count = 0;

  Future<void> add(String title, {DateTime? due, String notes = ''}) => put(
    OwnTask(
      '${now().microsecondsSinceEpoch}-${_count++}',
      title,
      due: due,
      notes: notes,
    ),
  );

  /// Adds a task, changes it or brings back one that was ticked off.
  Future<void> put(OwnTask task) => _change((state) {
    final open = [...state.open];
    final at = open.indexWhere((e) => e.id == task.id);
    at < 0 ? open.add(task) : open[at] = task;
    return OwnTasksState(
      open,
      state.done.where((e) => e.own?.id != task.id).toList(),
    );
  });

  Future<void> complete(String id) => _change((state) {
    final task = state.open.where((e) => e.id == id).firstOrNull;
    if (task == null) return state;
    return OwnTasksState(state.open.where((e) => e.id != id).toList(), [
      ...state.done,
      DoneTask('own:$id', task.title, now(), task),
    ]);
  });

  Future<void> remove(String id) => _change(
    (state) =>
        OwnTasksState(state.open.where((e) => e.id != id).toList(), state.done),
  );

  /// Something from another place was ticked off.
  Future<void> remember(String key, String title) => _change(
    (state) => OwnTasksState(state.open, [
      ...state.done.where((e) => e.key != key),
      DoneTask(key, title, now()),
    ]),
  );

  Future<void> forget(String key) => _change(
    (state) => OwnTasksState(
      state.open,
      state.done.where((e) => e.key != key).toList(),
    ),
  );
}
