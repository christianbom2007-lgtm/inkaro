import 'dart:async';
import 'dart:math';

import 'package:butterfly/services/calendar_sheet.dart' show weekOf;
import 'package:butterfly/widgets/motion.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Monday, 5 January 1970, is where the counting starts. In UTC, because a day
/// is not always 24 hours long.
int _dayNumber(DateTime day) => DateTime.utc(
  day.year,
  day.month,
  day.day,
).difference(DateTime.utc(1970, 1, 5)).inDays;

DateTime _dayOf(int number) => DateTime(1970, 1, 5 + number);

/// Days or weeks next to each other. They hang on the finger, settle softly,
/// and the ones on both sides are ready before anybody looks.
class DayPages extends StatefulWidget {
  final DateTime day;

  /// How many days are on one page: 1 or 7.
  final int days;
  final bool locked;

  /// While a page passes the middle, and once it came to rest.
  final ValueChanged<DateTime> onPassing, onDay;
  final Widget Function(DateTime from) builder;
  const DayPages({
    super.key,
    required this.day,
    required this.days,
    this.locked = false,
    required this.onPassing,
    required this.onDay,
    required this.builder,
  });

  @override
  State<DayPages> createState() => _DayPagesState();
}

class _DayPagesState extends State<DayPages> {
  int _pageOf(DateTime day) => _dayNumber(day) ~/ widget.days;

  late int _page = _pageOf(widget.day);
  late final _controller = PageController(initialPage: _page);

  /// The same weekday on another page.
  DateTime _on(int page) =>
      _dayOf(page * widget.days + _dayNumber(widget.day) % widget.days);

  @override
  void didUpdateWidget(DayPages old) {
    super.didUpdateWidget(old);
    final target = _pageOf(widget.day);
    if (target == _page) return;
    final forward = target > _page;
    final far = (target - _page).abs() > 1;
    _page = target;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_controller.hasClients) return;
      final duration = motion(context, 280);
      if (duration == Duration.zero) return _controller.jumpToPage(target);
      _going = true;
      // Nobody needs to see all the weeks in between.
      if (far) _controller.jumpToPage(target + (forward ? -1 : 1));
      unawaited(
        _controller
            .animateToPage(
              target,
              duration: duration,
              curve: Curves.easeOutCubic,
            )
            .whenComplete(() => _going = false),
      );
    });
  }

  bool _going = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  bool _rested(ScrollEndNotification notification) {
    if (notification.depth != 0 || !_controller.hasClients) return false;
    final page = _controller.page!.round();
    if ((page - _controller.page!).abs() > .01 || page == _page) return false;
    final day = _on(page);
    _page = page;
    unawaited(HapticFeedback.selectionClick());
    widget.onDay(day);
    return false;
  }

  @override
  Widget build(BuildContext context) => ScrollConfiguration(
    // The mouse pulls here too, there is nothing to select by dragging.
    behavior: ScrollConfiguration.of(context).copyWith(
      dragDevices: PointerDeviceKind.values.toSet(),
      scrollbars: false,
    ),
    child: NotificationListener<ScrollEndNotification>(
      onNotification: _rested,
      child: PageView.builder(
        controller: _controller,
        allowImplicitScrolling: true,
        physics: widget.locked ? const NeverScrollableScrollPhysics() : null,
        onPageChanged: (page) {
          if (!_going) widget.onPassing(_on(page));
        },
        itemBuilder: (context, page) => ScrollConfiguration(
          behavior: const MaterialScrollBehavior(),
          child: RepaintBoundary(
            child: widget.builder(_dayOf(page * widget.days)),
          ),
        ),
      ),
    ),
  );
}

/// Weeks below each other without an end.
class EndlessWeeks extends StatefulWidget {
  /// Any day in the month at the top.
  final DateTime month;
  final bool locked;
  final ValueChanged<DateTime> onMonth;
  final Widget Function(DateTime monday) builder;

  /// Tells which day lies at a place on the screen.
  final DayFinder? finder;
  const EndlessWeeks({
    super.key,
    required this.month,
    this.locked = false,
    required this.onMonth,
    required this.builder,
    this.finder,
  });

