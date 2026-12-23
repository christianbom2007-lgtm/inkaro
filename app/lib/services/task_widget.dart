import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'package:butterfly/cubits/settings.dart';
import 'package:butterfly/models/own_event.dart';
import 'package:butterfly/services/all_events.dart';
import 'package:butterfly/services/drive_sync.dart';
import 'package:butterfly/services/google_calendar.dart';
import 'package:butterfly/services/other_calendars.dart';
import 'package:butterfly/services/own_events.dart';
import 'package:butterfly/services/google_tasks.dart';
import 'package:butterfly/services/logger.dart';
import 'package:butterfly/services/own_tasks.dart';
import 'package:butterfly/services/task_text.dart';
import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart' show kIsWeb, listEquals;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:lw_file_system/lw_file_system.dart';

/// Connects the tasks with the widget on the Android home screen.
///
/// The widget shows what [_show] hands over. What the person does there waits
/// in a list on the Android side until [_apply] has carried it out, so nothing
/// gets lost without a network or while the app is closed.
class TaskWidget {
  static const _channel = MethodChannel('inkaro/aufgaben');
  static bool get isAvailable => !kIsWeb && Platform.isAndroid;

  final OwnTasks own;
  final GoogleTasks google;
  final _listening = <StreamSubscription<void>>[];
  Future<void>? _applying;

  TaskWidget(this.own, this.google);

  Future<void> start() async {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'changed') await refresh();
    });
    _listening
      ..add(own.stream.listen((_) => _show()))
      ..add(google.stream.listen((_) => _show()));
    await _apply();
    await _show();
  }

  void dispose() {
    for (final e in _listening) {
      unawaited(e.cancel());
    }
  }

  /// Carries out what was done in the widget and fetches what is new.
  Future<void> refresh() async {
    // The other part of the app may have changed them.
    await own.load();
    await _apply();
    if (google.state.connected) await google.reload();
    await _show();
  }

  Future<void> _apply() =>
      _applying ??= _applyAll().whenComplete(() => _applying = null);

  Future<void> _applyAll() async {
    try {
      // Otherwise a task for Google could end up on this device.
      if (!await google.known) return;
      final text = await _channel.invokeMethod<String>('take');
      final actions = (jsonDecode(text ?? '[]') as List)
          .cast<Map<String, dynamic>>();
      for (final action in actions) {
        final done = await applyTaskAction(action, own, google);
        await _channel.invokeMethod(done ? 'settle' : 'later', action['key']);
      }
    } catch (error, stackTrace) {
      talker.warning('Aufgaben-Widget', error, stackTrace);
    }
  }

  Future<void> _show() async {
    try {
      await _channel.invokeMethod('show', {
        'tasks': jsonEncode(widgetTasks(own.state.open, google.state.tasks)),
        'google': google.state.connected,
        // Nothing to say yet while the first answer is on its way.
        'known': !google.state.connected || google.state.lists.isNotEmpty,
      });
    } catch (error, stackTrace) {
      talker.warning('Aufgaben-Widget', error, stackTrace);
    }
  }

  /// Hands the next events over to the other widget.
  static Future<void> showDay(List<CalendarEvent> events) async {
    try {
      await _channel.invokeMethod('day', jsonEncode(widgetEvents(events)));
    } catch (error, stackTrace) {
      talker.warning('Kalender-Widget', error, stackTrace);
    }
  }

  /// Opens the settings of the widget, such as how much shines through.
  static Future<void> settings() => _channel.invokeMethod('settings');

  /// Hands the notebooks over that were opened last.
  static Future<void> showRecent(List<AssetLocation> history) async {
    try {
      await _channel.invokeMethod('recent', jsonEncode(widgetNotes(history)));
    } catch (error, stackTrace) {
      talker.warning('Zuletzt-Widget', error, stackTrace);
    }
  }

  /// Asks Android to put the widget on the home screen.
  static Future<bool> pin([HomeWidget widget = HomeWidget.tasks]) async =>
      await _channel.invokeMethod<bool>('pin', widget.id) ?? false;
}

