import 'package:butterfly/cubits/settings.dart';
import 'package:butterfly/models/kit.dart';
import 'package:butterfly/widgets/look.dart' show barScheme;
import 'package:material_ui/material_ui.dart';

/// A whole arrangement in one tap. Everything in it can be changed afterwards.
enum KitPreset {
  usual('Inkaro', 'Werkzeuge rechts, Titel oben', Kit()),
  one(
    'Eine Leiste',
    'Alles oben am Rand',
    Kit(merged: true, radius: 0, inset: 0),
    position: .inline,
  ),
  thumb(
    'Daumen unten',
    'Farben und Werkzeuge unten in der Mitte',
    Kit(merged: true, radius: 24, inset: 10, options: .sheet),
    position: .bottom,
    panel: .bottom,
  ),
  left(
    'Linke Hand',
    'Werkzeuge links, Fenster daneben',
    Kit(options: .beside),
    position: .left,
  ),
  quiet(
    'Vorlesung',
    'Die Leisten weichen dem Stift aus',
    Kit(writing: .dodge, shadow: 2),
  ),
  paper(
    'Nur Papier',
    'Symbole auf dem Blatt, beim Schreiben weg',
    Kit(look: .bare, writing: .hide, shadow: 0, handle: false),
    position: .bottom,
    panel: .bottom,
  ),
  frame(
    'Zeichenbrett',
    'Feine Rahmen und blasse Leisten',
    Kit(look: .line, writing: .pale, radius: 6, inset: 12, shadow: 0),
    position: .left,
    glass: false,
  ),
  clear('Rund', 'Große Ecken und Abstand zum Rand', Kit(radius: 24, inset: 10));

  final String label, hint;
  final Kit kit;
  final ToolbarPosition position;
  final OptionsPanelPosition panel;
  final bool glass;

  const KitPreset(
    this.label,
    this.hint,
    this.kit, {
    this.position = .right,
    this.panel = .top,
    this.glass = true,
  });

  /// Null if somebody made their own.
  static KitPreset? of(ButterflySettings settings) => values
      .where(
        (e) =>
            e._with(settings.kit) == settings.kit.copyWith(folded: false) &&
            e.position == settings.toolbarPosition &&
            e.panel == settings.optionsPanelPosition &&
            e.glass == settings.hasFlag('glas'),
      )
      .firstOrNull;

  /// An arrangement keeps the colours and symbols somebody chose.
  Kit _with(Kit own) => kit.copyWith(
    bars: own.bars,
    light: own.light,
    dark: own.dark,
    symbols: own.symbols,
    tempo: own.tempo,
    otherHeadings: own.otherHeadings,
    locked: own.locked,
    quick: own.quick,
    quickPlace: () => own.quickPlace,
    backdrop: own.backdrop,
    backdropStrength: own.backdropStrength,
  );

  Future<void> choose(SettingsCubit cubit) =>
      cubit.changeKit(_with, position: position, panel: panel, glass: glass);
}

/// Draws an arrangement as a small picture of the page with its bars.
class KitPainter extends CustomPainter {
  final Kit kit;
  final ToolbarPosition position;
  final OptionsPanelPosition panel;
  final bool glass;
  final ColorScheme colors;

  /// One pixel of the picture stands for this many on the screen.
  final double shrink;

  const KitPainter({
    required this.kit,
    required this.position,
    required this.panel,
    required this.glass,
    required this.colors,
    this.shrink = 5,
  });

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..save()
      ..clipRect(Offset.zero & size)
      ..drawRect(Offset.zero & size, Paint()..color = colors.surfaceDim);
    final sheet = Rect.fromLTRB(
      size.width * .16,
      size.height * .1,
      size.width * .84,
      size.height * 1.1,
    );
    canvas.drawRect(
      sheet,
      Paint()..color = Color.lerp(colors.surface, colors.onSurface, .13)!,
    );
    final grid = Paint()
      ..color = colors.onSurface.withValues(alpha: .1)
      ..strokeWidth = .5;
    final cell = 40 / shrink;
    for (var x = sheet.left + cell; x < sheet.right; x += cell) {
      canvas.drawLine(Offset(x, sheet.top), Offset(x, size.height), grid);
    }
    for (var y = sheet.top + cell; y < size.height; y += cell) {
      canvas.drawLine(Offset(sheet.left, y), Offset(sheet.right, y), grid);
    }
    final ink = Path()..moveTo(sheet.left + cell * 2, size.height * .5);
    for (var i = 0; i < 5; i++) {
      ink.relativeCubicTo(
        cell * .5,
        -cell * 1.6,
        cell * 1.1,
        cell * 1.4,
        cell * 1.6,
        -cell * .1,
      );
    }
    canvas.drawPath(
      ink,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 5 / shrink + .8
        ..color = colors.primary,
    );

