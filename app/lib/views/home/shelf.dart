import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:butterfly/cubits/settings.dart';
import 'package:butterfly/services/logger.dart';
import 'package:butterfly/widgets/motion.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// How often each notebook was opened. It stays on this device.
class BookUse {
  static const _key = 'inkaro_opened';
  static Map<String, int> _counts = {};
  static bool _read = false;

  static Future<Map<String, int>> load() async {
    if (_read) return _counts;
    _read = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final json = jsonDecode(prefs.getString(_key) ?? '{}') as Map;
      _counts = {
        for (final MapEntry(:key, :value) in json.entries)
          key as String: (value as num).toInt(),
      };
    } catch (error, stackTrace) {
      talker.warning('Gebrauchsspuren', error, stackTrace);
    }
    return _counts;
  }

  static int of(String path) => _counts[path] ?? 0;

  static Future<void> opened(String path) async {
    await load();
    _counts[path] = of(path) + 1;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, jsonEncode(_counts));
  }

  @visibleForTesting
  static void forget() {
    _counts = {};
    _read = false;
  }

  /// From 0 for a new notebook to 1 for one that was carried around for long.
  static double wearOf(String path, int pages) =>
      ((of(path) + pages * .4) / 40).clamp(0, 1);
}

/// The colour of the left edge of a cover, which goes on over the back.
Future<Color?> edgeColor(Uint8List picture) async {
  try {
    final codec = await ui.instantiateImageCodec(
      picture,
      targetWidth: 8,
      targetHeight: 8,
    );
    final image = (await codec.getNextFrame()).image;
    codec.dispose();
    final data = await image.toByteData();
    image.dispose();
    if (data == null) return null;
    var r = 0, g = 0, b = 0;
    for (var y = 1; y < 7; y++) {
      r += data.getUint8(y * 32);
      g += data.getUint8(y * 32 + 1);
      b += data.getUint8(y * 32 + 2);
    }
    return Color.fromARGB(255, r ~/ 6, g ~/ 6, b ~/ 6);
  } catch (_) {
    return null;
  }
}

/// How thick the back is for a number of pages, compared to the height.
double bookDepth(int pages) => .06 + .2 * (1 - exp(-max(0, pages - 1) / 22));

/// A notebook standing in a shelf. Its back is seen from the side, and it
/// turns towards whoever points at it.
class ShelfBook extends StatefulWidget {
  final Widget cover;
  final String title;
  final int pages;
  final Color color;

  /// Whether it also follows the way the tablet is held.
  final bool leans;
  const ShelfBook({
    super.key,
    required this.cover,
    required this.title,
    required this.pages,
    required this.color,
    this.leans = true,
  });

  /// The turn of a book at rest, in radians.
  static const rest = -.52;

  /// The shelf is seen slightly from above, so the pages show at the top.
  static const above = .36;

  @override
  State<ShelfBook> createState() => _ShelfBookState();
}