/// The widgets for the Android home screen.
enum HomeWidget {
  tasks(null, 'Aufgaben', 'Abhaken und neue notieren'),
  day('day', 'Kalender', 'Die nächsten Termine als Liste'),
  month('month', 'Monat', 'Ein Punkt an jedem Tag mit Terminen'),
  countdown('countdown', 'Nächste Klausur', 'Wie viele Tage noch bleiben'),
  start('start', 'Schnellstart', 'Notizbuch, Tagesseite und Suche'),
  recent('recent', 'Zuletzt geöffnet', 'Mit einem Tipp weiterschreiben');

  /// The name on the Android side.
  final String? id;
  final String label, text;
  const HomeWidget(this.id, this.label, this.text);
}

/// The notebooks as the widget shows them.
List<Map<String, String>> widgetNotes(List<AssetLocation> history) => [
  for (final e
      in history
          .where((e) => e.remote.isEmpty && !e.absolute && e.path.isNotEmpty)
          .take(5))
    {
      'path': e.path,
      'name': e.path.split('/').last.replaceFirst(RegExp(r'\.t?bfly$'), ''),
    },
];

String googleKey(GoogleTask task) =>
    'google:${jsonEncode([task.listId, task.id])}';

/// The due ones first. The words for the day are chosen on the Android side,
/// because they change at midnight without the app.
List<Map<String, String>> widgetTasks(
  List<OwnTask> own,
  List<GoogleTask> google,
) {
  final tasks = [
    for (final e in own)
      (
        key: 'own:${e.id}',
        title: e.title,
        due: e.due,
        list: '',
        notes: e.notes,
      ),
    for (final e in google)
      if (e.id.isNotEmpty)
        (
          key: googleKey(e),
          title: e.title,
          due: e.due,
          list: e.list,
          notes: e.notes,
        ),
  ];
  final late = DateTime(9999);
  mergeSort(tasks, compare: (a, b) => (a.due ?? late).compareTo(b.due ?? late));
  return [
    for (final e in tasks)
      {
        'id': e.key,
        'title': e.title,
        'list': e.list,
        'notes': e.notes,
        if (e.due != null) 'due': _day(e.due!),
      },
  ];
}

/// How far ahead the widget knows. It lasts that long without the app.
const widgetDays = 60;

/// The events as the widget shows them. It leaves out by itself what is over.
List<Map<String, Object>> widgetEvents(List<CalendarEvent> events) {
  String clock(DateTime time) =>
      '${'${time.hour}'.padLeft(2, '0')}:${'${time.minute}'.padLeft(2, '0')}';
  final sorted = [...events]..sort((a, b) => a.start.compareTo(b.start));
  return [
    // More does not fit through the way to the home screen.
    for (final e in sorted.take(200))
      {
        'title': e.title,
        'place': e.place,
        'day': _day(e.start),
        'start': e.start.millisecondsSinceEpoch,
        'end': e.end.millisecondsSinceEpoch,
        if (!e.allDay) 'from': clock(e.start),
        if (!e.allDay && e.end.isAfter(e.start)) 'to': clock(e.end),
        'color': (e.color ?? const Color(0xFF9DBAFF)).toARGB32().toSigned(32),
        if (e.own?.kind == EventKind.deadline) 'deadline': true,
      },
  ];
}

String _day(DateTime due) =>
    DateTime(due.year, due.month, due.day).toIso8601String().substring(0, 10);

