import 'dart:async';
import 'dart:isolate';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:butterfly/services/logger.dart';
import 'package:butterfly/services/page_code.dart';
import 'package:butterfly/services/photo.dart';
import 'package:butterfly/services/sheet_finder.dart';
import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

/// What the camera sees at the moment.
enum LiveState {
  searching('Halte die Kamera über das Blatt.'),
  dark('Es ist zu dunkel. Mach Licht an.'),
  small('Geh näher ran.'),
  unsure('Fast. Zeig alle vier Ecken.'),
  found('Blatt erkannt. Kurz ruhig halten …'),
  taken('Aufgenommen. Zeig das nächste Blatt, oder füge es ein.'),
  nothing(
    'Noch kein Blatt erkannt. Zeig das ganze Blatt, am besten auf einem '
    'andersfarbigen Untergrund. Auslösen geht trotzdem.',
  );

  final String text;
  const LiveState(this.text);
}

/// Looks at the running camera picture and tells where the sheet is.
///
/// It takes small copies of what is on the screen. So the frame fits however
/// the camera is built in, and the camera does not have to deliver anything
/// besides its preview.
class LiveSheet extends ChangeNotifier {
  final GlobalKey boundary;
  final VoidCallback onSteady;

  /// Called with the code of a sheet that was printed by this app.
  final ValueChanged<PageCode>? onCode;

  LiveSheet({required this.boundary, required this.onSteady, this.onCode});

  static const _pause = Duration(milliseconds: 160);
  static const _steadyFor = Duration(milliseconds: 1100);
  static const _patience = Duration(seconds: 5);

  LiveState state = LiveState.searching;
  Corners? corners;

  /// From 0 to 1 while the sheet is held still.
  double steady = 0;

  /// Whether to call [onSteady]. After a photo the sheet has to change first.
  bool automatic = true;
  Corners? _taken;

  Timer? _timer;
  bool _running = false, _disposed = false;
  int _blank = 0, _missed = 0, _looks = 0;
  final _since = Stopwatch(), _still = Stopwatch();

  void start() {
    if (_running || _disposed) return;
    _running = true;
    _since
      ..reset()
      ..start();
    _still
      ..stop()
      ..reset();
    _timer = Timer(_pause, _look);
  }

  void stop() {
    _running = false;
    _timer?.cancel();
    _set(LiveState.searching, null, 0);
  }

