import 'dart:math';
import 'dart:ui' as ui;

import 'package:butterfly/cubits/settings.dart';
import 'package:butterfly/services/page_effects.dart';
import 'package:butterfly/views/home/shelf.dart';
import 'package:butterfly/widgets/feel.dart';
import 'package:butterfly/widgets/motion.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

Future<void> showTutorial(BuildContext context) =>
    openDialog<void>(context: context, builder: (_) => const TutorialDialog());

typedef _Draw = void Function(_Stage stage);

class _Chapter {
  final String title;
  final List<String> lines;
  final int seconds;
  final _Draw draw;
  const _Chapter(this.title, this.lines, this.draw, {this.seconds = 6});
}

const _chapters = [
  _Chapter('Schreiben und blättern', [
    'Der Stift schreibt, der Finger schiebt das Blatt. Die aufliegende Hand '
        'zählt nicht.',
    'Ein Notizbuch läuft von oben nach unten durch. Unten links kommt ein '
        'neues Blatt dazu.',
  ], _drawWrite),
  _Chapter('Verschrieben? Durchkritzeln.', [
    'Kritzle über das falsche Wort, dann ist es weg. Du musst kein Werkzeug '
        'wechseln.',
    'War es doch richtig, holt „Rückgängig“ es zurück.',
  ], _drawScribble),
  _Chapter('Halten macht es gerade', [
    'Halte den Stift am Ende eines Strichs kurz still. Aus dem Strich wird '
        'eine gerade Linie.',
    'Mit Kreisen, Rechtecken und Dreiecken geht das auch.',
  ], _drawHold),
  _Chapter('Zwei Arten zu radieren', [
    'Der Radierer nimmt entweder den ganzen Strich oder nur die Stelle, über '
        'die du fährst.',
    'Tippe zweimal auf den Radierer, um zu wechseln.',
    'Mit „Nur Marker“ verschwinden nur Markierungen, die Schrift bleibt '
        'stehen.',
  ], _drawErase),
  _Chapter('Auswählen mit dem Lasso', [
    'Kreise ein, was du verschieben, vergrößern oder umfärben willst.',
    'Ein Tipp auf die Auswahl zeigt Kopieren, Duplizieren und Löschen.',
  ], _drawLasso),
  _Chapter(
    'Marker und Laserpointer',
    [
      'Der Marker liegt unter der Schrift, auch in PDFs und Bildern.',
      'Der Laserpointer zeigt nur. Seine Spur verglüht, auf dem Blatt bleibt '
          'nichts. Fehlt er in deiner Leiste, holst du ihn über das Plus.',
    ],
    _drawLight,
    seconds: 7,
  ),
  _Chapter('Blätter scannen', [
    'Halte die Kamera über das Blatt. Die App findet den Rand, zieht ihn '
        'gerade und macht das Papier weiß.',
    'Auch PDFs lassen sich öffnen und beschreiben.',
  ], _drawScan),
  _Chapter(
    'Dein Tag auf einen Blick',
    [
      'Auf der Tagesseite stehen Aufgaben, Termine und das Wetter. Der Himmel '
          'darüber folgt der Uhrzeit.',
      'Aufgaben gehen auch ohne Google. Auf dem Tablet gibt es dafür ein '
          'Widget.',
    ],
    _drawDay,
    seconds: 8,
  ),
  _Chapter('Überall dieselben Notizen', [
    'Verbinde Google Drive, Nextcloud oder einen Ordner. Danach läuft der '
        'Abgleich von allein.',
    'In Obsidian liegt jedes Notizbuch als PDF und Notiz bereit.',
  ], _drawSync),
  _Chapter('So lebendig, wie du magst', [
    'Himmel, Umblättern, Radierkrümel und alles andere schaltest du hier '
        'gemeinsam ab.',
    'Einzeln geht es in den Einstellungen unter „Personalisierung“. Dort warten auch '
        'Geheimtinte, Seitenfächer und Gebrauchsspuren.',
  ], _drawShelf),
];

/// Short chapters that show what the app can do instead of only telling it.
class TutorialDialog extends StatefulWidget {
  const TutorialDialog({super.key});

  @visibleForTesting
  static int get chapters => _chapters.length;

  @override
  State<TutorialDialog> createState() => _TutorialDialogState();
}

