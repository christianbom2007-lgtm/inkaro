import 'dart:async';
import 'dart:math';

import 'package:butterfly/models/edition.dart';
import 'package:butterfly/services/card_index.dart';
import 'package:butterfly/views/home/cards.dart';
import 'package:butterfly/dialogs/calendars.dart';
import 'package:butterfly/dialogs/sidebar.dart';
import 'package:butterfly/models/kit.dart';
import 'package:butterfly/models/order.dart';
import 'package:butterfly/views/home/deadlines.dart';
import 'package:butterfly/views/home/diary.dart';
import 'package:butterfly/services/all_events.dart';
import 'package:butterfly/services/own_events.dart';
import 'package:butterfly/views/home/calendar.dart';
import 'package:butterfly/widgets/google_connect.dart';
import 'package:butterfly/widgets/feel.dart';
import 'package:butterfly/cubits/settings.dart';
import 'package:butterfly/services/google_calendar.dart';
import 'package:butterfly/services/logger.dart';
import 'package:butterfly/services/page_effects.dart';
import 'package:butterfly/services/task_text.dart';
import 'package:butterfly/services/weather.dart';
import 'package:butterfly/views/home/sky.dart';
import 'package:butterfly/views/home/tasks.dart';
import 'package:butterfly/views/home/weather.dart';
import 'package:butterfly/widgets/look.dart';
import 'package:butterfly/widgets/motion.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:butterfly/widgets/symbol.dart';
import 'package:url_launcher/url_launcher.dart';

String clockTime(DateTime time) => DateFormat('HH:mm').format(time);

/// "in 25 Minuten", "in 2 Stunden".
String untilText(Duration time) {
  final minutes = (time.inSeconds / 60).ceil();
  if (minutes < 60) return 'in $minutes Minute${minutes == 1 ? '' : 'n'}';
  final hours = (minutes / 60).round();
  return 'in $hours Stunde${hours == 1 ? '' : 'n'}';
}

/// One field of the page. Nothing moves behind it, so it is a tint and needs
/// no blur, which matters while scrolling on a tablet.
class DayPanel extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  const DayPanel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(20),
  });

  @override
  Widget build(BuildContext context) {
    final colors = ColorScheme.of(context);
    final glass = Look.of(context)?.glass ?? false;
    return Material(
      color: colors.surfaceContainerLow.withValues(alpha: glass ? .6 : 1),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: colors.onSurface.withValues(alpha: .08)),
      ),
      child: Padding(padding: padding, child: child),
    );
  }
}

/// The fields of the day page. Greeting and days always stand above.
enum DayPart {
  weather('Wetter', PhosphorIconsLight.cloudSun),
  calendar('Kalender', PhosphorIconsLight.calendarBlank),
  tasks('Aufgaben', PhosphorIconsLight.checkSquare),
  recent('Weiterschreiben', PhosphorIconsLight.clockCounterClockwise),
  deadlines('Fristen', PhosphorIconsLight.hourglassMedium),
  favorites('Favoriten', PhosphorIconsLight.heart),
  cards('Karteikarten', PhosphorIconsLight.cards),
  habits('Gewohnheiten', PhosphorIconsLight.listChecks),
  diary('Tagebuch', PhosphorIconsLight.smiley);

  final String label;
  final PhosphorIconData icon;
  const DayPart(this.label, this.icon);

  bool get inEdition => switch (this) {
    calendar || deadlines => AppPart.calendar.inEdition,
    tasks => AppPart.tasks.inEdition,
    cards => AppPart.cards.inEdition,
    _ => true,
  };

  static List<(DayPart, bool)> plan(Kit kit) => orderOf(
    kit.dayParts,
    [...values.where((e) => e.inEdition)],
    hiddenAtFirst: const {deadlines, favorites, habits, diary},
  );
}

/// The day at a glance: weather, calendar, tasks and the last notebooks.
class DayView extends StatefulWidget {
  final VoidCallback onTasks, onSheet;
  final VoidCallback? onCalendar;
  final List<Widget> recent, favorites;

  /// The notebooks somebody learns from, and how to start with one.
  final Future<List<LearnedNote>>? learned;
  final ValueChanged<String>? onLearn;