  /// The sheet in view has been photographed.
  void taken() {
    _taken = corners;
    _still
      ..stop()
      ..reset();
    steady = 0;
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _look() async {
    try {
      final picture = await _copy();
      if (!_running || _disposed) return;
      if (picture != null) {
        final seen = await Isolate.run(() => _find(picture));
        if (!_running || _disposed) return;
        _judge(seen);
      }
      // A code needs a sharper picture, so it is looked for less often.
      if (onCode != null && _looks++ % 3 == 0) {
        final sharp = await _copy(1400);
        if (!_running || _disposed || sharp == null) return _next();
        final code = await findPageCode(sharp.rgba, sharp.width, sharp.height);
        if (_running && !_disposed && code != null) onCode!(code);
      }
    } catch (error, stackTrace) {
      talker.info('Livesuche', error, stackTrace);
      // Taking the photo works without it.
      _blank += 5;
    }
    _next();
  }

  void _next() {
    if (_running && !_disposed && _blank < 30) _timer = Timer(_pause, _look);
  }

  Future<Pixels?> _copy([double longest = 260]) async {
    final box = boundary.currentContext?.findRenderObject();
    if (box is! RenderRepaintBoundary || !box.attached || box.size.isEmpty) {
      return null;
    }
    final image = await box.toImage(
      pixelRatio: min(2, longest / box.size.longestSide),
    );
    try {
      final data = await image.toByteData(
        format: ui.ImageByteFormat.rawStraightRgba,
      );
      return data == null
          ? null
          : Pixels(image.width, image.height, data.buffer.asUint8List());
    } finally {
      image.dispose();
    }
  }

  static ({double light, double score, Corners? corners}) _find(Pixels p) {
    final finder = SheetFinder.rgba(p.rgba, p.width, p.height, longest: 240);
    final found = finder.find();
    return (
      light: finder.brightness,
      score: found?.score ?? 0,
      corners: found?.within(finder),
    );
  }

  void _judge(({double light, double score, Corners? corners}) seen) {
    if (seen.light < 1) {
      // Some graphics drivers leave the camera out of copies.
      _blank++;
      return;
    }
    _blank = 0;
    final now = seen.corners, before = corners;
    if (now == null) {
      _still
        ..stop()
        ..reset();
      // A single miss does not make the frame flicker.
      if (before != null && ++_missed < 3) return _set(state, before, 0);
      _taken = null;
      return _set(
        seen.light < 40
            ? LiveState.dark
            : _since.elapsed > _patience
            ? LiveState.nothing
            : LiveState.searching,
        null,
        0,
      );
    }
    _missed = 0;
    _since.reset();
    final moved = before == null ? 1.0 : _between(before, now);
    if (_taken case final taken? when _between(taken, now) > .1) _taken = null;
    final large = _size(now) > .12;
    final sure = seen.score >= SheetFinder.sure;
    if (moved > .03 || !sure || !large) {
      _still
        ..stop()
        ..reset();
    } else {
      _still.start();
    }
    final shown = moved < .08
        ? Corners([
            for (var i = 0; i < 4; i++)
              Offset.lerp(before!.points[i], now.points[i], .5)!,
          ])
        : now;
    final done = _taken != null
        ? 0.0
        : min(1.0, _still.elapsedMilliseconds / _steadyFor.inMilliseconds);
    _set(
      !large
          ? LiveState.small
          : _taken != null
          ? LiveState.taken
          : sure
          ? LiveState.found
          : LiveState.unsure,
      shown,
      done,
    );
    if (done >= 1 && automatic) {
      taken();
      onSteady();
    }
  }

  static double _between(Corners a, Corners b) =>
      [for (var i = 0; i < 4; i++) (a.points[i] - b.points[i]).distance]
          .reduce(max);

  static double _size(Corners c) {
    var area = 0.0;
    for (var i = 0; i < 4; i++) {
      final a = c.points[i], b = c.points[(i + 1) % 4];
      area += (a.dx * b.dy - b.dx * a.dy) / 2;
    }
    return area;
  }

  void _set(LiveState next, Corners? where, double held) {
    if (_disposed) return;
    if (state == next && corners == where && steady == held) return;
    state = next;
    corners = where;
    steady = held;
    notifyListeners();
  }
}

/// The frame around the sheet in the camera picture.
class LiveFrame extends StatelessWidget {
  final LiveSheet live;
  const LiveFrame(this.live, {super.key});

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: ListenableBuilder(
      listenable: live,
      builder: (context, _) => TweenAnimationBuilder<double>(
        tween: Tween(end: live.corners == null ? 0 : 1),
        duration: const Duration(milliseconds: 180),
        builder: (context, shown, _) => CustomPaint(
          size: Size.infinite,
          painter: _FramePainter(
            live.corners,
            live.state == LiveState.found || live.state == LiveState.taken
                ? ColorScheme.of(context).primary
                : Colors.white,
            shown,
            live.automatic ? live.steady : 0,
          ),
        ),
      ),
    ),
  );
}

class _FramePainter extends CustomPainter {
  final Corners? corners;
  final Color color;
  final double shown, steady;
  const _FramePainter(this.corners, this.color, this.shown, this.steady);

  @override
  void paint(Canvas canvas, Size size) {
    final corners = this.corners;
    if (corners == null) return;
    final points = [
      for (final e in corners.points)
        Offset(e.dx * size.width, e.dy * size.height),
    ];
    final outline = Path()..addPolygon(points, true);
    canvas.drawPath(
      outline,
      Paint()..color = color.withValues(alpha: (.12 + .16 * steady) * shown),
    );
    canvas.drawPath(
      outline,
      Paint()
        ..color = color.withValues(alpha: shown)
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = 3 + 3 * steady,
    );
    for (final point in points) {
      canvas.drawCircle(
        point,
        7,
        Paint()..color = Colors.white.withValues(alpha: shown),
      );
    }
  }

  @override
  bool shouldRepaint(_FramePainter old) =>
      old.corners != corners ||
      old.color != color ||
      old.shown != shown ||
      old.steady != steady;
}
