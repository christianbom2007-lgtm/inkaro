import 'dart:async';
import 'dart:math';

import 'package:butterfly/models/own_event.dart';
import 'package:butterfly/services/google_calendar.dart';
import 'package:butterfly/services/task_text.dart';
import 'package:butterfly/widgets/motion.dart';
import 'package:butterfly/widgets/symbol.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

/// A task that is pulled into the day to make time for it.
class PlanTask {
  final String title;
  const PlanTask(this.title);
}

/// What hangs on the finger or the pointer.
class Dragged {
  /// A [CalendarEvent] or a [PlanTask].
  final Object what;
  final int minutes;

  /// From the point that is reported to the middle of what is dragged.
  final double centre;
  const Dragged(this.what, this.minutes, [this.centre = 0]);
}

typedef PlacedEvent = ({CalendarEvent event, int column, int columns});

/// Puts events side by side that take place at the same time.
List<PlacedEvent> placeEvents(List<CalendarEvent> events) {
  final sorted = [...events]
    ..sort((a, b) {
      final order = a.start.compareTo(b.start);
      return order != 0 ? order : b.end.compareTo(a.end);
    });
  final result = <PlacedEvent>[];
  var group = <(CalendarEvent, int)>[];
  var ends = <DateTime>[];
  DateTime? last;
  void close() {
    for (final (event, column) in group) {
      result.add((event: event, column: column, columns: ends.length));
    }
    group = [];
    ends = [];
    last = null;
  }

  for (final event in sorted) {
    // Even the shortest one needs room for its name.
    final least = event.start.add(const Duration(minutes: 20));
    final end = event.end.isBefore(least) ? least : event.end;
    if (last != null && !event.start.isBefore(last!)) close();
    var column = ends.indexWhere((e) => !e.isAfter(event.start));
    if (column < 0) {
      column = ends.length;
      ends.add(end);
    } else {
      ends[column] = end;
    }
    group.add((event, column));
    if (last == null || end.isAfter(last!)) last = end;
  }
  close();
  return result;
}

/// The hours of one or several days with everything that is on them.
class TimeGrid extends StatefulWidget {
  final List<DateTime> days;
  final List<CalendarEvent> events;

  /// Titles of the tasks that are due on a day.
  final Map<DateTime, List<String>> due;
  final DateTime now;
  final ValueChanged<CalendarEvent> onOpen;
  final ValueChanged<DateTime> onCreate, onDay;
  final void Function(Object what, DateTime start) onDrop;
  final void Function(CalendarEvent event, int minutes) onResize;

  /// Where the hours are scrolled to. Weeks side by side share it, so that nine
  /// o'clock stays at the same height while they pass.
  final ValueNotifier<double?>? hours;
  const TimeGrid({
    super.key,
    required this.days,
    required this.events,
    this.due = const {},
    required this.now,
    required this.onOpen,
    required this.onCreate,
    required this.onDay,
    required this.onDrop,
    required this.onResize,
    this.hours,
  });

  @override
  State<TimeGrid> createState() => _TimeGridState();
}

class _TimeGridState extends State<TimeGrid> {
  final _content = GlobalKey(), _view = GlobalKey();
  ScrollController? _scroll;
  Timer? _pull;
  double _speed = 0;
  ({DateTime start, int minutes})? _ghost;
  (String id, int minutes)? _resizing;

  bool _following = false;

  void _follow() {
    final to = widget.hours?.value;
    if (to == null || _scroll?.hasClients != true) return;
    final position = _scroll!.position;
    if (!position.hasContentDimensions) return;
    final target = to.clamp(0.0, position.maxScrollExtent);
    if (target == position.pixels) return;
    _following = true;
    _scroll!.jumpTo(target);
    _following = false;
  }

  void _lead() {
    if (!_following) widget.hours?.value = _scroll!.offset;
  }

  @override
  void initState() {
    super.initState();
    widget.hours?.addListener(_follow);
  }

  @override
  void dispose() {
    widget.hours?.removeListener(_follow);
    _pull?.cancel();
    _scroll?.dispose();
    super.dispose();
  }

