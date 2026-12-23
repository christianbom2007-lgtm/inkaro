import 'dart:async';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:butterfly/services/weather.dart';
import 'package:butterfly/widgets/motion.dart';
import 'package:material_ui/material_ui.dart';

/// What the sky looks like at one moment.
@immutable
class SkyLook {
  final DateTime time;
  final Sky sky;

  /// Hours after midnight.
  final double rise, set;
  const SkyLook(this.time, this.sky, {this.rise = 7, this.set = 19});

  factory SkyLook.at(DateTime now, Forecast? forecast) {
    final time = forecast?.clock(now) ?? now;
    final day = forecast?.dayAt(time);
    double? hours(DateTime? e) => e == null ? null : e.hour + e.minute / 60;
    return SkyLook(
      time,
      forecast?.hourAt(time)?.sky ?? day?.sky ?? Sky.clear,
      rise: hours(day?.sunrise) ?? 7,
      set: hours(day?.sunset) ?? 19,
    );
  }

  double get hour => time.hour + time.minute / 60;

  /// 0 at night, 1 by day, and in between while the sun is near the horizon.
  double get light {
    double step(double x) => x <= 0
        ? 0
        : x >= 1
        ? 1
        : x * x * (3 - 2 * x);
    return min(step((hour - rise + .8) / 1.6), step((set + .8 - hour) / 1.6));
  }

  /// How red the sun colours the sky.
  double get glow {
    double near(double other) => max(0, 1 - (hour - other).abs() / 1.3);
    return max(near(rise), near(set));
  }

  /// How grey the clouds make it.
  double get grey => switch (sky) {
    Sky.clear => 0,
    Sky.fair => .15,
    Sky.cloudy => .72,
    Sky.fog => .8,
    Sky.rain || Sky.snow => .85,
    Sky.storm => .95,
  };

  int get clouds => switch (sky) {
    Sky.clear => 0,
    Sky.fair => 3,
    Sky.fog => 2,
    _ => 7,
  };

  /// Top and bottom of the sky. Dark enough for white writing at all times.
  (Color, Color) get colors {
    var top = Color.lerp(
      const Color(0xFF0B1130),
      const Color(0xFF1F5FAE),
      light,
    )!;
    var bottom = Color.lerp(
      const Color(0xFF27346B),
      const Color(0xFF4A8FCB),
      light,
    )!;
    final red = glow * (1 - grey * .8);
    top = Color.lerp(top, const Color(0xFF3E3473), red * .75)!;
    bottom = Color.lerp(bottom, const Color(0xFFD9774F), red * .85)!;
    final flat = Color.lerp(
      const Color(0xFF1A1F2C),
      sky == Sky.storm ? const Color(0xFF3A4252) : const Color(0xFF5B6B7E),
      light,
    )!;
    return (
      Color.lerp(top, flat, grey)!,
      Color.lerp(bottom, Color.lerp(flat, Colors.white, .1), grey)!,
    );
  }

  /// Along the way of the sun by day and of the moon by night, 0 to 1.
  double get way {
    if (hour >= rise && hour <= set) return (hour - rise) / (set - rise);
    final night = 24 - (set - rise);
    return ((hour > set ? hour - set : hour + 24 - set) / night).clamp(0, 1);
  }

  bool get isDay => hour >= rise && hour <= set;

  /// The age of the moon, 0 and 1 for a new one, .5 for a full one.
  double get moon {
    final days =
        time.toUtc().difference(DateTime.utc(2000, 1, 6, 18, 14)).inMinutes /
        1440;
    return (days / 29.530588853) % 1;
  }

  /// Under a clear sky by day nothing moves, so nothing has to be drawn.
  bool get moves => sky != Sky.clear || light < .6;

  bool looksLike(SkyLook other) =>
      sky == other.sky &&
      rise == other.rise &&
      set == other.set &&
      time.day == other.time.day &&
      (hour - other.hour).abs() < .1;
}

/// The sky as a picture that moves a little.
class LivingSky extends StatefulWidget {
  final SkyLook look;
  const LivingSky({super.key, required this.look});

  @override
  State<LivingSky> createState() => _LivingSkyState();
}

class _LivingSkyState extends State<LivingSky> with WidgetsBindingObserver {
  /// Calm movements look the same with few pictures, and the battery lasts.
  static const _pause = Duration(milliseconds: 40);
  static ui.Image? _cloud;

