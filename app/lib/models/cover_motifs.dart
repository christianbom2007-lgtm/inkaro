import 'dart:math';

import 'package:butterfly/models/cover.dart';
import 'package:butterfly/models/cover_art.dart';

/// The pictures for subjects, each in a field of 100 by 90.
void drawMotif(CoverDesign design, CoverArt a) => switch (design) {
  .geometry => _geometry(a),
  .golden => _golden(a),
  .graphs => _graphs(a),
  .logic => _logic(a),
  .numbers => _numbers(a),
  .integral => _integral(a),
  .operating => _operating(a),
  .packets => _packets(a),
  .chip => _chip(a),
  .security => _security(a),
  .neurons => _neurons(a),
  .browser => _browser(a),
  .software => _software(a),
  .automaton => _automaton(a),
  .cloud => _cloud(a),
  .process => _process(a),
  .marketing => _marketing(a),
  .finance => _finance(a),
  .economics => _economics(a),
  .logistics => _logistics(a),
  .strategy => _strategy(a),
  .staff => _staff(a),
  .chemistry => _chemistry(a),
  .biology => _biology(a),
  .medicine => _medicine(a),
  .psychology => _psychology(a),
  .pharmacy => _pharmacy(a),
  .environment => _environment(a),
  .astronomy => _astronomy(a),
  .mechanics => _mechanics(a),
  .electronics => _electronics(a),
  .civil => _civil(a),
  .architecture => _architecture(a),
  .geography => _geography(a),
  .philosophy => _philosophy(a),
  .pedagogy => _pedagogy(a),
  .sociology => _sociology(a),
  .politics => _politics(a),
  .media => _media(a),
  .history => _history(a),
  .german => _german(a),
  .english => _english(a),
  .french => _french(a),
  .spanish => _spanish(a),
  .latin => _latin(a),
  .maths => _maths(a),
  .art => _art(a),
  .music => _music(a),
  .sport => _sport(a),
  .drama => _drama(a),
  .religion => _religion(a),
  .ethics => _ethics(a),
  .crafts => _crafts(a),
  .cooking => _cooking(a),
  .science => _science(a),
  _ => throw ArgumentError.value(design),
};

String _n(num v) => v.toStringAsFixed(2);

String _through(Iterable<(num, num)> points, {bool closed = false}) => [
  for (final (i, (x, y)) in points.indexed)
    '${i == 0 ? 'M' : 'L'}${_n(x)} ${_n(y)}',
  if (closed) 'Z',
].join();

/// A regular polygon, a star with [inner].
String _polygon(num x, num y, num r, int n, {double turn = 0, num? inner}) =>
    _through([
      for (var i = 0; i < n * (inner == null ? 1 : 2); i++)
        () {
          final far = inner == null || i.isEven ? r : inner;
          final angle =
              turn - pi / 2 + i * 2 * pi / (n * (inner == null ? 1 : 2));
          return (x + far * cos(angle), y + far * sin(angle));
        }(),
    ], closed: true);

String _curve(double Function(double t) x, double Function(double t) y) =>
    _through([for (var i = 0; i <= 80; i++) (x(i / 80), y(i / 80))]);

void _arrow(
  CoverArt a,
  num x0,
  num y0,
  num x1,
  num y1, [
  Tone tone = .shape,
  double width = 1.6,
  double head = 4,
]) {
  final angle = atan2(y1 - y0, x1 - x0);
  a.line(
    'M${_n(x0)} ${_n(y0)}L${_n(x1 - head * .7 * cos(angle))} '
    '${_n(y1 - head * .7 * sin(angle))}',
    tone,
    width,
  );
  a.fill(
    _through([
      (x1, y1),
      (x1 - head * 1.4 * cos(angle - .42), y1 - head * 1.4 * sin(angle - .42)),
      (x1 - head * 1.4 * cos(angle + .42), y1 - head * 1.4 * sin(angle + .42)),
    ], closed: true),
    tone,
  );
}

String _gear(num x, num y, num r, int teeth, [double turn = 0]) => _through([
  for (var i = 0; i < teeth; i++)
    for (final (at, far) in [(-.30, .82), (-.17, 1.0), (.17, 1.0), (.30, .82)])
      (
        x + r * far * cos(turn + (i + at) * 2 * pi / teeth),
        y + r * far * sin(turn + (i + at) * 2 * pi / teeth),
      ),
], closed: true);

void _geometry(CoverArt a) {
  a.fill('M14 76H86L50 40Z', .shape, .5);
  a.fill('M32 70H68L50 52Z', .ground);
  a.line('M14 76H86L50 40Z', .shape, 1.6);
  for (var i = 0; i <= 12; i++) {
    a.line('M${20 + i * 5} 76v${i.isEven ? -4 : -2.5}', .accent, .9);
  }
  a.ring(50, 34, 22, .accent, 2);
  a.line('M50 10L37 40M50 10L63 40', .shape, 3);
  a.dot(50, 10, 4, .accent);
}

