import 'package:butterfly/cubits/settings.dart';
import 'package:butterfly/services/page_effects.dart';
import 'package:butterfly/views/home/shelf.dart';
import 'package:butterfly/widgets/look.dart';
import 'package:butterfly/widgets/motion.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

/// How the notebooks are shown on the start page.
enum BookView {
  shelf('Regal', PhosphorIconsLight.books),
  covers('Titelblätter', PhosphorIconsLight.squaresFour),
  list('Liste', PhosphorIconsLight.listBullets);

  final String label;
  final IconData icon;
  const BookView(this.label, this.icon);

  static const _list = 'buecher_liste';

  static BookView of(ButterflySettings settings) => settings.hasFlag(_list)
      ? list
      : PageEffect.shelf.isOn(settings)
      ? shelf
      : covers;

  /// Whoever asks for the shelf gets it, also when all effects were off. The
  /// other ones are not touched by that and stay off.
  Map<String, bool> flagsFor(ButterflySettings settings) => {
    _list: this == list,
    if (this != list) ...PageEffect.shelf.choose(this == shelf),
    if (this == shelf && !PageEffect.areOn(settings)) ...{
      PageEffect.allOff: false,
      for (final effect in PageEffect.values)
        if (effect != PageEffect.shelf) ...effect.choose(false),
    },
  };

  void choose(SettingsCubit cubit) => cubit.setFlags(flagsFor(cubit.state));
}

/// The look of the whole app in one tap. Colour and brightness stay as they
/// are, and every part of it can still be changed on its own.
enum AppStyle {
  covers('Flach', 'Schlichte Titelblätter', BookView.covers),
  night('Nachtregal', 'Bücher auf Schiefer', BookView.shelf),
  library(
    'Bibliothek',
    'Bücher auf Nussbaum',
    BookView.shelf,
    material: ShelfMaterial.walnut,
  ),
  bright(
    'Studio',
    'Bücher auf Eiche',
    BookView.shelf,
    material: ShelfMaterial.oak,
  ),
  glass(
    'Glas',
    'Bücher und Leisten aus Glas',
    BookView.shelf,
    material: ShelfMaterial.glass,
    glassy: true,
  ),
  plain('Schlicht', 'Liste, ohne Effekte', BookView.list, effects: false);

  final String label, hint;
  final BookView view;
  final ShelfMaterial material;
  final bool glassy, effects;
  const AppStyle(
    this.label,
    this.hint,
    this.view, {
    this.material = ShelfMaterial.slate,
    this.glassy = false,
    this.effects = true,
  });

  /// Null if somebody mixed their own.
  static AppStyle? of(ButterflySettings settings) => values
      .where(
        (e) =>
            e.view == BookView.of(settings) &&
            (e.view != BookView.shelf ||
                e.material == ShelfMaterial.of(settings)) &&
            e.glassy == settings.hasFlag(glassFlag) &&
            e.effects == PageEffect.areOn(settings),
      )
      .firstOrNull;

  void choose(SettingsCubit cubit) => cubit.setFlags({
    PageEffect.allOff: !effects,
    BookView._list: view == BookView.list,
    if (view != BookView.list)
      ...PageEffect.shelf.choose(view == BookView.shelf),
    for (final e in ShelfMaterial.values)
      if (e != ShelfMaterial.slate) e.flag: e == material,
    glassFlag: glassy,
  });
}