  static const rows = 6;

  @override
  State<EndlessWeeks> createState() => _EndlessWeeksState();
}

class _EndlessWeeksState extends State<EndlessWeeks> {
  ScrollController? _controller;
  double _row = 100;
  late DateTime _month = DateTime(widget.month.year, widget.month.month);

  static int _rowOf(DateTime month) =>
      _dayNumber(weekOf(DateTime(month.year, month.month))) ~/ 7;

  @override
  void initState() {
    super.initState();
    widget.finder?._weeks = _dayAt;
  }

  @override
  void dispose() {
    if (widget.finder?._weeks == _dayAt) widget.finder?._weeks = null;
    _controller?.dispose();
    super.dispose();
  }

  DateTime? _dayAt(Offset global) {
    final box = context.findRenderObject();
    if (box is! RenderBox || _controller?.hasClients != true) return null;
    final at = box.globalToLocal(global);
    if (!(Offset.zero & box.size).contains(at)) return null;
    final row = (_controller!.offset + at.dy) ~/ _row;
    return _dayOf(row * 7 + (at.dx / box.size.width * 7).floor());
  }

  @override
  void didUpdateWidget(EndlessWeeks old) {
    super.didUpdateWidget(old);
    final month = DateTime(widget.month.year, widget.month.month);
    if (month == _month) return;
    final forward = month.isAfter(_month);
    final far = _dayNumber(month) - _dayNumber(_month);
    _month = month;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _controller?.hasClients != true) return;
      final target = _rowOf(month) * _row, duration = motion(context, 340);
      if (duration == Duration.zero) return _controller!.jumpTo(target);
      if (far.abs() > 45) {
        _controller!.jumpTo(target + (forward ? -5 : 5) * _row);
      }
      _going = true;
      unawaited(
        _controller!
            .animateTo(target, duration: duration, curve: Curves.easeOutCubic)
            .whenComplete(() => _going = false),
      );
    });
  }

  /// On the way to a month that was asked for the ones in between do not count.
  bool _going = false;

  void _moved() {
    if (_going) return;
    // The Thursday of the third row says which month fills the view.
    final row = (_controller!.offset / _row).round() + 2;
    final day = _dayOf(row * 7 + 3), month = DateTime(day.year, day.month);
    if (month == _month) return;
    _month = month;
    widget.onMonth(month);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, size) {
      final row = max(52.0, size.maxHeight / EndlessWeeks.rows);
      if (_controller == null || row != _row) {
        // The same week stays at the top when the window changes its size.
        final top = _controller?.hasClients == true
            ? _controller!.offset / _row
            : _rowOf(_month).toDouble();
        final old = _controller;
        if (old != null) {
          WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
        }
        _row = row;
        _controller = ScrollController(initialScrollOffset: top * row)
          ..addListener(_moved);
      }
      return ScrollConfiguration(
        behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
        child: ListView.builder(
          key: ValueKey(row),
          controller: _controller,
          physics: widget.locked
              ? const NeverScrollableScrollPhysics()
              : _RowPhysics(row),
          itemExtent: row,
          itemBuilder: (context, index) =>
              RepaintBoundary(child: widget.builder(_dayOf(index * 7))),
        ),
      );
    },
  );
}

/// Comes to rest with a whole week at the top.
class _RowPhysics extends ScrollPhysics {
  final double row;
  const _RowPhysics(this.row, {super.parent});

  @override
  _RowPhysics applyTo(ScrollPhysics? ancestor) =>
      _RowPhysics(row, parent: buildParent(ancestor));

  @override
  Simulation? createBallisticSimulation(
    ScrollMetrics position,
    double velocity,
  ) {
    final free = super.createBallisticSimulation(position, velocity);
    final end = free?.x(double.infinity) ?? position.pixels;
    final target = ((end.isFinite ? end : position.pixels) / row).round() * row;
    if ((target - position.pixels).abs() < .5) return null;
    return ScrollSpringSimulation(
      SpringDescription.withDampingRatio(mass: .5, stiffness: 60, ratio: 1.05),
      position.pixels,
      target,
      velocity,
      tolerance: toleranceFor(position),
    );
  }