void _golden(CoverArt a) {
  // Squares whose sides follow Fibonacci, with their quarter circles.
  var x = 5.0, y = 17.0, w = 90.0, h = 55.6;
  final spiral = StringBuffer();
  for (var i = 0; i < 8; i++) {
    final s = min(w, h);
    final (l, t) = switch (i % 4) {
      0 => (x, y),
      1 => (x, y),
      2 => (x + w - s, y),
      _ => (x, y + h - s),
    };
    a.box(l, t, s, s, 0, .shape, i.isEven ? .75 - i * .07 : .35);
    final (sx, sy, ex, ey) = switch (i % 4) {
      0 => (l, t + s, l + s, t),
      1 => (l, t, l + s, t + s),
      2 => (l + s, t, l, t + s),
      _ => (l + s, t + s, l, t),
    };
    spiral.write(i == 0 ? 'M${_n(sx)} ${_n(sy)}' : '');
    spiral.write('A${_n(s)} ${_n(s)} 0 0 1 ${_n(ex)} ${_n(ey)}');
    switch (i % 4) {
      case 0:
        x += s;
        w -= s;
      case 1:
        y += s;
        h -= s;
      case 2:
        w -= s;
      default:
        h -= s;
    }
  }
  a.line('$spiral', .accent, 2.2);
}

void _graphs(CoverArt a) {
  final points = [
    for (var i = 0; i < 6; i++)
      (50 + 36 * cos(i * pi / 3 - pi / 2), 45 + 36 * sin(i * pi / 3 - pi / 2)),
  ];
  for (var i = 0; i < 6; i++) {
    for (var k = i + 1; k < 6; k++) {
      a.line(_through([points[i], points[k]]), .shape, .9, .7);
    }
  }
  a.line(
    _through([
      for (final i in [0, 2, 5, 3, 1, 4]) points[i],
    ]),
    .accent,
    2,
  );
  for (final (i, (x, y)) in points.indexed) {
    a.dot(x, y, 6, i == 0 || i == 4 ? .accent : .shape);
  }
}

void _logic(CoverArt a) {
  a.line('M8 22H30M8 36H30M8 58H30M8 72H30', .shape, 1.8);
  a.fill('M28 16H42A13 13 0 0 1 42 42H28Z');
  a.fill('M26 52H36C48 52 54 60 57 65C54 70 48 78 36 78H26C32 69 32 61 26 52Z');
  a.line('M55 29H62V38H68M57 65H62V52H68', .shape, 1.8);
  a.fill('M66 32H77A13 13 0 0 1 77 58H66Z', .accent);
  a.dot(92, 45, 2.6, .accent);
  a.dot(8, 22, 2.4, .accent);
  a.dot(8, 58, 2.4, .accent);
}

void _numbers(CoverArt a) {
  // The sieve: primes stay.
  bool prime(int n) => n > 1 && [2, 3, 5, 7].every((p) => n == p || n % p != 0);
  for (var i = 0; i < 90; i++) {
    final x = 10 + i % 10 * 8.9, y = 8 + i ~/ 10 * 9.2;
    if (prime(i + 1)) {
      a.dot(x, y, 3.6, .accent);
    } else {
      a.dot(x, y, 1.9, .shape, .75);
    }
  }
}

void _integral(CoverArt a) {
  double f(double t) => 48 - 26 * sin(t * 4.4 + .3);
  for (var i = 0; i < 12; i++) {
    final t = (i + .5) / 12, top = f(t);
    a.box(28 + i * 5.2, top, 4.2, 78 - top, 0, .shape, .3 + i * .045);
  }
  a.line('M26 78H94', .shape, 1.4);
  a.line(_curve((t) => 28 + t * 62.4, f), .accent, 2.4);
  a.line('M20 14C14 9 12 17 12 24V66C12 75 9 82 3 76', .accent, 3.6);
}

void _operating(CoverArt a) {
  // Windows of several processes, and whose turn it is.
  a.box(8, 10, 52, 36, 3, .shape, .45);
  a.box(8, 10, 52, 7, 3);
  a.box(22, 24, 54, 38, 3, .shape, .8);
  a.box(22, 24, 54, 7, 3, .accent);
  a.box(27, 36, 44, 21, 1.5, .ground);
  a.line('M31 41L35 44.5L31 48', .accent, 1.6);
  a.line('M38 48H48', .accent, 1.6);
  for (final (i, x) in [27.0, 30.5, 34.0].indexed) {
    a.dot(x, 27.5, 1, .ground, 1 - i * .1);
  }
  for (var i = 0; i < 9; i++) {
    a.box(8 + i * 9.4, 74, 7.6, 8, 1.5, i == 3 ? .accent : .shape, .9);
  }
  a.fill('M37.7 66L43 71.5H32.4Z', .accent);
}

void _packets(CoverArt a) {
  // Two hosts, routers between them and packets on their way.
  a.line(
    'M20 66L36 34L62 28L80 58M36 34L52 64L80 58M52 64L20 66M62 28L52 64',
    .shape,
    1.4,
    .8,
  );
  for (final (x, y) in [(36, 34), (62, 28), (52, 64)]) {
    a.oval(x, y + 3, 8.5, 5);
    a.oval(x, y - 1, 8.5, 5, .accent);
    a.line('M${x - 4} ${y - 1}H${x + 4}M$x ${y - 3.4}V${y + 1.4}', .ground, .9);
  }
  for (final (x, y) in [(12, 58), (74, 50)]) {
    a.box(x, y, 17, 12, 1.5);
    a.box(x + 1.8, y + 1.8, 13.4, 8.4, .6, .ground);
    a.box(x - 2, y + 13.5, 21, 2.6, 1);
  }
  for (final (x, y) in [(27, 46), (48, 27), (70, 38)]) {
    a.box(x - 3.4, y - 2.4, 6.8, 4.8, .8, .accent);
  }
}