/// All styles as small pictures.
class AppStylePicker extends StatelessWidget {
  final ButterflySettings state;
  const AppStylePicker({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    final colors = ColorScheme.of(context);
    final texts = TextTheme.of(context);
    final selected = AppStyle.of(state);
    return Wrap(
      spacing: 12,
      runSpacing: 12,
      children: [
        for (final style in AppStyle.values)
          Semantics(
            button: true,
            selected: style == selected,
            label: '${style.label}: ${style.hint}',
            excludeSemantics: true,
            onTap: () => style.choose(context.read<SettingsCubit>()),
            child: Press(
              child: SizedBox(
                width: 168,
                child: Material(
                  color: style == selected
                      ? colors.primaryContainer
                      : colors.surfaceContainer,
                  clipBehavior: Clip.antiAlias,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                    side: BorderSide(
                      color: style == selected
                          ? colors.primary
                          : colors.outlineVariant,
                      width: style == selected ? 2.5 : 1,
                    ),
                  ),
                  child: InkWell(
                    onTap: () => style.choose(context.read<SettingsCubit>()),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        RepaintBoundary(
                          child: CustomPaint(
                            size: const Size(168, 104),
                            painter: _StylePainter(style, colors),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(style.label, style: texts.titleSmall),
                              Text(
                                style.hint,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: texts.bodySmall?.copyWith(height: 1.25),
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
      ],
    );
  }
}

class _StylePainter extends CustomPainter {
  final AppStyle style;
  final ColorScheme colors;
  const _StylePainter(this.style, this.colors);

  static const _books = [
    Color(0xFF2F5FD0),
    Color(0xFF1E7F6B),
    Color(0xFFB4553D),
    Color(0xFF6A4FB5),
    Color(0xFFC08A2E),
    Color(0xFF2B3A67),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..save()
      ..clipRect(Offset.zero & size)
      ..drawRect(Offset.zero & size, Paint()..color = colors.surface);
    final line = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 4
      ..color = colors.onSurface.withValues(alpha: .7);
    switch (style.view) {
      case BookView.shelf:
        // The real shelf, only smaller.
        canvas
          ..save()
          ..scale(.8);
        ShelfPainter(
          style.material,
          colors,
        ).paint(canvas, Size(size.width / .8, 116));
        canvas.restore();
        const foot = 80.0;
        var x = 16.0;
        for (final (i, width) in const [15.0, 11.0, 19.0, 13.0].indexed) {
          final height = const [58.0, 50.0, 62.0, 54.0][i];
          canvas
            ..save()
            ..translate(x, foot - height);
          SpinePainter(
            title: '',
            color: _books[i],
            family: null,
          ).paint(canvas, Size(width, height));
          canvas.restore();
          x += width + 2;
        }
        // One of them is turned to the front.
        final cover = Path()
          ..moveTo(x + 14, foot - 62)
          ..lineTo(x + 56, foot - 57)
          ..lineTo(x + 56, foot + 1)
          ..lineTo(x + 14, foot + 3)
          ..close();
        canvas
          ..drawPath(
            Path()
              ..moveTo(x + 6, foot - 59)
              ..lineTo(x + 14, foot - 62)
              ..lineTo(x + 14, foot + 3)
              ..lineTo(x + 6, foot)
              ..close(),
            Paint()..color = const Color(0xFF1A2F6B),
          )
          ..drawPath(cover, Paint()..color = _books[0])
          ..drawCircle(
            Offset(x + 36, foot - 36),
            10,
            Paint()..color = const Color(0xFFF3D58C),
          );
      case BookView.covers:
        for (var i = 0; i < 6; i++) {
          final box = RRect.fromRectAndRadius(
            Rect.fromLTWH(16.0 + i % 3 * 47, 10.0 + i ~/ 3 * 52, 40, 46),
            const Radius.circular(5),
          );
          canvas
            ..drawShadow(Path()..addRRect(box), Colors.black, 3, false)
            ..drawRRect(box, Paint()..color = _books[i])
            ..drawCircle(
              box.center - const Offset(0, 6),
              8,
              Paint()..color = Colors.white.withValues(alpha: .8),
            );
        }
      case BookView.list:
        for (var i = 0; i < 4; i++) {
          final y = 12.0 + i * 23;
          canvas
            ..drawRRect(
              RRect.fromLTRBR(16, y, 28, y + 16, const Radius.circular(2)),
              Paint()..color = _books[i],
            )
            ..drawLine(
              Offset(40, y + 8),
              Offset(40 + const [70.0, 48.0, 84.0, 60.0][i], y + 8),
              line,
            );
        }
    }
    if (style.glassy) {
      final bar = RRect.fromLTRBR(100, 10, 158, 28, const Radius.circular(9));
      canvas
        ..drawRRect(bar, Paint()..color = Colors.white.withValues(alpha: .22))
        ..drawRRect(
          bar,
          Paint()
            ..style = PaintingStyle.stroke
            ..color = Colors.white.withValues(alpha: .5),
        );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_StylePainter old) =>
      old.style != style || old.colors != colors;
}
