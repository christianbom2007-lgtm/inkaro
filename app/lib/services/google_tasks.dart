import 'dart:async';
import 'dart:convert';
import 'dart:io' show HttpException;

import 'package:butterfly/services/drive_sync.dart';
import 'package:butterfly/services/google_auth.dart';
import 'package:butterfly/services/logger.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:http/http.dart' as http;
import 'package:notiz_sync/notiz_sync.dart';

class GoogleTask {
  final String id, listId, list, title, notes;
  final DateTime? due;
  const GoogleTask({
    required this.id,
    required this.listId,
    required this.list,
    required this.title,
    this.notes = '',
    this.due,
  });
}

typedef TaskListInfo = ({String id, String title});

/// Talks to Google Tasks.
class GoogleTasksApi {
  final http.Client client;
  final Future<String> Function({bool refresh}) token;
  const GoogleTasksApi(this.client, this.token);

  Future<Map<String, dynamic>> _send(
    String method,
    String path, {
    Map<String, String>? query,
    Object? body,
  }) async {
    final uri = Uri.https('tasks.googleapis.com', '/tasks/v1/$path', query);
    for (var attempt = 0; ; attempt++) {
      final request = http.Request(method, uri)
        ..headers['authorization'] =
            'Bearer ${await token(refresh: attempt > 0)}';
      if (body != null) {
        request
          ..headers['content-type'] = 'application/json; charset=utf-8'
          ..body = jsonEncode(body);
      }
      final http.Response response;
      try {
        response = await http.Response.fromStream(await client.send(request))
            .timeout(const Duration(seconds: 30));
      } catch (error) {
        throw RemoteUnavailableException('Google nicht erreichbar: $error');
      }
      if (response.statusCode == 401 && attempt == 0) continue;
      if (response.statusCode == 401) {
        throw const RemoteAuthException('Anmeldung abgelaufen');
      }
      if (response.statusCode == 403 &&
          (response.body.contains('accessNotConfigured') ||
              response.body.contains('SERVICE_DISABLED'))) {
        throw const HttpException(
          'Im Google-Projekt ist die „Google Tasks API“ noch nicht '
          'eingeschaltet.',
        );
      }
      if (response.statusCode >= 300) {
        throw RemoteUnavailableException(
          'Google Tasks meldet ${response.statusCode}',
        );
      }
      if (response.body.isEmpty) return const {};
      return jsonDecode(utf8.decode(response.bodyBytes))
          as Map<String, dynamic>;
    }
  }

  /// All pages of an answer that comes in parts.
  Future<List<Map<String, dynamic>>> _all(
    String path, [
    Map<String, String> query = const {},
  ]) async {
    final result = <Map<String, dynamic>>[];
    String? page;
    do {
      final json = await _send(
        'GET',
        path,
        query: {...query, 'maxResults': '100', 'pageToken': ?page},
      );
      result.addAll(
        (json['items'] as List? ?? const []).cast<Map<String, dynamic>>(),
      );
      page = json['nextPageToken'] as String?;
    } while (page != null);
    return result;
  }

  Future<List<TaskListInfo>> lists() async => [
    for (final e in await _all('users/@me/lists'))
      (id: e['id'] as String, title: e['title'] as String? ?? 'Aufgaben'),
  ];

  Future<List<GoogleTask>> open(TaskListInfo list) async => [
    for (final e in await _all('lists/${list.id}/tasks', const {
      'showCompleted': 'false',
    }))
      if ((e['title'] as String? ?? '').trim().isNotEmpty)
        GoogleTask(
          id: e['id'] as String,
          listId: list.id,
          list: list.title,
          title: e['title'] as String,
          notes: e['notes'] as String? ?? '',
          due: DateTime.tryParse(e['due'] as String? ?? ''),
        ),
  ];

  Future<void> complete(GoogleTask task, {bool done = true}) => _send(
    'PATCH',
    'lists/${task.listId}/tasks/${task.id}',
    body: {
      'status': done ? 'completed' : 'needsAction',
      if (!done) 'completed': null,
    },
  );

  Future<void> update(GoogleTask task) => _send(
    'PATCH',
    'lists/${task.listId}/tasks/${task.id}',
    body: {'title': task.title, 'notes': task.notes, 'due': _day(task.due)},
  );

  Future<void> delete(GoogleTask task) =>
      _send('DELETE', 'lists/${task.listId}/tasks/${task.id}');

  /// Google keeps only the day.
  static String? _day(DateTime? due) => due == null
      ? null
      : DateTime.utc(due.year, due.month, due.day).toIso8601String();

  Future<void> add(
    String listId,
    String title, {
    DateTime? due,
    String notes = '',
  }) => _send(
    'POST',
    'lists/$listId/tasks',
    body: {
      'title': title,
      if (due != null) 'due': _day(due),
      if (notes.isNotEmpty) 'notes': notes,
    },
  );
}

class GoogleTasksState {
  final bool connected, loading;
  final List<TaskListInfo> lists;
  final List<GoogleTask> tasks;
  final String? message;
  const GoogleTasksState({
    this.connected = false,
    this.loading = false,
    this.lists = const [],
    this.tasks = const [],
    this.message,
  });

  GoogleTasksState copyWith({
    bool? loading,
    List<TaskListInfo>? lists,
    List<GoogleTask>? tasks,
    String? Function()? message,
  }) => GoogleTasksState(
    connected: connected,
    loading: loading ?? this.loading,
    lists: lists ?? this.lists,
    tasks: tasks ?? this.tasks,
    message: message == null ? this.message : message(),
  );
}

