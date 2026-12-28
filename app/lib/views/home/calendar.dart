import 'dart:async';
import 'dart:math';

import 'package:butterfly/dialogs/home_widgets.dart';
import 'package:butterfly/api/file_system.dart';
import 'package:butterfly/api/open.dart';
import 'package:butterfly/cubits/settings.dart';
import 'package:butterfly/dialogs/calendars.dart';
import 'package:butterfly/dialogs/event.dart';
import 'package:butterfly/models/own_event.dart';
import 'package:butterfly/models/repeat.dart';
import 'package:butterfly/services/all_events.dart';
import 'package:butterfly/services/calendar_sheet.dart';
import 'package:butterfly/services/day_page.dart';
import 'package:butterfly/services/favorites.dart';
import 'package:butterfly/services/google_calendar.dart';
import 'package:butterfly/services/google_tasks.dart';
import 'package:butterfly/services/logger.dart';
import 'package:butterfly/services/obsidian_sync.dart';
import 'package:butterfly/services/other_calendars.dart';
import 'package:butterfly/services/own_events.dart';
import 'package:butterfly/services/own_tasks.dart';
import 'package:butterfly/services/task_text.dart';
import 'package:butterfly/services/task_widget.dart';
import 'package:butterfly/views/home/day.dart';
import 'package:butterfly/views/main.dart';
import 'package:butterfly/views/note_links.dart';
import 'package:butterfly/widgets/calendar_pages.dart';
import 'package:butterfly/widgets/feel.dart';
import 'package:butterfly/widgets/motion.dart';
import 'package:butterfly/widgets/symbol.dart';
import 'package:butterfly/widgets/time_grid.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:lw_file_system/lw_file_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

enum CalendarMode {
  day('Tag', PhosphorIconsLight.calendarBlank),
  week('Woche', PhosphorIconsLight.columns),
  month('Monat', PhosphorIconsLight.calendarDots),
  list('Liste', PhosphorIconsLight.listBullets);

  final String label;
  final IconData icon;
  const CalendarMode(this.label, this.icon);

  String get _flag => 'kalender_$name';

  static CalendarMode of(ButterflySettings settings) =>
      values.firstWhere((e) => settings.hasFlag(e._flag), orElse: () => week);

  Map<String, bool> choose() => {
    for (final mode in values) mode._flag: mode == this && mode != week,
  };
}

/// Opens the notebook of an event at the page of its day. The first time it
/// takes the notebook with the same name, or makes a new one.
Future<void> openEventNote(BuildContext context, CalendarEvent event) async {
  final own = context.read<OwnEvents>();
  final messenger = ScaffoldMessenger.of(context);
  final system = context.read<ButterflyFileSystem>().buildDocumentSystem();
  try {
    final known = own.state.notes[event.key]?.path;
    final name = noteNameFor(event.title);
    final paper = Favorites.current.value.paper;
    final files = await noteFiles(system);
    final target = await preparePage(
      system,
      note: name,
      // A notebook that is gone must not be made again under its old name.
      path: known != null && resolveNoteLink(known, files) != null
          ? known
          : null,
      name: dayName(event.start),
      paper: paper,
      build: () => buildEventPage(event, paper),
    );
    if (known != target.path) await own.link(event.key, target.path);
    if (!context.mounted) return;
    ProjectPage.openAt(target.path, target.page);
    await openFile(context, false, AssetLocation.local(target.path));
  } catch (error, stackTrace) {
    talker.error('Notiz zum Termin', error, stackTrace);
    messenger.showSnackBar(
      const SnackBar(content: Text('Die Notiz ließ sich nicht öffnen.')),
    );
  }
}

enum _Answer { note, edit, delete, web }

/// Shows an event and what can be done with it.
Future<void> openEvent(BuildContext context, CalendarEvent event) async {
  final answer = await openDialog<_Answer>(
    context: context,
    builder: (_) => _EventCard(
      event,
      hasNote: context.read<OwnEvents>().state.notes[event.key]?.path != null,
    ),
  );
  if (answer == null || !context.mounted) return;
  switch (answer) {
    case _Answer.note:
      await openEventNote(context, event);
    case _Answer.web:
      await launchUrl(event.link!, mode: LaunchMode.externalApplication);
    case _Answer.edit:
      await changeEvent(context, event);
    case _Answer.delete:
      await changeEvent(context, event, delete: true);
  }
}

void _say(BuildContext context, String text, [VoidCallback? undo]) {
  if (!context.mounted) return;
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(text),
        persist: false,
        action: undo == null
            ? null
            : SnackBarAction(label: 'Rückgängig', onPressed: undo),
      ),
    );
}

