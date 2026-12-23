import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:butterfly/cubits/settings.dart';
import 'package:butterfly/cubits/transform.dart';
import 'package:butterfly/renderers/renderer.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_leap/material_leap.dart';
import 'package:material_ui/material_ui.dart';

/// Small extras that only please the eye. Each one can be turned off, and all
/// of them are off when the device asks for less motion.
enum PageEffect {
  turn('Seiten umblättern', 'Beim Wechsel mit den Seitenknöpfen'),
  crumple('Gelöschte Seiten zerknüllen', 'Sie fliegen als Papierball weg'),
  crumbs('Radierkrümel', 'Sie fallen und werden weggepustet'),
  ink(
    'Nasse Tinte',
    'Frische Striche glänzen kurz und trocknen dann',
    atStart: false,
  ),
  glow('Leuchtende Textmarker', 'Auf dunklem Papier'),
  depth(
    'Titelblätter mit Tiefe',
    'Auf der Startseite, beim Kippen des Tablets oder unter der Maus',
    atStart: false,
  ),
  sky('Lebendiger Himmel', 'Die Tagesseite folgt Uhrzeit und Wetter'),
  shelf(
    'Bücherregal',
    'Notizbücher stehen mit Buchrücken im Regal, volle Hefte sind dicker',
    atStart: false,
  ),
  open('Buch aufschlagen', 'Der Deckel klappt auf, wenn du es öffnest'),
  fan(
    'Seitenfächer',
    'Zwei Finger auf einem Notizbuch spreizen oder „Seiten auffächern“ im Menü',
    atStart: false,
  ),
  wear(
    'Gebrauchsspuren',
    'Oft geöffnete Notizbücher bekommen Knicke und ein Lesebändchen',
    atStart: false,
  ),
  secret(
    'Geheimtinte',
    'Ein Stift unter „Hinzufügen“, dessen Schrift erst beim Reiben erscheint',
    atStart: false,
  );

  final String label, description;

  /// Whether it is on before anybody has chosen.
  final bool atStart;
  const PageEffect(this.label, this.description, {this.atStart = true});

  /// Kept in the settings as soon as it differs from the start.
  String get flag => atStart ? 'ohne_$name' : 'mit_$name';

  /// One switch for all of them. What was chosen for each one stays.
  static const allOff = 'ohne_effekte';

  static bool areOn(ButterflySettings settings) => !settings.hasFlag(allOff);

  /// What has to be kept so that it is on or off.
  Map<String, bool> choose(bool on) => {flag: on != atStart};

  bool isChosen(ButterflySettings settings) =>
      settings.hasFlag(flag) != atStart;

  bool isOn(ButterflySettings settings) =>
      areOn(settings) && isChosen(settings);
}

/// Turns every effect off at once, or back to what was chosen for each.
void setEffects(BuildContext context, bool on) {
  final cubit = context.read<SettingsCubit>();
  on ? cubit.removeFlag(PageEffect.allOff) : cubit.addFlag(PageEffect.allOff);
}

/// The trail of a laser pointer.
class _Laser {
  final Color color;
  final double width, hold, fade;

  /// Whether the whole trail vanishes at once instead of burning away.
  final bool together;
  final points = <(Offset, double)>[];
  bool held = true;
  _Laser(this.color, this.width, this.hold, this.fade, this.together);
}

/// A stroke of secret ink that can be read for a while.
class _Revealed {
  final Path path;
  final Color color;
  double shown = 0, until;
  _Revealed(this.path, this.color, this.until);
}

/// A sheet that is just leaving the screen.
class _Leaving {
  final ui.Image image;

  /// Where the sheet was, in the coordinates of the screen.
  final Rect place;
  final bool removed, forward;
  final Color back;

  /// Seconds that were shown. A slow device skips no part of it.
  double shown = 0;
  _Mesh? mesh;
  _Leaving(this.image, this.place, this.removed, this.forward, this.back);
}

class _Crumb {
  Offset at, speed;
  final double size, turn;
  double angle;
  final Color color;

  /// How long it already exists, and since when it is blown away.
  double age = 0;
  double? blown;
  _Crumb(this.at, this.speed, this.size, this.turn, this.angle, this.color);
}

class _Wet {
  final Path path;
  final double width;
  final bool light;
  Duration? start;
  _Wet(this.path, this.width, this.light);
}