  /// The names of the day pages there are, and how to open an old one.
  final Future<Set<String>>? sheets;
  final ValueChanged<DateTime>? onOldSheet;
  final DateTime Function() now;
  const DayView({
    super.key,
    required this.onTasks,
    required this.onSheet,
    this.onCalendar,
    this.recent = const [],
    this.favorites = const [],
    this.learned,
    this.onLearn,
    this.sheets,
    this.onOldSheet,
    this.now = DateTime.now,
  });

  @override
  State<DayView> createState() => _DayViewState();
}

class _DayViewState extends State<DayView> with WidgetsBindingObserver {
  late DateTime _now = widget.now();
  Timer? _minute;

  /// Days from today, so that the page moves on at midnight.
  int _ahead = 0;

  List<LearnedNote> _learned = const [];
  Set<String> _sheets = const {};

  Future<void> _readSheets() async {
    final asked = widget.sheets;
    final sheets = await asked;
    if (sheets == null || !mounted || asked != widget.sheets) return;
    setState(() => _sheets = sheets);
  }

  Future<void> _readLearned() async {
    final asked = widget.learned;
    final notes = await asked;
    if (notes == null || !mounted || asked != widget.learned) return;
    setState(() => _learned = notes);
  }

  @override
  void didUpdateWidget(DayView old) {
    super.didUpdateWidget(old);
    if (old.learned != widget.learned) unawaited(_readLearned());
    if (old.sheets != widget.sheets) unawaited(_readSheets());
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _start();
    unawaited(_readLearned());
    unawaited(_readSheets());
  }

  void _start() {
    _minute?.cancel();
    _minute = Timer.periodic(const Duration(minutes: 1), (_) => _tick());
    unawaited(Future.microtask(_refresh));
  }

  void _tick() {
    if (!mounted) return;
    setState(() => _now = widget.now());
    _refresh();
  }

  /// Only asks again when the last answer has become old.
  void _refresh() {
    if (!mounted) return;
    unawaited(
      context.read<GoogleCalendar>().refresh(const Duration(minutes: 5)),
    );
    unawaited(context.read<Weather>().refresh(const Duration(minutes: 30)));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _tick();
      _start();
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _minute?.cancel();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _minute?.cancel();
    super.dispose();
  }