/// Writes and tells if that did not work, because then nothing was changed.
Future<bool> _keep(BuildContext context, Future<void> change) async {
  try {
    await change;
    return true;
  } catch (error, stackTrace) {
    talker.error('Termin speichern', error, stackTrace);
    if (context.mounted) _say(context, 'Der Termin ließ sich nicht speichern.');
    return false;
  }
}

enum _Scope { one, following, all }

Future<_Scope?> _askScope(BuildContext context, String title) =>
    openDialog<_Scope>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: const Text('Dieser Termin wiederholt sich.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Abbrechen'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, _Scope.all),
            child: const Text('Alle'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, _Scope.following),
            child: const Text('Ab diesem'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, _Scope.one),
            child: const Text('Nur diesen'),
          ),
        ],
      ),
    );

/// The rule of [event], ending before the day of [start].
OwnEvent _until(OwnEvent event, DateTime start) => event.copyWith(
  repeat: () => event.repeat!.copyWith(
    until: DateTime(start.year, start.month, start.day - 1, 23, 59, 59),
  ),
);

/// Changes, moves or deletes an event of this app. Of a repeated one it asks
/// which days are meant.
Future<void> changeEvent(
  BuildContext context,
  CalendarEvent shown, {
  bool delete = false,
  DateTime? start,
  int? minutes,
}) async {
  final cubit = context.read<OwnEvents>();
  final before = shown.own;
  if (before == null) return;
  final day = wallOf(shown.start);
  var scope = _Scope.all;
  if (before.repeat != null) {
    final answer = await _askScope(
      context,
      delete
          ? 'Welche löschen?'
          : start == null && minutes == null
          ? 'Welche bearbeiten?'
          : 'Welche verschieben?',
    );
    if (answer == null || !context.mounted) return;
    scope = answer;
    // From the first day on means all of them.
    if (scope == _Scope.following && day == before.start) scope = _Scope.all;
  }

  // What stands for the chosen days, before anything about it is changed.
  var event = switch (scope) {
    _Scope.all => before,
    _Scope.one => before.copyWith(
      id: cubit.newId(),
      start: day,
      repeat: () => null,
      skipped: const {},
    ),
    _Scope.following => before.copyWith(id: cubit.newId(), start: day),
  };
  if (start != null) {
    final shift = wallOf(start).difference(day);
    var moved = event.start.add(shift);
    var repeat = event.repeat;
    // All days of the week move by the same number of days.
    final days = DateTime.utc(moved.year, moved.month, moved.day)
        .difference(
          DateTime.utc(event.start.year, event.start.month, event.start.day),
        )
        .inDays;
    if (repeat != null && days % 7 != 0 && repeat.days.isNotEmpty) {
      repeat = Repeat(
        repeat.every,
        interval: repeat.interval,
        days: [for (final (n, d) in repeat.days) (n, (d - 1 + days) % 7 + 1)],
        monthDays: repeat.monthDays,
        months: repeat.months,
        positions: repeat.positions,
        weekStart: repeat.weekStart,
        count: repeat.count,
        until: repeat.until,
      );
    }
    event = event.copyWith(
      start: moved,
      repeat: () => repeat,
      skipped: {
        for (final e in event.skipped)
          if (parseIcsTime(e) case final skipped?)
            dayKey(DateTime(skipped.year, skipped.month, skipped.day + days)),
      },
    );
  }
  if (minutes != null) event = event.copyWith(minutes: minutes);
  if (!delete && start == null && minutes == null) {
    final result = await editEvent(context, event, oneDay: scope == _Scope.one);
    if (result == null || !context.mounted) return;
    delete = result.delete;
    event = result.event ?? event;
  }

  final rest = switch (scope) {
    _Scope.all => null,
    _Scope.one => before.copyWith(skipped: {...before.skipped, dayKey(day)}),
    _Scope.following => _until(before, day),
  };
  final done = await _keep(context, () async {
    if (rest != null || !delete) {
      await cubit.put([?rest, if (!delete) event]);
    } else {
      await cubit.remove(before.id);
    }
    // The notebook belongs to the part that was split off, too.
    final note = cubit.state.notes[shown.key]?.path;
    if (rest != null && !delete && note != null) {
      await cubit.link('own:${event.id}', note);
    }
  }());
  if (!done || !context.mounted) return;
  _say(
    context,
    delete
        ? '„${before.title}“ gelöscht.'
        : start != null
        ? '„${event.title}“ verschoben.'
        : 'Gespeichert.',
    () => unawaited(() async {
      await cubit.put([before]);
      if (rest != null && !delete) await cubit.remove(event.id);
    }()),
  );
}