class _TutorialDialogState extends State<TutorialDialog>
    with SingleTickerProviderStateMixin {
  late final _time = AnimationController(vsync: this);
  int _index = 0;

  bool get _last => _index == _chapters.length - 1;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _play();
  }

  /// Without motion the end of each scene is shown, where everything is done.
  void _play() {
    _time.duration = Duration(seconds: _chapters[_index].seconds);
    if (motion(context, 1) == Duration.zero) {
      _time.value = .8;
    } else {
      _time.repeat();
    }
  }

  void _go(int index) {
    if (index < 0 || index >= _chapters.length || index == _index) return;
    setState(() => _index = index);
    _time.value = 0;
    _play();
  }

  void _next() => _last ? Navigator.pop(context) : _go(_index + 1);

  @override
  void dispose() {
    _time.dispose();
    super.dispose();
  }

  Widget _scene(BuildContext context) {
    final colors = ColorScheme.of(context);
    return ExcludeSemantics(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: RepaintBoundary(
          child: CustomPaint(
            size: Size.infinite,
            painter: _ScenePainter(
              _time,
              _chapters[_index].draw,
              colors,
              DefaultTextStyle.of(context).style.fontFamily,
            ),
          ),
        ),
      ),
    );
  }

  Widget _text(BuildContext context) {
    final texts = TextTheme.of(context);
    final chapter = _chapters[_index];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(chapter.title, style: texts.headlineSmall),
        for (final line in chapter.lines) ...[
          const SizedBox(height: 14),
          Text(line, style: texts.bodyLarge),
        ],
        if (_last) ...[
          const SizedBox(height: 14),
          BlocBuilder<SettingsCubit, ButterflySettings>(
            builder: (context, settings) => SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Alle Effekte'),
              value: PageEffect.areOn(settings),
              onChanged: (value) => setEffects(context, value),
            ),
          ),
        ],
      ],
    );
  }

  Widget _steps(BuildContext context) {
    final colors = ColorScheme.of(context);
    return Row(
      children: [
        for (var i = 0; i < _chapters.length; i++)
          Expanded(
            child: Semantics(
              button: true,
              selected: i == _index,
              label: 'Kapitel ${i + 1}: ${_chapters[i].title}',
              child: InkWell(
                onTap: () => _go(i),
                borderRadius: BorderRadius.circular(8),
                child: Tooltip(
                  message: _chapters[i].title,
                  excludeFromSemantics: true,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 3,
                      vertical: 18,
                    ),
                    child: AnimatedContainer(
                      duration: motion(context, 240),
                      height: 4,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(2),
                        color: i == _index
                            ? colors.primary
                            : i < _index
                            ? colors.primary.withValues(alpha: .45)
                            : colors.surfaceContainerHighest,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
    bindings: {
      const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
          _go(_index + 1),
      const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
          _go(_index - 1),
    },
    child: Focus(
      autofocus: true,
      child: Dialog(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 980, maxHeight: 620),
          child: GestureDetector(
            onHorizontalDragEnd: (details) {
              final speed = details.primaryVelocity ?? 0;
              if (speed.abs() > 200) _go(_index + (speed < 0 ? 1 : -1));
            },
            child: Padding(
              padding: const EdgeInsets.fromLTRB(28, 28, 28, 16),
              child: Column(
                children: [
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, size) {
                        final text = AnimatedSwitcher(
                          duration: motion(context, 220),
                          layoutBuilder: (current, previous) => Stack(
                            alignment: Alignment.topLeft,
                            children: [...previous, ?current],
                          ),
                          child: SingleChildScrollView(
                            key: ValueKey(_index),
                            child: _text(context),
                          ),
                        );
                        return size.maxWidth > 640
                            ? Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(flex: 6, child: _scene(context)),
                                  const SizedBox(width: 28),
                                  Expanded(flex: 5, child: text),
                                ],
                              )
                            : Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Expanded(flex: 5, child: _scene(context)),
                                  const SizedBox(height: 20),
                                  Expanded(flex: 6, child: text),
                                ],
                              );
                      },
                    ),
                  ),
                  const SizedBox(height: 8),
                  _steps(context),
                  SizedBox(
                    width: double.infinity,
                    child: Wrap(
                      alignment: WrapAlignment.end,
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        if (!_last)
                          TextButton(
                            onPressed: () => Navigator.pop(context),
                            child: const Text('Beenden'),
                          ),
                        if (_index > 0)
                          TextButton(
                            onPressed: () => _go(_index - 1),
                            child: const Text('Zurück'),
                          ),
                        FilledButton(
                          onPressed: _next,
                          child: Text(_last ? 'Fertig' : 'Weiter'),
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
  );
}

class _ScenePainter extends CustomPainter {
  final Animation<double> time;
  final _Draw draw;
  final ColorScheme colors;
  final String? font;
  _ScenePainter(this.time, this.draw, this.colors, this.font)
    : super(repaint: time);

  @override
  void paint(Canvas canvas, Size size) {
    final scale = min(size.width / 320, size.height / 260);
    final width = size.width / scale, height = size.height / scale;
    canvas
      ..save()
      ..scale(scale);
    final stage = _Stage(canvas, Size(width, height), time.value, colors, font);
    stage.paper();
    // Every scene is drawn on 320 x 260 in the middle.
    canvas.translate((width - 320) / 2, (height - 260) / 2);
    draw(stage);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_ScenePainter old) =>
      old.draw != draw || old.colors != colors;
}

/// What the scenes are drawn with.
class _Stage {
  final Canvas canvas;
  final Size size;
  final double t;
  final ColorScheme colors;
  final String? font;
  const _Stage(this.canvas, this.size, this.t, this.colors, this.font);

  bool get dark => colors.brightness == Brightness.dark;
  Color get ink => dark ? const Color(0xFFEFF3FA) : const Color(0xFF1A2230);
  Color get blue => dark ? const Color(0xFF7DA2FF) : const Color(0xFF2F5FD0);
  Color get ground => dark ? const Color(0xFF1B1F27) : const Color(0xFFFCFBF7);
  Color get line => dark ? const Color(0x1FA9BCE8) : const Color(0x26406AB0);

  /// How far the part between [from] and [to] is, from 0 to 1.
  double part(double from, double to, [Curve curve = Curves.easeInOut]) =>
      curve.transform(((t - from) / (to - from)).clamp(0, 1));

  void paper([double shift = 0]) {
    canvas.drawRect(Offset.zero & size, Paint()..color = ground);
    final paint = Paint()..color = line;
    for (var x = 0.0; x < size.width; x += 13) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
    }
    for (var y = -shift % 13; y < size.height; y += 13) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }
  }

  /// Draws the first [amount] of [path] and says where the pen is then.
  Offset stroke(
    Path path,
    double amount, {
    Color? color,
    double width = 2.6,
    double from = 0,
  }) {
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = color ?? ink;
    final metrics = path.computeMetrics().toList();
    final all = metrics.fold(0.0, (sum, e) => sum + e.length);
    var left = all * amount, skip = all * from;
    var at = metrics.first.getTangentForOffset(0)?.position ?? Offset.zero;
    for (final metric in metrics) {
      final length = min(left, metric.length);
      if (length <= 0) break;
      if (length > skip) {
        canvas.drawPath(metric.extractPath(max(0, skip), length), paint);
      }
      at = metric.getTangentForOffset(length)?.position ?? at;
      left -= metric.length;
      skip -= metric.length;
    }
    return at;
  }

  void pen(Offset at, {Color? color, double alpha = 1}) {
    if (alpha <= 0) return;
    canvas
      ..save()
      ..translate(at.dx, at.dy)
      ..rotate(.62);
    Paint fill(Color color) =>
        Paint()..color = color.withValues(alpha: color.a * alpha);
    canvas
      ..drawPath(
        Path()
          ..moveTo(0, 0)
          ..lineTo(-4.5, -13)
          ..lineTo(4.5, -13)
          ..close(),
        fill(const Color(0xFFCBD3E1)),
      )
      ..drawCircle(const Offset(0, -2), 1.6, fill(color ?? ink))
      ..drawRRect(
        RRect.fromLTRBR(-4.5, -72, 4.5, -13, const Radius.circular(4)),
        fill(dark ? const Color(0xFF3B4457) : const Color(0xFF39435A)),
      )
      ..drawRect(const Rect.fromLTRB(-4.5, -24, 4.5, -21), fill(blue))
      ..restore();
  }

  void finger(Offset at, double alpha) {
    if (alpha <= 0) return;
    canvas
      ..drawCircle(at, 13, Paint()..color = blue.withValues(alpha: .25 * alpha))
      ..drawCircle(
        at,
        13,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..color = blue.withValues(alpha: .8 * alpha),
      );
  }

  void text(
    String text,
    Offset at, {
    double size = 11,
    Color? color,
    bool middle = false,
    FontWeight weight = FontWeight.w500,
  }) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontFamily: font,
          fontSize: size,
          fontWeight: weight,
          color: color ?? ink,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    painter.paint(
      canvas,
      middle ? at - Offset(painter.width / 2, painter.height / 2) : at,
    );
    painter.dispose();
  }

  void box(Rect rect, Color color, {double radius = 8, Color? border}) {
    final shape = RRect.fromRectAndRadius(rect, Radius.circular(radius));
    canvas.drawRRect(shape, Paint()..color = color);
    if (border != null) {
      canvas.drawRRect(
        shape,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4
          ..color = border,
      );
    }
  }
}

/// Something that looks like a written word.
Path _word(double x, double y, double width, [int seed = 1]) {
  final random = Random(seed);
  final path = Path()..moveTo(x, y);
  final count = max(2, (width / 9).round());
  final step = width / count;
  for (var i = 0; i < count; i++) {
    final high = random.nextDouble() < .3 ? 17.0 : 8.0;
    final left = x + i * step;
    path
      ..cubicTo(
        left + step * .1,
        y - high,
        left + step * .7,
        y - high,
        left + step * .55,
        y - high * .35,
      )
      ..cubicTo(
        left + step * .4,
        y + 2,
        left + step * .75,
        y + 2,
        left + step,
        y - 1,
      );
  }
  return path;
}

void _drawWrite(_Stage s) {
  final scroll = s.part(.6, .85) * 92;
  s.canvas
    ..save()
    ..clipRect(const Rect.fromLTWH(-200, -200, 720, 660))
    ..translate(0, -scroll);
  const words = [
    (30.0, 78.0, 92.0),
    (136.0, 78.0, 62.0),
    (30.0, 117.0, 60.0),
    (104.0, 117.0, 120.0),
    (30.0, 156.0, 104.0),
  ];
  var at = Offset.zero;
  final writing = s.part(.02, .52, Curves.linear) * words.length;
  for (final (i, (x, y, width)) in words.indexed) {
    final amount = (writing - i).clamp(0.0, 1.0);
    if (amount <= 0) break;
    at = s.stroke(
      _word(x, y, width, i + 2),
      amount,
      color: i == 0 ? s.blue : null,
    );
  }
  // The next sheet comes from below.
  s.canvas.drawLine(
    const Offset(-200, 236),
    const Offset(520, 236),
    Paint()
      ..strokeWidth = 3
      ..color = s.colors.outlineVariant,
  );
  s
    ..stroke(_word(30, 286, 130, 9), 1, color: s.blue)
    ..stroke(_word(30, 325, 190, 12), 1);
  s.canvas.restore();
  s.pen(at, alpha: 1 - s.part(.54, .58));
  s.finger(
    Offset(246, 206 - scroll * .9),
    s.part(.57, .61) * (1 - s.part(.86, .92)),
  );
}

void _drawScribble(_Stage s) {
  final gone = s.part(.62, .74);
  s
    ..stroke(_word(34, 90, 86, 4), 1)
    ..stroke(_word(34, 180, 170, 8), 1);
  final wrong = _word(140, 90, 96, 6);
  final amount = s.part(.02, .22, Curves.linear);
  var at = s.stroke(wrong, amount, color: s.ink.withValues(alpha: 1 - gone));
  if (s.t > .3) {
    final scribble = Path()..moveTo(136, 92);
    for (var i = 0; i < 9; i++) {
      scribble.lineTo(147 + i * 11.5, i.isEven ? 68 : 97);
    }
    at = s.stroke(
      scribble,
      s.part(.3, .56, Curves.linear),
      color: s.ink.withValues(alpha: 1 - gone),
    );
  }
  if (gone > 0 && gone < 1) {
    final random = Random(3);
    for (var i = 0; i < 22; i++) {
      final from = Offset(
        140 + random.nextDouble() * 96,
        72 + random.nextDouble() * 20,
      );
      s.canvas.drawCircle(
        from + Offset((random.nextDouble() - .5) * 30, 34 * gone) * gone,
        1.4,
        Paint()..color = s.ink.withValues(alpha: .7 * (1 - gone)),
      );
    }
  }
  s.pen(at, alpha: 1 - s.part(.6, .66));
}

void _drawHold(_Stage s) {
  // A shaky line that jumps straight, then the same with a circle.
  final straight = s.part(.32, .37, Curves.easeOutBack);
  final line = Path()..moveTo(40, 72);
  for (var i = 1; i <= 40; i++) {
    line.lineTo(
      40 + i * 6,
      72 + (sin(i * .55) * 5 + sin(i * 1.7) * 2) * (1 - straight),
    );
  }
  final drawn = s.part(.02, .2, Curves.linear);
  var at = s.stroke(line, drawn, color: s.blue, width: 3);
  final round = s.part(.8, .85, Curves.easeOutBack);
  if (s.t > .45) {
    final circle = Path();
    for (var i = 0; i <= 60; i++) {
      final angle = -pi / 2 + i / 60 * 2 * pi;
      final off = (sin(i * .5) * 5 + cos(i * .23) * 6 - i * .1) * (1 - round);
      final point = Offset(
        160 + cos(angle) * (50 + off),
        170 + sin(angle) * (50 + off),
      );
      i == 0
          ? circle.moveTo(point.dx, point.dy)
          : circle.lineTo(point.dx, point.dy);
    }
    at = s.stroke(circle, s.part(.45, .68, Curves.linear), width: 3);
  }
  // The ring shows that the pen is being held.
  for (final (from, to) in const [(.2, .33), (.68, .81)]) {
    if (s.t < from || s.t > to) continue;
    s.canvas.drawArc(
      Rect.fromCircle(center: at, radius: 12),
      -pi / 2,
      2 * pi * s.part(from, to, Curves.linear),
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..color = s.colors.tertiary,
    );
  }
  s.pen(at, alpha: 1 - s.part(.88, .94));
}

void _drawErase(_Stage s) {
  s
    ..text('Ganzer Strich', const Offset(30, 28), color: s.blue)
    ..text('Nur die Stelle', const Offset(30, 146), color: s.blue);
  Path wave(double y) => Path()
    ..moveTo(34, y)
    ..cubicTo(90, y - 40, 130, y + 40, 180, y)
    ..cubicTo(220, y - 30, 250, y + 20, 286, y - 6);
  Offset rubber(double y, double amount) => Offset(160, y - 34 + 68 * amount);
  void circle(Offset at, double alpha) {
    if (alpha <= 0) return;
    s.canvas
      ..drawCircle(at, 11, Paint()..color = s.ink.withValues(alpha: .12))
      ..drawCircle(
        at,
        11,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..color = s.ink.withValues(alpha: .8 * alpha),
      );
  }

  final first = s.part(.12, .36), second = s.part(.52, .8);
  final gone = s.part(.24, .3);
  s.stroke(wave(92), 1, width: 3.4, color: s.ink.withValues(alpha: 1 - gone));
  if (s.t < .45) circle(rubber(92, first), 1 - s.part(.38, .44));

  // Here only what the circle touched is missing.
  final spot = rubber(210, second);
  s.canvas.saveLayer(null, Paint());
  s.stroke(wave(210), 1, width: 3.4);
  if (second > 0) {
    s.canvas.drawLine(
      rubber(210, 0),
      spot,
      Paint()
        ..strokeWidth = 22
        ..strokeCap = StrokeCap.round
        ..blendMode = BlendMode.clear,
    );
  }
  s.canvas.restore();
  if (s.t > .45) circle(spot, s.part(.46, .52) * (1 - s.part(.84, .9)));
}

void _drawLasso(_Stage s) {
  final moved = s.part(.5, .74) * 104;
  s
    ..stroke(_word(34, 62, 110, 4), 1)
    ..stroke(_word(168, 62, 90, 5), 1);
  s.canvas
    ..save()
    ..translate(0, moved);
  s.stroke(_word(66, 118, 76, 7), 1, color: s.blue);
  final loop = Path()
    ..moveTo(60, 92)
    ..cubicTo(100, 78, 160, 84, 158, 110)
    ..cubicTo(156, 138, 60, 142, 50, 118)
    ..cubicTo(46, 106, 50, 96, 60, 92);
  final amount = s.part(.05, .36, Curves.linear);
  if (amount == 1) {
    s.canvas.drawPath(loop, Paint()..color = s.blue.withValues(alpha: .13));
  }
  final at = s.stroke(loop, amount, color: s.blue, width: 1.6);
  s.canvas.restore();
  if (s.t < .42) {
    s.pen(at, color: s.blue);
  } else {
    s.pen(Offset(120, 116 + moved), color: s.blue, alpha: 1 - s.part(.78, .84));
  }
}

void _drawLight(_Stage s) {
  // The marker goes below the words.
  final marked = s.part(.05, .3);
  if (marked > 0) {
    s.canvas.drawLine(
      const Offset(32, 72),
      Offset(32 + 126 * marked, 72),
      Paint()
        ..strokeWidth = 20
        ..color = (s.dark ? const Color(0xFFB58A00) : const Color(0xFFFFE25A))
            .withValues(alpha: .75),
    );
  }
  s
    ..stroke(_word(36, 78, 118, 4), 1)
    ..stroke(_word(176, 78, 90, 6), 1)
    ..stroke(_word(36, 172, 150, 11), 1);
  if (s.t < .36) {
    return s.pen(
      Offset(32 + 126 * marked, 74),
      color: const Color(0xFFFFD43B),
      alpha: 1 - s.part(.32, .36),
    );
  }
  // The trail of the laser burns away from its beginning.
  final path = Path()
    ..moveTo(196, 150)
    ..cubicTo(180, 208, 20, 204, 26, 160)
    ..cubicTo(30, 128, 196, 126, 200, 164)
    ..cubicTo(204, 196, 90, 206, 60, 196);
  const red = Color(0xFFFF3B4E);
  final head = s.part(.4, .78, Curves.linear);
  final tail = s.part(.5, .94, Curves.easeIn);
  if (head > tail) {
    s.stroke(
      path,
      head,
      from: tail,
      width: 9,
      color: red.withValues(alpha: .3),
    );
    final at = s.stroke(path, head, from: tail, width: 3, color: red);
    s.stroke(path, head, from: tail, width: 1.2, color: Colors.white);
    if (s.t < .84) {
      s.canvas
        ..drawCircle(at, 8, Paint()..color = red.withValues(alpha: .35))
        ..drawCircle(at, 3.4, Paint()..color = Colors.white);
    }
  }
}

void _drawScan(_Stage s) {
  final found = s.part(.18, .34), flat = s.part(.48, .72);
  const crooked = [
    Offset(96, 52),
    Offset(236, 40),
    Offset(256, 208),
    Offset(70, 218),
  ];
  const straight = [
    Offset(94, 30),
    Offset(226, 30),
    Offset(226, 226),
    Offset(94, 226),
  ];
  final corners = [
    for (var i = 0; i < 4; i++) Offset.lerp(crooked[i], straight[i], flat)!,
  ];
  s.canvas.drawRect(
    const Rect.fromLTWH(-400, -300, 1120, 860),
    Paint()..color = Color.lerp(const Color(0xFF6B4B33), s.ground, flat)!,
  );
  final sheet = Path()..addPolygon(corners, true);
  s.canvas
    ..drawShadow(sheet, Colors.black, 6, false)
    ..drawPath(
      sheet,
      Paint()..color = Color.lerp(const Color(0xFFCDBF9F), Colors.white, flat)!,
    );
  Offset on(double x, double y) => Offset.lerp(
    Offset.lerp(corners[0], corners[1], x),
    Offset.lerp(corners[3], corners[2], x),
    y,
  )!;
  final dark = Paint()
    ..strokeWidth = 2.4
    ..strokeCap = StrokeCap.round
    ..color = const Color(0xFF26304A);
  for (var i = 0; i < 9; i++) {
    final y = .14 + i * .085;
    s.canvas.drawLine(
      on(.12, y),
      on(i == 0 ? .55 : (i % 4 == 3 ? .6 : .88), y),
      dark,
    );
  }
  if (found > 0 && flat < 1) {
    final alpha = found * (1 - flat);
    s.canvas.drawPath(
      sheet,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..color = s.blue.withValues(alpha: alpha),
    );
    for (final corner in corners) {
      s.canvas.drawCircle(
        corner,
        6,
        Paint()..color = s.blue.withValues(alpha: alpha),
      );
    }
  }
  // The shutter.
  final flash = s.t > .4 && s.t < .48 ? 1 - s.part(.4, .48) : 0.0;
  if (flash > 0) {
    s.canvas.drawRect(
      const Rect.fromLTWH(-400, -300, 1120, 860),
      Paint()..color = Colors.white.withValues(alpha: .7 * flash),
    );
  }
}

void _drawDay(_Stage s) {
  final day = s.t;
  const sky = Rect.fromLTWH(24, 22, 272, 92);
  const looks = [
    (Color(0xFF14224A), Color(0xFFD98A62)),
    (Color(0xFF2C6CC4), Color(0xFF7DB2E8)),
    (Color(0xFF3B2F63), Color(0xFFE07A5A)),
    (Color(0xFF070C22), Color(0xFF232C5C)),
  ];
  final at = day * 3.999;
  final a = looks[at.floor().clamp(0, 3)];
  final b = looks[(at.floor() + 1).clamp(0, 3)];
  final mix = Curves.easeInOut.transform(at % 1);
  final shape = RRect.fromRectAndRadius(sky, const Radius.circular(12));
  s.canvas
    ..save()
    ..clipRRect(shape)
    ..drawRect(
      sky,
      Paint()
        ..shader = ui.Gradient.linear(sky.topCenter, sky.bottomCenter, [
          Color.lerp(a.$1, b.$1, mix)!,
          Color.lerp(a.$2, b.$2, mix)!,
        ]),
    );
  final night = s.part(.68, .85);
  if (night > 0) {
    final random = Random(5);
    for (var i = 0; i < 34; i++) {
      s.canvas.drawCircle(
        Offset(
          sky.left + random.nextDouble() * sky.width,
          sky.top + random.nextDouble() * 70,
        ),
        .5 + random.nextDouble() * .8,
        Paint()..color = Colors.white.withValues(alpha: .8 * night),
      );
    }
  }
  void globe(double way, Color color) {
    final center = Offset(
      sky.left + way * sky.width,
      sky.bottom + 6 - sin(way * pi) * 80,
    );
    s.canvas
      ..drawCircle(
        center,
        26,
        Paint()
          ..color = color.withValues(alpha: .35)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 12),
      )
      ..drawCircle(center, 10, Paint()..color = color);
  }

  if (day < .72) globe(.06 + day / .72 * .92, const Color(0xFFFFE3A0));
  if (day > .66) globe((day - .66) * 1.6, const Color(0xFFF3EFDC));
  s.canvas.restore();
  s.text(
    switch (day) {
      < .28 => 'Guten Morgen',
      < .62 => 'Guten Tag',
      < .8 => 'Guten Abend',
      _ => 'Gute Nacht',
    },
    const Offset(38, 36),
    size: 15,
    color: Colors.white,
  );
  // Tasks that get done during the day.
  final card = s.colors.surfaceContainerHigh;
  s
    ..box(const Rect.fromLTWH(24, 124, 130, 116), card)
    ..box(const Rect.fromLTWH(166, 124, 130, 116), card);
  for (var i = 0; i < 3; i++) {
    final done = s.part(.22 + i * .22, .27 + i * .22);
    final center = Offset(42, 148 + i * 32);
    s.canvas.drawCircle(
      center,
      7,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..color = s.blue,
    );
    if (done > 0) {
      s.canvas.drawCircle(center, 7 * done, Paint()..color = s.blue);
      s.stroke(
        Path()
          ..moveTo(38.6, center.dy)
          ..lineTo(41.2, center.dy + 2.8)
          ..lineTo(45.6, center.dy - 2.8),
        done,
        color: s.ground,
        width: 1.8,
      );
    }
    s.canvas.drawLine(
      Offset(58, center.dy),
      Offset(58 + const [70.0, 48.0, 62.0][i], center.dy),
      Paint()
        ..strokeWidth = 5
        ..strokeCap = StrokeCap.round
        ..color = s.ink.withValues(alpha: .75 - .5 * done),
    );
  }
  for (var i = 0; i < 3; i++) {
    final y = 140.0 + i * 32;
    s
      ..box(Rect.fromLTWH(178, y, 3, 20), s.colors.tertiary, radius: 2)
      ..box(
        Rect.fromLTWH(188, y + 2, const [76.0, 92.0, 58.0][i], 6),
        s.ink.withValues(alpha: .75),
        radius: 3,
      )
      ..box(
        Rect.fromLTWH(188, y + 13, 44, 4),
        s.ink.withValues(alpha: .3),
        radius: 2,
      );
  }
  final now = 132 + day * 98;
  s.canvas.drawLine(
    Offset(166, now),
    Offset(296, now),
    Paint()
      ..strokeWidth = 1.4
      ..color = const Color(0xFFFF7A6B),
  );
}

void _drawSync(_Stage s) {
  final screen = s.dark ? const Color(0xFF262C39) : const Color(0xFFE9EDF6);
  const tablet = Rect.fromLTWH(24, 136, 112, 84);
  const laptop = Rect.fromLTWH(190, 140, 112, 72);
  s
    ..box(tablet, screen, border: s.colors.outline)
    ..box(laptop, screen, radius: 5, border: s.colors.outline)
    ..box(const Rect.fromLTWH(180, 214, 132, 8), s.colors.outline, radius: 4);
  // A cloud between them.
  final cloud = Path()
    ..addOval(Rect.fromCircle(center: const Offset(142, 62), radius: 20))
    ..addOval(Rect.fromCircle(center: const Offset(168, 50), radius: 26))
    ..addOval(Rect.fromCircle(center: const Offset(194, 64), radius: 18))
    ..addRRect(RRect.fromLTRBR(126, 58, 210, 82, const Radius.circular(12)));
  s.canvas.drawPath(cloud, Paint()..color = s.blue.withValues(alpha: .28));
  final written = s.part(.02, .28, Curves.linear);
  final at = s.stroke(_word(40, 184, 76, 7), written, color: s.blue);
  void parcel(Offset a, Offset b, double amount) {
    if (amount <= 0 || amount >= 1) return;
    final place = Offset.lerp(a, b, amount)! - Offset(0, sin(amount * pi) * 14);
    s.box(
      Rect.fromCenter(center: place, width: 16, height: 21),
      s.ground,
      radius: 3,
      border: s.blue,
    );
  }

  parcel(const Offset(80, 132), const Offset(150, 62), s.part(.32, .5));
  parcel(const Offset(188, 62), const Offset(246, 136), s.part(.52, .7));
  final there = s.part(.7, .78);
  if (there > 0) {
    s.stroke(_word(208, 184, 76, 7), 1, color: s.blue.withValues(alpha: there));
    s.stroke(
      Path()
        ..moveTo(156, 62)
        ..lineTo(165, 71)
        ..lineTo(182, 52),
      there,
      width: 4,
    );
  }
  s
    ..text('Tablet', const Offset(80, 236), middle: true)
    ..text('Windows', const Offset(246, 236), middle: true)
    ..pen(at, color: s.blue, alpha: 1 - s.part(.3, .34));
}

void _drawShelf(_Stage s) {
  const books = [
    (Color(0xFF2F5FD0), 26.0, 126.0),
    (Color(0xFF1E7F6B), 16.0, 112.0),
    (Color(0xFFB4553D), 34.0, 132.0),
    (Color(0xFF7A4FB5), 20.0, 118.0),
    (Color(0xFF2B3A67), 28.0, 128.0),
  ];
  const board = 206.0;
  s.canvas
    ..save()
    ..translate(-200, 0);
  ShelfPainter(
    ShelfMaterial.walnut,
    s.colors,
  ).paint(s.canvas, const Size(720, board + 22));
  s.canvas.restore();
  // The third one comes out, turns and opens.
  final out = s.part(.2, .5) * (1 - s.part(.9, 1));
  final open = s.part(.5, .72) * (1 - s.part(.84, .94));
  var x = 48.0;
  for (final (i, (color, width, height)) in books.indexed) {
    final chosen = i == 2;
    if (chosen) {
      x += width + 4;
      continue;
    }
    s.canvas
      ..save()
      ..translate(x, board - height);
    SpinePainter(
      title: '',
      color: color,
      family: null,
    ).paint(s.canvas, Size(width, height));
    s.canvas.restore();
    x += width + 4;
  }
  final (color, depth, height) = books[2];
  final width = depth + (88 - depth) * out;
  final left = 98 + 74 * out, grown = height * (1 + .12 * out);
  final place = Rect.fromLTWH(left, board - grown, width, grown);
  if (out > .02) {
    s.box(
      place,
      s.dark ? const Color(0xFFE8E4D8) : Colors.white,
      radius: 3,
      border: s.colors.outlineVariant,
    );
    for (var i = 1; i < 8; i++) {
      s.canvas.drawLine(
        Offset(place.left + 10, place.top + i * 17),
        Offset(place.right - 10, place.top + i * 17),
        Paint()..color = const Color(0x552F5FD0),
      );
    }
  }
  s.canvas
    ..save()
    ..translate(place.left, 0)
    ..transform(
      (Matrix4.identity()
            ..setEntry(3, 2, .002)
            ..rotateY(open * pi * .8))
          .storage,
    )
    ..translate(-place.left, 0);
  s.box(
    place,
    open > .62 ? Color.lerp(color, Colors.white, .4)! : color,
    radius: 3,
  );
  if (out < .3) {
    // Its back turns away while it comes out.
    s.canvas
      ..saveLayer(
        place,
        Paint()..color = Colors.black.withValues(alpha: 1 - out / .3),
      )
      ..translate(place.left, place.top);
    SpinePainter(
      title: '',
      color: color,
      family: null,
    ).paint(s.canvas, place.size);
    s.canvas.restore();
  }
  if (open < .6 && out > .5) {
    s.canvas
      ..drawCircle(
        place.center - const Offset(0, 14),
        22 * (out - .5) * 2,
        Paint()..color = Colors.white.withValues(alpha: .85),
      )
      ..drawRect(
        Rect.fromCenter(
          center: place.center + const Offset(0, 36),
          width: 40 * out,
          height: 4,
        ),
        Paint()..color = Colors.white.withValues(alpha: .85),
      );
  }
  s.canvas.restore();
}