/// Draws the effects above the page. There is only work to do while something
/// moves. In between the ticker stands still and costs nothing.
class PageEffects extends ChangeNotifier {
  static const _turning = Duration(milliseconds: 620),
      _crumpling = Duration(milliseconds: 950),
      _drying = Duration(milliseconds: 1100);
  static const _mostCrumbs = 90, _mostWet = 10;

  final bool Function(PageEffect effect) isOn;
  late final Ticker _ticker;
  final _random = Random();

  _Leaving? _leaving;
  final _crumbs = <_Crumb>[];
  final _wet = <_Wet>[];
  final _lasers = <int, _Laser>{};
  final _burning = <_Laser>[];
  final _secrets = <String, _Revealed>{};
  ({Offset at, Color color, double width})? _aim;
  double _time = 0, _lastShine = 0;
  Duration _now = Duration.zero;

  PageEffects(TickerProvider vsync, this.isOn) {
    _ticker = vsync.createTicker(_tick);
  }

  bool get isActive =>
      _leaving != null ||
      _crumbs.isNotEmpty ||
      _wet.isNotEmpty ||
      _lasers.isNotEmpty ||
      _burning.isNotEmpty ||
      _secrets.isNotEmpty;

  void _run() {
    if (_ticker.isActive) return;
    _now = Duration.zero;
    for (final wet in _wet) {
      wet.start = null;
    }
    _ticker.start();
  }

  /// [image] shows the sheet at [place]. This takes a copy of it.
  void leave(
    ui.Image image,
    Rect place, {
    required bool removed,
    required bool forward,
    required Color back,
  }) {
    if (!isOn(removed ? PageEffect.crumple : PageEffect.turn)) return;
    if (place.isEmpty) return;
    _leaving?.image.dispose();
    _leaving = _Leaving(image.clone(), place, removed, forward, back);
    _run();
    notifyListeners();
  }

  /// Something was rubbed off at [at] on the page.
  void rub(Offset at, double radius, Color color) {
    if (!isOn(PageEffect.crumbs) || _crumbs.length >= _mostCrumbs) return;
    for (var i = 0; i < 2; i++) {
      final angle = _random.nextDouble() * 2 * pi;
      final rubber = Color.lerp(
        const Color(0xFFD9D3CC),
        color.withValues(alpha: 1),
        .25 + _random.nextDouble() * .4,
      )!;
      _crumbs.add(
        _Crumb(
          at + Offset.fromDirection(angle, radius * _random.nextDouble()),
          Offset.fromDirection(angle, 10 + 26 * _random.nextDouble()),
          1.2 + 1.8 * _random.nextDouble(),
          (_random.nextDouble() - .5) * 9,
          angle,
          rubber,
        ),
      );
    }
    _run();
  }

  /// The eraser was lifted. Whoever did that blows the crumbs away.
  void blow() {
    for (final crumb in _crumbs) {
      crumb.blown ??= -_random.nextDouble() * .25;
    }
  }

  /// The laser pointer is held at [at] on the page. This is a tool and no
  /// ornament, so it works without the other effects as well.
  void shine(
    int pointer,
    Offset at, {
    required Color color,
    required double width,
    required double hold,
    required double fade,
    bool together = false,
    bool start = false,
  }) {
    _aim = null;
    if (start) dim(pointer);
    (_lasers[pointer] ??= _Laser(
      color,
      width,
      hold,
      max(.05, fade),
      together,
    )).points.add((at, _time));
    _lastShine = _time;
    _run();
    notifyListeners();
  }

  /// The laser pointer was lifted.
  void dim(int pointer) {
    final laser = _lasers.remove(pointer);
    if (laser == null) return;
    _burning.add(laser..held = false);
    _lastShine = _time;
  }

  /// Shows where the laser pointer would shine.
  void aim(Offset? at, Color color, double width) {
    if (at == null && _aim == null) return;
    _aim = at == null ? null : (at: at, color: color, width: width);
    notifyListeners();
  }