/// The open tasks from Google, kept fresh while the app runs. Signed in
/// separately from Google Drive, because Google asks for more trust here.
class GoogleTasks extends Cubit<GoogleTasksState> {
  static const _token = 'tasks_token';
  final SecretStore secrets;
  final http.Client client;
  final GoogleClient Function() googleClient;
  final Duration interval;

  GoogleTasksApi? _api;
  Timer? _timer;
  Future<void>? _loading;
  final _known = Completer<bool>();

  /// Whether it could be found out if somebody is signed in.
  Future<bool> get known => _known.future;

  GoogleTasks({
    required this.secrets,
    required this.client,
    required this.googleClient,
    this.interval = const Duration(minutes: 3),
  }) : super(const GoogleTasksState());

  GoogleAuth _auth() => GoogleAuth(
    googleClient: googleClient(),
    client: client,
    access: GoogleAuth.tasksScope,
  );

  Future<void> start() async {
    try {
      final token = await secrets.read(_token);
      if (token != null) _connect(GoogleAccount('', token), _auth());
      _known.complete(true);
    } catch (error, stackTrace) {
      talker.warning('Google Tasks', error, stackTrace);
      if (!_known.isCompleted) _known.complete(false);
    }
  }

  Future<void> signIn(
    Future<bool> Function(Uri url) open, {
    Future<void>? cancelled,
  }) async {
    final auth = _auth();
    final account = await auth.signIn(open, cancelled: cancelled);
    await secrets.write(_token, account.refreshToken);
    _connect(account, auth);
  }

  Future<void> signOut() async {
    _timer?.cancel();
    _api = null;
    _answer = const [];
    _expected.clear();
    await secrets.write(_token, null);
    if (!isClosed) emit(const GoogleTasksState());
  }

  void _connect(GoogleAccount account, GoogleAuth auth) {
    _api = GoogleTasksApi(
      client,
      ({bool refresh = false}) => auth.token(account, refresh: refresh),
    );
    emit(const GoogleTasksState(connected: true));
    unawaited(reload());
  }

  Future<void> reload() => _loading ??= _reload().whenComplete(() {
    _loading = null;
  });

  Future<void> _reload() async {
    final api = _api;
    if (api == null) return;
    _timer?.cancel();
    emit(state.copyWith(loading: true));
    String? message;
    var lists = state.lists;
    var tasks = _answer;
    try {
      lists = await api.lists();
      tasks = [for (final list in lists) ...await api.open(list)];
      tasks.sort((a, b) {
        if (a.due == null || b.due == null) {
          return (a.due == null ? 1 : 0) - (b.due == null ? 1 : 0);
        }
        return a.due!.compareTo(b.due!);
      });
    } on RemoteAuthException {
      message = 'Bitte melde dich für Google Tasks neu an.';
    } catch (error, stackTrace) {
      talker.warning('Google Tasks', error, stackTrace);
      message = error is HttpException
          ? error.message
          : 'Google Tasks ist gerade nicht erreichbar.';
    }
    if (isClosed || api != _api) return;
    _answer = tasks;
    emit(
      state.copyWith(
        loading: false,
        lists: lists,
        tasks: _shown(),
        message: () => message,
      ),
    );
    _schedule();
  }

  void _schedule() => _timer = Timer(interval, () {
    // Nobody sees the list while the app is in the background.
    final shown = switch (WidgetsBinding.instance.lifecycleState) {
      AppLifecycleState.paused || AppLifecycleState.hidden => false,
      _ => true,
    };
    shown ? unawaited(reload()) : _schedule();
  });

  /// Shows [expected] at once and takes it back if Google does not answer.
  Future<bool> _change(
    Future<void> Function(GoogleTasksApi api) action, [
    List<GoogleTask> Function(List<GoogleTask> tasks)? expected,
  ]) async {
    final api = _api;
    if (api == null) return false;
    var done = false;
    if (expected != null) {
      _expected.add(expected);
      emit(state.copyWith(tasks: expected(state.tasks)));
    }
    try {
      await action(api);
      done = true;
    } catch (error, stackTrace) {
      talker.warning('Google Tasks', error, stackTrace);
    }
    // An answer that is already on its way does not know the change yet.
    await _loading;
    _expected.remove(expected);
    if (!done && !isClosed) emit(state.copyWith(tasks: _shown()));
    await reload();
    return done;
  }

  /// What Google said last, and the changes it does not know yet.
  List<GoogleTask> _answer = const [];
  final _expected = <List<GoogleTask> Function(List<GoogleTask> tasks)>[];

  List<GoogleTask> _shown() =>
      _expected.fold(_answer, (tasks, change) => change(tasks));

  Future<bool> complete(GoogleTask task, {bool done = true}) => _change(
    (api) => api.complete(task, done: done),
    (tasks) => [...tasks.where((e) => e.id != task.id), if (!done) task],
  );

  Future<bool> update(GoogleTask task) => _change(
    (api) => api.update(task),
    (tasks) => [for (final e in tasks) e.id == task.id ? task : e],
  );

  Future<bool> delete(GoogleTask task) => _change(
    (api) => api.delete(task),
    (tasks) => tasks.where((e) => e.id != task.id).toList(),
  );

  Future<bool> add(
    String title, {
    String? listId,
    DateTime? due,
    String notes = '',
  }) {
    final list =
        state.lists.where((e) => e.id == listId).firstOrNull ??
        state.lists.firstOrNull;
    final id = list?.id ?? '@default';
    return _change(
      (api) => api.add(id, title, due: due, notes: notes),
      (tasks) => [
        ...tasks,
        // Without a number, because Google has not given one yet.
        GoogleTask(
          id: '',
          listId: id,
          list: list?.title ?? 'Google',
          title: title,
          notes: notes,
          due: due,
        ),
      ],
    );
  }

  @override
  Future<void> close() {
    _timer?.cancel();
    return super.close();
  }
}