class _ShelfBookState extends State<ShelfBook>
    with SingleTickerProviderStateMixin {
  late final _pull = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 260),
    reverseDuration: const Duration(milliseconds: 340),
  );

  void _set(bool out) {
    if (motion(context, 1) == Duration.zero) return;
    out ? _pull.forward() : _pull.reverse();
  }

  @override
  void dispose() {
    _pull.dispose();
    super.dispose();
  }

  Widget _face(
    Matrix4 place,
    Size box,
    Size size,
    CustomPainter painter, {
    Key? key,
  }) => Positioned(
    left: (box.width - size.width) / 2,
    top: (box.height - size.height) / 2,
    child: Transform(
      alignment: Alignment.center,
      transform: place,
      child: RepaintBoundary(
        child: CustomPaint(key: key, size: size, painter: painter),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => MouseRegion(
    onEnter: (_) => _set(true),
    onExit: (_) => _set(false),
    child: Listener(
      onPointerDown: (_) => _set(true),
      onPointerUp: (_) => _set(false),
      onPointerCancel: (_) => _set(false),
      child: LayoutBuilder(
        builder: (context, size) {
          // Turned to the front it must still fit between its neighbours.
          final width = min(size.maxWidth * .82, size.maxHeight * .68);
          // Not every book has the same height.
          final tall = .94 + .06 * (_seed(widget.title) % 5) / 4;
          final height = min(size.maxHeight * .93, width * 1.44) * tall;
          final depth = height * bookDepth(widget.pages);
          final box = Size(width, height);
          final cover = RepaintBoundary(
            child: SizedBox.fromSize(size: box, child: widget.cover),
          );
          // A little lighter than the cover, or the edge between is lost.
          final color = Color.lerp(widget.color, Colors.white, .1)!;
          final spine = SpinePainter(
            title: widget.title,
            color: color,
            family: DefaultTextStyle.of(context).style.fontFamily,
          );
          final pages = _PagesPainter(color);
          return TiltUser(
            uses: widget.leans,
            child: AnimatedBuilder(
              animation: Listenable.merge([
                _pull,
                if (widget.leans) DeviceTilt.value,
              ]),
              builder: (context, _) {
                final out = Curves.easeOutCubic.transform(_pull.value);
                final lean = widget.leans ? DeviceTilt.value.value.dx : 0.0;
                final turn = min(
                  -.03,
                  ShelfBook.rest * (1 - .72 * out) + lean * .22,
                );
                final room = Matrix4.identity()
                  ..setEntry(3, 2, .0011)
                  ..rotateX(ShelfBook.above)
                  ..rotateY(turn)
                  ..scaleByDouble(1 + .04 * out, 1 + .04 * out, 1, 1);
                // The book takes more room on the left than on the right.
                final shift = depth * sin(turn.abs()) / 2;
                return Stack(
                  alignment: Alignment.bottomCenter,
                  clipBehavior: Clip.none,
                  children: [
                    // The shadow on the wall moves away when it comes closer.
                    Positioned(
                      bottom: 4,
                      child: Transform.translate(
                        offset: Offset(shift + width * (.1 + .05 * out), 0),
                        child: Opacity(
                          opacity: 1 - .35 * out,
                          child: RepaintBoundary(
                            child: CustomPaint(
                              size: Size(width * .92, height * .95),
                              painter: const _ShadowPainter(false),
                            ),
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      bottom: -9,
                      child: RepaintBoundary(
                        child: CustomPaint(
                          size: Size(width * 1.02 + depth * .5, 16),
                          painter: const _ShadowPainter(true),
                        ),
                      ),
                    ),
                    Transform.translate(
                      offset: Offset(shift, -9 * out),
                      child: SizedBox.fromSize(
                        size: box,
                        child: Stack(
                          clipBehavior: Clip.none,
                          children: [
                            _face(
                              room.multiplied(
                                Matrix4.translationValues(0, -height / 2, 0)
                                  ..rotateX(pi / 2),
                              ),
                              box,
                              Size(width, depth),
                              pages,
                            ),
                            _face(
                              room.multiplied(
                                Matrix4.translationValues(-width / 2, 0, 0)
                                  ..rotateY(pi / 2),
                              ),
                              box,
                              Size(depth, height),
                              spine,
                            ),
                            Transform(
                              alignment: Alignment.center,
                              transform: room.multiplied(
                                Matrix4.translationValues(0, 0, -depth / 2),
                              ),
                              child: Stack(
                                children: [
                                  cover,
                                  Positioned.fill(
                                    child: IgnorePointer(
                                      child: CustomPaint(
                                        painter: _BindingPainter(
                                          // The light stands still, the book
                                          // turns below it.
                                          (turn - ShelfBook.rest) * 1.7,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          );
        },
      ),
    ),
  );
}

/// Always the same for a name. The hash of a text may differ at each start.
int _seed(String name) =>
    name.codeUnits.fold(7, (a, b) => (a * 31 + b) & 0xFFFFFF);

class _ShadowPainter extends CustomPainter {
  /// The one below the book instead of the one behind it.
  final bool below;
  const _ShadowPainter(this.below);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Color(below ? 0x99000000 : 0x5C000000)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, below ? 5 : 10);
    below
        ? canvas.drawOval(Offset.zero & size, paint)
        : canvas.drawRect(Offset.zero & size, paint);
  }

  @override
  bool shouldRepaint(_ShadowPainter old) => old.below != below;
}

/// Fine threads that cross each other, like the linen of a binding.
void _linen(Canvas canvas, Size size, double strength) {
  final light = Paint()..color = Colors.white.withValues(alpha: strength);
  final dark = Paint()..color = Colors.black.withValues(alpha: strength * 1.3);
  final down = <Offset>[], across = <Offset>[];
  for (var x = .5; x < size.width; x += 2.2) {
    down
      ..add(Offset(x, 0))
      ..add(Offset(x, size.height));
  }
  for (var y = .5; y < size.height; y += 2.2) {
    across
      ..add(Offset(0, y))
      ..add(Offset(size.width, y));
  }
  canvas
    ..drawPoints(ui.PointMode.lines, down, light..strokeWidth = .7)
    ..drawPoints(ui.PointMode.lines, across, dark..strokeWidth = .7);
}

/// Folio gold, darker and lighter in turn as it catches the light.
Shader _gold(Rect rect) => const LinearGradient(
  begin: Alignment.topLeft,
  end: Alignment.bottomRight,
  colors: [
    Color(0xFFF7E8BC),
    Color(0xFFCBA254),
    Color(0xFFFBF0CF),
    Color(0xFFB88C3C),
    Color(0xFFEFD795),
  ],
).createShader(rect);

/// The rounded back of a book: linen, raised bands and a name in gold.
class SpinePainter extends CustomPainter {
  final String title;
  final Color color;
  final String? family;
  const SpinePainter({
    required this.title,
    required this.color,
    required this.family,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final all = Offset.zero & size;
    final w = size.width, h = size.height;
    canvas.drawRect(all, Paint()..color = color);
    _linen(canvas, size, .05);
    // Round: the light falls on it from the front.
    canvas.drawRect(
      all,
      Paint()
        ..shader = const LinearGradient(
          colors: [
            Color(0x8C000000),
            Color(0x26000000),
            Color(0x2EFFFFFF),
            Color(0x0DFFFFFF),
            Color(0x4D000000),
          ],
          stops: [0, .26, .6, .78, 1],
        ).createShader(all),
    );
    // Gold cannot be read on a light back, there it is printed dark.
    final gold = color.computeLuminance() > .3
        ? (Paint()..color = const Color(0xE62A2622))
        : (Paint()..shader = _gold(all));
    void band(double y, double thick) {
      canvas
        ..drawRect(
          Rect.fromLTWH(0, y + thick, w, 3),
          Paint()..color = const Color(0x59000000),
        )
        ..drawRect(
          Rect.fromLTWH(0, y, w, thick),
          Paint()
            ..shader = LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Color.lerp(color, Colors.white, .42)!,
                color,
                Color.lerp(color, Colors.black, .45)!,
              ],
            ).createShader(Rect.fromLTWH(0, y, w, thick)),
        );
    }

    final thick = (h * .022).clamp(2.5, 6.0);
    final bands = w < 16 ? const [.1, .87] : const [.09, .2, .77, .88];
    for (final place in bands) {
      band(h * place, thick);
    }
    if (w < 16) return;
    for (final place in const [.2, .77]) {
      final y = place == .2 ? h * place + thick + 5 : h * place - 6;
      canvas.drawRect(Rect.fromLTWH(w * .08, y, w * .84, 1.4), gold);
    }
    // A small diamond between the lower bands.
    final at = Offset(w * .52, h * (.77 + .11 / 2) + thick / 2);
    final r = min(w * .2, h * .03);
    canvas.drawPath(
      Path()
        ..moveTo(at.dx, at.dy - r * 1.35)
        ..lineTo(at.dx + r, at.dy)
        ..lineTo(at.dx, at.dy + r * 1.35)
        ..lineTo(at.dx - r, at.dy)
        ..close(),
      gold,
    );
    if (w < 24) return;
    final room = h * .49;
    TextPainter lettering(double height) => TextPainter(
      text: TextSpan(
        text: title,
        style: TextStyle(
          fontFamily: family,
          fontSize: height,
          height: 1,
          letterSpacing: .4,
          fontWeight: FontWeight.w700,
          foreground: gold,
          shadows: [
            if (color.computeLuminance() <= .3)
              const Shadow(color: Color(0x80000000), offset: Offset(0, 1)),
          ],
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
      ellipsis: '…',
    )..layout(maxWidth: room);

    // A long name gets smaller letters before it is cut.
    var letters = min(22.0, w * .46);
    var painter = lettering(letters);
    while (painter.didExceedMaxLines && letters > 9) {
      painter.dispose();
      painter = lettering(letters -= 1.5);
    }
    canvas
      ..save()
      ..translate(w * .52, h * .495)
      ..rotate(-pi / 2);
    painter.paint(canvas, Offset(-painter.width / 2, -painter.height / 2));
    canvas.restore();
    painter.dispose();
  }

  @override
  bool shouldRepaint(SpinePainter old) =>
      old.title != title || old.color != color || old.family != family;
}

/// The top of a book: its pages between the two covers.
class _PagesPainter extends CustomPainter {
  final Color color;
  const _PagesPainter(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    // Above is the back cover, below the front one, on the left the spine.
    final board = min(3.2, size.height * .2);
    final block = Rect.fromLTRB(
      board * 1.6,
      board,
      size.width - 5,
      size.height - board,
    );
    canvas
      ..drawRect(
        Offset.zero & size,
        Paint()..color = Color.lerp(color, Colors.black, .35)!,
      )
      ..drawRect(
        Rect.fromLTWH(0, size.height - board, size.width, board),
        Paint()..color = Color.lerp(color, Colors.white, .25)!,
      )
      ..drawRect(block, Paint()..color = const Color(0xFFEFE8D6));
    final sheets = <Offset>[];
    for (var y = block.top + 1; y < block.bottom; y += 1.7) {
      sheets
        ..add(Offset(block.left, y))
        ..add(Offset(block.right, y));
    }
    canvas
      ..drawPoints(
        ui.PointMode.lines,
        sheets,
        Paint()
          ..strokeWidth = .6
          ..color = const Color(0x668A7B5C),
      )
      // It lies deeper than the covers.
      ..drawRect(
        block,
        Paint()
          ..shader = const LinearGradient(
            colors: [Color(0x80000000), Color(0x00000000), Color(0x33000000)],
            stops: [0, .22, 1],
          ).createShader(block),
      )
      // The headband.
      ..drawRect(
        Rect.fromLTWH(block.left, block.top, 3, block.height),
        Paint()..color = const Color(0xFFB7383F),
      );
  }

  @override
  bool shouldRepaint(_PagesPainter old) => old.color != color;
}

/// What makes a picture a binding: the groove of the hinge, worked edges and
/// a light that wanders over it when the book turns.
class _BindingPainter extends CustomPainter {
  final double light;
  const _BindingPainter(this.light);

  @override
  void paint(Canvas canvas, Size size) {
    final all = Offset.zero & size;
    final w = size.width, h = size.height;
    final hinge = Rect.fromLTWH(w * .045, 0, w * .045, h);
    canvas
      ..drawRect(
        Rect.fromLTWH(0, 0, w * .045, h),
        Paint()..color = const Color(0x1FFFFFFF),
      )
      ..drawRect(
        hinge,
        Paint()
          ..shader = const LinearGradient(
            colors: [Color(0x73000000), Color(0x26000000), Color(0x40FFFFFF)],
            stops: [0, .7, 1],
          ).createShader(hinge),
      )
      // Worked edges: lit from above, dark below.
      ..drawRect(
        Rect.fromLTWH(0, 0, w, 1.6),
        Paint()..color = const Color(0x66FFFFFF),
      )
      ..drawRect(
        Rect.fromLTWH(0, h - 2.2, w, 2.2),
        Paint()..color = const Color(0x66000000),
      )
      ..drawRect(
        Rect.fromLTWH(w - 1.4, 0, 1.4, h),
        Paint()..color = const Color(0x40FFFFFF),
      )
      ..drawRect(
        all,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment(-1.5 + light * 2.4, -1),
            end: Alignment(.7 + light * 2.4, 1),
            colors: const [
              Color(0x00FFFFFF),
              Color(0x0AFFFFFF),
              Color(0x2EFFFFFF),
              Color(0x0FFFFFFF),
              Color(0x00FFFFFF),
            ],
            stops: const [0, .3, .5, .58, 1],
          ).createShader(all),
      )
      // Less light arrives at the foot.
      ..drawRect(
        all,
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0x00000000), Color(0x00000000), Color(0x47000000)],
            stops: [0, .6, 1],
          ).createShader(all),
      );
  }

  @override
  bool shouldRepaint(_BindingPainter old) => old.light != light;
}

/// What the shelf is made of.
enum ShelfMaterial {
  slate('Schiefer'),
  walnut('Nussbaum'),
  oak('Eiche'),
  glass('Glas');

  final String label;
  const ShelfMaterial(this.label);

  static ShelfMaterial of(ButterflySettings settings) => values.firstWhere(
    (e) => e != slate && settings.hasFlag(e.flag),
    orElse: () => slate,
  );

  String get flag => 'regal_$name';

  bool get _wood => this == walnut || this == oak;

  /// The upper side, the front and the wall of the shelf.
  (Color, Color, Color) colorsIn(ColorScheme colors) {
    final dark = colors.brightness == Brightness.dark;
    return switch (this) {
      slate => (
        Color.lerp(
          colors.surfaceContainerHighest,
          dark ? Colors.white : Colors.black,
          dark ? .14 : .08,
        )!,
        Color.lerp(
          colors.surfaceContainerHighest,
          Colors.black,
          dark ? .22 : .2,
        )!,
        dark
            ? Color.lerp(colors.surface, colors.primary, .17)!
            : Color.lerp(colors.surface, Colors.black, .1)!,
      ),
      walnut => (
        const Color(0xFF8E6244),
        const Color(0xFF5C3A25),
        dark ? const Color(0xFF38241A) : const Color(0xFFB08A6C),
      ),
      oak => (
        const Color(0xFFE2C595),
        const Color(0xFFB98F5C),
        dark ? const Color(0xFF55432F) : const Color(0xFFEAD8B9),
      ),
      glass => (
        colors.primary.withValues(alpha: .3),
        colors.primary.withValues(alpha: .5),
        colors.primary.withValues(alpha: .13),
      ),
    };
  }

  Color get _lamp => _wood ? const Color(0xFFFFD79A) : const Color(0xFFCFE0FF);
}

/// One place in the shelf: wall, lamp and board. Neighbours touch and look
/// like a single piece of furniture.
class ShelfPlace extends StatelessWidget {
  /// How much of the board can be seen from above, and how thick it is.
  static const deep = 22.0, thick = 12.0;

  final Widget? child;
  final ShelfMaterial material;
  const ShelfPlace({super.key, this.child, required this.material});

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    clipBehavior: Clip.none,
    children: [
      RepaintBoundary(
        child: CustomPaint(
          painter: ShelfPainter(material, ColorScheme.of(context)),
        ),
      ),
      if (child != null)
        Padding(
          padding: const EdgeInsets.only(bottom: thick + deep * .3),
          child: child,
        ),
    ],
  );
}

class ShelfPainter extends CustomPainter {
  final ShelfMaterial material;
  final ColorScheme colors;
  const ShelfPainter(this.material, this.colors);

  @override
  void paint(Canvas canvas, Size size) {
    final (top, front, back) = material.colorsIn(colors);
    final dark = colors.brightness == Brightness.dark;
    const deep = ShelfPlace.deep, thick = ShelfPlace.thick;
    // Without smoothed sides no seam can be seen between neighbours.
    final wide = size.width;
    final board = size.height - deep - thick;
    final wall = Rect.fromLTWH(0, 0, wide, board + 1);
    canvas.drawRect(
      wall,
      Paint()
        ..isAntiAlias = false
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [back.withValues(alpha: 0), back, back],
          stops: const [0, .16, 1],
        ).createShader(wall),
    );
    if (material._wood) {
      // Boards at the back, with their grain.
      final random = Random(4);
      final grain = Paint()
        ..isAntiAlias = false
        ..style = PaintingStyle.stroke
        ..strokeWidth = .8
        ..color = Colors.black.withValues(alpha: dark ? .16 : .08);
      for (var i = 0; i < 26; i++) {
        final x = (i + random.nextDouble()) / 26 * size.width;
        final way = (random.nextDouble() - .5) * 10;
        canvas.drawPath(
          Path()
            ..moveTo(x, board * .14)
            ..cubicTo(x + way, board * .4, x - way, board * .7, x, board),
          grain,
        );
      }
      for (var i = 0; i < 3; i++) {
        final x = i * size.width / 3;
        canvas
          ..drawRect(
            Rect.fromLTWH(x, board * .12, 1.6, board * .88),
            Paint()
              ..isAntiAlias = false
              ..color = Colors.black.withValues(alpha: dark ? .34 : .16),
          )
          ..drawRect(
            Rect.fromLTWH(x + 1.6, board * .12, .8, board * .88),
            Paint()
              ..isAntiAlias = false
              ..color = Colors.white.withValues(alpha: .07),
          );
      }
    }
    // The lamp below the board above, and the dark at the foot of the wall.
    canvas
      ..drawRect(
        wall,
        Paint()
          ..isAntiAlias = false
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              material._lamp.withValues(alpha: 0),
              material._lamp.withValues(alpha: dark ? .2 : .3),
              material._lamp.withValues(alpha: 0),
            ],
            stops: const [0, .17, .72],
          ).createShader(wall),
      )
      ..drawRect(
        Rect.fromLTWH(0, board - 34, wide, 35),
        Paint()
          ..isAntiAlias = false
          ..shader = ui.Gradient.linear(
            Offset(0, board - 34),
            Offset(0, board),
            [Colors.transparent, Colors.black.withValues(alpha: .3)],
          ),
      );

    final above = Rect.fromLTWH(0, board, wide, deep);
    final edge = Rect.fromLTWH(0, board + deep, wide, thick);
    canvas
      ..drawRect(
        above,
        Paint()
          ..isAntiAlias = false
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color.lerp(top, Colors.black, .45)!, top],
          ).createShader(above),
      )
      ..drawRect(
        edge,
        Paint()
          ..isAntiAlias = false
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [front, Color.lerp(front, Colors.black, .35)!],
          ).createShader(edge),
      )
      ..drawRect(
        Rect.fromLTWH(0, board + deep, wide, 1.2),
        Paint()
          ..isAntiAlias = false
          ..color = Colors.white.withValues(
            alpha: material == ShelfMaterial.glass ? .7 : .28,
          ),
      )
      ..drawRect(
        Rect.fromLTWH(0, size.height, wide, 14),
        Paint()
          ..isAntiAlias = false
          ..shader = ui.Gradient.linear(
            Offset(0, size.height),
            Offset(0, size.height + 14),
            [
              Colors.black.withValues(alpha: dark ? .42 : .16),
              Colors.transparent,
            ],
          ),
      );
    if (material._wood) {
      // The grain runs along, so it goes on in the next place.
      final random = Random(9);
      for (var i = 0; i < 7; i++) {
        final y = board + 2 + random.nextDouble() * (deep + thick - 4);
        canvas.drawRect(
          Rect.fromLTWH(0, y, wide, .5 + random.nextDouble() * .7),
          Paint()
            ..isAntiAlias = false
            ..color = Colors.black.withValues(alpha: .15),
        );
      }
    }
  }

  @override
  bool shouldRepaint(ShelfPainter old) =>
      old.material != material || old.colors != colors;
}

/// Folds, rubbed edges and a ribbon on a cover that was used for a while.
class WearMarks extends StatelessWidget {
  final double wear;
  final String name;
  const WearMarks({super.key, required this.wear, required this.name});

  @override
  Widget build(BuildContext context) => wear < .06
      ? const SizedBox.shrink()
      : IgnorePointer(
          child: CustomPaint(
            size: Size.infinite,
            painter: _WearPainter(wear, _seed(name), ColorScheme.of(context)),
          ),
        );
}

class _WearPainter extends CustomPainter {
  final double wear;
  final int seed;
  final ColorScheme colors;
  const _WearPainter(this.wear, this.seed, this.colors);

  @override
  void paint(Canvas canvas, Size size) {
    final random = Random(seed);
    final w = size.width, h = size.height;
    double some(double from, double to) =>
        from + (to - from) * random.nextDouble();

    // Rubbed edges: short light scratches where hands hold it.
    final rubbed = Paint()
      ..strokeCap = StrokeCap.round
      ..color = Colors.white.withValues(alpha: .1 + .22 * wear);
    for (var i = 0; i < 6 + 34 * wear; i++) {
      final along = random.nextDouble(), length = some(3, 14);
      final inset = some(0, 3.5);
      rubbed.strokeWidth = some(.6, 2);
      switch (random.nextInt(3)) {
        case 0:
          canvas.drawLine(
            Offset(w - inset, along * h),
            Offset(w - inset, min(h, along * h + length)),
            rubbed,
          );
        case 1:
          canvas.drawLine(
            Offset(along * w, h - inset),
            Offset(min(w, along * w + length), h - inset),
            rubbed,
          );
        default:
          canvas.drawLine(
            Offset(along * w, inset),
            Offset(min(w, along * w + length), inset),
            rubbed,
          );
      }
    }

    // Folds across the corners: a dark line with a light one beside it.
    void fold(Offset a, Offset b, double strength) {
      final way = b - a;
      final side = Offset(-way.dy, way.dx) / way.distance;
      final path = Path()
        ..moveTo(a.dx, a.dy)
        ..quadraticBezierTo(
          a.dx + way.dx / 2 + side.dx * 5,
          a.dy + way.dy / 2 + side.dy * 5,
          b.dx,
          b.dy,
        );
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1
        ..color = Colors.black.withValues(alpha: .34 * strength);
      canvas
        ..drawPath(path, paint)
        ..drawPath(
          path.shift(side * 1.2),
          paint..color = Colors.white.withValues(alpha: .3 * strength),
        );
    }

    fold(
      Offset(0, some(.16, .26) * h),
      Offset(some(.2, .34) * w, 0),
      .5 + wear / 2,
    );
    if (wear > .35) {
      fold(
        Offset(some(.04, .12) * w, some(.5, .7) * h),
        Offset(some(.4, .6) * w, some(.72, .9) * h),
        wear * .7,
      );
    }
    if (wear > .6) {
      // A cup stood here once.
      final at = Offset(some(.3, .7) * w, some(.3, .6) * h);
      final radius = w * .19;
      const coffee = Color(0xFF7A4A22);
      final ring = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.4
        ..color = coffee.withValues(alpha: .3)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, .8);
      canvas
        ..drawArc(
          Rect.fromCircle(center: at, radius: radius),
          some(0, 6),
          5.2,
          false,
          ring,
        )
        ..drawCircle(
          at,
          radius * .97,
          ring
            ..strokeWidth = 1
            ..color = coffee.withValues(alpha: .25),
        );
    }

    // A turned over corner.
    final ear = w * (.07 + .08 * wear);
    canvas
      ..drawPath(
        Path()
          ..moveTo(w, h - ear)
          ..lineTo(w - ear, h)
          ..lineTo(w - ear * .96, h - ear * .96)
          ..close(),
        Paint()..color = const Color(0xFFD9D4C8),
      )
      ..drawPath(
        Path()
          ..moveTo(w + 1, h - ear)
          ..lineTo(w - ear, h + 1)
          ..lineTo(w + 1, h + 1)
          ..close(),
        Paint()..color = Color.lerp(colors.surface, colors.primary, .14)!,
      );

    if (wear > .25) {
      // The ribbon hangs out at the bottom.
      final x = w * .16, long = h * .1;
      final ribbon = Path()
        ..moveTo(x, h - long)
        ..lineTo(x + 9, h - long)
        ..lineTo(x + 9, h + 9)
        ..lineTo(x + 4.5, h + 4)
        ..lineTo(x, h + 9)
        ..close();
      canvas.drawPath(
        ribbon,
        Paint()
          ..shader = ui.Gradient.linear(Offset(x, h - long), Offset(x, h), [
            const Color(0xFF8E2331),
            const Color(0xFFC93A4B),
          ]),
      );
    }
  }

  @override
  bool shouldRepaint(_WearPainter old) =>
      old.wear != wear || old.seed != seed || old.colors != colors;
}

/// Calls [onSpread] when two fingers move apart, the first one on [child].
class SpreadDetector extends StatefulWidget {
  final Widget child;
  final VoidCallback onSpread;
  const SpreadDetector({
    super.key,
    required this.child,
    required this.onSpread,
  });

  @override
  State<SpreadDetector> createState() => _SpreadDetectorState();
}

class _SpreadDetectorState extends State<SpreadDetector> {
  static const _far = 46.0;
  final _fingers = <int, Offset>{};
  double? _start;

  void _down(PointerDownEvent event) {
    if (event.kind != PointerDeviceKind.touch || _fingers.isNotEmpty) return;
    _fingers[event.pointer] = event.position;
    GestureBinding.instance.pointerRouter.addGlobalRoute(_follow);
  }

  void _follow(PointerEvent event) {
    if (event is PointerDownEvent && event.kind == PointerDeviceKind.touch) {
      if (_fingers.length < 2) _fingers[event.pointer] = event.position;
      _start = _distance;
    } else if (event is PointerMoveEvent &&
        _fingers.containsKey(event.pointer)) {
      _fingers[event.pointer] = event.position;
      final start = _start, now = _distance;
      if (start != null && now != null && now - start > _far) {
        _end();
        widget.onSpread();
      }
    } else if (event is PointerUpEvent || event is PointerCancelEvent) {
      if (_fingers.containsKey(event.pointer)) _end();
    }
  }

  double? get _distance {
    if (_fingers.length < 2) return null;
    final [a, b] = _fingers.values.toList();
    return (a - b).distance;
  }

  void _end() {
    if (_fingers.isEmpty) return;
    _fingers.clear();
    _start = null;
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_follow);
  }

  @override
  void dispose() {
    _end();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      Listener(onPointerDown: _down, child: widget.child);
}

/// The cover swings open and the page comes closer, while the notebook is
/// loading behind it. Nothing waits for it and touches go through.
void openBook(
  BuildContext context, {
  required Rect from,
  required Uint8List? cover,
  required Color color,
  double turned = 0,
}) {
  final time = motion(context, 620);
  final overlay = Navigator.of(context, rootNavigator: true).overlay;
  if (time == Duration.zero || overlay == null || from.isEmpty) return;
  late final OverlayEntry entry;
  entry = OverlayEntry(
    builder: (context) => _OpeningBook(
      from: from,
      cover: cover,
      color: color,
      turned: turned,
      time: time,
      onDone: entry.remove,
    ),
  );
  overlay.insert(entry);
}

class _OpeningBook extends StatefulWidget {
  final Rect from;
  final Uint8List? cover;
  final Color color;

  /// How the book stood in the shelf.
  final double turned;
  final Duration time;
  final VoidCallback onDone;
  const _OpeningBook({
    required this.from,
    required this.cover,
    required this.color,
    required this.turned,
    required this.time,
    required this.onDone,
  });

  @override
  State<_OpeningBook> createState() => _OpeningBookState();
}

class _OpeningBookState extends State<_OpeningBook>
    with SingleTickerProviderStateMixin {
  late final _controller =
      AnimationController(vsync: this, duration: widget.time)
        ..addStatusListener((status) {
          if (status == AnimationStatus.completed) widget.onDone();
        })
        ..forward();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.sizeOf(context);
    final from = widget.from;
    final ratio = from.width / from.height;
    // Large enough that the page fills the window at the end.
    final height = screen.height * 1.06;
    final to = Rect.fromCenter(
      center: screen.center(Offset.zero),
      width: height * ratio,
      height: height,
    );
    final colors = ColorScheme.of(context);
    final paper = colors.brightness == Brightness.dark
        ? const Color(0xFF20242C)
        : const Color(0xFFFBFAF6);
    final picture = widget.cover;
    final cover = picture == null || picture.isEmpty
        ? ColoredBox(color: widget.color)
        : Image.memory(picture, fit: BoxFit.cover, gaplessPlayback: true);
    return IgnorePointer(
      child: ExcludeSemantics(
        child: AnimatedBuilder(
          animation: _controller,
          child: cover,
          builder: (context, cover) {
            final t = _controller.value;
            final grow = Curves.easeInOutCubic.transform((t / .85).clamp(0, 1));
            final swing = Curves.easeInOutSine.transform(
              ((t - .12) / .68).clamp(0, 1),
            );
            final gone = Curves.easeIn.transform(((t - .72) / .28).clamp(0, 1));
            final place = Rect.lerp(from, to, grow)!;
            final angle = swing * pi * .93 + widget.turned.abs() * (1 - swing);
            return Opacity(
              opacity: 1 - gone,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned.fromRect(
                    rect: place,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: paper,
                        borderRadius: BorderRadius.circular(4),
                        boxShadow: const [
                          BoxShadow(
                            color: Color(0x66000000),
                            blurRadius: 24,
                            offset: Offset(0, 10),
                          ),
                        ],
                      ),
                      child: CustomPaint(painter: _LinesPainter(colors)),
                    ),
                  ),
                  Positioned.fromRect(
                    rect: place,
                    child: Transform(
                      alignment: Alignment.centerLeft,
                      transform: Matrix4.identity()
                        ..setEntry(3, 2, .0007)
                        ..rotateY(angle),
                      child: angle < pi / 2
                          ? cover
                          // The inside of the cover.
                          : ColoredBox(
                              color: Color.lerp(widget.color, paper, .55)!,
                            ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Boxes like those of the paper the page will have.
class _LinesPainter extends CustomPainter {
  final ColorScheme colors;
  const _LinesPainter(this.colors);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = colors.primary.withValues(alpha: .13);
    final step = size.width / 24;
    for (var i = 1; i < 24; i++) {
      canvas.drawLine(
        Offset(i * step, 0),
        Offset(i * step, size.height),
        paint,
      );
    }
    for (var y = step; y < size.height; y += step) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }
  }

  @override
  bool shouldRepaint(_LinesPainter old) => old.colors != colors;
}
