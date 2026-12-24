import 'package:butterfly/widgets/feel.dart';

import 'dart:math';

import 'package:butterfly/services/note_map.dart';
import 'package:butterfly/widgets/motion.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

/// All notes as a sky full of stars. Links between them are lines, folders are
/// constellations.
class NoteMap extends StatefulWidget {
  final Future<List<NoteStar>> stars;
  final ValueChanged<String> onOpen;
  const NoteMap({super.key, required this.stars, required this.onOpen});

  @override
  State<NoteMap> createState() => _NoteMapState();
}

class _NoteMapState extends State<NoteMap> with TickerProviderStateMixin {
  final _view = TransformationController();
  late final _rise = AnimationController(vsync: this);
  Sky? _sky;
  int? _chosen;
  Size? _fitted;

  /// How much larger each star may get without touching the next one.
  List<double> _room = const [];

  @override
  void initState() {
    super.initState();
    _arrange();
  }

  @override
  void didUpdateWidget(NoteMap old) {
    super.didUpdateWidget(old);
    if (!identical(old.stars, widget.stars)) _arrange();
  }

  Future<void> _arrange() async {
    final wanted = widget.stars;
    final stars = await wanted;
    final sky = stars.length < 60
        ? arrangeSky(stars)
        : await compute(arrangeSky, stars);
    if (!mounted || !identical(wanted, widget.stars)) return;
    final first = _sky == null;
    setState(() {
      _sky = sky;
      _room = [
        for (final (index, place) in sky.places.indexed)
          max(
            1,
            [
                  400.0,
                  for (final (other, to) in sky.places.indexed)
                    if (other != index) place.distanceTo(to),
                ].reduce(min) /
                140,
          ),
      ];
      _chosen = null;
      _fitted = null;
    });
    if (!first) return;
    final time = motion(context, 1100);
    if (time == Duration.zero) {
      _rise.value = 1;
    } else {
      _rise
        ..duration = time
        ..forward();
    }
  }

  @override
  void dispose() {
    _view.dispose();
    _rise.dispose();
    super.dispose();
  }

  void _fit(Size room, Sky sky) {
    if (_fitted == room || room.isEmpty) return;
    _fitted = room;
    final scale = min(
      1.2,
      min(room.width / sky.width, room.height / sky.height),
    );
    _view.value = Matrix4.identity()
      ..translateByDouble(
        (room.width - sky.width * scale) / 2,
        (room.height - sky.height * scale) / 2,
        0,
        1,
      )
      ..scaleByDouble(scale, scale, 1, 1);
  }

  /// Far away the names keep their size on the screen as long as there is room.
  double _growth(int index) =>
      (1 / _view.value.entry(0, 0)).clamp(1, _room[index]).toDouble();

  static double _sizeOf(NoteStar star) =>
      5 + 3.2 * min(4, log(star.pages.toDouble()) + .4);