  /// Lets a stroke of secret ink be read for some [seconds].
  void reveal(PenRenderer renderer, {double seconds = 6}) {
    final id = renderer.element.id, path = renderer.outline;
    final paint = renderer.element.property.paint;
    if (!PenRenderer.hidesSecrets || id == null || path == null) return;
    if (_secrets[id] case final known?) {
      known.until = max(known.until, _time + seconds);
    } else {
      _secrets[id] = _Revealed(
        path,
        paint.previewColor.toColor(),
        _time + seconds,
      )..shown = seconds < 2 ? 1 : 0;
    }
    _run();
  }

  /// Forgets what belonged to the page that is no longer the current one.
  void changedPage() {
    _crumbs.clear();
    _wet.clear();
    _burning.clear();
    _lasers.clear();
    _secrets.clear();
    _aim = null;
  }

  /// A stroke was finished.
  void dry(PenRenderer renderer) {
    if (!isOn(PageEffect.ink) || renderer.isHighlighter) return;
    final paint = renderer.element.property.paint;
    final path = renderer.outline;
    if (path == null || paint is! SolidElementPaint || paint.blur > 0) return;
    if (_wet.length >= _mostWet) _wet.removeAt(0);
    _wet.add(
      _Wet(
        path,
        renderer.element.property.strokeWidth,
        paint.color.toColor().computeLuminance() > .55,
      ),
    );
    _run();
  }

  void _tick(Duration elapsed) {
    final passed = (elapsed - _now).inMicroseconds / 1e6;
    final step = min(.07, passed);
    _now = elapsed;
    _time += passed;
    for (final laser in [..._lasers.values, ..._burning]) {
      // The place the pen is at always shines.
      while (laser.points.length > (laser.held ? 1 : 0) &&
          _life(laser, laser.points.first.$2) <= 0) {
        laser.points.removeAt(0);
      }
    }
    _burning.removeWhere((e) => e.points.isEmpty);
    for (final secret in _secrets.values) {
      secret.shown = (secret.shown + (_time < secret.until ? 4 : -1.4) * step)
          .clamp(0.0, 1.0);
    }
    _secrets.removeWhere((_, e) => e.shown <= 0 && _time >= e.until);
    if (_leaving case final sheet?) {
      sheet.shown += step;
      final time = sheet.removed ? _crumpling : _turning;
      if (sheet.shown >= time.inMicroseconds / 1e6) {
        sheet.image.dispose();
        _leaving = null;
      }
    }
    for (final crumb in _crumbs) {
      crumb.age += step;
      var speed = crumb.speed * exp(-step * 7);
      if (crumb.blown case final blown?) {
        crumb.blown = blown + step;
        // A breath from the left, a little different for each one.
        if (blown > 0) speed += Offset(1500 + 260 * crumb.turn, -320) * step;
      } else if (crumb.age > 4) {
        crumb.blown = 0;
      }
      crumb
        ..speed = speed
        ..at += speed * step
        ..angle += crumb.turn * step * min(1, speed.distance / 30);
    }
    _crumbs.removeWhere((e) => (e.blown ?? 0) > .55);
    for (final wet in _wet) {
      wet.start ??= elapsed;
    }
    _wet.removeWhere((e) => elapsed - e.start! >= _drying);
    if (!isActive) _ticker.stop();
    notifyListeners();
  }

  /// From 1 for a fresh point to 0 for one that is burnt out.
  double _life(_Laser laser, double born) {
    if (laser.together) {
      if (_lasers.isNotEmpty) return 1;
      born = _lastShine;
    }
    return (1 - (_time - born - laser.hold) / laser.fade).clamp(0.0, 1.0);
  }