void _chip(CoverArt a) {
  for (var i = 0; i < 7; i++) {
    final at = 26.0 + i * 8;
    a.line('M$at 8V82M${at - 5 + 0} 0', .shape, 1.6, .8);
    a.line('M10 ${21 + i * 8}H90', .shape, 1.6, .8);
  }
  a.box(22, 17, 56, 56, 4);
  a.box(29, 24, 42, 42, 2, .ground);
  for (final (i, (x, y)) in [
    (32, 27),
    (51.5, 27),
    (32, 46.5),
    (51.5, 46.5),
  ].indexed) {
    a.box(x, y, 16.5, 16.5, 1.5, i == 1 ? .accent : .shape, i == 1 ? 1 : .7);
  }
}

void _security(CoverArt a) {
  a.fill('M50 6L82 17V42C82 62 68 76 50 84C32 76 18 62 18 42V17Z', .shape, .55);
  a.fill('M50 14L75 22.5V42C75 58 64 69.5 50 76C36 69.5 25 58 25 42V22.5Z');
  a.line('M41 42V35A9 9 0 0 1 59 35V42', .accent, 3.4);
  a.box(36, 41, 28, 21, 3, .accent);
  a.dot(50, 49.5, 2.8, .ground);
  a.fill('M48.6 50H51.4L52.4 57H47.6Z', .ground);
}

void _neurons(CoverArt a) {
  const layers = [3, 5, 5, 2];
  List<(double, double)> layer(int i) => [
    for (var k = 0; k < layers[i]; k++)
      (12.0 + i * 25.4, 45 + (k - (layers[i] - 1) / 2) * 16),
  ];
  for (var i = 0; i < 3; i++) {
    for (final from in layer(i)) {
      for (final to in layer(i + 1)) {
        a.line(_through([from, to]), .shape, .7, .55);
      }
    }
  }
  a.line(
    _through([layer(0)[1], layer(1)[3], layer(2)[1], layer(3)[0]]),
    .accent,
    2.2,
  );
  const lit = [1, 3, 1, 0];
  for (var i = 0; i < 4; i++) {
    for (final (k, (x, y)) in layer(i).indexed) {
      a.dot(x, y, 5.4, k == lit[i] ? .accent : .shape);
    }
  }
}

void _browser(CoverArt a) {
  a.box(8, 12, 84, 66, 4);
  a.box(12, 26, 76, 48, 1.5, .ground);
  for (final x in [15.0, 21.0, 27.0]) {
    a.dot(x, 19, 1.9, .accent);
  }
  a.box(34, 16.5, 50, 5, 2.5, .ground);
  a.box(17, 31, 66, 14, 1.5, .accent);
  for (final x in [17.0, 40.5, 64.0]) {
    a.box(x, 50, 19, 12, 1.5, .shape, .7);
    a.line('M${x + 1} 67h${x == 40.5 ? 10 : 16}', .shape, 1.6);
  }
}

void _software(CoverArt a) {
  void unit(double x, double y, [Tone tone = .shape]) {
    a.box(x, y, 30, 25, 1.5, tone);
    a.box(x + 2, y + 9, 26, 14, .5, .ground);
    a.line('M${x + 5} ${y + 13}h15M${x + 5} ${y + 18}h10', tone, 1.3);
  }

  a.line('M50 33V44M23 55V44H77V55', .shape, 1.6);
  a.fill('M50 31L55 38H45Z', .accent);
  unit(35, 6, .accent);
  unit(8, 55);
  unit(62, 55);
}

void _automaton(CoverArt a) {
  for (final (i, (x, y)) in [(22, 50), (56, 24), (72, 64)].indexed) {
    a.dot(x, y, 11, i == 2 ? .accent : .shape, .85);
    if (i == 2) a.ring(x, y, 14, .accent, 1.6);
  }
  _arrow(a, 2, 50, 11, 50);
  _arrow(a, 31, 43, 46, 31, .accent);
  _arrow(a, 60, 34, 67, 50, .accent);
  _arrow(a, 58, 65, 32, 55);
  a.line('M50 14C44 2 66 0 63 12', .shape, 1.6);
  a.fill('M62 15.5L58.6 9.6L65.8 10Z');
  a.dot(22, 50, 3, .ground);
  a.dot(56, 24, 3, .ground);
  a.dot(72, 64, 3, .ground);
}

void _cloud(CoverArt a) {
  a.fill('M28 48A13 13 0 0 1 27 22A19 19 0 0 1 62 15A15 15 0 0 1 74 48Z');
  for (final (i, x) in [18.0, 43.0, 68.0].indexed) {
    a.line('M${x + 7} 48V62', .accent, 1.6);
    for (var k = 0; k < 2; k++) {
      a.box(x, 62 + k * 9.5, 14, 8, 1.5, k == 0 && i == 1 ? .accent : .shape);
      a.dot(x + 3.4, 66 + k * 9.5, 1.1, .ground);
    }
  }
  _arrow(a, 45, 42, 45, 25, .ground, 2, 4.5);
  _arrow(a, 56, 25, 56, 42, .ground, 2, 4.5);
}