    final inside = barScheme(colors, kit);
    final inset = kit.inset / shrink, thick = 60 / shrink;
    void bar(Rect rect, int dots, {bool name = false}) {
      final box = RRect.fromRectAndRadius(
        rect,
        Radius.circular(
          (kit.radius / shrink).clamp(0, rect.shortestSide / 2).toDouble(),
        ),
      );
      final ground = inside.surfaceContainerLow;
      if (kit.look == BarLook.filled && kit.shadow > 0 && !glass) {
        canvas.drawShadow(
          Path()..addRRect(box),
          Colors.black,
          kit.shadow / shrink * 1.5,
          false,
        );
      }
      canvas.drawRRect(
        box,
        Paint()
          ..color = ground.withValues(
            alpha: switch (kit.look) {
              BarLook.bare => .4,
              _ => glass ? .5 : 1,
            },
          ),
      );
      final symbol = inside.onSurface;
      if (kit.look == BarLook.line || glass) {
        canvas.drawRRect(
          box,
          Paint()
            ..style = PaintingStyle.stroke
            ..color = symbol.withValues(alpha: .5),
        );
      }
      final flat = rect.width >= rect.height;
      final length = flat ? rect.width : rect.height;
      var from = thick * .5;
      if (name) {
        final middle = rect.centerLeft + Offset(thick * .5, 0);
        canvas
          ..drawCircle(middle, thick * .24, Paint()..color = colors.primary)
          ..drawLine(
            middle + Offset(thick * .5, 0),
            middle + Offset(thick * 2, 0),
            Paint()
              ..strokeWidth = thick * .16
              ..strokeCap = StrokeCap.round
              ..color = symbol,
          );
        from += thick * 2.5;
      }
      for (var i = 0; i < dots && from + thick * .2 < length; i++) {
        final at = flat
            ? Offset(rect.left + from, rect.center.dy)
            : Offset(rect.center.dx, rect.top + from);
        if (i == 1) {
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromCenter(
                center: at,
                width: thick * .8,
                height: thick * .8,
              ),
              Radius.circular(thick * .2),
            ),
            Paint()..color = inside.primaryContainer,
          );
        }
        canvas.drawCircle(at, thick * .15, Paint()..color = symbol);
        from += thick * .82;
      }
    }

    Rect across(double y, double part) => Rect.fromCenter(
      center: Offset(size.width / 2, y),
      width: size.width * part,
      height: thick,
    );
    final top = inset + thick / 2, bottom = size.height - inset - thick / 2;
    final place = kit.place;
    final part = kit.align?.part, floating = kit.colorsPlace;
    final atTop = place == null && (position == .inline || position == .top);
    if (kit.merged) {
      bar(
        Rect.fromLTWH(inset, inset, size.width - 2 * inset, thick),
        atTop ? 20 : 4,
        name: true,
      );
    } else {
      bar(Rect.fromLTWH(inset, inset, thick * 5, thick), 3, name: true);
      if (atTop) {
        bar(
          Rect.fromLTRB(
            inset + thick * 5.4,
            inset,
            size.width - inset,
            inset + thick,
          ),
          20,
        );
      } else if (panel == .top && floating == null) {
        bar(across(top, .26).shift(Offset(thick, 0)), 6);
      }
    }
    if (place != null) {
      final long = Size(
        kit.upright ? thick : thick * 7,
        kit.upright ? thick * 7 : thick,
      );
      final center = Offset(
        (size.width * place.$1).clamp(
          long.width / 2,
          size.width - long.width / 2,
        ),
        (size.height * place.$2).clamp(
          long.height / 2,
          (size.height - long.height / 2).clamp(long.height / 2, size.height),
        ),
      );
      bar(
        Rect.fromCenter(center: center, width: long.width, height: long.height),
        8,
      );
      if (panel == .bottom && floating == null) bar(across(bottom, .3), 6);
    } else if (position == .bottom) {
      if (kit.merged && panel == .bottom && floating == null) {
        bar(
          Rect.fromCenter(
            center: Offset(size.width / 2, bottom - thick / 2),
            width: size.width * .5,
            height: thick * 2,
          ),
          9,
        );
      } else {
        bar(
          across(bottom, .5).shift(
            Offset(((part ?? .5) - .5) * (size.width * .5 - 2 * inset), 0),
          ),
          9,
        );
        if (panel == .bottom && floating == null) {
          bar(across(bottom - thick * 1.25, .3), 6);
        }
      }
    } else {
      if (panel == .bottom && floating == null) bar(across(bottom, .3), 6);
      if (position == .left || position == .right) {
        final height = size.height * .62;
        final least = inset + thick * 1.3;
        final most = size.height - height - inset;
        bar(
          Rect.fromLTWH(
            position == .left ? inset : size.width - inset - thick,
            part == null
                ? (size.height - height) / 2 + thick * .4
                : least + (most - least) * part,
            thick,
            height,
          ),
          20,
        );
      }
    }
    if (floating case (final x, final y)) {
      final width = size.width * .28;
      bar(
        Rect.fromCenter(
          center: Offset(
            (size.width * x).clamp(width / 2, size.width - width / 2),
            (size.height * y).clamp(thick / 2, size.height - thick / 2),
          ),
          width: width,
          height: thick,
        ),
        6,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(KitPainter old) =>
      old.kit != kit ||
      old.position != position ||
      old.panel != panel ||
      old.glass != glass ||
      old.colors != colors;
}