  void _paintLaser(Canvas canvas, _Laser laser, double zoom) {
    final points = <(Offset, double)>[];
    for (final (at, born) in laser.points) {
      // Points that lie on each other have no direction.
      if (points.isNotEmpty && (points.last.$1 - at).distance * zoom < 1) {
        continue;
      }
      points.add((at, _life(laser, born)));
    }
    if (points.isEmpty) return;
    final half = laser.width / 2 / zoom;
    final hot = Color.lerp(laser.color, Colors.white, .75)!;
    if (points.length > 1) {
      Path ribbon(double part) {
        final left = <Offset>[], right = <Offset>[];
        for (final (i, (at, life)) in points.indexed) {
          final before = points[max(0, i - 1)].$1;
          final after = points[min(points.length - 1, i + 1)].$1;
          final way = after - before;
          final side = way.distance == 0
              ? Offset.zero
              : Offset(-way.dy, way.dx) / way.distance;
          final width = half * part * Curves.easeOut.transform(life);
          left.add(at + side * width);
          right.add(at - side * width);
        }
        return Path()..addPolygon([...left, ...right.reversed], true);
      }

      final alpha = laser.together ? points.last.$2 : 1.0;
      canvas
        ..drawPath(
          ribbon(1.9),
          Paint()
            ..color = laser.color.withValues(alpha: .5 * alpha)
            ..maskFilter = MaskFilter.blur(BlurStyle.normal, half * 1.3),
        )
        ..drawPath(
          ribbon(1),
          Paint()..color = laser.color.withValues(alpha: alpha),
        )
        ..drawPath(ribbon(.42), Paint()..color = hot.withValues(alpha: alpha));
    }
    final (at, life) = points.last;
    _paintDot(canvas, at, laser.color, half * (laser.held ? 1 : life));
  }

  void _paintDot(Canvas canvas, Offset at, Color color, double half) {
    if (half <= 0) return;
    final radius = half * 4.2;
    canvas
      ..drawCircle(
        at,
        radius,
        Paint()
          ..shader = ui.Gradient.radial(
            at,
            radius,
            [
              color.withValues(alpha: .6),
              color.withValues(alpha: .18),
              color.withValues(alpha: 0),
            ],
            const [.2, .55, 1],
          ),
      )
      ..drawCircle(at, half * 1.35, Paint()..color = color)
      ..drawCircle(
        at,
        half * .75,
        Paint()..color = Color.lerp(color, Colors.white, .85)!,
      );
  }

  void _paint(Canvas canvas, Size size, CameraTransform transform) {
    if (isActive || _aim != null) {
      canvas.save();
      canvas
        ..scale(transform.size)
        ..rotate(transform.rotation)
        ..translate(-transform.position.dx, -transform.position.dy);
      for (final wet in _wet) {
        _paintWet(canvas, wet);
      }
      for (final crumb in _crumbs) {
        _paintCrumb(canvas, crumb, transform.size);
      }
      for (final secret in _secrets.values) {
        final alpha = Curves.easeInOut.transform(secret.shown);
        canvas.drawPath(
          secret.path,
          Paint()..color = secret.color.withValues(alpha: alpha),
        );
      }
      for (final laser in [..._burning, ..._lasers.values]) {
        _paintLaser(canvas, laser, transform.size);
      }
      if (_aim case final aim?) {
        _paintDot(canvas, aim.at, aim.color, aim.width / 2 / transform.size);
      }
      canvas.restore();
    }
    if (_leaving case final sheet?) {
      final passed = sheet.shown * 1e6;
      sheet.removed
          ? _paintCrumple(
              canvas,
              size,
              sheet,
              passed / _crumpling.inMicroseconds,
            )
          : _paintTurn(canvas, sheet, passed / _turning.inMicroseconds);
    }
  }

  void _paintWet(Canvas canvas, _Wet wet) {
    final passed = (_now - (wet.start ?? _now)).inMicroseconds;
    final left = 1 - (passed / _drying.inMicroseconds).clamp(0.0, 1.0);
    final shine = Curves.easeInOut.transform(left);
    canvas
      ..save()
      ..clipPath(wet.path)
      ..drawPath(
        wet.path.shift(Offset(-.16, -.16) * wet.width),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = wet.width * .42
          ..color = (wet.light ? Colors.black : Colors.white).withValues(
            alpha: (wet.light ? .28 : .62) * shine,
          ),
      )
      ..restore();
  }

  void _paintCrumb(Canvas canvas, _Crumb crumb, double zoom) {
    final gone = ((crumb.blown ?? 0) / .55).clamp(0.0, 1.0);
    final size = crumb.size / zoom;
    canvas
      ..save()
      ..translate(crumb.at.dx, crumb.at.dy)
      ..rotate(crumb.angle)
      ..drawOval(
        Rect.fromCenter(center: Offset.zero, width: size * 2.6, height: size),
        Paint()..color = crumb.color.withValues(alpha: .9 * (1 - gone)),
      )
      ..restore();
  }