/// Asks for a new event, beginning at [start].
Future<void> createEvent(
  BuildContext context,
  DateTime start, {
  EventKind kind = EventKind.event,
}) async {
  final cubit = context.read<OwnEvents>();
  final result = await editEvent(
    context,
    OwnEvent(id: cubit.newId(), title: '', start: wallOf(start), kind: kind),
    isNew: true,
  );
  final event = result?.event;
  if (event == null || !context.mounted) return;
  await _keep(context, cubit.put([event]));
}

class _EventCard extends StatelessWidget {
  final CalendarEvent event;
  final bool hasNote;
  const _EventCard(this.event, {required this.hasNote});

  @override
  Widget build(BuildContext context) {
    final colors = ColorScheme.of(context);
    final quiet = TextStyle(color: colors.onSurfaceVariant);
    final own = event.own;
    final sameDay = dayOf(event.start) == dayOf(event.end);
    final lastDay = event.end.subtract(const Duration(days: 1));
    final when = event.allDay
        ? dayOf(lastDay).isAfter(dayOf(event.start))
              ? '${longDay(event.start)} bis ${longDay(lastDay)}'
              : longDay(event.start)
        : '${longDay(event.start)}, ${clockTime(event.start)} bis '
              '${sameDay ? '' : '${longDay(event.end)}, '}'
              '${clockTime(event.end)}';
    Widget line(IconData icon, String text) => Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          PhosphorIcon(icon, size: 20, color: colors.onSurfaceVariant),
          const SizedBox(width: 12),
          Expanded(child: SelectableText(text)),
        ],
      ),
    );
    return AlertDialog(
      title: Row(
        children: [
          Container(
            width: 5,
            height: 28,
            decoration: BoxDecoration(
              color: markOf(context, event),
              borderRadius: BorderRadius.circular(3),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(child: Text(event.title)),
        ],
      ),
      scrollable: true,
      content: SizedBox(
        width: 420,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              own == null || own.kind == EventKind.event
                  ? event.calendar
                  : own.kind.label,
              style: quiet,
            ),
            line(PhosphorIconsLight.clock, when),
            if (own?.repeat != null)
              line(PhosphorIconsLight.repeat, 'Wiederholt sich'),
            if (event.place.isNotEmpty)
              line(PhosphorIconsLight.mapPin, event.place),
            if (own?.notes.isNotEmpty ?? false)
              line(PhosphorIconsLight.textAlignLeft, own!.notes),
            const SizedBox(height: 20),
            FilledButton.tonalIcon(
              onPressed: () => Navigator.pop(context, _Answer.note),
              icon: const PhosphorIcon(PhosphorIconsLight.notebook),
              label: Text(hasNote ? 'Notiz öffnen' : 'Notiz zu diesem Termin'),
            ),
          ],
        ),
      ),
      actions: [
        if (own != null) ...[
          TextButton(
            onPressed: () => Navigator.pop(context, _Answer.delete),
            child: Text('Löschen', style: TextStyle(color: colors.error)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, _Answer.edit),
            child: const Text('Bearbeiten'),
          ),
        ] else if (event.link != null)
          TextButton(
            onPressed: () => Navigator.pop(context, _Answer.web),
            child: const Text('In Google öffnen'),
          ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Schließen'),
        ),
      ],
    );
  }
}

/// Everything that takes place, by day, week, month or as a list.
class CalendarView extends StatefulWidget {
  final DateTime Function() now;
  const CalendarView({super.key, this.now = DateTime.now});

  @override
  State<CalendarView> createState() => _CalendarViewState();
}