  @override
  Widget build(BuildContext context) {
    final sky = _sky;
    if (sky == null) return const Loading();
    if (sky.stars.isEmpty) {
      return const Center(
        child: Text('Mit der ersten Notiz geht hier ein Stern auf.'),
      );
    }
    final colors = ColorScheme.of(context);
    final folders = {for (final star in sky.stars) star.folder}.toList();
    Color colorOf(String folder) {
      if (folder.isEmpty) return colors.primary;
      final own = HSLColor.fromColor(colors.primary);
      return own
          .withHue((own.hue + 47 * folders.indexOf(folder)) % 360)
          .withSaturation(max(.45, own.saturation))
          .toColor();
    }

    final chosen = _chosen;
    final near = chosen == null ? null : {chosen, ...sky.neighbours(chosen)};
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: ClipRect(
            child: LayoutBuilder(
              builder: (context, constraints) {
                _fit(constraints.biggest, sky);
                return InteractiveViewer(
                  transformationController: _view,
                  constrained: false,
                  boundaryMargin: const EdgeInsets.all(400),
                  minScale: .15,
                  maxScale: 4,
                  child: SizedBox(
                    width: sky.width,
                    height: sky.height,
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Positioned.fill(
                          child: RepaintBoundary(
                            child: CustomPaint(
                              painter: _SkyPainter(
                                sky,
                                _rise,
                                _view,
                                growth: _growth,
                                chosen: chosen,
                                colors: colors,
                                colorOf: colorOf,
                              ),
                            ),
                          ),
                        ),
                        for (final (index, star) in sky.stars.indexed)
                          Positioned(
                            left: sky.places[index].x - 70,
                            top: sky.places[index].y - 28,
                            width: 140,
                            child: ListenableBuilder(
                              listenable: _view,
                              builder: (context, child) => Transform.scale(
                                scale: _growth(index),
                                alignment: Alignment.topLeft,
                                origin: const Offset(70, 28),
                                child: child,
                              ),
                              child: _Star(
                                star: star,
                                size: _sizeOf(star),
                                faded: near != null && !near.contains(index),
                                rise: _rise,
                                start: index / sky.stars.length * .6,
                                onChosen: (on) => setState(
                                  () => _chosen = on
                                      ? index
                                      : _chosen == index
                                      ? null
                                      : _chosen,
                                ),
                                onOpen: () => widget.onOpen(star.path),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(28, 8, 28, 16),
          child: Text(
            sky.lines.isEmpty
                ? 'Verknüpfe Notizen über das Kettensymbol auf der Seite. '
                      'Dann verbinden sie sich hier zu Sternbildern.'
                : 'Tippe auf einen Stern, um die Notiz zu öffnen. '
                      'Halte ihn gedrückt, um seine Verbindungen zu sehen.',
            textAlign: TextAlign.center,
            style: TextStyle(color: colors.onSurfaceVariant),
          ),
        ),
      ],
    );
  }
}

class _Star extends StatelessWidget {
  final NoteStar star;
  final double size, start;
  final bool faded;
  final Animation<double> rise;
  final ValueChanged<bool> onChosen;
  final VoidCallback onOpen;
  const _Star({
    required this.star,
    required this.size,
    required this.start,
    required this.faded,
    required this.rise,
    required this.onChosen,
    required this.onOpen,
  });

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: '${star.name}, ${star.pages} Seiten',
    excludeSemantics: true,
    onTap: onOpen,
    child: MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => onChosen(true),
      onExit: (_) => onChosen(false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onOpen,
        onLongPressStart: (_) => onChosen(true),
        onLongPressEnd: (_) => onChosen(false),
        child: AnimatedOpacity(
          opacity: faded ? .25 : 1,
          duration: motion(context, 180),
          child: FadeTransition(
            opacity: CurvedAnimation(
              parent: rise,
              curve: Interval(start, start + .4, curve: Curves.easeOut),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // The star itself is painted below, this is its tap target.
                const SizedBox(height: 46),
                Text(
                  star.name,
                  maxLines: 2,
                  textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 13, height: 1.2),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class _SkyPainter extends CustomPainter {
  final Sky sky;
  final Animation<double> rise;
  final double Function(int index) growth;
  final int? chosen;
  final ColorScheme colors;
  final Color Function(String folder) colorOf;
  _SkyPainter(
    this.sky,
    this.rise,
    Listenable view, {
    required this.growth,
    required this.chosen,
    required this.colors,
    required this.colorOf,
  }) : super(repaint: Listenable.merge([rise, view]));

  Offset _at(int index) => Offset(sky.places[index].x, sky.places[index].y);

  double _of(double start, double length) => Curves.easeOutBack.transform(
    ((rise.value - start) / length).clamp(0.0, 1.0),
  );

  @override
  void paint(Canvas canvas, Size size) {
    final dark = colors.brightness == Brightness.dark;
    // Far stars that only make it a sky.
    final random = Random(7);
    final dust = Paint();
    for (var i = 0; i < 160; i++) {
      dust.color = colors.onSurface.withValues(
        alpha: (dark ? .28 : .16) * random.nextDouble() * rise.value,
      );
      canvas.drawCircle(
        Offset(
          (random.nextDouble() * 1.6 - .3) * size.width,
          (random.nextDouble() * 1.6 - .3) * size.height,
        ),
        .5 + random.nextDouble(),
        dust,
      );
    }
    _folders(canvas);
    final drawn = Curves.easeInOut.transform(
      ((rise.value - .5) / .5).clamp(0, 1),
    );
    for (final (a, b) in sky.lines) {
      final lit = chosen == null || a == chosen || b == chosen;
      canvas.drawLine(
        _at(a),
        Offset.lerp(_at(a), _at(b), drawn)!,
        Paint()
          ..strokeWidth = lit && chosen != null ? 2.4 : 1.4
          ..strokeCap = StrokeCap.round
          ..color = colors.primary.withValues(alpha: lit ? .7 : .12),
      );
    }
    final near = chosen == null ? null : {chosen!, ...sky.neighbours(chosen!)};
    for (final (index, star) in sky.stars.indexed) {
      final grown = _of(index / sky.stars.length * .6, .4);
      if (grown <= 0) continue;
      final faded = near != null && !near.contains(index);
      final radius =
          _NoteMapState._sizeOf(star) *
          growth(index) *
          grown *
          (index == chosen ? 1.3 : 1);
      final color = colorOf(star.folder);
      final center = _at(index);
      if (dark && !faded) {
        canvas.drawCircle(
          center,
          radius * 3.4,
          Paint()
            ..shader =
                RadialGradient(
                  colors: [
                    color.withValues(alpha: .45),
                    color.withValues(alpha: 0),
                  ],
                ).createShader(
                  Rect.fromCircle(center: center, radius: radius * 3.4),
                ),
        );
      }
      canvas.drawPath(
        _star(center, radius * 1.5),
        Paint()
          ..color = Color.lerp(
            color,
            Colors.white,
            dark ? .35 : 0,
          )!.withValues(alpha: faded ? .25 : 1),
      );
    }
  }

  /// Four soft points.
  Path _star(Offset center, double radius) {
    final path = Path()..moveTo(center.dx, center.dy - radius);
    for (var i = 1; i <= 4; i++) {
      final to = center + Offset.fromDirection(i * pi / 2 - pi / 2, radius);
      final between =
          center + Offset.fromDirection(i * pi / 2 - pi * .75, radius * .2);
      path.quadraticBezierTo(between.dx, between.dy, to.dx, to.dy);
    }
    return path..close();
  }

  void _folders(Canvas canvas) {
    final groups = <String, Rect>{};
    for (final (index, star) in sky.stars.indexed) {
      if (star.folder.isEmpty) continue;
      final at = Rect.fromCircle(center: _at(index), radius: 1);
      groups[star.folder] = groups[star.folder]?.expandToInclude(at) ?? at;
    }
    for (final MapEntry(key: folder, value: area) in groups.entries) {
      final text = TextPainter(
        text: TextSpan(
          text: folder.split('/').last,
          style: TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.w600,
            color: colorOf(folder).withValues(alpha: .5 * rise.value),
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      text.paint(
        canvas,
        Offset(area.center.dx - text.width / 2, area.top - 74),
      );
      text.dispose();
    }
  }

  @override
  bool shouldRepaint(_SkyPainter old) =>
      old.sky != sky || old.chosen != chosen || old.colors != colors;
}