  void _paintTurn(Canvas canvas, _Leaving sheet, double progress) {
    final time = Curves.easeInOutCubic.transform(progress.clamp(0, 1));
    paintTurningSheet(
      canvas,
      sheet.image,
      sheet.place,
      time: time,
      forward: sheet.forward,
      back: sheet.back,
    );
  }

  void _paintCrumple(
    Canvas canvas,
    Size size,
    _Leaving sheet,
    double progress,
  ) {
    final mesh = sheet.mesh ??= _Mesh(sheet.place, _random.nextInt(1 << 30));
    // First it is crumpled, then it is thrown.
    final fold = Curves.easeInOutCubic.transform((progress / .5).clamp(0, 1));
    final fly = ((progress - .45) / .55).clamp(0.0, 1.0);
    // Swings back a little before it goes.
    final way = Curves.easeInBack.transform(fly);
    final middle = Rect.fromLTRB(
      max(0, sheet.place.left),
      max(0, sheet.place.top),
      min(size.width, sheet.place.right),
      min(size.height, sheet.place.bottom),
    ).center;
    final from = Offset.lerp(sheet.place.center, middle, fold)!;
    final to = Offset(-80, size.height + 60);
    final center =
        Offset.lerp(from, to, way)! -
        Offset(0, sin(pi * fly) * size.height * .22);
    mesh.paint(
      canvas,
      sheet.image,
      center: center,
      fold: fold,
      scale: 1 - .35 * fly,
      turn: fold * .5 + fly * 5,
    );
  }

  @override
  void dispose() {
    _ticker.dispose();
    _leaving?.image.dispose();
    _leaving = null;
    super.dispose();
  }
}

/// Cuts off everything of a convex shape that lies before [limit].
List<(Offset, double)> _cut(
  List<(Offset, double)> shape,
  double limit, {
  bool behind = false,
}) {
  final result = <(Offset, double)>[];
  for (var i = 0; i < shape.length; i++) {
    final (a, da) = shape[i];
    final (b, db) = shape[(i + 1) % shape.length];
    final keepsA = behind ? da <= limit : da >= limit;
    final keepsB = behind ? db <= limit : db >= limit;
    if (keepsA) result.add((a, da));
    if (keepsA != keepsB) {
      result.add((Offset.lerp(a, b, (limit - da) / (db - da))!, limit));
    }
  }
  return result;
}