void _process(CoverArt a) {
  // A business process with a decision, as in BPMN.
  a.frame(4, 8, 92, 74, 2, .shape, 1.2);
  a.line('M4 45H96M12 8V82', .shape, 1.2);
  a.ring(21, 26, 4.6, .accent, 1.8);
  a.box(33, 18, 20, 16, 3);
  a.fill('M69 16L79 26L69 36L59 26Z', .accent);
  a.box(59, 55, 20, 16, 3);
  a.box(27, 55, 20, 16, 3, .shape, .7);
  a.dot(88, 63, 4.8, .accent);
  _arrow(a, 26, 26, 33, 26, .shape, 1.3, 3);
  _arrow(a, 53, 26, 59, 26, .shape, 1.3, 3);
  _arrow(a, 69, 36, 69, 55, .shape, 1.3, 3);
  _arrow(a, 59, 63, 47, 63, .shape, 1.3, 3);
  _arrow(a, 79, 63, 83, 63, .shape, 1.3, 2.4);
}

void _marketing(CoverArt a) {
  a.fill('M22 36L62 16V66L22 50Z');
  a.box(12, 35, 14, 16, 4, .accent);
  a.fill('M28 53L36 56L40 76H31Z', .accent);
  a.oval(62, 41, 6, 25);
  a.oval(62, 41, 2.6, 15, .ground);
  a.line('M75 41H92M73 27L87 18M73 55L87 64', .accent, 3);
}

void _finance(CoverArt a) {
  for (final (i, (x, high, open, close)) in [
    (12.0, 78.0, 70.0, 56.0),
    (24.0, 72.0, 58.0, 64.0),
    (36.0, 66.0, 62.0, 44.0),
    (48.0, 56.0, 46.0, 52.0),
    (60.0, 54.0, 50.0, 32.0),
    (72.0, 46.0, 34.0, 38.0),
    (84.0, 42.0, 36.0, 16.0),
  ].indexed) {
    final up = close < open, top = min(open, close);
    a.line('M${x + 3} ${top - 6}V$high', up ? .accent : .shape, 1.2);
    a.box(x, top, 6, (open - close).abs(), .8, up ? .accent : .shape);
    if (i == 6) a.line('M6 84H94', .shape, 1.4);
  }
}

void _economics(CoverArt a) {
  a.line('M14 8V80H92', .shape, 2);
  a.fill('M14 44H50V80H14Z', .shape, .3);
  a.line('M20 16C32 44 56 62 86 70', .shape, 3);
  a.line('M20 72C44 66 66 46 82 14', .accent, 3);
  a.line('M14 53.5H50M50 53.5V80', .shape, 1, .8);
  a.dot(50.5, 53.5, 3.8, .accent);
}

void _logistics(CoverArt a) {
  a.box(8, 28, 50, 36, 2);
  a.fill('M60 38H76L88 51V64H60Z', .accent);
  a.fill('M65 42H74.5L82 51H65Z', .ground);
  a.line('M4 71H96', .shape, 1.4, .7);
  for (final x in [22.0, 44.0, 75.0]) {
    a.dot(x, 65, 7, .ground);
    a.dot(x, 65, 5.4, x == 75 ? .accent : .shape);
    a.dot(x, 65, 1.8, .ground);
  }
  for (final (x, y) in [(13.0, 14.0), (27.0, 14.0), (20.0, 2.0)]) {
    a.box(x, y, 12.6, 11, 1, .accent, y == 2 ? 1 : .8);
  }
}

void _strategy(CoverArt a) {
  for (var i = 0; i < 16; i++) {
    final row = i ~/ 8;
    if ((i + row).isEven) {
      a.box(10 + i % 8 * 10, 66 + row * 9, 10, 9, 0, .shape, .5);
    }
  }
  a.box(33, 60, 34, 7, 2);
  a.fill(
    'M38 60C46 50 40 44 38 40C32 32 38 22 47 15L45 7L53 11C66 15 71 34 64 60Z',
  );
  a.fill(
    'M38 41C34 44 29 43 28 39C28 35 36 30 40 25L49 33C46 38 42 38 38 41Z',
    .accent,
  );
  a.dot(48, 22, 1.8, .ground);
}

void _staff(CoverArt a) {
  a.line('M50 34V46M20 60V46H80V60M50 46V60', .shape, 1.8);
  void person(double x, double y, Tone tone) {
    a.dot(x, y, 5.6, tone);
    a.fill(
      'M${x - 10} ${y + 18}C${x - 10} ${y + 4} ${x + 10} ${y + 4} '
      '${x + 10} ${y + 18}Z',
      tone,
    );
  }

  person(50, 14, .accent);
  person(20, 66, .shape);
  person(50, 66, .shape);
  person(80, 66, .shape);
}

void _chemistry(CoverArt a) {
  a.fill(
    'M42 10H58V34L80 74C82 79 80 82 75 82H25C20 82 18 79 20 74L42 34Z',
    .shape,
    .45,
  );
  a.fill(
    'M34 50H66L79.6 74C81.6 79 79.6 81.6 75 81.6H25C20.4 81.6 18.4 79 '
    '20.4 74Z',
    .accent,
  );
  a.box(38, 6, 24, 5, 2);
  for (final (x, y, r) in [
    (42.0, 66.0, 4.0),
    (55.0, 72.0, 3.0),
    (52.0, 58.0, 2.4),
  ]) {
    a.dot(x, y, r, .ground);
  }
  a.dot(48, 40, 2.4, .accent);
  a.dot(53, 28, 1.7, .accent);
  a.line(_polygon(84, 22, 9, 6), .shape, 1.8);
  a.line('M84 13V5M91.8 26.5L98 30', .shape, 1.8);
}