  /// What was just added has to be seen, also in the evening.
  @override
  void didUpdateWidget(TimeGrid old) {
    super.didUpdateWidget(old);
    if (identical(old.events, widget.events) ||
        old.days.first != widget.days.first ||
        old.days.length != widget.days.length) {
      return;
    }
    final known = {for (final event in old.events) event.key};
    final added = [
      for (final event in widget.events)
        if (event.own != null && !known.contains(event.key)) event,
    ];
    if (added.length != 1 ||
        added.single.allDay ||
        !widget.days.contains(dayOf(added.single.start))) {
      return;
    }
    final start = added.single.start;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _scroll?.hasClients != true) return;
      final position = _scroll!.position;
      final top = (start.hour + start.minute / 60) * _hour;
      if (top > position.pixels &&
          top + _hour < position.pixels + position.viewportDimension) {
        return;
      }
      final target = (top - position.viewportDimension / 3).clamp(
        0.0,
        position.maxScrollExtent,
      );
      final duration = motion(context, 420);
      duration == Duration.zero
          ? _scroll!.jumpTo(target)
          : unawaited(
              _scroll!.animateTo(
                target,
                duration: duration,
                curve: Curves.easeInOutCubic,
              ),
            );
    });
  }

  double _hour = 52;

  static DateTime _at(DateTime day, int minutes) =>
      DateTime(day.year, day.month, day.day, 0, minutes);

  /// Where the day begins on the screen: an hour before it gets busy.
  double _firstHour() {
    var hour = 7;
    for (final event in widget.events) {
      if (event.allDay || !widget.days.any((e) => e == dayOf(event.start))) {
        continue;
      }
      hour = min(hour, event.start.hour);
    }
    return max(0, hour - .5);
  }

  DateTime? _timeAt(Offset global, double centre, double gutter, double hour) {
    final box = _content.currentContext?.findRenderObject() as RenderBox?;
    if (box == null) return null;
    final at = box.globalToLocal(global);
    final width = (box.size.width - gutter) / widget.days.length;
    final column = ((at.dx + centre - gutter) / width).floor();
    if (column < 0 || column >= widget.days.length) return null;
    final minutes = (at.dy / hour * 4).round() * 15;
    return _at(widget.days[column], minutes.clamp(0, 24 * 60 - 15));
  }

  void _drag(DragTargetDetails<Dragged> details, double gutter, double hour) {
    final start = _timeAt(details.offset, details.data.centre, gutter, hour);
    if (start != _ghost?.start) {
      if (start != null) unawaited(HapticFeedback.selectionClick());
      setState(
        () => _ghost = start == null
            ? null
            : (start: start, minutes: details.data.minutes),
      );
    }
    // At the edge the hours move on by themselves.
    final view = _view.currentContext?.findRenderObject() as RenderBox?;
    if (view == null) return;
    final y = view.globalToLocal(details.offset).dy;
    _speed = y < 24
        ? -7
        : y > view.size.height - 72
        ? 7
        : 0;
    if (_speed == 0) {
      _pull?.cancel();
      _pull = null;
    } else {
      _pull ??= Timer.periodic(const Duration(milliseconds: 16), (_) {
        final position = _scroll!.position;
        _scroll!.jumpTo(
          (position.pixels + _speed).clamp(0, position.maxScrollExtent),
        );
      });
    }
  }

  void _endDrag() {
    _pull?.cancel();
    _pull = null;
    if (mounted && _ghost != null) setState(() => _ghost = null);
  }

  @override
  Widget build(BuildContext context) {
    final colors = ColorScheme.of(context);
    final texts = TextTheme.of(context);
    final scaler = MediaQuery.textScalerOf(context);
    final gutter = scaler.scale(52);
    final hour = _hour = max(52.0, scaler.scale(52));
    _scroll ??= ScrollController(
      initialScrollOffset: widget.hours?.value ?? _firstHour() * hour,
    )..addListener(_lead);
    final today = dayOf(widget.now);
    final quiet = texts.bodySmall?.copyWith(color: colors.onSurfaceVariant);
    final whole = [
      for (final day in widget.days)
        [
          for (final event in widget.events)
            if (event.allDay && event.isOn(day)) event,
        ],
    ];
    final hasWhole =
        whole.any((e) => e.isNotEmpty) ||
        widget.days.any((e) => widget.due[e]?.isNotEmpty ?? false);

    return Column(
      children: [
        if (widget.days.length > 1)
          Padding(
            padding: EdgeInsets.only(left: gutter),
            child: Row(
              children: [
                for (final day in widget.days)
                  Expanded(
                    child: DayHead(
                      day: day,
                      isToday: day == today,
                      onTap: () => widget.onDay(day),
                    ),
                  ),
              ],
            ),
          ),
        if (hasWhole)
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 116),
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(gutter, 4, 0, 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final (i, day) in widget.days.indexed)
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (final event in whole[i])
                            EventChip(
                              event: event,
                              onTap: () => widget.onOpen(event),
                            ),
                          for (final task in widget.due[day] ?? const [])
                            _DueChip(task),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
        Divider(height: 1, color: colors.outlineVariant),
        Expanded(
          key: _view,
          child: Scrollbar(
            controller: _scroll,
            child: SingleChildScrollView(
              controller: _scroll,
              child: DragTarget<Dragged>(
                onMove: (details) => _drag(details, gutter, hour),
                onLeave: (_) => _endDrag(),
                onAcceptWithDetails: (details) {
                  final start = _timeAt(
                    details.offset,
                    details.data.centre,
                    gutter,
                    hour,
                  );
                  _endDrag();
                  if (start == null) return;
                  unawaited(HapticFeedback.lightImpact());
                  widget.onDrop(details.data.what, start);
                },
                builder: (context, _, _) => SizedBox(
                  key: _content,
                  height: hour * 24,
                  child: LayoutBuilder(
                    builder: (context, size) {
                      final width =
                          (size.maxWidth - gutter) / widget.days.length;
                      return Stack(
                        clipBehavior: Clip.none,
                        children: [
                          Positioned.fill(
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              excludeFromSemantics: true,
                              onTapUp: (details) {
                                final column =
                                    ((details.localPosition.dx - gutter) /
                                            width)
                                        .floor();
                                if (column < 0) return;
                                widget.onCreate(
                                  _at(
                                    widget.days[min(
                                      column,
                                      widget.days.length - 1,
                                    )],
                                    (details.localPosition.dy / hour * 2)
                                            .floor() *
                                        30,
                                  ),
                                );
                              },
                              child: CustomPaint(
                                painter: _HoursPainter(
                                  hour: hour,
                                  gutter: gutter,
                                  days: widget.days.length,
                                  today: widget.days.indexOf(today),
                                  line: colors.outlineVariant.withValues(
                                    alpha: .55,
                                  ),
                                  tint: colors.primary.withValues(alpha: .05),
                                ),
                              ),
                            ),
                          ),
                          for (var h = 1; h < 24; h++)
                            Positioned(
                              top: h * hour - scaler.scale(8),
                              width: gutter - 10,
                              child: IgnorePointer(
                                child: Text(
                                  '$h:00',
                                  textAlign: TextAlign.end,
                                  style: quiet,
                                ),
                              ),
                            ),
                          for (final (i, day) in widget.days.indexed)
                            ..._events(day, gutter + i * width, width, hour),
                          if (_ghost case final ghost?)
                            _ghostBox(ghost, gutter, width, hour),
                          if (widget.days.indexOf(today) case final i
                              when i >= 0)
                            _nowLine(gutter + i * width, width, hour),
                        ],
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  double _y(DateTime time, DateTime day, double hour) => dayOf(time) == day
      ? (time.hour + time.minute / 60) * hour
      : time.isBefore(day)
      ? 0
      : 24 * hour;

  Iterable<Widget> _events(
    DateTime day,
    double left,
    double width,
    double hour,
  ) sync* {
    final events = [
      for (final event in widget.events)
        if (!event.allDay && event.isOn(day)) event,
    ];
    for (final (:event, :column, :columns) in placeEvents(events)) {
      final resizing = _resizing?.$1 == event.id ? _resizing!.$2 : null;
      final end = resizing == null
          ? event.end
          : event.start.add(Duration(minutes: resizing));
      final top = _y(event.start, day, hour);
      final height = max(hour / 3, _y(end, day, hour) - top);
      final space = (width - 4) / columns;
      final minutes = event.end.difference(event.start).inMinutes;
      final tile = SizedBox(
        width: space - 2,
        height: height - 2,
        child: EventTile(
          event: event,
          end: end,
          now: widget.now,
          onTap: () => widget.onOpen(event),
        ),
      );
      // What makes room for something else glides there. Pulling an edge has to
      // follow the hand at once.
      yield AnimatedPositioned(
        key: ValueKey((event.id, day)),
        duration: resizing == null ? motion(context, 220) : Duration.zero,
        curve: Curves.easeOutCubic,
        left: left + 2 + column * space,
        top: top + 1,
        child: Appear(
          index: widget.days.indexOf(day),
          child: event.own == null
              ? Press(depth: .03, child: tile)
              : Stack(
                  children: [
                    LongPressDraggable<Dragged>(
                      delay: const Duration(milliseconds: 220),
                      data: Dragged(event, minutes, space / 2),
                      feedback: Opacity(
                        opacity: .85,
                        child: Material(color: Colors.transparent, child: tile),
                      ),
                      childWhenDragging: Opacity(opacity: .35, child: tile),
                      onDragEnd: (_) => _endDrag(),
                      child: Press(depth: .03, child: tile),
                    ),
                    // With a mouse the lower edge can be pulled.
                    if (dayOf(event.end) == day || resizing != null)
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 0,
                        height: 8,
                        child: MouseRegion(
                          cursor: SystemMouseCursors.resizeUpDown,
                          child: GestureDetector(
                            supportedDevices: const {PointerDeviceKind.mouse},
                            onVerticalDragStart: (_) =>
                                setState(() => _resizing = (event.id, minutes)),
                            onVerticalDragUpdate: (details) {
                              final box =
                                  _content.currentContext!.findRenderObject()!
                                      as RenderBox;
                              final y = box
                                  .globalToLocal(details.globalPosition)
                                  .dy;
                              final wanted =
                                  ((y - top) / hour * 4).round() * 15;
                              setState(
                                () => _resizing = (
                                  event.id,
                                  wanted.clamp(15, 24 * 60),
                                ),
                              );
                            },
                            onVerticalDragEnd: (_) {
                              final wanted = _resizing?.$2;
                              setState(() => _resizing = null);
                              if (wanted != null && wanted != minutes) {
                                widget.onResize(event, wanted);
                              }
                            },
                            onVerticalDragCancel: () =>
                                setState(() => _resizing = null),
                          ),
                        ),
                      ),
                  ],
                ),
        ),
      );
    }
  }

  Widget _ghostBox(
    ({DateTime start, int minutes}) ghost,
    double gutter,
    double width,
    double hour,
  ) {
    final colors = ColorScheme.of(context);
    final column = widget.days.indexOf(dayOf(ghost.start));
    if (column < 0) return const SizedBox.shrink();
    return AnimatedPositioned(
      key: const ValueKey('ziel'),
      duration: motion(context, 90),
      curve: Curves.easeOut,
      left: gutter + column * width + 2,
      top: _y(ghost.start, dayOf(ghost.start), hour),
      width: width - 6,
      height: max(hour / 3, ghost.minutes / 60 * hour),
      child: IgnorePointer(
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: colors.primary, width: 2),
            color: colors.primary.withValues(alpha: .12),
          ),
          child: Align(
            alignment: Alignment.topRight,
            child: Padding(
              padding: const EdgeInsets.all(4),
              child: Text(
                DateFormat('HH:mm').format(ghost.start),
                style: TextTheme.of(context).labelLarge,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _nowLine(double left, double width, double hour) {
    final color = ColorScheme.of(context).error;
    return Positioned(
      left: left - 4,
      width: width + 4,
      top: _y(widget.now, dayOf(widget.now), hour) - 4,
      child: IgnorePointer(
        child: Row(
          children: [
            DecoratedBox(
              decoration: BoxDecoration(shape: BoxShape.circle, color: color),
              child: const SizedBox.square(dimension: 8),
            ),
            Expanded(child: Divider(color: color, height: 8, thickness: 1.5)),
          ],
        ),
      ),
    );
  }
}

class _HoursPainter extends CustomPainter {
  final double hour, gutter;
  final int days, today;
  final Color line, tint;
  const _HoursPainter({
    required this.hour,
    required this.gutter,
    required this.days,
    required this.today,
    required this.line,
    required this.tint,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final width = (size.width - gutter) / days;
    if (today >= 0 && days > 1) {
      canvas.drawRect(
        Rect.fromLTWH(gutter + today * width, 0, width, size.height),
        Paint()..color = tint,
      );
    }
    final paint = Paint()
      ..color = line
      ..strokeWidth = 1;
    for (var h = 1; h < 24; h++) {
      canvas.drawLine(
        Offset(gutter, h * hour),
        Offset(size.width, h * hour),
        paint,
      );
    }
    for (var d = 0; d < days; d++) {
      final x = gutter + d * width;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
    }
  }

  @override
  bool shouldRepaint(_HoursPainter old) =>
      hour != old.hour ||
      gutter != old.gutter ||
      days != old.days ||
      today != old.today ||
      line != old.line ||
      tint != old.tint;
}

class DayHead extends StatelessWidget {
  final DateTime day;
  final bool isToday;
  final VoidCallback onTap;
  const DayHead({
    super.key,
    required this.day,
    required this.isToday,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = ColorScheme.of(context);
    final texts = TextTheme.of(context);
    return Semantics(
      button: true,
      label: longDay(day),
      excludeSemantics: true,
      onTap: onTap,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(
            children: [
              Text(
                longDay(day).substring(0, 2),
                style: texts.bodySmall?.copyWith(
                  color: isToday ? colors.primary : colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 2),
              DayNumber(day: day, isToday: isToday),
            ],
          ),
        ),
      ),
    );
  }
}

class DayNumber extends StatelessWidget {
  final DateTime day;
  final bool isToday, quiet;
  const DayNumber({
    super.key,
    required this.day,
    required this.isToday,
    this.quiet = false,
  });

  @override
  Widget build(BuildContext context) {
    final colors = ColorScheme.of(context);
    return Container(
      constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
      alignment: Alignment.center,
      padding: const EdgeInsets.symmetric(horizontal: 4),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: isToday ? colors.primaryContainer : null,
      ),
      child: Text(
        '${day.day}',
        style: TextTheme.of(context).titleMedium?.copyWith(
          color: isToday
              ? colors.onPrimaryContainer
              : quiet
              ? colors.onSurfaceVariant.withValues(alpha: .6)
              : null,
        ),
      ),
    );
  }
}

IconData? eventIcon(CalendarEvent event) => switch (event.own?.kind) {
  EventKind.deadline => PhosphorIconsLight.flag,
  EventKind.block => PhosphorIconsLight.checkSquare,
  EventKind.lesson => PhosphorIconsLight.graduationCap,
  _ => null,
};

Color markOf(BuildContext context, CalendarEvent event) =>
    event.color ??
    (event.own?.kind == EventKind.deadline
        ? ColorScheme.of(context).error
        : ColorScheme.of(context).primary);

/// Letters never become smaller than this part of their size.
const _leastScale = .78;

/// How much of its size [text] may keep, so that its longest word fits into
/// [width].
double _wordScale(
  BuildContext context,
  String text,
  TextStyle? style,
  double width,
) {
  var longest = 0.0;
  final painter = TextPainter(
    textDirection: Directionality.of(context),
    textScaler: MediaQuery.textScalerOf(context),
  );
  for (final word in text.split(RegExp(r'[\s-]+'))) {
    painter
      ..text = TextSpan(
        text: word,
        style: DefaultTextStyle.of(context).style.merge(style),
      )
      ..layout();
    longest = max(longest, painter.width);
  }
  painter.dispose();
  return longest <= 0 ? 1 : max(0.0, width - .5) / longest;
}

/// An event with its hours, as large as it is long.
class EventTile extends StatelessWidget {
  final CalendarEvent event;
  final DateTime end, now;
  final VoidCallback onTap;
  const EventTile({
    super.key,
    required this.event,
    required this.end,
    required this.now,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = ColorScheme.of(context);
    final texts = TextTheme.of(context);
    final mark = markOf(context, event);
    final isBlock = event.own?.kind == EventKind.block;
    final time =
        '${DateFormat('HH:mm').format(event.start)} bis '
        '${DateFormat('HH:mm').format(end)}';
    final from = DateFormat('HH:mm').format(event.start);
    final icon = eventIcon(event);
    return Semantics(
      button: true,
      label: '${event.title}, $time',
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        color: Color.alphaBlend(
          mark.withValues(alpha: isBlock ? .1 : .26),
          colors.surfaceContainerLow,
        ),
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
          side: isBlock
              ? BorderSide(color: mark.withValues(alpha: .6))
              : BorderSide.none,
        ),
        child: InkWell(
          onTap: onTap,
          child: LayoutBuilder(
            builder: (context, size) {
              final small = size.maxHeight < 40;
              final slim = size.maxWidth < 90;
              final gone = !end.isAfter(now);
              final ink = gone ? colors.onSurfaceVariant : colors.onSurface;
              final width = size.maxWidth - (isBlock ? 10 : 13);
              final style = (slim ? texts.labelSmall : texts.labelLarge)
                  ?.copyWith(color: ink, height: 1.2);
              // A word stays in one piece: first the symbol goes, then the
              // letters become smaller, and at last the word is cut short.
              var showsIcon = icon != null && size.maxWidth > 70;
              var fits = _wordScale(
                context,
                event.title,
                style,
                width - (showsIcon ? 18 : 0),
              );
              if (showsIcon && fits < 1) {
                showsIcon = false;
                fits = _wordScale(context, event.title, style, width);
              }
              final title = fits < 1
                  ? style?.copyWith(
                      fontSize: (style.fontSize ?? 14) * max(fits, _leastScale),
                      letterSpacing:
                          (style.letterSpacing ?? 0) * max(fits, _leastScale),
                    )
                  : style;
              final placeStyle = texts.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              );
              final wrapsPlace =
                  _wordScale(context, event.place, placeStyle, width) >= 1;
              final when = slim ? from : time;
              return Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (!isBlock) Container(width: 3, color: mark),
                  Expanded(
                    child: ClipRect(
                      child: OverflowBox(
                        alignment: Alignment.topLeft,
                        maxHeight: double.infinity,
                        child: Padding(
                          padding: EdgeInsets.fromLTRB(6, small ? 1 : 5, 4, 2),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Row(
                                children: [
                                  if (icon != null && showsIcon) ...[
                                    PhosphorIcon(icon, size: 14, color: ink),
                                    const SizedBox(width: 4),
                                  ],
                                  Expanded(
                                    child: Text(
                                      event.title,
                                      maxLines: small || fits < _leastScale
                                          ? 1
                                          : max(1, (size.maxHeight - 24) ~/ 20),
                                      softWrap: fits >= _leastScale,
                                      overflow: TextOverflow.ellipsis,
                                      style: title,
                                    ),
                                  ),
                                ],
                              ),
                              if (!small) ...[
                                Text(
                                  when,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: placeStyle,
                                ),
                                if (size.maxHeight > 64 &&
                                    event.place.isNotEmpty)
                                  Text(
                                    event.place,
                                    maxLines: wrapsPlace ? 2 : 1,
                                    softWrap: wrapsPlace,
                                    overflow: TextOverflow.ellipsis,
                                    style: placeStyle,
                                  ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

/// An event in one line, for whole days and for the month.
class EventChip extends StatelessWidget {
  final CalendarEvent event;
  final VoidCallback? onTap;
  final bool time;
  const EventChip({
    super.key,
    required this.event,
    this.onTap,
    this.time = false,
  });

  @override
  Widget build(BuildContext context) {
    final colors = ColorScheme.of(context);
    final mark = markOf(context, event);
    final icon = eventIcon(event);
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 0, 2, 2),
      child: Material(
        color: Color.alphaBlend(
          mark.withValues(alpha: .26),
          colors.surfaceContainerLow,
        ),
        borderRadius: BorderRadius.circular(6),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Container(
            decoration: BoxDecoration(
              border: Border(left: BorderSide(color: mark, width: 3)),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
            child: Row(
              children: [
                if (icon == PhosphorIconsLight.flag) ...[
                  PhosphorIcon(icon!, size: 12),
                  const SizedBox(width: 3),
                ],
                Expanded(
                  child: Text(
                    time && !event.allDay
                        ? '${DateFormat('HH:mm').format(event.start)} '
                              '${event.title}'
                        : event.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextTheme.of(context).bodySmall,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _DueChip extends StatelessWidget {
  final String title;
  const _DueChip(this.title);

  @override
  Widget build(BuildContext context) {
    final color = ColorScheme.of(context).onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 1, 4, 1),
      child: Row(
        children: [
          PhosphorIcon(PhosphorIconsLight.square, size: 13, color: color),
          const SizedBox(width: 4),
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextTheme.of(context).bodySmall?.copyWith(color: color),
            ),
          ),
        ],
      ),
    );
  }
}