/// Draws a sheet that is rolled over a cylinder and laid on its other side.
///
/// The sheet is cut into strips along the fold. That needs few of them and
/// they are already in the order in which they cover each other.
@visibleForTesting
void paintTurningSheet(
  Canvas canvas,
  ui.Image image,
  Rect place, {
  required double time,
  required bool forward,
  required Color back,
}) {
  const slices = 22, angle = .16;
  final direction = Offset(cos(angle), sin(angle));
  final width = place.width, height = place.height;
  final radius = width * .085;
  final curl = pi * radius;
  final reach = width * direction.dx + height * direction.dy;
  final fold = reach * (1 - time) - curl * time;
  double distance(Offset at) =>
      at.dx * direction.dx + at.dy * direction.dy - fold;
  final sheet = [
    for (final corner in [
      Offset.zero,
      Offset(width, 0),
      Offset(width, height),
      Offset(0, height),
    ])
      (corner, distance(corner)),
  ];
  // At the end nothing but the back is left. It lifts off.
  // Dark paper is seen by its light edge, as a shadow would not show on it.
  final dark = back.computeLuminance() < .2;
  final paper = dark ? Color.lerp(back, Colors.white, .16)! : back;
  final alpha = 1 - Curves.easeIn.transform(((time - .7) / .3).clamp(0, 1));

  final positions = <double>[], textures = <double>[];
  final colors = <int>[], backs = <int>[], prints = <int>[];
  void vertex(Offset at, double far) {
    final turn = (far / radius).clamp(0.0, pi);
    final lies = far <= 0
        ? far
        : far < curl
        ? radius * sin(turn)
        : curl - far;
    final to = at + direction * (lies - far);
    positions
      ..add(forward ? to.dx : width - to.dx)
      ..add(to.dy);
    textures
      ..add((forward ? at.dx / width : 1 - at.dx / width) * image.width)
      ..add(at.dy / height * image.height);
    final isBack = far > curl / 2;
    // The light comes from above, so the steep part of the roll is darkest.
    // The back is a little darker, or it could not be told from the front.
    final shade =
        (isBack ? .92 : 1) * (1 - .42 * pow(sin(turn), 1.5).toDouble());
    int tone(Color color, double alpha) => color
        .withValues(
          alpha: alpha,
          red: color.r * shade,
          green: color.g * shade,
          blue: color.b * shade,
        )
        .toARGB32();
    colors.add(tone(Colors.white, isBack ? 0 : alpha));
    backs.add(tone(paper, isBack ? alpha : 0));
    prints.add(tone(Colors.white, isBack ? (dark ? .2 : .1) * alpha : 0));
  }

  void strip(double from, double to) {
    final shape = _cut(_cut(sheet, from), to, behind: true);
    if (shape.length < 3) return;
    // Which side is seen changes exactly between two strips.
    double inside(double far) =>
        from >= curl / 2 ? max(far, curl / 2 + .001) : min(far, curl / 2);
    for (var i = 1; i < shape.length - 1; i++) {
      for (final (at, far) in [shape[0], shape[i], shape[i + 1]]) {
        vertex(at, inside(far));
      }
    }
  }

  strip(-reach * 2, 0);
  for (var i = 0; i < slices; i++) {
    strip(curl * i / slices, curl * (i + 1) / slices);
  }
  strip(curl, reach * 2 + curl);

  canvas
    ..save()
    ..translate(place.left, place.top);
  // The roll keeps the light from the sheet below.
  final edge = direction * (fold + radius);
  final shadow = direction * (radius * 1.6);
  Offset side(Offset at) => forward ? at : Offset(width - at.dx, at.dy);
  canvas
    ..save()
    ..clipRect(Offset.zero & place.size)
    ..drawRect(
      Offset.zero & place.size,
      Paint()
        // Impeller breaks off long gradients in rectangles with smooth edges.
        ..isAntiAlias = false
        ..shader = ui.Gradient.linear(
          side(edge - direction),
          side(edge + shadow),
          [
            Colors.transparent,
            Colors.black.withValues(alpha: .34 * alpha),
            Colors.transparent,
          ],
          const [0, .02, 1],
        ),
    )
    ..restore();
  if (positions.isNotEmpty) {
    final at = Float32List.fromList(positions);
    final on = Float32List.fromList(textures);
    final shader = ImageShader(
      image,
      TileMode.clamp,
      TileMode.clamp,
      Matrix4.identity().storage,
      filterQuality: FilterQuality.medium,
    );
    for (final (tones, printed) in [
      (colors, true),
      (backs, false),
      (prints, true),
    ]) {
      final vertices = ui.Vertices.raw(
        ui.VertexMode.triangles,
        at,
        textureCoordinates: printed ? on : null,
        colors: Int32List.fromList(tones),
      );
      final paint = Paint();
      if (printed) paint.shader = shader;
      canvas.drawVertices(
        vertices,
        printed ? BlendMode.modulate : BlendMode.dst,
        paint,
      );
      vertices.dispose();
    }
    shader.dispose();
    if (dark) {
      Offset lying(Offset corner) {
        final far = distance(corner);
        return side(corner + direction * (curl - 2 * far));
      }

      // The free edge of the part that was turned over.
      final corners = _cut(sheet, curl);
      final rim = Paint()
        ..strokeWidth = 1.2
        ..color = Colors.white.withValues(alpha: .3 * alpha);
      for (var i = 0; i < corners.length; i++) {
        final (a, da) = corners[i];
        final (b, db) = corners[(i + 1) % corners.length];
        if (da - curl < 1e-6 && db - curl < 1e-6) continue;
        canvas.drawLine(lying(a), lying(b), rim);
      }
    }
  }
  canvas.restore();
}

/// A sheet of paper as a net of triangles that can be pressed into a ball.
class _Mesh {
  static const _columns = 12, _rows = 16;
  final Rect place;
  final _flat = <(double, double)>[];
  final _ball = <(double, double, double)>[];
  late final double _radius = min(place.width, place.height) * .13;