void _biology(CoverArt a) {
  double x(double t, int side) => 50 + side * 20 * sin(t * 3 * pi);
  for (var i = 0; i < 16; i++) {
    final t = (i + .5) / 16, y = 6 + t * 78;
    a.line(
      'M${_n(x(t, 1))} ${_n(y)}H${_n(x(t, -1))}',
      i % 3 == 1 ? .accent : .shape,
      1.5,
      .8,
    );
  }
  a.line(_curve((t) => x(t, 1), (t) => 6 + t * 78), .accent, 3.4);
  a.line(_curve((t) => x(t, -1), (t) => 6 + t * 78), .shape, 3.4);
  a.fill('M76 74C72 56 82 46 95 44C97 58 92 72 76 74Z');
  a.line('M76 76C80 64 86 54 93 47', .ground, 1.2);
  a.fill('M24 30C10 30 4 22 4 10C16 10 26 16 24 30Z');
  a.line('M25 32C19 24 12 17 6 12', .ground, 1.2);
}

void _medicine(CoverArt a) {
  a.fill(
    'M50 82C18 60 10 44 14 28C18 12 40 10 50 26C60 10 82 12 86 28C90 44 82 '
    '60 50 82Z',
  );
  a.line('M4 46H28L35 30L45 62L54 36L60 50L64 46H96', .accent, 3);
}

void _psychology(CoverArt a) {
  a.fill(
    'M34 84V70C20 66 14 52 18 36C22 18 40 8 58 12C76 16 84 30 82 44L88 56'
    'L81 59V68C81 73 76 74 66 73V84Z',
  );
  a.line(
    _curve(
      (t) => 49 + (1 + t * 20) * cos(t * 5.6 * pi),
      (t) => 40 + (1 + t * 18) * sin(t * 5.6 * pi),
    ),
    .accent,
    2.6,
  );
}

void _pharmacy(CoverArt a) {
  a.fill('M20 42H80C80 62 70 72 62 74V80H38V74C30 72 20 62 20 42Z');
  a.box(15, 36, 70, 8, 4);
  a.line('M58 34L74 8', .accent, 7);
  a.line('M38 20C30 20 28 12 32 6C40 8 42 14 38 20ZM38 20L42 32', .shape, 1.6);
  a.line('M44 58H56M50 52V64', .accent, 3.4);
}

void _environment(CoverArt a) {
  a.dot(74, 22, 11, .accent);
  a.fill('M0 74C24 56 50 66 100 58V88H0Z', .shape, .5);
  a.line('M28 70V28M66 66V40', .shape, 2);
  for (final (x, y, r, turn) in [
    (28.0, 28.0, 17.0, .2),
    (66.0, 40.0, 12.0, .9),
  ]) {
    for (var i = 0; i < 3; i++) {
      final angle = turn + i * 2 * pi / 3;
      a.line(
        'M$x ${y}L${_n(x + r * cos(angle))} ${_n(y + r * sin(angle))}',
        .shape,
        2.8,
      );
    }
    a.dot(x, y, 2.4, .accent);
  }
  a.fill('M46 84C40 68 50 58 62 56C66 70 60 82 46 84Z', .accent);
}

void _astronomy(CoverArt a) {
  a.dot(50, 45, 20);
  a.fill(
    'M34 33C44 38 56 36 66 33.4A20 20 0 0 1 69 40C58 44 42 44 31 40Z',
    .ground,
    .5,
  );
  a.line(
    'M31 53C6 66 8 72 24 66C44 59 74 40 88 26C96 17 84 18 68 28',
    .accent,
    3,
  );
  a.dot(82, 66, 5, .shape, .8);
  for (final (x, y, r) in [
    (12.0, 16.0, 4.0),
    (90.0, 46.0, 2.6),
    (34.0, 80.0, 3.0),
    (70.0, 8.0, 3.0),
    (14.0, 46.0, 2.0),
  ]) {
    a.fill(_polygon(x, y, r, 4, inner: r * .28), .accent);
  }
}

void _mechanics(CoverArt a) {
  a.fill(_gear(36, 50, 28, 12));
  a.dot(36, 50, 10, .ground);
  a.fill(_gear(75, 25, 18, 8, .28), .accent);
  a.dot(75, 25, 6, .ground);
  a.fill(_gear(77, 70, 14, 7, .1), .shape, .65);
  a.dot(77, 70, 4.4, .ground);
}

void _electronics(CoverArt a) {
  a.line(
    'M12 20H34L37 13L43 27L49 13L55 27L58 20H88V38M88 48V72H60M50 72H12V52'
    'M12 38V20',
    .shape,
    2.2,
  );
  a.line('M80 38H96M80 48H96', .accent, 3);
  a.line('M4 38H20M8 45H16M4 52H20', .shape, 2);
  a.dot(55, 72, 8, .accent);
  a.line('M51 68L59 76M59 68L51 76', .ground, 1.6);
  a.dot(12, 20, 2.6, .accent);
  a.dot(88, 20, 2.6, .accent);
}