  final _time = ValueNotifier(0.0);
  Timer? _timer;
  bool _visible = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _cloud ??= _drawCloud();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _update();
  }

  @override
  void didUpdateWidget(LivingSky oldWidget) {
    super.didUpdateWidget(oldWidget);
    _update();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _visible = state == AppLifecycleState.resumed;
    _update();
  }

  void _update() {
    final runs =
        _visible &&
        widget.look.moves &&
        TickerMode.valuesOf(context).enabled &&
        motion(context, 1) != Duration.zero;
    if (runs == (_timer != null)) return;
    _timer?.cancel();
    _timer = runs ? Timer.periodic(_pause, (_) => _time.value += .04) : null;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    _time.dispose();
    super.dispose();
  }

  static ui.Image _drawCloud() {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final paint = Paint()
      ..color = Colors.white
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 11);
    for (final (x, y, r) in const [
      (70.0, 86.0, 26.0),
      (110.0, 66.0, 38.0),
      (156.0, 60.0, 42.0),
      (196.0, 82.0, 30.0),
      (132.0, 92.0, 30.0),
    ]) {
      canvas.drawCircle(Offset(x, y), r, paint);
    }
    final picture = recorder.endRecording();
    final image = picture.toImageSync(270, 150);
    picture.dispose();
    return image;
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(
      size: Size.infinite,
      painter: SkyPainter(widget.look, _time, _cloud!),
    ),
  );
}

class SkyPainter extends CustomPainter {
  final SkyLook look;
  final ValueNotifier<double> time;
  final ui.Image cloud;
  SkyPainter(this.look, this.time, this.cloud) : super(repaint: time);

  /// The same numbers every time, so that no star ever jumps.
  static final _spots = () {
    final random = Random(7);
    return [
      for (var i = 0; i < 90; i++)
        (random.nextDouble(), random.nextDouble(), random.nextDouble()),
    ];
  }();

  @override
  void paint(Canvas canvas, Size size) {
    final now = time.value, area = Offset.zero & size;
    final (top, bottom) = look.colors;
    canvas
      ..save()
      ..clipRect(area)
      ..drawRect(
        area,
        Paint()
          ..isAntiAlias = false
          ..shader = ui.Gradient.linear(area.topCenter, area.bottomCenter, [
            top,
            bottom,
          ]),
      );
    if (look.light < .6) _stars(canvas, size, now);
    _body(canvas, size);
    _clouds(canvas, size, now);
    switch (look.sky) {
      case Sky.fog:
        _fog(canvas, size, now);
      case Sky.rain:
        _rain(canvas, size, now, 60);
      case Sky.storm:
        _rain(canvas, size, now, 85);
        // A far lightning now and then, soft and never twice in a row.
        final since = now % 11 - 7;
        if (since >= 0 && since < .5) {
          canvas.drawRect(
            area,
            Paint()
              ..color = Colors.white.withValues(alpha: .2 * (1 - since * 2)),
          );
        }
      case Sky.snow:
        _snow(canvas, size, now);
      default:
        break;
    }
    // The writing on the left stays readable in front of everything.
    // Without smooth edges, as Impeller breaks off a gradient longer than
    // about 256 in a rectangle that has them.
    canvas
      ..drawRect(
        area,
        Paint()
          ..isAntiAlias = false
          ..shader = ui.Gradient.linear(
            area.centerLeft,
            area.center + Offset(size.width * .2, 0),
            const [Color(0x59000000), Color(0x00000000)],
          ),
      )
      ..restore();
  }

  void _stars(Canvas canvas, Size size, double now) {
    final seen = (1 - look.light / .6) * (1 - look.grey);
    if (seen <= 0) return;
    for (var group = 0; group < 3; group++) {
      canvas.drawPoints(
        ui.PointMode.points,
        [
          for (var i = group; i < _spots.length; i += 3)
            Offset(_spots[i].$1 * size.width, _spots[i].$2 * size.height * .85),
        ],
        Paint()
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 1.3 + group * .6
          ..color = Colors.white.withValues(
            alpha: seen * (.62 + .3 * sin(now * (.7 + group * .3) + group * 2)),
          ),
      );
    }
  }

  /// Sun or moon on its way from the left to the right.
  void _body(Canvas canvas, Size size) {
    if (look.grey > .75) return;
    final way = look.way;
    final at = Offset(
      size.width * (.42 + .52 * way),
      size.height * (.86 - .62 * sin(pi * way)),
    );
    final radius = min(26.0, size.height * .16);
    if (look.isDay) {
      final warm = Color.lerp(
        const Color(0xFFFFE9A8),
        const Color(0xFFFFB067),
        look.glow,
      )!;
      final far = radius * 4.6;
      canvas
        ..drawCircle(
          at,
          far,
          Paint()
            ..shader = ui.Gradient.radial(
              at,
              far,
              [
                warm.withValues(alpha: .6 * (1 - look.grey)),
                warm.withValues(alpha: .16 * (1 - look.grey)),
                warm.withValues(alpha: 0),
              ],
              const [.15, .45, 1],
            ),
        )
        ..drawCircle(
          at,
          radius,
          Paint()..color = warm.withValues(alpha: 1 - look.grey * .6),
        );
      return;
    }
    final seen = 1 - look.grey * .8;
    const pale = Color(0xFFF1EFDF);
    canvas
      ..drawCircle(
        at,
        radius * 3,
        Paint()
          ..shader = ui.Gradient.radial(at, radius * 3, [
            pale.withValues(alpha: .22 * seen),
            pale.withValues(alpha: 0),
          ]),
      )
      ..drawCircle(
        at,
        radius * .8,
        Paint()..color = pale.withValues(alpha: .1 * seen),
      )
      ..drawPath(
        moonPath(at, radius * .8, look.moon),
        Paint()..color = pale.withValues(alpha: seen),
      );
  }