/// Whether it is done for good. False means to try it again later.
Future<bool> applyTaskAction(
  Map<String, dynamic> action,
  OwnTasks own,
  GoogleTasks google,
) async {
  final id = action['id'] as String? ?? '';
  final what = action['do'] as String? ?? 'done';
  final title = (action['title'] as String? ?? '').trim();
  final due = DateTime.tryParse(action['due'] as String? ?? '');
  final notes = action['notes'] as String? ?? '';
  if (what == 'add') {
    if (title.isEmpty) return true;
    final typed = due == null ? parseTaskText(title, DateTime.now()) : null;
    final name = typed?.title ?? title, day = typed?.due ?? due;
    if (google.state.connected) {
      return google.add(name, due: day, notes: notes);
    }
    await own.add(name, due: day, notes: notes);
    return true;
  }
  if (id.startsWith('own:')) {
    final key = id.substring(4);
    switch (what) {
      case 'edit' when title.isNotEmpty:
        // Not one that was ticked off in the app in the meantime.
        if (own.state.open.any((e) => e.id == key)) {
          await own.put(OwnTask(key, title, due: due, notes: notes));
        }
      case 'delete':
        await own.remove(key);
      case 'done':
        await own.complete(key);
    }
    return true;
  }
  if (!id.startsWith('google:')) return true;
  // Signed out in the meantime: the task is no longer shown anyway.
  if (!google.state.connected) return true;
  final [listId as String, taskId as String] =
      jsonDecode(id.substring(7)) as List;
  final task = GoogleTask(
    id: taskId,
    listId: listId,
    list: '',
    title: title,
    notes: notes,
    due: due,
  );
  switch (what) {
    case 'edit' when title.isNotEmpty:
      return google.update(task);
    case 'delete':
      return google.delete(task);
    case 'done':
      if (!await google.complete(task)) return false;
      if (title.isNotEmpty) await own.remember(id, title);
  }
  return true;
}

/// Android starts this without a window when the widget was used while the app
/// is closed.
@pragma('vm:entry-point')
Future<void> widgetMain() async {
  WidgetsFlutterBinding.ensureInitialized();
  DartPluginRegistrant.ensureInitialized();
  final drive = DriveSync();
  final own = OwnTasks();
  final google = GoogleTasks(
    secrets: drive.secrets,
    client: drive.client,
    googleClient: () => drive.googleClient,
  );
  final widget = TaskWidget(own, google);
  try {
    await own.load();
    await google.start();
    await widget.refresh().timeout(const Duration(minutes: 2));
  } finally {
    await TaskWidget._channel.invokeMethod('finished');
  }
}

/// Keeps the widget on the home screen up to date while the app runs.
class TaskWidgetLink extends StatefulWidget {
  final Widget child;
  const TaskWidgetLink({super.key, required this.child});

  @override
  State<TaskWidgetLink> createState() => _TaskWidgetLinkState();
}

class _TaskWidgetLinkState extends State<TaskWidgetLink> {
  TaskWidget? _widget;

  @override
  void initState() {
    super.initState();
    if (TaskWidget.isAvailable) unawaited(_start());
  }

  Future<void> _start() async {
    final own = context.read<OwnTasks>();
    final widget = TaskWidget(own, context.read<GoogleTasks>());
    // The widget must not show an empty list for a moment.
    await own.load();
    if (!mounted) return;
    _widget = widget;
    final events = context.read<OwnEvents>();
    final google = context.read<GoogleCalendar>();
    final others = context.read<OtherCalendars>();
    final settings = context.read<SettingsCubit>();
    List<AssetLocation>? shown;
    void showRecent(List<AssetLocation> history) {
      if (listEquals(shown, history)) return;
      shown = history;
      unawaited(TaskWidget.showRecent(history));
    }

    void show() {
      _soon?.cancel();
      _soon = Timer(const Duration(seconds: 1), () {
        // An empty list would only mean that nothing is read yet.
        if (!events.state.loaded) return;
        final today = dayOf(DateTime.now());
        unawaited(
          TaskWidget.showDay(
            gatherEvents(
              today,
              today.add(const Duration(days: widgetDays)),
              own: events.state,
              google: google.state,
              others: others.state,
            ),
          ),
        );
      });
    }

    _calendars = [
      events.stream.listen((_) => show()),
      google.stream.listen((_) => show()),
      others.stream.listen((_) => show()),
      settings.stream.listen((state) => showRecent(state.history)),
    ];
    show();
    showRecent(settings.state.history);
    await widget.start();
  }

  List<StreamSubscription<void>> _calendars = const [];
  Timer? _soon;

  @override
  void dispose() {
    _soon?.cancel();
    for (final e in _calendars) {
      unawaited(e.cancel());
    }
    _widget?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