void _civil(CoverArt a) {
  a.line('M2 60H98', .accent, 3.4);
  a.box(25, 12, 5, 68, 1);
  a.box(70, 12, 5, 68, 1);
  a.line(
    'M2 56C12 44 22 24 27.5 14C38 58 62 58 72.5 14C78 24 88 44 98 56',
    .shape,
    2,
  );
  for (var i = 1; i < 11; i++) {
    final t = i / 11, x = 27.5 + t * 45;
    a.line('M${_n(x)} 60V${_n(14 + 34 * 4 * t * (1 - t))}', .shape, .9);
  }
  a.line('M4 78C14 74 20 82 30 78S50 74 60 78S80 82 96 77', .shape, 1.6, .7);
}

void _architecture(CoverArt a) {
  a.line('M12 80H88V34H58V12H12Z', .shape, 3.4);
  a.line('M12 48H34M46 48H58M58 34V44M58 56V80', .shape, 2.4);
  a.line('M34 48A12 12 0 0 1 46 60V48', .accent, 1.4);
  a.line('M58 44A12 12 0 0 1 70 56H58', .accent, 1.4);
  a.box(18, 18, 14, 18, 1.5, .accent, .8);
  a.box(74, 40, 9, 14, 1, .shape, .6);
  a.line('M12 5H58M12 2V8M58 2V8M96 34V80M93 34H99M93 80H99', .accent, 1.1);
}

void _geography(CoverArt a) {
  a.dot(46, 42, 30, .shape, .55);
  a.fill(
    'M30 22C40 14 46 20 44 28C40 34 34 32 32 40C26 42 20 34 30 22Z',
    .accent,
  );
  a.fill(
    'M50 36C62 30 72 38 70 48C64 60 56 66 52 60C52 52 44 48 50 36Z',
    .accent,
  );
  a.fill('M28 52C36 50 40 58 36 66C30 64 26 58 28 52Z', .accent);
  a.line('M58 8A36 36 0 1 1 24 71.4', .shape, 2.6);
  a.line('M46 78V84M32 86H60', .shape, 3);
}

void _philosophy(CoverArt a) {
  a.fill(
    'M50 8C68 8 78 21 76 36C74 48 64 52 63 64H37C36 52 26 48 24 36C22 21 '
    '32 8 50 8Z',
    .accent,
  );
  a.line('M42 64L38 40L46 45L50 38L54 45L62 40L58 64', .ground, 1.8);
  a.line('M38 69H62M40 75H60', .shape, 4);
  a.line('M46 81H54', .shape, 4);
  a.line('M10 36H16M84 36H90M20 10L25 15M80 10L75 15', .shape, 2.6);
}

void _pedagogy(CoverArt a) {
  a.box(12, 48, 34, 34, 3);
  a.box(50, 48, 34, 34, 3, .shape, .65);
  a.box(31, 11, 34, 34, 3, .accent);
  a.line('M40 38L48 18L56 38M43 31H53', .ground, 3.4);
  a.line(
    'M23 56V74H30C38 74 38 65 30 65H23M30 65C36 65 36 56 30 56H23',
    .ground,
    3.2,
  );
  a.line('M75 59C70 53 59 56 59 65S70 77 75 71', .ground, 3.4);
}

void _sociology(CoverArt a) {
  a.dot(38, 38, 27, .shape, .5);
  a.dot(63, 38, 27, .shape, .5);
  a.dot(50.5, 59, 27, .accent, .5);
  for (final (x, y) in [
    (28.0, 28.0),
    (73.0, 28.0),
    (50.5, 66.0),
    (50.5, 40.0),
  ]) {
    a.dot(x, y, 4, .ground);
    a.fill(
      'M${x - 7} ${y + 13}C${x - 7} ${y + 3} ${x + 7} ${y + 3} '
      '${x + 7} ${y + 13}Z',
      .ground,
    );
  }
}

void _politics(CoverArt a) {
  a.fill('M36 34A14 14 0 0 1 64 34Z', .accent);
  a.line('M50 20V8', .shape, 1.6);
  a.fill('M50 8H62L58 11.5L62 15H50Z', .accent);
  a.fill('M10 46L50 32L90 46Z');
  for (var i = 0; i < 7; i++) {
    a.box(15 + i * 11, 49, 5, 22, 1);
  }
  a.box(10, 73, 80, 4.6, 1);
  a.box(5, 79, 90, 4.6, 1);
}

void _media(CoverArt a) {
  a.box(20, 10, 68, 72, 2, .shape, .55);
  a.box(12, 16, 68, 66, 2);
  a.box(18, 22, 56, 9, 1, .accent);
  a.box(18, 36, 26, 22, 1, .ground);
  a.fill('M20 56L28 44L34 51L38 46L42 56Z', .accent);
  a.line(
    'M50 38H73M50 44H73M50 50H68M50 56H73M18 65H73M18 71H73M18 77H54',
    .ground,
    1.8,
  );
}

void _history(CoverArt a) {
  a.box(24, 6, 52, 7, 2);
  a.box(24, 77, 52, 7, 2);
  a.fill(
    'M30 14H70C70 30 55 38 53 45C55 52 70 60 70 76H30C30 60 45 52 47 45C45 38 '
    '30 30 30 14Z',
    .shape,
    .45,
  );
  a.fill('M34 27H66C62 34 54 39 51.4 45H48.6C46 39 38 34 34 27Z', .accent);
  a.fill('M32 76C34 66 44 64 50 58C56 64 66 66 68 76Z', .accent);
  a.line('M50 46V58', .accent, 1.4);
}