  void _clouds(Canvas canvas, Size size, double now) {
    final tone = Color.lerp(
      const Color(0xFF55607A),
      Colors.white,
      look.light * (1 - .45 * look.grey),
    )!;
    final source =
        Offset.zero & Size(cloud.width.toDouble(), cloud.height.toDouble());
    for (var i = 0; i < look.clouds; i++) {
      final (x, y, z) = _spots[i * 5 + 2];
      final width = (150 + 150 * z) * (size.height / 190).clamp(.8, 1.4);
      final far = size.width + width;
      final left = (x * far + now * (3 + 6 * z)) % far - width;
      canvas.drawImageRect(
        cloud,
        source,
        Rect.fromLTWH(left, (y * .7 - .25) * size.height, width, width * .55),
        Paint()
          ..filterQuality = FilterQuality.low
          ..colorFilter = ColorFilter.mode(tone, BlendMode.srcIn)
          ..color = Colors.white.withValues(alpha: .34 + .22 * z),
      );
    }
  }

  void _rain(Canvas canvas, Size size, double now, int drops) {
    final lines = Float32List(drops * 4);
    for (var i = 0; i < drops; i++) {
      final (x, y, z) = _spots[i];
      final length = 9 + 9 * z;
      final fall = (y + now * (1.1 + .7 * z)) % 1.15;
      final top = fall * (size.height + 20) - 20;
      final left = x * (size.width + 40) - fall * 18;
      lines
        ..[i * 4] = left
        ..[i * 4 + 1] = top
        ..[i * 4 + 2] = left - length * .16
        ..[i * 4 + 3] = top + length;
    }
    canvas.drawRawPoints(
      ui.PointMode.lines,
      lines,
      Paint()
        ..strokeWidth = 1.2
        ..strokeCap = StrokeCap.round
        ..color = Colors.white.withValues(alpha: .38),
    );
  }

  void _snow(Canvas canvas, Size size, double now) {
    for (var group = 0; group < 2; group++) {
      canvas.drawPoints(
        ui.PointMode.points,
        [
          for (var i = group; i < 70; i += 2)
            Offset(
              _spots[i].$1 * size.width + 9 * sin(now * .8 + i),
              ((_spots[i].$2 + now * (.05 + .05 * _spots[i].$3)) % 1) *
                      (size.height + 10) -
                  5,
            ),
        ],
        Paint()
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 2.4 + group * 1.6
          ..color = Colors.white.withValues(alpha: .8),
      );
    }
  }

  void _fog(Canvas canvas, Size size, double now) {
    for (var i = 0; i < 3; i++) {
      final y = size.height * (.35 + .24 * i);
      final band = Rect.fromCenter(
        center: Offset(size.width * (.5 + .18 * sin(now * .12 + i * 2)), y),
        width: size.width * 1.5,
        height: size.height * .34,
      );
      canvas.drawRect(
        band,
        Paint()
          ..isAntiAlias = false
          ..shader = ui.Gradient.linear(
            band.topCenter,
            band.bottomCenter,
            [
              const Color(0x00FFFFFF),
              Colors.white.withValues(alpha: .13 + .03 * i),
              const Color(0x00FFFFFF),
            ],
            const [0, .5, 1],
          ),
      );
    }
  }

  @override
  bool shouldRepaint(SkyPainter old) => !old.look.looksLike(look);
}

/// The lit part of the moon. [age] is 0 for a new moon and .5 for a full one.
Path moonPath(Offset center, double radius, double age) {
  final grows = age < .5;
  // From -1 for a new moon to 1 for a full one.
  final width = -cos(2 * pi * age);
  final half = Rect.fromCircle(center: center, radius: radius);
  final edge = Rect.fromCenter(
    center: center,
    width: 2 * radius * width.abs(),
    height: 2 * radius,
  );
  // In the north the right side is lit while the moon grows.
  final side = Path()..addArc(half, grows ? -pi / 2 : pi / 2, pi);
  final oval = Path()..addOval(edge);
  return Path.combine(
    width > 0 ? PathOperation.union : PathOperation.difference,
    side..close(),
    oval,
  );
}