  Widget _row(String title, List<Widget> books) => DayPanel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: TextTheme.of(context).titleMedium),
        const SizedBox(height: 14),
        SizedBox(
          height: 224,
          child: SideFade(
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: books.length,
              separatorBuilder: (_, _) => const SizedBox(width: 16),
              itemBuilder: (_, i) => SizedBox(width: 128, child: books[i]),
            ),
          ),
        ),
      ],
    ),
  );

  /// Null if there is nothing to show.
  Widget? _panel(DayPart part, DateTime day) => switch (part) {
    DayPart.weather => WeatherPanel(day: day, now: _now),
    DayPart.calendar => _CalendarPanel(
      day: day,
      now: _now,
      onAll: widget.onCalendar,
    ),
    DayPart.tasks => DayPanel(
      padding: const EdgeInsets.fromLTRB(20, 16, 12, 8),
      child: TasksView.brief(onAll: widget.onTasks),
    ),
    DayPart.recent when widget.recent.isNotEmpty => _row(
      'Weiterschreiben',
      widget.recent,
    ),
    DayPart.favorites when widget.favorites.isNotEmpty => _row(
      'Favoriten',
      widget.favorites,
    ),
    DayPart.deadlines => DeadlinesPanel(today: dayOf(_now)),
    DayPart.cards when _learned.isNotEmpty => CardsPanel(
      today: dayOf(_now),
      notes: _learned,
      onLearn: (path) => widget.onLearn?.call(path),
    ),
    // Nothing can be done tomorrow yet.
    DayPart.habits => HabitsPanel(day: dayOf(_now)),
    DayPart.diary => DiaryPanel(
      day: dayOf(_now),
      sheets: _sheets,
      onSheet: widget.onOldSheet,
    ),
    _ => null,
  };

  @override
  Widget build(BuildContext context) {
    final today = dayOf(_now);
    final day = DateTime(today.year, today.month, today.day + _ahead);
    final head = _Head(
      now: _now,
      today: today,
      ahead: _ahead,
      onSheet: widget.onSheet,
    );
    final plan = [
      for (final (part, shown) in DayPart.plan(
        context.watch<SettingsCubit>().state.kit,
      ))
        if (shown) part,
    ];
    final panels = [for (final part in plan) ?_panel(part, day)];
    const gap = SizedBox(height: 16, width: 16);
    List<Widget> stack(Iterable<Widget> panels) => [
      for (final (index, panel) in panels.indexed) ...[
        if (index > 0) gap,
        panel,
      ],
    ];
    // Two columns are filled like a snake, so that what comes first stays above
    // and neighbours stay close.
    bool isLeft(int index) => index % 4 == 0 || index % 4 == 3;
    return LayoutBuilder(
      builder: (context, size) {
        final side = max(16.0, (size.maxWidth - 1320) / 2);
        return ListView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: EdgeInsets.fromLTRB(side, 4, side, 32),
          children: [
            Appear(index: 0, child: head),
            gap,
            Appear(
              index: 1,
              child: _DayStrip(
                today: today,
                ahead: _ahead,
                onChanged: (ahead) => setState(() => _ahead = ahead),
              ),
            ),
            gap,
            if (size.maxWidth >= 840 && panels.length > 1)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    flex: 6,
                    child: Column(
                      children: stack([
                        for (final (i, panel) in panels.indexed)
                          if (isLeft(i))
                            Appear(key: panel.key, index: 2 + i, child: panel),
                      ]),
                    ),
                  ),
                  gap,
                  Expanded(
                    flex: 5,
                    child: Column(
                      children: stack([
                        for (final (i, panel) in panels.indexed)
                          if (!isLeft(i))
                            Appear(key: panel.key, index: 2 + i, child: panel),
                      ]),
                    ),
                  ),
                ],
              )
            else
              ...stack([
                for (final (i, panel) in panels.indexed)
                  Appear(key: panel.key, index: 2 + i, child: panel),
              ]),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: () => showDayPartsDialog(context),
                icon: const PhosphorIcon(PhosphorIconsLight.squaresFour),
                label: const Text('Tagesseite ordnen'),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// The greeting, in front of the sky as it is right now.
class _Head extends StatelessWidget {
  final DateTime now, today;
  final int ahead;
  final VoidCallback onSheet;
  const _Head({
    required this.now,
    required this.today,
    required this.ahead,
    required this.onSheet,
  });

  @override
  Widget build(BuildContext context) {
    final texts = TextTheme.of(context);
    final alive = context.select<SettingsCubit, bool>(
      (e) => PageEffect.sky.isOn(e.state),
    );
    final forecast = context.watch<Weather>().state.forecast;
    // Another day is shown as it looks at noon.
    final time = ahead == 0
        ? now
        : DateTime(today.year, today.month, today.day + ahead, 13);
    final look = ahead == 0
        ? SkyLook.at(now, forecast)
        : SkyLook(time, forecast?.dayAt(time)?.sky ?? Sky.clear);
    final hour = forecast?.hourAt(look.time);
    final ink = alive ? Colors.white : null;
    final row = Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(switch (now.hour) {
                < 5 => 'Gute Nacht',
                < 11 => 'Guten Morgen',
                < 18 => 'Guten Tag',
                _ => 'Guten Abend',
              }, style: texts.headlineSmall?.copyWith(color: ink)),
              const SizedBox(height: 2),
              Text(
                longDay(today),
                style: texts.bodyLarge?.copyWith(
                  color: ink ?? ColorScheme.of(context).onSurfaceVariant,
                ),
              ),
              if (alive && hour != null && ahead == 0) ...[
                const SizedBox(height: 10),
                Text(
                  '${hour.temperature.round()}°, ${hour.sky.label}',
                  style: texts.titleMedium?.copyWith(color: ink),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(width: 12),
        Press(
          child: FilledButton.tonalIcon(
            onPressed: onSheet,
            icon: const PhosphorIcon(PhosphorIconsLight.pencilSimpleLine),
            label: const Text('Tagesnotiz'),
          ),
        ),
      ],
    );
    if (!alive) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: row,
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: Stack(
        children: [
          Positioned.fill(
            child: ExcludeSemantics(
              child: AnimatedSwitcher(
                duration: motion(context, 700),
                layoutBuilder: (current, previous) => Stack(
                  fit: StackFit.expand,
                  children: [...previous, ?current],
                ),
                child: LivingSky(key: ValueKey((look.sky, ahead)), look: look),
              ),
            ),
          ),
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 176),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 20, 20, 20),
              child: Align(
                alignment: Alignment.bottomLeft,
                heightFactor: 1,
                child: row,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Today and the days after it. Says for which day weather and calendar are
/// shown, and how these days look.
class _DayStrip extends StatelessWidget {
  final DateTime today;
  final int ahead;
  final ValueChanged<int> onChanged;
  const _DayStrip({
    required this.today,
    required this.ahead,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final forecast = context.watch<Weather>().state.forecast;
    final calendar = context.watch<GoogleCalendar>().state;
    final colors = ColorScheme.of(context);
    final texts = TextTheme.of(context);
    Widget entry(int i, double width) {
      final day = DateTime(today.year, today.month, today.day + i);
      final weather = forecast?.dayAt(day);
      final events = calendar.on(day).length;
      final chosen = i == ahead;
      final ink = chosen ? colors.onPrimaryContainer : colors.onSurface;
      return Semantics(
        button: true,
        selected: chosen,
        excludeSemantics: true,
        label: [
          longDay(day),
          if (weather != null)
            '${weather.sky.label}, ${weather.high.round()} Grad',
          if (events > 0) '$events Termin${events == 1 ? '' : 'e'}',
        ].join(', '),
        onTap: () => onChanged(i),
        child: SizedBox(
          width: width,
          child: Press(
            child: AnimatedContainer(
              duration: motion(context, 220),
              curve: Curves.easeOutCubic,
              decoration: BoxDecoration(
                color: colors.primaryContainer.withValues(
                  alpha: chosen ? 1 : 0,
                ),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Material(
                type: MaterialType.transparency,
                child: InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: () => onChanged(i),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Column(
                      children: [
                        Text(
                          i == 0 ? 'Heute' : longDay(day).substring(0, 2),
                          style: texts.labelLarge?.copyWith(color: ink),
                        ),
                        if (weather != null) ...[
                          const SizedBox(height: 6),
                          PhosphorIcon(
                            weather.sky.icon(),
                            color: ink,
                            size: 22,
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '${weather.high.round()}°',
                            style: texts.bodyMedium?.copyWith(color: ink),
                          ),
                        ] else
                          Text(
                            '${day.day}',
                            style: texts.titleMedium?.copyWith(color: ink),
                          ),
                        const SizedBox(height: 4),
                        SizedBox(
                          height: 5,
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              for (var e = 0; e < min(events, 3); e++)
                                Container(
                                  width: 5,
                                  margin: const EdgeInsets.symmetric(
                                    horizontal: 1.5,
                                  ),
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: chosen ? ink : colors.primary,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return DayPanel(
      padding: const EdgeInsets.all(8),
      child: LayoutBuilder(
        builder: (context, size) {
          const count = GoogleCalendar.days;
          final width = max(60.0, size.maxWidth / count);
          return SideFade(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [for (var i = 0; i < count; i++) entry(i, width)],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _CalendarPanel extends StatelessWidget {
  final DateTime day, now;
  final VoidCallback? onAll;
  const _CalendarPanel({required this.day, required this.now, this.onAll});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<GoogleCalendar>().state;
    final colors = ColorScheme.of(context);
    final texts = TextTheme.of(context);
    final quiet = TextStyle(color: colors.onSurfaceVariant);
    final isToday = dayOf(now) == day;
    final events = watchEvents(
      context,
      day,
      DateTime(day.year, day.month, day.day + 1),
    );
    final timed = events.where((e) => !e.allDay).toList();
    final next = timed.where((e) => e.start.isAfter(now)).firstOrNull;
    final running = timed.where((e) => e.isRunning(now)).firstOrNull;
    final coming = isToday
        ? deadlines(context.watch<OwnEvents>().state, now).take(3).toList()
        : const <CalendarEvent>[];
    final line = events.isEmpty
        ? null
        : !isToday
        ? longDay(day)
        : running != null
        ? '„${running.title}“ noch bis ${clockTime(running.end)}'
        : next != null
        ? '„${next.title}“ ${untilText(next.start.difference(now))}'
        : 'Für heute war es das.';
    // Where the line for the present belongs, after everything that began.
    final past = timed.where((e) => !e.start.isAfter(now)).length;

    return DayPanel(
      padding: const EdgeInsets.fromLTRB(20, 16, 12, 16),
      child: AnimatedSize(
        duration: motion(context, 260),
        curve: Curves.easeOutCubic,
        alignment: Alignment.topCenter,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Kalender', style: texts.titleMedium),
                      if (line != null) HangingText(line, style: quiet),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Neuer Termin',
                  icon: const PhosphorIcon(PhosphorIconsLight.plus),
                  onPressed: () => unawaited(
                    createEvent(
                      context,
                      DateTime(
                        day.year,
                        day.month,
                        day.day,
                        isToday ? min(23, now.hour + 1) : 9,
                      ),
                    ),
                  ),
                ),
                OriginMenu(
                  icon: PhosphorIconsLight.dotsThree,
                  tooltip: 'Mehr zum Kalender',
                  entries: [
                    if (onAll != null)
                      (
                        'Kalender öffnen',
                        PhosphorIconsLight.calendarBlank,
                        onAll!,
                      ),
                    if (state.connected)
                      (
                        'Jetzt abgleichen',
                        PhosphorIconsLight.arrowsClockwise,
                        () =>
                            unawaited(context.read<GoogleCalendar>().refresh()),
                      ),
                    (
                      'Kalender verwalten',
                      PhosphorIconsLight.stack,
                      () => unawaited(manageCalendars(context)),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 10),
            for (final event in coming)
              _Coming(
                event: event,
                now: now,
                onTap: () => unawaited(openEvent(context, event)),
              ),
            if (state.connected) ...[
              if (state.message case final message?)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    children: [
                      PhosphorIcon(
                        PhosphorIconsLight.cloudSlash,
                        color: colors.error,
                      ),
                      const SizedBox(width: 12),
                      Expanded(child: Text(message)),
                    ],
                  ),
                ),
              if (state.expired) const GoogleConnect(label: 'Neu anmelden'),
              if (state.switchOn case final page?)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Das geht nur einmal und nur mit dem Google-Konto, dem '
                        'das Projekt gehört: Seite öffnen, „Aktivieren“ '
                        'drücken, etwa fünf Minuten warten, dann hier '
                        '„Nochmal“.',
                        style: quiet,
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          FilledButton.icon(
                            onPressed: () =>
                                unawaited(_openPage(context, page)),
                            icon: const PhosphorIcon(PhosphorIconsLight.power),
                            label: const Text('Bei Google einschalten'),
                          ),
                          TextButton(
                            onPressed: () => unawaited(
                              context.read<GoogleCalendar>().refresh(),
                            ),
                            child: const Text('Nochmal'),
                          ),
                        ],
                      ),
                    ],
                  ),
                )
              else if (state.events == null && state.message == null)
                for (var i = 0; i < 3; i++)
                  const Padding(
                    padding: EdgeInsets.only(bottom: 10),
                    child: SizedBox(height: 44, child: Skeleton(radius: 10)),
                  ),
            ],
            if (events.isEmpty && (!state.connected || state.events != null))
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Text('Keine Termine.', style: quiet),
              ),
            if (events.isEmpty && !state.connected)
              const GoogleConnect(quiet: true),
            if (events.any((e) => e.allDay))
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final event in events.where((e) => e.allDay))
                      ActionChip(
                        avatar: _dot(context, event),
                        label: Text(event.title),
                        onPressed: () => unawaited(openEvent(context, event)),
                      ),
                  ],
                ),
              ),
            for (final (i, event) in timed.indexed) ...[
              if (isToday && i == past) _NowLine(now),
              EventRow(
                event: event,
                day: day,
                now: now,
                onTap: () => unawaited(openEvent(context, event)),
              ),
            ],
            if (isToday && timed.isNotEmpty && past == timed.length)
              _NowLine(now),
          ],
        ),
      ),
    );
  }

  Widget _dot(BuildContext context, CalendarEvent event) => DecoratedBox(
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      color: event.color ?? ColorScheme.of(context).primary,
    ),
    child: const SizedBox.square(dimension: 10),
  );

  Future<void> _openPage(BuildContext context, Uri link) async {
    try {
      if (await launchUrl(link, mode: LaunchMode.externalApplication)) return;
    } catch (error, stackTrace) {
      talker.warning('Google Kalender', error, stackTrace);
    }
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(content: Text('Die Seite ließ sich nicht öffnen.')),
      );
  }
}

/// Grows with the text size, so that a time never breaks into two lines.
double _timeWidth(BuildContext context) =>
    MediaQuery.textScalerOf(context).scale(52);

/// A deadline with the days that are left.
class _Coming extends StatelessWidget {
  final CalendarEvent event;
  final DateTime now;
  final VoidCallback onTap;
  const _Coming({required this.event, required this.now, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final colors = ColorScheme.of(context);
    final soon = daysUntil(event.start, dayOf(now)) < 7;
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(4, 9, 12, 9),
        child: Row(
          children: [
            PhosphorIcon(
              PhosphorIconsLight.flag,
              size: 20,
              color: event.color ?? colors.error,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                event.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: 8),
            Text(
              countdown(event.start, now),
              style: TextStyle(
                color: soon ? colors.error : colors.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class EventRow extends StatelessWidget {
  final CalendarEvent event;
  final DateTime day, now;
  final VoidCallback onTap;
  const EventRow({
    super.key,
    required this.event,
    required this.day,
    required this.now,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = ColorScheme.of(context);
    final texts = TextTheme.of(context);
    final mark = event.color ?? colors.primary;
    final running = event.isRunning(now);
    final over = !running && !event.end.isAfter(now);
    final quiet = texts.bodySmall?.copyWith(color: colors.onSurfaceVariant);
    final total = event.end.difference(event.start).inSeconds;
    // What began yesterday or ends tomorrow says so.
    final starts = dayOf(event.start) == day;
    final ends = dayOf(event.end) == day;
    return Opacity(
      opacity: over ? .55 : 1,
      child: Material(
        color: running ? mark.withValues(alpha: .14) : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(0, 8, 12, 8),
            child: IntrinsicHeight(
              child: Row(
                children: [
                  SizedBox(
                    width: _timeWidth(context),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          starts ? clockTime(event.start) : 'seit',
                          style: texts.bodyMedium,
                        ),
                        Text(
                          ends
                              ? clockTime(event.end)
                              : shortDay(event.end, day).substring(0, 2),
                          style: quiet,
                        ),
                      ],
                    ),
                  ),
                  Container(
                    width: 4,
                    margin: const EdgeInsets.symmetric(horizontal: 12),
                    decoration: BoxDecoration(
                      color: mark,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          event.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: texts.bodyLarge,
                        ),
                        Text(
                          event.place.isEmpty ? event.calendar : event.place,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: quiet,
                        ),
                        if (running && total > 0)
                          Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: LinearProgressIndicator(
                              value:
                                  now.difference(event.start).inSeconds / total,
                              minHeight: 3,
                              color: mark,
                              backgroundColor: mark.withValues(alpha: .2),
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _NowLine extends StatelessWidget {
  final DateTime now;
  const _NowLine(this.now);

  @override
  Widget build(BuildContext context) {
    final color = ColorScheme.of(context).error;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          SizedBox(
            width: _timeWidth(context),
            child: Text(
              clockTime(now),
              textAlign: TextAlign.end,
              style: TextTheme.of(context).bodySmall?.copyWith(color: color),
            ),
          ),
          const SizedBox(width: 10),
          DecoratedBox(
            decoration: BoxDecoration(shape: BoxShape.circle, color: color),
            child: const SizedBox.square(dimension: 8),
          ),
          Expanded(child: Divider(color: color, height: 8, thickness: 1.5)),
        ],
      ),
    );
  }
}