class _CalendarViewState extends State<CalendarView>
    with WidgetsBindingObserver {
  late DateTime _now = widget.now();
  late DateTime _day = dayOf(_now);

  /// What lies under the finger while it is not let go.
  DateTime? _passing;

  /// The next view comes from closer or from further away.
  bool _closer = true;
  Timer? _minute;
  final _hours = ValueNotifier<double?>(null);
  final _finder = DayFinder();
  final _area = GlobalKey();

  /// Events by day range, so that a page that is only pushed costs nothing.
  final _gathered = <(DateTime, int), List<CalendarEvent>>{};
  Object? _gatheredFrom;

  static const _listDays = 60;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _minute = Timer.periodic(const Duration(minutes: 1), (_) => _tick());
    unawaited(
      Future.microtask(() {
        if (!mounted) return;
        _ask();
        unawaited(
          context.read<OtherCalendars>().refresh(const Duration(hours: 6)),
        );
      }),
    );
  }

  void _tick() {
    if (mounted) setState(() => _now = widget.now());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _tick();
      _ask();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _minute?.cancel();
    _hours.dispose();
    super.dispose();
  }

  CalendarMode get _mode =>
      CalendarMode.of(context.read<SettingsCubit>().state);

  static DateTime _plus(DateTime day, int days) =>
      DateTime(day.year, day.month, day.day + days);

  /// What is asked for is wider than what is seen. The neighbours have to be
  /// there before somebody pulls them in.
  void _ask() {
    final (from, to) = switch (_mode) {
      CalendarMode.day => (_plus(_day, -2), _plus(_day, 3)),
      CalendarMode.week => (_plus(weekOf(_day), -7), _plus(weekOf(_day), 14)),
      CalendarMode.month => (
        DateTime(_day.year, _day.month - 1),
        DateTime(_day.year, _day.month + 2, 14),
      ),
      CalendarMode.list => (_day, _plus(_day, _listDays)),
    };
    unawaited(context.read<GoogleCalendar>().show(from, to));
  }

  void _go(DateTime day) {
    setState(() {
      _passing = null;
      _day = dayOf(day);
    });
    _ask();
  }

  void _step(int by) => _go(switch (_mode) {
    CalendarMode.day => _plus(_day, by),
    CalendarMode.week => _plus(_day, by * 7),
    // The 31st would jump over a short month.
    CalendarMode.month => DateTime(_day.year, _day.month + by),
    CalendarMode.list => _plus(_day, by * 30),
  });

  void _pass(DateTime day) {
    if (day != _passing) setState(() => _passing = day);
  }

  /// From the month to the week to the day and back, at the day in between the
  /// fingers.
  void _zoom(bool closer, Offset at) {
    const order = [CalendarMode.month, CalendarMode.week, CalendarMode.day];
    final now = order.indexOf(_mode), next = now + (closer ? 1 : -1);
    if (now < 0 || next < 0 || next >= order.length) return;
    unawaited(HapticFeedback.lightImpact());
    _choose(order[next], closer ? _dayAt(at) : null);
  }

  DateTime? _dayAt(Offset at) {
    if (_mode == CalendarMode.month) return _finder.inWeeks(at);
    final box = _area.currentContext?.findRenderObject();
    if (_mode != CalendarMode.week || box is! RenderBox) return null;
    final gutter = MediaQuery.textScalerOf(context).scale(52);
    final x = box.globalToLocal(at).dx - gutter;
    final column = (x / (box.size.width - gutter) * 7).floor();
    return _plus(weekOf(_day), column.clamp(0, 6));
  }

  void _choose(CalendarMode mode, [DateTime? day]) {
    if (mode != _mode) {
      const order = [
        CalendarMode.list,
        CalendarMode.month,
        CalendarMode.week,
        CalendarMode.day,
      ];
      _closer = order.indexOf(mode) > order.indexOf(_mode);
    }
    context.read<SettingsCubit>().setFlags(mode.choose());
    _go(day ?? _day);
  }

  String _title(CalendarMode mode, bool narrow, DateTime day) => switch (mode) {
    CalendarMode.day =>
      narrow
          ? '${longDay(day).substring(0, 2)}, ${day.day}.${day.month}.'
          : '${longDay(day)} ${day.year}',
    CalendarMode.week =>
      narrow
          ? 'KW ${weekNumber(day)}'
          : '${monthName(_plus(weekOf(day), 3))}, Woche ${weekNumber(day)}',
    CalendarMode.month => monthName(day),
    CalendarMode.list => 'Ab ${day.day}. ${monthName(day)}',
  };

  void _drop(Object what, DateTime start) {
    if (what is PlanTask) {
      final cubit = context.read<OwnEvents>();
      final block = OwnEvent(
        id: cubit.newId(),
        title: what.title,
        start: wallOf(start),
        kind: EventKind.block,
      );
      unawaited(
        _keep(context, cubit.put([block])).then((done) {
          if (!done || !mounted) return;
          _say(
            context,
            'Zeit für „${what.title}“ eingeplant.',
            () => unawaited(cubit.remove(block.id)),
          );
        }),
      );
    } else if (what is CalendarEvent && what.start != start) {
      unawaited(changeEvent(context, what, start: start));
    }
  }

  Future<void> _sheet(CalendarMode mode) async {
    final month = mode == CalendarMode.month;
    final (from, to) = month
        ? (DateTime(_day.year, _day.month), DateTime(_day.year, _day.month + 1))
        : (weekOf(_day), _plus(weekOf(_day), 7));
    try {
      final target = await preparePlanner(
        context.read<ButterflyFileSystem>().buildDocumentSystem(),
        _day,
        gatherEvents(
          from,
          to,
          own: context.read<OwnEvents>().state,
          google: context.read<GoogleCalendar>().state,
          others: context.read<OtherCalendars>().state,
        ),
        month: month,
        like: Favorites.current.value.paper,
      );
      if (!mounted) return;
      ProjectPage.openAt(target.path, target.page);
      await openFile(context, false, AssetLocation.local(target.path));
    } catch (error, stackTrace) {
      talker.error('Planer', error, stackTrace);
      if (mounted) _say(context, 'Das Blatt ließ sich nicht anlegen.');
    }
  }

  /// At nine, or at the next full hour if that day is today.
  DateTime get _freeHour => _day == dayOf(_now)
      ? DateTime(_day.year, _day.month, _day.day, min(23, _now.hour + 1))
      : DateTime(_day.year, _day.month, _day.day, 9);

  Widget _bar(CalendarMode mode, double width) {
    final narrow = width < 760;
    // On a phone the views get a line of their own.
    final split = width < 560;
    final modes = SegmentedButton<CalendarMode>(
      showSelectedIcon: false,
      style: const ButtonStyle(visualDensity: VisualDensity.compact),
      segments: [
        for (final e in CalendarMode.values)
          ButtonSegment(
            value: e,
            label: narrow ? null : Text(e.label),
            icon: narrow ? PhosphorIcon(e.icon) : null,
            tooltip: narrow ? e.label : null,
          ),
      ],
      selected: {mode},
      onSelectionChanged: (e) => _choose(e.single),
    );
    final text = Text(
      _title(mode, narrow, _passing ?? _day),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextTheme.of(context).titleLarge,
    );
    final line = Row(
      children: [
        IconButton(
          tooltip: 'Zurück',
          icon: const PhosphorIcon(PhosphorIconsLight.caretLeft),
          onPressed: () => _step(-1),
        ),
        IconButton(
          tooltip: 'Weiter',
          icon: const PhosphorIcon(PhosphorIconsLight.caretRight),
          onPressed: () => _step(1),
        ),
        const SizedBox(width: 4),
        if (_day != dayOf(_now)) ...[
          OutlinedButton(
            onPressed: () => _go(dayOf(_now)),
            child: const Text('Heute'),
          ),
          const SizedBox(width: 12),
        ],
        Expanded(child: text),
        const SizedBox(width: 8),
        if (!split) ...[modes, const SizedBox(width: 8)],
        OriginMenu(
          icon: PhosphorIconsLight.dotsThree,
          tooltip: 'Mehr zum Kalender',
          entries: [
            (
              mode == CalendarMode.month ? 'Monatsblatt' : 'Wochenblatt',
              PhosphorIconsLight.pencilSimpleLine,
              () => unawaited(_sheet(mode)),
            ),
            (
              'Neue Stunde',
              PhosphorIconsLight.graduationCap,
              () => unawaited(
                createEvent(context, _freeHour, kind: EventKind.lesson),
              ),
            ),
            (
              'Klausur oder Frist',
              PhosphorIconsLight.flag,
              () => unawaited(
                createEvent(context, _freeHour, kind: EventKind.deadline),
              ),
            ),
            if (TaskWidget.isAvailable)
              (
                'Widgets für den Startbildschirm',
                PhosphorIconsLight.squaresFour,
                () => unawaited(showHomeWidgets(context)),
              ),
            (
              'Kalender verwalten',
              PhosphorIconsLight.stack,
              () => unawaited(manageCalendars(context)),
            ),
          ],
        ),
        const SizedBox(width: 4),
        Press(
          child: narrow
              ? IconButton.filled(
                  tooltip: 'Neuer Termin',
                  icon: const PhosphorIcon(PhosphorIconsLight.plus),
                  onPressed: () => unawaited(createEvent(context, _freeHour)),
                )
              : FilledButton.icon(
                  onPressed: () => unawaited(createEvent(context, _freeHour)),
                  icon: const PhosphorIcon(PhosphorIconsLight.plus),
                  label: const Text('Termin'),
                ),
        ),
      ],
    );
    return Padding(
      padding: EdgeInsets.fromLTRB(split ? 8 : 28, 0, split ? 8 : 20, 10),
      child: split
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [line, const SizedBox(height: 6), modes],
            )
          : line,
    );
  }

  @override
  Widget build(BuildContext context) {
    final mode = context.select<SettingsCubit, CalendarMode>(
      (e) => CalendarMode.of(e.state),
    );
    final own = context.watch<OwnEvents>().state;
    final google = context.watch<GoogleCalendar>().state;
    final others = context.watch<OtherCalendars>().state;
    final source = (own, google, others);
    if (source != _gatheredFrom || _gathered.length > 80) _gathered.clear();
    _gatheredFrom = source;
    List<CalendarEvent> events(DateTime from, int days) =>
        _gathered[(from, days)] ??= gatherEvents(
          from,
          _plus(from, days),
          own: own,
          google: google,
          others: others,
        );
    final tasks = <DayTask>[
      for (final task in context.watch<OwnTasks>().state.open)
        (title: task.title, due: task.due),
      for (final task in context.watch<GoogleTasks>().state.tasks)
        (title: task.title, due: task.due),
      for (final task in context.watch<ObsidianSync>().state.tasks)
        obsidianTask(task.text),
    ];
    final due = <DateTime, List<String>>{};
    for (final task in tasks) {
      if (task.due case final day?) (due[dayOf(day)] ??= []).add(task.title);
    }
    void open(CalendarEvent event) => unawaited(openEvent(context, event));
    Widget view(bool pinching) => switch (mode) {
      CalendarMode.day || CalendarMode.week => DayPages(
        day: _day,
        days: mode == CalendarMode.day ? 1 : 7,
        locked: pinching,
        onPassing: _pass,
        onDay: _go,
        builder: (from) => TimeGrid(
          days: [
            for (var i = 0; i < (mode == CalendarMode.day ? 1 : 7); i++)
              _plus(from, i),
          ],
          events: events(from, mode == CalendarMode.day ? 1 : 7),
          due: due,
          now: _now,
          hours: _hours,
          onOpen: open,
          onCreate: (start) => unawaited(createEvent(context, start)),
          onDay: (day) => _choose(CalendarMode.day, day),
          onDrop: _drop,
          onResize: (event, minutes) =>
              unawaited(changeEvent(context, event, minutes: minutes)),
        ),
      ),
      CalendarMode.month => Column(
        children: [
          const _WeekDays(),
          Expanded(
            child: EndlessWeeks(
              month: _day,
              locked: pinching,
              finder: _finder,
              onMonth: (month) {
                final today = dayOf(_now);
                _go(
                  month.year == today.year && month.month == today.month
                      ? today
                      : month,
                );
              },
              builder: (from) => _WeekRow(
                month: _day.month,
                from: from,
                events: events(from, 7),
                due: due,
                today: dayOf(_now),
                onOpen: open,
                onDay: (day) => _choose(CalendarMode.day, day),
                onDrop: (what, day) => _drop(
                  what,
                  what is CalendarEvent
                      ? DateTime(
                          day.year,
                          day.month,
                          day.day,
                          what.start.hour,
                          what.start.minute,
                        )
                      : DateTime(day.year, day.month, day.day, 9),
                ),
              ),
            ),
          ),
        ],
      ),
      CalendarMode.list => _Agenda(
        from: _day,
        days: _listDays,
        events: events(_day, _listDays),
        due: due,
        now: _now,
        onOpen: open,
      ),
    };
    return LayoutBuilder(
      builder: (context, size) {
        final plan =
            size.maxWidth >= 980 &&
            tasks.isNotEmpty &&
            mode != CalendarMode.list;
        return Column(
          children: [
            _bar(mode, size.maxWidth),
            if (google.connected && google.message != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(32, 0, 28, 8),
                child: Row(
                  children: [
                    PhosphorIcon(
                      PhosphorIconsLight.cloudSlash,
                      size: 18,
                      color: ColorScheme.of(context).error,
                    ),
                    const SizedBox(width: 10),
                    Expanded(child: Text(google.message!)),
                  ],
                ),
              ),
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(28, 0, 20, 12),
                      child: DayPanel(
                        padding: const EdgeInsets.fromLTRB(4, 6, 6, 0),
                        child: PinchZoom(
                          key: _area,
                          onZoom: _zoom,
                          builder: (context, pinching) => AnimatedSwitcher(
                            duration: motion(context, 260),
                            switchInCurve: Curves.easeOutCubic,
                            switchOutCurve: Curves.easeInCubic,
                            transitionBuilder: (child, animation) {
                              // The new view arrives from where the fingers
                              // went, the old one goes on in that direction.
                              final comes = child.key == ValueKey(mode);
                              return FadeTransition(
                                opacity: animation,
                                child: ScaleTransition(
                                  scale: Tween(
                                    begin: comes == _closer ? .9 : 1.1,
                                    end: 1.0,
                                  ).animate(animation),
                                  child: child,
                                ),
                              );
                            },
                            child: KeyedSubtree(
                              key: ValueKey(mode),
                              child: view(pinching),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (plan)
                    SizedBox(
                      width: 240,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(0, 0, 20, 12),
                        child: _ToPlan(tasks),
                      ),
                    ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

/// The open tasks, to be pulled into the hours.
class _ToPlan extends StatelessWidget {
  final List<DayTask> tasks;
  const _ToPlan(this.tasks);

  @override
  Widget build(BuildContext context) {
    final texts = TextTheme.of(context);
    final colors = ColorScheme.of(context);
    final today = dayOf(DateTime.now());
    final sorted = [...tasks]
      ..sort(
        (a, b) => (a.due ?? DateTime(9999)).compareTo(b.due ?? DateTime(9999)),
      );
    Widget card(DayTask task) => Material(
      color: colors.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(task.title, maxLines: 2, overflow: TextOverflow.ellipsis),
            if (task.due != null)
              Text(
                shortDay(dayOf(task.due!), today),
                style: texts.bodySmall?.copyWith(
                  color: task.due!.isBefore(today)
                      ? colors.error
                      : colors.onSurfaceVariant,
                ),
              ),
          ],
        ),
      ),
    );
    return DayPanel(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Aufgaben', style: texts.titleMedium),
          Text(
            'Gedrückt halten und in den Tag ziehen',
            style: texts.bodySmall?.copyWith(color: colors.onSurfaceVariant),
          ),
          const SizedBox(height: 10),
          Expanded(
            child: ListView.separated(
              padding: const EdgeInsets.only(bottom: 14),
              itemCount: sorted.length,
              separatorBuilder: (_, _) => const SizedBox(height: 8),
              itemBuilder: (context, i) => LongPressDraggable<Dragged>(
                delay: const Duration(milliseconds: 220),
                dragAnchorStrategy: pointerDragAnchorStrategy,
                data: Dragged(PlanTask(sorted[i].title), 60),
                feedback: SizedBox(
                  width: 190,
                  child: Opacity(opacity: .9, child: card(sorted[i])),
                ),
                childWhenDragging: Opacity(opacity: .4, child: card(sorted[i])),
                child: card(sorted[i]),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _WeekDays extends StatelessWidget {
  const _WeekDays();

  @override
  Widget build(BuildContext context) => Row(
    children: [
      for (final name in const ['Mo', 'Di', 'Mi', 'Do', 'Fr', 'Sa', 'So'])
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(
              name,
              textAlign: TextAlign.center,
              style: TextTheme.of(context).bodySmall
                  ?.copyWith(color: ColorScheme.of(context).onSurfaceVariant),
            ),
          ),
        ),
    ],
  );
}

/// One row of the month.
class _WeekRow extends StatelessWidget {
  /// The month that is looked at. The days of the others step back.
  final int month;
  final DateTime from, today;
  final List<CalendarEvent> events;
  final Map<DateTime, List<String>> due;
  final ValueChanged<CalendarEvent> onOpen;
  final ValueChanged<DateTime> onDay;
  final void Function(Object what, DateTime day) onDrop;
  const _WeekRow({
    required this.month,
    required this.from,
    required this.today,
    required this.events,
    required this.due,
    required this.onOpen,
    required this.onDay,
    required this.onDrop,
  });

  @override
  Widget build(BuildContext context) {
    final line = BorderSide(
      color: ColorScheme.of(context).outlineVariant.withValues(alpha: .5),
    );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < 7; i++)
          Expanded(
            child: _cell(
              context,
              DateTime(from.year, from.month, from.day + i),
              Border(top: line, left: i == 0 ? BorderSide.none : line),
            ),
          ),
      ],
    );
  }

  Widget _cell(BuildContext context, DateTime day, Border border) {
    final colors = ColorScheme.of(context);
    final small = TextTheme.of(context).bodySmall
        ?.copyWith(color: colors.onSurfaceVariant);
    final mine = events.where((e) => e.isOn(day)).toList();
    final tasks = due[day] ?? const <String>[];
    return DragTarget<Dragged>(
      onWillAcceptWithDetails: (_) => true,
      onAcceptWithDetails: (details) => onDrop(details.data.what, day),
      builder: (context, over, _) => Semantics(
        label:
            '${longDay(day)}, '
            '${mine.length == 1 ? 'ein Termin' : '${mine.length} Termine'}',
        button: true,
        onTap: () => onDay(day),
        child: InkWell(
          onTap: () => onDay(day),
          child: Ink(
            decoration: BoxDecoration(
              border: border,
              color: over.isEmpty
                  ? null
                  : colors.primary.withValues(alpha: .14),
            ),
            child: LayoutBuilder(
              builder: (context, size) {
                final scale = MediaQuery.textScalerOf(context);
                final chip = scale.scale(16) + 8;
                final wide = size.maxWidth >= 76;
                final room = max(0, ((size.maxHeight - 40) / chip).floor());
                final count = mine.length + tasks.length;
                final shown = count <= room ? count : max(0, room - 1);
                return ClipRect(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                        padding: const EdgeInsets.all(3),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            // Without an end the months need a name.
                            if (day.day == 1)
                              Expanded(
                                child: Text(
                                  monthName(day).substring(0, 3),
                                  textAlign: TextAlign.end,
                                  maxLines: 1,
                                  softWrap: false,
                                  overflow: TextOverflow.clip,
                                  style: small?.copyWith(
                                    color: colors.primary,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            Flexible(
                              flex: day.day == 1 ? 2 : 1,
                              child: DayNumber(
                                day: day,
                                isToday: day == today,
                                quiet: day.month != month,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (wide) ...[
                        for (final event in mine.take(shown)) _chip(event),
                        for (final task in tasks.take(
                          max(0, shown - mine.length),
                        ))
                          SizedBox(
                            height: chip - 2,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                              ),
                              child: Text(
                                task,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: small,
                              ),
                            ),
                          ),
                        if (count > shown && size.maxHeight > 60)
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            child: Text('${count - shown} mehr', style: small),
                          ),
                      ] else if (size.maxHeight > 50)
                        Wrap(
                          alignment: WrapAlignment.center,
                          spacing: 3,
                          children: [
                            for (final event in mine.take(4))
                              DecoratedBox(
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: markOf(context, event),
                                ),
                                child: const SizedBox.square(dimension: 6),
                              ),
                          ],
                        ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _chip(CalendarEvent event) {
    final chip = EventChip(
      event: event,
      time: true,
      onTap: () => onOpen(event),
    );
    if (event.own == null) return chip;
    return LongPressDraggable<Dragged>(
      delay: const Duration(milliseconds: 220),
      dragAnchorStrategy: pointerDragAnchorStrategy,
      data: Dragged(event, event.end.difference(event.start).inMinutes),
      feedback: SizedBox(
        width: 160,
        child: Opacity(opacity: .9, child: EventChip(event: event, time: true)),
      ),
      childWhenDragging: Opacity(opacity: .4, child: chip),
      child: chip,
    );
  }
}

class _Agenda extends StatelessWidget {
  final DateTime from, now;
  final int days;
  final List<CalendarEvent> events;
  final Map<DateTime, List<String>> due;
  final ValueChanged<CalendarEvent> onOpen;
  const _Agenda({
    required this.from,
    required this.now,
    required this.days,
    required this.events,
    required this.due,
    required this.onOpen,
  });

  @override
  Widget build(BuildContext context) {
    final colors = ColorScheme.of(context);
    final texts = TextTheme.of(context);
    final today = dayOf(now);
    final shown = [
      for (var i = 0; i < days; i++)
        DateTime(from.year, from.month, from.day + i),
    ].where((day) => events.any((e) => e.isOn(day)) || due[day] != null);
    if (shown.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            PhosphorIcon(
              PhosphorIconsLight.calendarBlank,
              size: 48,
              color: colors.primary,
            ),
            const SizedBox(height: 12),
            Text(
              'In den nächsten Wochen steht nichts an.',
              style: texts.titleMedium,
            ),
          ],
        ),
      );
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
      children: [
        for (final day in shown) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 18, 12, 4),
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(text: longDay(day)),
                  if (daysUntil(day, today) case final n when n >= 0 && n < 2)
                    TextSpan(
                      text: n == 0 ? '  heute' : '  morgen',
                      style: TextStyle(color: colors.primary),
                    ),
                ],
              ),
              style: texts.titleSmall,
            ),
          ),
          for (final event in events.where((e) => e.isOn(day)))
            if (event.allDay)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: EventChip(event: event, onTap: () => onOpen(event)),
              )
            else
              EventRow(
                event: event,
                day: day,
                now: now,
                onTap: () => onOpen(event),
              ),
          for (final task in due[day] ?? const <String>[])
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 6, 12, 6),
              child: Row(
                children: [
                  PhosphorIcon(
                    PhosphorIconsLight.square,
                    size: 18,
                    color: colors.onSurfaceVariant,
                  ),
                  const SizedBox(width: 12),
                  Expanded(child: Text(task)),
                ],
              ),
            ),
        ],
      ],
    );
  }
}
