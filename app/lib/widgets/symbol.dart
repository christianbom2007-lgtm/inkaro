import 'package:butterfly/models/kit.dart';
import 'package:butterfly/widgets/look.dart';
import 'package:flutter/widgets.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart' as phosphor;

export 'package:phosphor_flutter/phosphor_flutter.dart' hide PhosphorIcon;

/// Symbols made of lines only. Their filled form is a box around them, which
/// nobody would recognise, so they become bold instead.
const _lines = {
  0xedc6,
  0xeb0c,
  0xe50a,
  0xeb0e,
  0xe50c,
  0xeb10,
  0xe50e,
  0xeaee,
  0xe510,
  0xeb12,
  0xeb14,
  0xe7bc,
  0xe014,
  0xe016,
  0xe03a,
  0xe03c,
  0xe018,
  0xe01a,
  0xe01c,
  0xe01e,
  0xe020,
  0xe022,
  0xe024,
  0xe026,
  0xe036,
  0xe038,
  0xe03e,
  0xe040,
  0xe042,
  0xe044,
  0xe046,
  0xe048,
  0xe04a,
  0xe04c,
  0xe04e,
  0xe050,
  0xe052,
  0xe054,
  0xe056,
  0xe058,
  0xe05e,
  0xe060,
  0xe062,
  0xe064,
  0xe068,
  0xe06a,
  0xe06c,
  0xe07e,
  0xe080,
  0xe082,
  0xe084,
  0xe086,
  0xe088,
  0xe08a,
  0xe08c,
  0xe08e,
  0xe090,
  0xe092,
  0xe094,
  0xe096,
  0xe098,
  0xeb06,
  0xe09a,
  0xe09c,
  0xe530,
  0xe532,
  0xe09e,
  0xe0a0,
  0xed3e,
  0xe0a2,
  0xe0a4,
  0xe534,
  0xe536,
  0xe0a6,
  0xed3c,
  0xeb04,
  0xe0aa,
  0xe126,
  0xe128,
  0xe12a,
  0xe12c,
  0xe136,
  0xe138,
  0xe132,
  0xe130,
  0xe13a,
  0xe13c,
  0xe140,
  0xe182,
  0xe1bc,
  0xe546,
  0xe1d0,
  0xe1d4,
  0xe1d6,
  0xe7d8,
  0xe1fa,
  0xe1fc,
  0xe794,
  0xeae2,
  0xe1fe,
  0xe204,
  0xe206,
  0xe208,
  0xe20a,
  0xe20c,
  0xe21c,
  0xeaf0,
  0xe626,
  0xebe4,
  0xe27e,
  0xeb58,
  0xe2a2,
  0xe634,
  0xe6d2,
  0xe6d4,
  0xe2e2,
  0xe2f0,
  0xe2f2,
  0xeadc,
  0xe2f4,
  0xebde,
  0xebe0,
  0xe2f6,
  0xe2f8,
  0xebdc,
  0xe30c,
  0xe31e,
  0xe32a,
  0xe960,
  0xe39c,
  0xe3b6,
  0xe3d4,
  0xe3da,
  0xed6e,
  0xe5a2,
  0xeae0,
  0xe69a,
  0xe746,
  0xe744,
  0xe428,
  0xe42a,
  0xe432,
  0xe434,
  0xe444,
  0xe446,
  0xe83c,
  0xed34,
  0xe6ee,
  0xe480,
  0xe482,
  0xe484,
  0xe486,
  0xe5be,
  0xec96,
  0xe6ba,
  0xe6c4,
  0xe6c2,
  0xe6bc,
  0xe6c6,
  0xe6c0,
  0xe6be,
  0xea1e,
  0xe5c0,
  0xea1c,
  0xe5c2,
  0xec98,
  0xec9a,
  0xe48a,
  0xe488,
  0xe5c4,
  0xe67c,
  0xe4be,
  0xe4c0,
  0xea9a,
  0xe4ea,
  0xe5d2,
  0xe4f6,
};

/// A symbol in the style that was chosen for the whole app. All styles have
/// the same symbols at the same places of their fonts.
class PhosphorIcon extends phosphor.PhosphorIcon {
  /// Overrides the style of the app, for examples.
  final SymbolStyle? style;
  const PhosphorIcon(
    super.icon, {
    super.key,
    super.size,
    super.color,
    super.shadows,
    super.semanticLabel,
    super.textDirection,
    this.style,
  });

  @override
  Widget build(BuildContext context) {
    final style =
        this.style ?? Look.of(context)?.kit.symbols ?? SymbolStyle.fine;
    if (style == SymbolStyle.fine || icon.fontFamily != 'PhosphorLight') {
      return super.build(context);
    }
    final onlyLines = _lines.contains(icon.codePoint);
    if (style == SymbolStyle.duo && onlyLines) return super.build(context);
    if (style != SymbolStyle.duo) {
      return _Glyph(
        this,
        style == SymbolStyle.bold || onlyLines
            ? 'InkaroSymbolsBold'
            : 'InkaroSymbolsFill',
      );
    }
    return Stack(
      alignment: Alignment.center,
      children: [
        ExcludeSemantics(child: _Glyph(this, 'InkaroSymbolsFill', .28)),
        super.build(context),
      ],
    );
  }
}

/// Does what [Icon] does, with a font that is chosen while the app runs.
class _Glyph extends StatelessWidget {
  final PhosphorIcon symbol;
  final String family;
  final double strength;
  const _Glyph(this.symbol, this.family, [this.strength = 1]);

  @override
  Widget build(BuildContext context) {
    final theme = IconTheme.of(context);
    final size = symbol.size ?? theme.size ?? 24;
    final color = symbol.color ?? theme.color ?? const Color(0xFF000000);
    final direction = symbol.textDirection ?? Directionality.of(context);
    Widget glyph = RichText(
      overflow: TextOverflow.visible,
      textDirection: direction,
      text: TextSpan(
        text: String.fromCharCode(symbol.icon.codePoint),
        style: TextStyle(
          inherit: false,
          color: color.withValues(
            alpha: color.a * (theme.opacity ?? 1) * strength,
          ),
          fontSize: size,
          fontFamily: family,
          shadows: symbol.shadows ?? theme.shadows,
          height: 1,
          leadingDistribution: TextLeadingDistribution.even,
        ),
      ),
    );
    if (symbol.icon.matchTextDirection && direction == TextDirection.rtl) {
      glyph = Transform.flip(flipX: true, child: glyph);
    }
    return Semantics(
      label: symbol.semanticLabel,
      child: ExcludeSemantics(
        child: SizedBox.square(
          dimension: size,
          child: Center(child: glyph),
        ),
      ),
    );
  }
}