void _german(CoverArt a) {
  a.fill(
    'M50 32C38 22 22 22 8 26V76C22 72 38 72 50 82C62 72 78 72 92 76V26C78 22 '
    '62 22 50 32Z',
  );
  a.line('M50 34V80', .ground, 1.4);
  a.line(
    'M15 36C24 34 34 35 43 40M15 46C24 44 34 45 43 50M15 56C24 54 34 55 43 '
    '60',
    .ground,
    1.5,
  );
  a.fill('M58 62C60 40 72 16 94 4C94 24 84 46 62 58Z', .accent);
  a.line('M56 67C62 50 74 28 90 10', .ground, 1.2);
}

void _english(CoverArt a) {
  // A clock tower beside a double-decker.
  a.box(16, 24, 18, 58, 1);
  a.fill('M14 24L25 4L36 24Z');
  a.dot(25, 34, 6.6, .ground);
  a.line('M25 30V34L28 36', .accent, 1.4);
  a.line('M21 48V76M25 48V76M29 48V76', .ground, 1.2);
  a.box(42, 38, 52, 38, 4, .accent);
  for (var i = 0; i < 4; i++) {
    a.box(46 + i * 11.6, 43, 9.4, 8.4, 1, .ground);
    if (i < 3) a.box(46 + i * 11.6, 57, 9.4, 8.4, 1, .ground);
  }
  a.box(81, 57, 8.6, 17, 1, .ground);
  a.dot(54, 77, 5.6);
  a.dot(82, 77, 5.6);
}

void _french(CoverArt a) {
  a.fill(
    'M48.6 6H51.4L53 30C55 50 62 68 74 82H62C58 72 54 68 50 68S42 72 38 82H26'
    'C38 68 45 50 47 30Z',
  );
  a.box(41, 47, 18, 4, 1, .accent);
  a.box(45, 28, 10, 3, 1, .accent);
  a.line('M44 62L56 53M56 62L44 53', .ground, 1.2);
  a.line('M8 82H92', .shape, 2);
  a.fill('M78 40C72 30 82 24 84 32C88 24 96 32 88 40L83 46Z', .accent);
  a.fill('M10 34C6 26 14 22 16 28C19 22 26 28 20 34L15.4 39Z', .accent, .8);
}

void _spanish(CoverArt a) {
  a.dot(50, 40, 17, .accent);
  for (var i = 0; i < 12; i++) {
    final angle = i * pi / 6;
    a.line(
      'M${_n(50 + 22 * cos(angle))} ${_n(40 + 22 * sin(angle))}'
      'L${_n(50 + (i.isEven ? 34 : 29) * cos(angle))} '
      '${_n(40 + (i.isEven ? 34 : 29) * sin(angle))}',
      .accent,
      2.8,
    );
  }
  a.fill('M4 82C16 58 26 56 34 66C44 50 58 50 66 64C76 54 90 62 96 82Z');
  a.line('M74 62V44M74 54H66V47M74 51H82V43', .shape, 4);
}

void _latin(CoverArt a) {
  a.box(20, 8, 60, 7, 1.5);
  a.box(26, 16, 48, 5, 1.5, .accent);
  a.box(31, 22, 38, 50, 0);
  for (var i = 0; i < 4; i++) {
    a.line('M${36.5 + i * 9} 27V67', .ground, 2.4);
  }
  a.box(26, 72, 48, 5, 1.5, .accent);
  a.box(20, 78, 60, 6, 1.5);
  for (final (mirror, x) in [(1, 18.0), (-1, 82.0)]) {
    a.line(
      'M$x 66C${x - 10 * mirror} 54 ${x - 10 * mirror} 40 $x 28',
      .shape,
      1.6,
    );
    for (var i = 0; i < 4; i++) {
      final y = 32.0 + i * 9;
      a.oval(x - mirror * 9, y, 3, 4.6, .accent);
    }
  }
}

void _maths(CoverArt a) {
  a.box(8, 8, 38, 34, 4);
  a.box(54, 8, 38, 34, 4, .shape, .65);
  a.box(8, 48, 38, 34, 4, .shape, .65);
  a.box(54, 48, 38, 34, 4, .accent);
  a.line('M27 16V34M18 25H36', .ground, 4);
  a.line('M64 25H82', .ground, 4);
  a.line('M20 58L34 72M34 58L20 72', .ground, 4);
  a.line(
    'M62 60C66 56 70 64 74 60S82 60 84 58M66 61L64 75M78 61L80 75',
    .ground,
    3.4,
  );
}

void _art(CoverArt a) {
  a.fill(
    'M48 14C74 10 94 26 92 46C90 60 76 58 68 58C60 59 62 66 64 72C66 80 58 84 '
    '46 82C22 80 6 64 8 44C10 28 26 16 48 14Z',
  );
  a.dot(46, 68, 6, .ground);
  for (final (i, (x, y)) in [
    (26.0, 54.0),
    (24.0, 38.0),
    (38.0, 27.0),
    (55.0, 25.0),
    (71.0, 32.0),
  ].indexed) {
    a.dot(x, y, 5.6, i.isEven ? .accent : .ground, i.isEven ? 1 : .8);
  }
  a.line('M96 6L70 50', .accent, 3.4);
  a.fill('M71.6 45L76 47.6C74 56 68 58 62 60C66 54 66 48 71.6 45Z', .accent);
}