  @override
  bool get allowImplicitScrolling => true;
}

/// Finds the day under two fingers.
class DayFinder {
  DateTime? Function(Offset global)? _weeks;
  DateTime? inWeeks(Offset global) => _weeks?.call(global);
}

/// Two fingers, the touchpad or Ctrl and the wheel go from the month to the
/// week to the day and back. What is below follows the fingers a little, so
/// that they feel where it goes.
class PinchZoom extends StatefulWidget {
  /// [closer] towards the day. [at] is the place between the fingers.
  final void Function(bool closer, Offset at) onZoom;
  final Widget Function(BuildContext context, bool pinching) builder;
  const PinchZoom({super.key, required this.onZoom, required this.builder});

  @override
  State<PinchZoom> createState() => _PinchZoomState();
}

class _PinchZoomState extends State<PinchZoom> {
  final _fingers = <int, Offset>{};
  double _start = 0, _scale = 1;
  Offset _middle = Offset.zero;
  DateTime _wheel = DateTime(0);

  bool get _pinching => _start > 0;

  void _down(PointerDownEvent event) {
    if (event.kind != PointerDeviceKind.touch) return;
    _fingers[event.pointer] = event.position;
    if (_fingers.length != 2) return;
    final [a, b] = _fingers.values.toList();
    setState(() {
      _start = max(40, (a - b).distance);
      _scale = 1;
      _middle = (a + b) / 2;
    });
  }

  void _move(PointerMoveEvent event) {
    if (!_fingers.containsKey(event.pointer)) return;
    _fingers[event.pointer] = event.position;
    if (!_pinching || _fingers.length < 2) return;
    final [a, b, ...] = _fingers.values.toList();
    setState(() => _scale = (a - b).distance / _start);
  }

  void _up(PointerEvent event) {
    if (_fingers.remove(event.pointer) == null || !_pinching) return;
    if (_fingers.length < 2) _end();
  }

  void _end() {
    final scale = _scale;
    setState(() {
      _start = 0;
      _scale = 1;
    });
    if (scale > 1.25 || scale < .8) widget.onZoom(scale > 1, _middle);
  }

  void _signal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent ||
        !HardwareKeyboard.instance.isControlPressed) {
      return;
    }
    GestureBinding.instance.pointerSignalResolver.register(event, (_) {
      // One turn of the wheel is many events.
      final now = DateTime.now();
      if (now.difference(_wheel) < const Duration(milliseconds: 350)) return;
      _wheel = now;
      widget.onZoom(event.scrollDelta.dy < 0, event.position);
    });
  }

  @override
  Widget build(BuildContext context) {
    final box = context.findRenderObject();
    final alignment = box is RenderBox && box.hasSize && !box.size.isEmpty
        ? () {
            final at = box.globalToLocal(_middle);
            return Alignment(
              (at.dx / box.size.width * 2 - 1).clamp(-1, 1),
              (at.dy / box.size.height * 2 - 1).clamp(-1, 1),
            );
          }()
        : Alignment.center;
    return Listener(
      onPointerDown: _down,
      onPointerMove: _move,
      onPointerUp: _up,
      onPointerCancel: _up,
      onPointerSignal: _signal,
      onPointerPanZoomStart: (event) => _middle = event.position,
      onPointerPanZoomUpdate: (event) {
        if ((event.scale - 1).abs() < .02 && !_pinching) return;
        setState(() {
          _start = 1;
          _scale = event.scale;
        });
      },
      onPointerPanZoomEnd: (_) {
        if (_pinching) _end();
      },
      child: AnimatedScale(
        scale: 1 + ((_scale - 1) * .3).clamp(-.14, .2),
        alignment: alignment,
        duration: motion(context, _pinching ? 0 : 220),
        curve: Curves.easeOutBack,
        child: widget.builder(context, _pinching),
      ),
    );
  }
}