  _Mesh(this.place, int seed) {
    final random = Random(seed);
    for (var row = 0; row <= _rows; row++) {
      for (var column = 0; column <= _columns; column++) {
        final x = column / _columns - .5, y = row / _rows - .5;
        _flat.add((x * place.width, y * place.height));
        // Wrapped around a ball more than once, with dents.
        final around = x * pi * 2.6 + (random.nextDouble() - .5) * .8;
        final up = y * pi * 1.05 + (random.nextDouble() - .5) * .5;
        final radius = _radius * (.72 + .5 * random.nextDouble());
        _ball.add((
          radius * sin(around) * cos(up),
          radius * sin(up),
          radius * cos(around) * cos(up),
        ));
      }
    }
  }

  void paint(
    Canvas canvas,
    ui.Image image, {
    required Offset center,
    required double fold,
    required double scale,
    required double turn,
  }) {
    final cosine = cos(turn), sine = sin(turn);
    final points = <(double, double, double)>[];
    for (final (index, (fx, fy)) in _flat.indexed) {
      final (bx, by, bz) = _ball[index];
      // The corners come in first, as if a hand closed around the sheet.
      final outer = max(fx.abs() / place.width, fy.abs() / place.height) * 2;
      final own = (fold * (1 + .35 * outer)).clamp(0.0, 1.0);
      final x = (fx + (bx - fx) * own) * scale;
      final y = (fy + (by - fy) * own) * scale;
      final z = bz * own * scale;
      points.add((
        center.dx + x * cosine - y * sine,
        center.dy + x * sine + y * cosine,
        z,
      ));
    }
    final triangles = <(double, int, int, int, double)>[];
    void add(int a, int b, int c) {
      final (ax, ay, az) = points[a];
      final (bx, by, bz) = points[b];
      final (cx, cy, cz) = points[c];
      final ux = bx - ax, uy = by - ay, uz = bz - az;
      final vx = cx - ax, vy = cy - ay, vz = cz - az;
      final nx = uy * vz - uz * vy;
      final ny = uz * vx - ux * vz;
      final nz = ux * vy - uy * vx;
      final length = sqrt(nx * nx + ny * ny + nz * nz);
      // Light from the upper left. Paper is seen from both sides.
      final light = length == 0
          ? 1.0
          : ((nx * -.42 + ny * -.52 + nz * .74) / length).abs();
      final shade = 1 - (1 - (.42 + .58 * light)) * fold;
      triangles.add((az + bz + cz, a, b, c, shade));
    }

    for (var row = 0; row < _rows; row++) {
      for (var column = 0; column < _columns; column++) {
        final a = row * (_columns + 1) + column, b = a + 1;
        final c = a + _columns + 1, d = c + 1;
        add(a, b, c);
        add(b, d, c);
      }
    }
    triangles.sort((a, b) => a.$1.compareTo(b.$1));
    final positions = Float32List(triangles.length * 6);
    final textures = Float32List(triangles.length * 6);
    final colors = Int32List(triangles.length * 3);
    var at = 0;
    for (final (_, a, b, c, shade) in triangles) {
      final grey = (shade * 255).round().clamp(0, 255);
      for (final index in [a, b, c]) {
        final (x, y, _) = points[index];
        final (fx, fy) = _flat[index];
        positions[at * 2] = x;
        positions[at * 2 + 1] = y;
        textures[at * 2] = (fx / place.width + .5) * image.width;
        textures[at * 2 + 1] = (fy / place.height + .5) * image.height;
        colors[at] = 0xFF000000 | grey << 16 | grey << 8 | grey;
        at++;
      }
    }
    final vertices = ui.Vertices.raw(
      ui.VertexMode.triangles,
      positions,
      textureCoordinates: textures,
      colors: colors,
    );
    canvas.drawVertices(
      vertices,
      BlendMode.modulate,
      Paint()
        ..shader = ImageShader(
          image,
          TileMode.clamp,
          TileMode.clamp,
          Matrix4.identity().storage,
        ),
    );
    vertices.dispose();
  }
}

class PageEffectsPainter extends CustomPainter {
  final PageEffects effects;
  final CameraTransform transform;
  PageEffectsPainter(this.effects, this.transform) : super(repaint: effects);

  @override
  void paint(Canvas canvas, Size size) {
    if (!effects.isActive && effects._aim == null) return;
    canvas.clipRect(Offset.zero & size);
    effects._paint(canvas, size, transform);
  }

  @override
  bool shouldRepaint(PageEffectsPainter old) =>
      old.effects != effects ||
      (effects.isActive || effects._aim != null) && old.transform != transform;
}