void _music(CoverArt a) {
  for (var i = 0; i < 5; i++) {
    final y = 24.0 + i * 11;
    a.line('M2 ${y + 4}C30 ${y - 8} 62 ${y + 12} 98 $y', .shape, 1.2, .8);
  }
  a.line('M36 66V22L70 14V58', .accent, 3.2);
  a.fill('M36 22L70 14V23L36 31Z', .accent);
  a.oval(29, 67, 8, 6, .accent);
  a.oval(63, 59, 8, 6, .accent);
  a.line('M86 60V32C90 38 96 38 94 46', .shape, 2.2);
  a.oval(81.6, 61, 5.4, 4.2);
}

void _sport(CoverArt a) {
  for (var i = 0; i < 4; i++) {
    a.frame(
      4 + i * 7,
      10 + i * 7,
      92 - i * 14,
      70 - i * 14,
      35 - i * 7,
      .shape,
      1.4,
    );
  }
  a.dot(50, 45, 15, .accent);
  a.fill(_polygon(50, 45, 6, 5), .ground);
  for (var i = 0; i < 5; i++) {
    final angle = -pi / 2 + i * 2 * pi / 5;
    a.line(
      'M${_n(50 + 6 * cos(angle))} ${_n(45 + 6 * sin(angle))}'
      'L${_n(50 + 14 * cos(angle))} ${_n(45 + 14 * sin(angle))}',
      .ground,
      1.6,
    );
  }
}

void _drama(CoverArt a) {
  a.fill('M44 26C58 32 76 32 92 24C96 50 88 74 70 82C52 76 42 52 44 26Z');
  a.line(
    'M54 44C58 40 62 41 64 45M74 44C77 39 82 39 85 42M58 66C64 58 76 57 82 63',
    .ground,
    2.6,
  );
  a.fill('M8 14C24 20 42 18 56 8C62 34 54 58 38 68C20 64 8 42 8 14Z', .accent);
  a.line(
    'M17 34C20 29 25 29 28 33M38 30C41 25 46 25 48 28M22 46C30 54 42 52 47 42',
    .ground,
    2.6,
  );
}

void _religion(CoverArt a) {
  // A window with light, not the sign of one faith.
  a.fill('M24 84V38A26 32 0 0 1 76 38V84Z');
  for (var i = 0; i < 3; i++) {
    a.box(
      30 + i * 14.4,
      i == 1 ? 32 : 40,
      11.2,
      i == 1 ? 47 : 39,
      1.5,
      i == 1 ? .accent : .ground,
      i == 1 ? 1 : .8,
    );
  }
  a.dot(50, 21, 7, .accent);
  a.dot(50, 21, 2.6, .ground);
  a.line('M8 84H92', .shape, 2.6);
  a.line('M12 30L18 34M88 30L82 34M14 12L22 20M86 12L78 20', .accent, 2);
}

void _ethics(CoverArt a) {
  a.dot(50, 34, 25, .accent, .9);
  a.line('M50 9V59M25 34H75', .ground, 1.2, .8);
  a.oval(50, 34, 12, 25, .ground, 1.2);
  a.fill(
    'M8 62C20 54 28 64 40 66H56C62 66 62 74 56 74H42L60 76L84 60C92 56 96 64 '
    '90 70L68 84H8Z',
  );
}

void _crafts(CoverArt a) {
  a.line('M24 78L62 32', .accent, 7);
  a.fill('M48 26L62 10C72 8 80 14 84 22L76 24L72 36L66 42Z');
  a.line('M78 78L44 44', .shape, 5);
  a.fill(
    'M40 48C28 48 20 38 24 24L33 33L41 30L43 22L34 14C46 10 56 20 53 33Z',
    .shape,
    .8,
  );
  a.fill(_polygon(82, 56, 9, 6), .accent);
  a.dot(82, 56, 3.6, .ground);
}

void _cooking(CoverArt a) {
  a.fill('M20 42H80V68C80 76 74 80 66 80H34C26 80 20 76 20 68Z');
  a.box(15, 35, 70, 7, 3, .accent);
  a.box(44, 28, 12, 6, 3, .accent);
  a.line('M20 50H8M80 50H92', .shape, 5);
  for (final x in [34.0, 50.0, 66.0]) {
    a.line('M$x 22C${x - 6} 17 ${x + 6} 12 $x 6', .shape, 2, .8);
  }
  a.fill('M42 66C38 54 48 48 60 48C62 60 54 68 42 66Z', .ground);
}

void _science(CoverArt a) {
  a.dot(42, 38, 28, .shape, .35);
  a.ring(42, 38, 28, .shape, 5);
  a.line('M63 59L86 82', .accent, 9);
  a.fill('M42 58C40 46 32 42 26 42C27 52 33 57 42 58Z', .accent);
  a.fill('M42 52C42 38 50 32 60 32C60 44 52 51 42 52Z', .accent);
  a.line('M42 62V46', .accent, 2.2);
  a.line('M28 26A18 18 0 0 1 38 20', .ground, 2.4);
}
