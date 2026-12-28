import 'dart:math';

import 'package:butterfly/models/kit.dart';
import 'package:butterfly/widgets/feel.dart';
import 'package:butterfly/widgets/motion.dart';
import 'package:flex_color_scheme/flex_color_scheme.dart';
import 'package:material_ui/material_ui.dart';

import 'cubits/settings.dart';
import 'main.dart';

const kClassicFirstColor = Color(0xFFc4840d);
const kClassicSecondColor = Color(0xFF7b8f96);
const kClassicThemePrimary = isNightly
    ? kClassicSecondColor
    : kClassicFirstColor;
const kClassicThemeSecondary = isNightly
    ? kClassicFirstColor
    : kClassicSecondColor;
const kClassicTheme = FlexSchemeColor(
  primary: kClassicThemePrimary,
  secondary: kClassicThemeSecondary,
);
const kClassicThemeData = FlexSchemeData(
  name: '',
  description: '',
  light: kClassicTheme,
  dark: kClassicTheme,
);

const inkaroBlue = Color(0xFF2F5FD0);

/// An own main colour is kept in the setting of the design as "#rrggbb".
String designOfAccent(Color color) => color == inkaroBlue
    ? ''
    : '#${(color.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';

Color? _ownColor(String design) {
  final value = RegExp(r'^#([0-9a-fA-F]{6})$').firstMatch(design)?.group(1);
  return value == null ? null : Color(0xFF000000 | int.parse(value, radix: 16));
}

Color accentOfDesign(String design) => design.isEmpty
    ? inkaroBlue
    : Trio.of(design)?.main ??
          _ownColor(design) ??
          getFlexThemeColor(design, false).primary;

/// Three colours somebody put together, kept as "welt:#main#paper#accent".
class Trio {
  final Color main, paper, accent;
  const Trio(this.main, this.paper, this.accent);

  String get design =>
      'welt:${writeHex(main)}${writeHex(paper)}${writeHex(accent)}';

  /// Also knows the ones that come with the app.
  static Trio? of(String design) {
    if (ColorWorld.of(design) case final world?) return world.trio;
    final hex = RegExp(r'^welt:((?:#[0-9a-fA-F]{6}){3})$').firstMatch(design);
    if (hex == null || design.length != 26) return null;
    final [main, paper, accent] = [
      for (var i = 0; i < 3; i++)
        readHex(hex.group(1)!.substring(i * 7, i * 7 + 7))!,
    ];
    return Trio(main, paper, accent);
  }

  /// Whether everything that is written in these colours can be read, bright
  /// and dark.
  bool get isReadable => [true, false].every((dark) {
    Color mix(Color a, Color b, double amount) => Color.lerp(a, b, amount)!;
    final colors = scheme(dark);
    return [
      (colors.onSurface, colors.surface),
      (colors.onSurface, colors.surfaceContainerHigh),
      (colors.onSurfaceVariant, colors.surface),
      (colors.onSurfaceVariant, colors.surfaceContainerHigh),
      (colors.onPrimary, colors.primary),
      (colors.onPrimaryContainer, colors.primaryContainer),
      (colors.primary, colors.surface),
      (colors.primary, colors.surfaceContainerHigh),
      (mix(main, Colors.black, .82), accent),
    ].every((e) => contrastOf(e.$1, e.$2) > 4.5);
  });

  /// Three colours nobody chose. They follow the rules of the ones that come
  /// with the app: a dark one, a pale one next to it and a bright one from the
  /// other side.
  static Trio surprise(Random random) {
    double between(double a, double b) => a + (b - a) * random.nextDouble();
    for (var i = 0; i < 200; i++) {
      final hue = between(0, 360);
      final trio = Trio(
        HSLColor.fromAHSL(
          1,
          hue,
          between(.2, .72),
          between(.14, .36),
        ).toColor(),
        HSLColor.fromAHSL(
          1,
          (hue + between(-40, 40)) % 360,
          between(.2, .6),
          between(.9, .95),
        ).toColor(),
        HSLColor.fromAHSL(
          1,
          (hue + between(110, 250)) % 360,
          between(.6, .92),
          between(.58, .72),
        ).toColor(),
      );
      if (trio.isReadable) return trio;
    }
    return ColorWorld.velvet.trio;
  }

  ColorScheme scheme(bool dark) {
    Color mix(Color a, Color b, double amount) => Color.lerp(a, b, amount)!;
    final deep = mix(main, Colors.black, .82);
    final scheme = ColorScheme.fromSeed(
      seedColor: main,
      brightness: dark ? Brightness.dark : Brightness.light,
    );
    if (!dark) {
      final ink = mix(main, Colors.black, .62);
      return scheme.copyWith(
        primary: readableOn(paper, main, least: 4.5),
        onPrimary: readableOn(main, Colors.white, least: 4.5),
        primaryContainer: main,
        onPrimaryContainer: readableOn(main, Colors.white, least: 4.5),
        secondary: mix(main, paper, .3),
        onSecondary: readableOn(mix(main, paper, .3), Colors.white, least: 4.5),
        tertiary: accent,
        onTertiary: deep,
        surface: mix(paper, Colors.white, .3),
        onSurface: ink,
        onSurfaceVariant: mix(ink, paper, .24),
        surfaceContainerLowest: Colors.white,
        surfaceContainerLow: mix(paper, Colors.white, .62),
        surfaceContainer: mix(paper, Colors.white, .5),
        surfaceContainerHigh: paper,
        surfaceContainerHighest: mix(paper, main, .08),
        outline: mix(main, paper, .4),
        outlineVariant: mix(paper, main, .18),
        surfaceTint: Colors.transparent,
      );
    }
    final ground = mix(main, const Color(0xFF0B0C10), .7);
    final ink = mix(paper, Colors.white, .4);
    return scheme.copyWith(
      primary: accent,
      onPrimary: deep,
      primaryContainer: mix(main, Colors.white, .06),
      onPrimaryContainer: Colors.white,
      secondary: mix(main, Colors.white, .55),
      onSecondary: readableOn(mix(main, Colors.white, .55), deep, least: 4.5),
      tertiary: accent,
      onTertiary: deep,
      surface: ground,
      onSurface: ink,
      onSurfaceVariant: mix(ink, ground, .26),
      surfaceContainerLowest: mix(ground, Colors.black, .3),
      surfaceContainerLow: mix(ground, main, .12),
      surfaceContainer: mix(ground, main, .22),
      surfaceContainerHigh: mix(ground, main, .36),
      surfaceContainerHighest: mix(ground, Colors.black, .3),
      outline: mix(ground, ink, .5),
      outlineVariant: mix(ground, ink, .18),
      surfaceTint: Colors.transparent,
    );
  }
}

/// Where a world of colours is found.
enum Mood {
  calm('Ruhig'),
  strong('Kräftig'),
  nature('Natur'),
  night('Nacht'),
  retro('Retro');

  final String label;
  const Mood(this.label);
}

/// Three colours that belong together: one that carries, a light one to rest on
/// and a third, strong one that is only used where something matters.
enum ColorWorld {
  velvet(
    'Samt',
    .calm,
    Color(0xFF6B587C),
    Color(0xFFF1ECF3),
    Color(0xFFF3BF4C),
  ),
  ink('Tinte', .calm, Color(0xFF23314F), Color(0xFFEAEEF6), Color(0xFF7FB4FF)),
  glacier(
    'Gletscher',
    .calm,
    Color(0xFF2C5F7C),
    Color(0xFFE6F1F6),
    Color(0xFFF4C95D),
  ),
  graphite(
    'Graphit',
    .calm,
    Color(0xFF3A3F47),
    Color(0xFFECEDEF),
    Color(0xFFB7E04B),
  ),
  lavender(
    'Lavendel',
    .calm,
    Color(0xFF4E4887),
    Color(0xFFEEEBF8),
    Color(0xFFFFB7A1),
  ),
  coffee(
    'Espresso',
    .calm,
    Color(0xFF4A3428),
    Color(0xFFF1E7DA),
    Color(0xFF6FC2B4),
  ),
  linen(
    'Leinen',
    .calm,
    Color(0xFF6A6152),
    Color(0xFFF4EFE4),
    Color(0xFFE0A96D),
  ),
  fog('Nebel', .calm, Color(0xFF4F5B66), Color(0xFFECF0F2), Color(0xFFF2B8A0)),
  porcelain(
    'Porzellan',
    .calm,
    Color(0xFF3B5B7A),
    Color(0xFFF3F5F4),
    Color(0xFFE8B4B8),
  ),
  sage(
    'Salbei',
    .calm,
    Color(0xFF4F6354),
    Color(0xFFEDF1E8),
    Color(0xFFE9C38A),
  ),
  slate(
    'Schiefer',
    .calm,
    Color(0xFF38444D),
    Color(0xFFE9ECEB),
    Color(0xFF8FD0D6),
  ),
  chai(
    'Milchtee',
    .calm,
    Color(0xFF7A5C48),
    Color(0xFFF6EDE2),
    Color(0xFFA9C9A4),
  ),
  berry(
    'Beere',
    .strong,
    Color(0xFF5E2342),
    Color(0xFFF7E9E6),
    Color(0xFFF4A259),
  ),
  wine(
    'Bordeaux',
    .strong,
    Color(0xFF5B1A24),
    Color(0xFFF6EAE2),
    Color(0xFFE6B35A),
  ),
  cherry(
    'Kirschblüte',
    .strong,
    Color(0xFF7A3B55),
    Color(0xFFFBECEF),
    Color(0xFF8ED1B2),
  ),
  cobalt(
    'Kobalt',
    .strong,
    Color(0xFF1F3FA8),
    Color(0xFFE8EDFB),
    Color(0xFFFFC83D),
  ),
  flame(
    'Flamme',
    .strong,
    Color(0xFFA3301A),
    Color(0xFFFDEBE3),
    Color(0xFFFFC247),
  ),
  emerald(
    'Smaragd',
    .strong,
    Color(0xFF0B6148),
    Color(0xFFE2F4EC),
    Color(0xFFFFB84D),
  ),
  magenta(
    'Magenta',
    .strong,
    Color(0xFF8E1B63),
    Color(0xFFFBE8F3),
    Color(0xFF5FD6D0),
  ),
  citrus(
    'Zitrus',
    .strong,
    Color(0xFF5C6A12),
    Color(0xFFF5F6DC),
    Color(0xFFFFA63D),
  ),
  ruby(
    'Rubin',
    .strong,
    Color(0xFF8B1533),
    Color(0xFFFBE8EA),
    Color(0xFFF6C453),
  ),
  peacock(
    'Pfau',
    .strong,
    Color(0xFF075E73),
    Color(0xFFE0F2F4),
    Color(0xFFF58FB0),
  ),
  mango(
    'Mango',
    .strong,
    Color(0xFF96480C),
    Color(0xFFFEF0DD),
    Color(0xFF7BD3A8),
  ),
  iris(
    'Iris',
    .strong,
    Color(0xFF4B2FA3),
    Color(0xFFECE8FB),
    Color(0xFF9BE15D),
  ),
  forest(
    'Waldrand',
    .nature,
    Color(0xFF2D493B),
    Color(0xFFF3EADB),
    Color(0xFFFF7F50),
  ),
  north(
    'Nordsee',
    .nature,
    Color(0xFF1F4E5F),
    Color(0xFFE3ECEB),
    Color(0xFFFFB35C),
  ),
  moss(
    'Moos',
    .nature,
    Color(0xFF474F2C),
    Color(0xFFF0EEDC),
    Color(0xFFE8B93E),
  ),
  lagoon(
    'Lagune',
    .nature,
    Color(0xFF0F5257),
    Color(0xFFE0F0EC),
    Color(0xFFFF8A73),
  ),
  desert(
    'Wüste',
    .nature,
    Color(0xFF8A4B2D),
    Color(0xFFF8EADB),
    Color(0xFF4FBDB4),
  ),
  fir(
    'Tanne',
    .nature,
    Color(0xFF173F35),
    Color(0xFFE6F0E8),
    Color(0xFFE9C46A),
  ),
  meadow(
    'Blumenwiese',
    .nature,
    Color(0xFF3C6B2F),
    Color(0xFFEEF6E3),
    Color(0xFFF7A8C4),
  ),
  autumn(
    'Herbstlaub',
    .nature,
    Color(0xFF7C3A1B),
    Color(0xFFF8ECDD),
    Color(0xFFE7B73C),
  ),
  reef(
    'Korallenriff',
    .nature,
    Color(0xFF136074),
    Color(0xFFE4F3F2),
    Color(0xFFFF9584),
  ),
  wheat(
    'Kornfeld',
    .nature,
    Color(0xFF6B5418),
    Color(0xFFF9F2DB),
    Color(0xFF86BDEB),
  ),
  rock(
    'Felsküste',
    .nature,
    Color(0xFF4A4F55),
    Color(0xFFEEEDE8),
    Color(0xFF62C4C3),
  ),
  snow(
    'Schneewald',
    .nature,
    Color(0xFF2F4F63),
    Color(0xFFEFF5F8),
    Color(0xFFF08A7C),
  ),
  harbour(
    'Hafen',
    .night,
    Color(0xFF1B274A),
    Color(0xFFF0E5CE),
    Color(0xFFF38C2B),
  ),
  dusk(
    'Dämmerung',
    .night,
    Color(0xFF3B2A5A),
    Color(0xFFF1EAF5),
    Color(0xFFFF8F6B),
  ),
  midnight(
    'Mitternacht',
    .night,
    Color(0xFF111B3D),
    Color(0xFFE7EAF6),
    Color(0xFF9DB2FF),
  ),
  aurora(
    'Polarlicht',
    .night,
    Color(0xFF12343B),
    Color(0xFFE2F2EE),
    Color(0xFF6FF0B0),
  ),
  neon(
    'Neonlicht',
    .night,
    Color(0xFF2A1146),
    Color(0xFFF3E8FB),
    Color(0xFFFF6EC7),
  ),
  moon(
    'Mondschein',
    .night,
    Color(0xFF2B3040),
    Color(0xFFEEEFF3),
    Color(0xFFF3E3A3),
  ),
  space(
    'Weltraum',
    .night,
    Color(0xFF1D1638),
    Color(0xFFEBE8F6),
    Color(0xFF7DE3F4),
  ),
  lantern(
    'Laterne',
    .night,
    Color(0xFF33211A),
    Color(0xFFF8EBDD),
    Color(0xFFFFB547),
  ),
  deepsea(
    'Tiefsee',
    .night,
    Color(0xFF06303F),
    Color(0xFFDDEFF1),
    Color(0xFF53E0D0),
  ),
  ember(
    'Glut',
    .night,
    Color(0xFF3A1512),
    Color(0xFFF9E9E2),
    Color(0xFFFF8552),
  ),
  orchid(
    'Nachtorchidee',
    .night,
    Color(0xFF3A1D3F),
    Color(0xFFF7EAF4),
    Color(0xFFF0A6E0),
  ),
  comet(
    'Komet',
    .night,
    Color(0xFF20303F),
    Color(0xFFE8EFF4),
    Color(0xFFD6F25C),
  ),
  brass(
    'Messing',
    .retro,
    Color(0xFF2B2B28),
    Color(0xFFF2EDE1),
    Color(0xFFD9A441),
  ),
  arcade(
    'Spielhalle',
    .retro,
    Color(0xFF2D1B69),
    Color(0xFFEDE7FB),
    Color(0xFFFFE14D),
  ),
  cassette(
    'Kassette',
    .retro,
    Color(0xFF6E3B2E),
    Color(0xFFF5E9D6),
    Color(0xFFF0B24A),
  ),
  diner(
    'Diner',
    .retro,
    Color(0xFF9B2335),
    Color(0xFFE9F5F1),
    Color(0xFF7FD1C7),
  ),
  seventies(
    'Siebziger',
    .retro,
    Color(0xFF7A4A12),
    Color(0xFFF9EBCB),
    Color(0xFFF4904A),
  ),
  polaroid(
    'Sofortbild',
    .retro,
    Color(0xFF3F5E6B),
    Color(0xFFF7F3E8),
    Color(0xFFF29C6B),
  ),
  typewriter(
    'Schreibmaschine',
    .retro,
    Color(0xFF2F3B36),
    Color(0xFFF1EFE4),
    Color(0xFFE58A7B),
  ),
  jukebox(
    'Jukebox',
    .retro,
    Color(0xFF7B1E4B),
    Color(0xFFFBEFE0),
    Color(0xFFFFC64A),
  ),
  terminal(
    'Terminal',
    .retro,
    Color(0xFF12291B),
    Color(0xFFE6F2E6),
    Color(0xFF63E07F),
  ),
  poster(
    'Plakat',
    .retro,
    Color(0xFF1E4A6D),
    Color(0xFFF6E8CC),
    Color(0xFFF2803F),
  ),
  caravan(
    'Wohnwagen',
    .retro,
    Color(0xFF2E6B66),
    Color(0xFFF8EFDC),
    Color(0xFFF6AE8E),
  ),
  racer(
    'Rennrad',
    .retro,
    Color(0xFF24415F),
    Color(0xFFF5EFE0),
    Color(0xFFF2C230),
  );

  final String label;
  final Mood mood;
  final Color main, paper, accent;
  const ColorWorld(this.label, this.mood, this.main, this.paper, this.accent);

  /// The one that suits the time of the year.
  static ColorWorld ofSeason(DateTime day) => switch (day.month) {
    3 || 4 || 5 => meadow,
    6 || 7 || 8 => reef,
    9 || 10 || 11 => autumn,
    _ => snow,
  };

  /// What stands in the setting of the design.
  String get design => 'welt:$name';

  static ColorWorld? of(String design) =>
      values.where((e) => e.design == design).firstOrNull;

  Trio get trio => Trio(main, paper, accent);

  ColorScheme scheme(bool dark) => trio.scheme(dark);
}

/// The look of Inkaro with another main colour.
ColorScheme schemeOfAccent(Color accent, bool dark) {
  final grey = HSLColor.fromColor(accent).saturation < .12;
  final scheme = ColorScheme.fromSeed(
    seedColor: accent,
    brightness: dark ? Brightness.dark : Brightness.light,
    dynamicSchemeVariant: grey
        ? DynamicSchemeVariant.neutral
        : DynamicSchemeVariant.tonalSpot,
  );
  // Text on the colour stays readable, whichever colour was chosen.
  final onAccent = accent.computeLuminance() > .36
      ? Colors.black
      : Colors.white;
  if (!dark) {
    return scheme.copyWith(
      primaryContainer: accent,
      onPrimaryContainer: onAccent,
    );
  }
  return scheme.copyWith(
    primaryContainer: accent,
    onPrimaryContainer: onAccent,
    surface: inkaroDark.surface,
    surfaceContainerLowest: inkaroDark.surfaceContainerLowest,
    surfaceContainerLow: inkaroDark.surfaceContainerLow,
    surfaceContainer: inkaroDark.surfaceContainer,
    surfaceContainerHigh: inkaroDark.surfaceContainerHigh,
    surfaceContainerHighest: inkaroDark.surfaceContainerHighest,
  );
}

/// The colours of the app symbol: blue and white on night blue.
final inkaroDark =
    ColorScheme.fromSeed(
      seedColor: const Color(0xFF2F5FD0),
      brightness: Brightness.dark,
    ).copyWith(
      primary: const Color(0xFF9DBAFF),
      onPrimary: const Color(0xFF0B1B45),
      primaryContainer: const Color(0xFF2F5FD0),
      onPrimaryContainer: Colors.white,
      surface: const Color(0xFF14161B),
      surfaceContainerLowest: const Color(0xFF0F1115),
      surfaceContainerLow: const Color(0xFF1A1D24),
      surfaceContainer: const Color(0xFF1F222B),
      surfaceContainerHigh: const Color(0xFF272B35),
      surfaceContainerHighest: const Color(0xFF0F1115),
    );
final inkaroLight = ColorScheme.fromSeed(seedColor: const Color(0xFF2F5FD0))
    .copyWith(
      primary: const Color(0xFF2F5FD0),
      primaryContainer: const Color(0xFF2F5FD0),
      onPrimaryContainer: Colors.white,
      surface: const Color(0xFFF3F6FC),
    );

/// What a part of the app looks like in [colors].
Color usualColor(ColorScheme colors, Part part) => switch (part) {
  Part.ground => colors.surface,
  Part.panel => colors.surfaceContainer,
  Part.ink || Part.symbol => colors.onSurface,
  Part.accent || Part.mark => colors.primaryContainer,
  Part.line => colors.outlineVariant,
  Part.bar => colors.surfaceContainerLow,
};

/// The main colour the logo and the symbol of the app wear: the own accent of
/// the kit, else the one of the design.
Color accentInUse(String design, Kit kit, bool dark) {
  final tints = kit.tints(dark);
  final usual = accentOfDesign(design);
  if (!tints.containsKey(Part.accent)) return usual;
  return colorOf(Part.accent, tints, (part) {
    if (part == Part.accent) return usual;
    final colors =
        Trio.of(design)?.scheme(dark) ?? (dark ? inkaroDark : inkaroLight);
    return usualColor(colors, part);
  });
}

/// Puts chosen colours into a scheme. However they were chosen, the text can
/// be read afterwards: nobody can lock themselves out, and no design that was
/// sent by others can do it either.
ColorScheme paintScheme(ColorScheme colors, Tints tints) {
  Color color(Part part) =>
      colorOf(part, tints, (part) => usualColor(colors, part));
  Color mix(Color a, Color b, double amount) => Color.lerp(a, b, amount)!;
  final ground = color(Part.ground);
  final chosenPanel = tints.containsKey(Part.panel);
  final chosenGround = tints.containsKey(Part.ground);
  final ink = readableOn(ground, color(Part.ink), least: 4.5);
  var panel = chosenPanel || !chosenGround
      ? color(Part.panel)
      : mix(ground, ink, .06);
  // One text colour has to work on both.
  for (var i = 0; i < 20 && contrastOf(panel, ink) < 4.5; i++) {
    panel = i < 19 ? mix(panel, ground, .15) : ground;
  }
  final surfaces = chosenPanel || chosenGround;
  // Raised areas move towards the text, or away from it if that is close.
  final step = contrastOf(panel, ink) > 7.5 ? .05 : -.05;
  Color clear(Color color) => contrastOf(color, ink) < 4.5 ? panel : color;

  final accent = color(Part.accent);
  final line = tints.containsKey(Part.line)
      ? color(Part.line)
      : mix(ground, ink, .2);
  var made = colors.copyWith(
    surface: ground,
    onSurface: ink,
    onSurfaceVariant: mix(ink, ground, .2),
    outlineVariant: line,
    outline: mix(line, ink, .35),
    surfaceTint: Colors.transparent,
  );
  if (surfaces) {
    made = made.copyWith(
      surfaceDim: mix(ground, Colors.black, .1),
      surfaceBright: mix(ground, Colors.white, .1),
      surfaceContainerLowest: mix(ground, panel, -.4),
      surfaceContainerLow: clear(mix(ground, panel, .7)),
      surfaceContainer: panel,
      surfaceContainerHigh: clear(mix(panel, ink, step)),
      surfaceContainerHighest: clear(mix(panel, ink, 2 * step)),
      primary: readableOn(ground, colors.primary, least: 4.5),
    );
  }
  if (tints.containsKey(Part.accent)) {
    final family = schemeOfAccent(accent, colors.brightness == Brightness.dark);
    final light = readableOn(
      panel,
      readableOn(ground, accent, least: 4.5),
      least: 4.5,
    );
    made = made.copyWith(
      primary: light,
      onPrimary: readableOn(light, ground, least: 4.5),
      primaryContainer: accent,
      onPrimaryContainer: readableOn(accent, Colors.white, least: 4.5),
      secondary: family.secondary,
      onSecondary: family.onSecondary,
      secondaryContainer: family.secondaryContainer,
      onSecondaryContainer: family.onSecondaryContainer,
      tertiary: family.tertiary,
      onTertiary: family.onTertiary,
      tertiaryContainer: family.tertiaryContainer,
      onTertiaryContainer: family.onTertiaryContainer,
    );
  }
  return made;
}

const EdgeInsets settingsCardMargin = .all(8);
const EdgeInsets settingsCardPadding = .all(16);
const EdgeInsets settingsCardTitlePadding = .only(left: 12, top: 8, right: 12);

ThemeData getThemeData(
  String name,
  bool dark, [
  VisualDensity? density,
  ColorScheme? overridden,
  bool highContrast = false,
  AppFont appFont = AppFont.comfortaa,
  Kit kit = const Kit(),
]) {
  final color = getFlexThemeColor(name, dark);
  if (name.isEmpty) overridden ??= dark ? inkaroDark : inkaroLight;
  final own = _ownColor(name);
  final world = Trio.of(name);
  if (world != null) overridden ??= world.scheme(dark);
  if (own != null) overridden ??= schemeOfAccent(own, dark);
  final tints = kit.tints(dark);
  if (tints.isNotEmpty) {
    overridden = paintScheme(
      overridden ??
          (dark
                  ? FlexThemeData.dark(colors: color, useMaterial3: true)
                  : FlexThemeData.light(colors: color, useMaterial3: true))
              .colorScheme,
      tints,
    );
  }
  final override =
      overridden != null &&
      (name.isEmpty || own != null || world != null || tints.isNotEmpty);
  final fontFamily = appFont.family;
  final fontFamilyFallback = [
    'Noto Sans Arabic',
    if (appFont != AppFont.roboto) AppFont.roboto.family,
  ];
  ThemeData theme;
  if (dark) {
    theme = FlexThemeData.dark(
      colors: override ? null : color,
      colorScheme: override ? overridden : null,
      useMaterial3: true,
      appBarElevation: 2,
      fontFamily: fontFamily,
      visualDensity: density,
      darkIsTrueBlack: highContrast,
      fontFamilyFallback: fontFamilyFallback,
    );
  } else {
    theme = FlexThemeData.light(
      colors: override ? null : color,
      colorScheme: override ? overridden : null,
      useMaterial3: true,
      appBarElevation: 0.5,
      fontFamily: fontFamily,
      visualDensity: density,
      lightIsWhite: highContrast,
      fontFamilyFallback: fontFamilyFallback,
    );
  }
  // Shadows carry a little of the main colour, pure black looks dirty.
  final colors = theme.colorScheme.copyWith(
    shadow: Color.lerp(
      Colors.black,
      theme.colorScheme.primaryContainer,
      dark ? .12 : .4,
    ),
  );
  final edge = BorderSide(color: colors.outlineVariant);
  final otherFont = kit.otherHeadings
      ? (appFont == AppFont.roboto ? AppFont.comfortaa : AppFont.roboto).family
      : null;
  TextStyle? heading(TextStyle? style) => style?.copyWith(
    fontFamily: otherFont,
    fontFamilyFallback: [fontFamily, ...fontFamilyFallback],
  );
  TextTheme headings(TextTheme texts) => otherFont == null
      ? texts
      : texts.copyWith(
          displayLarge: heading(texts.displayLarge),
          displayMedium: heading(texts.displayMedium),
          displaySmall: heading(texts.displaySmall),
          headlineLarge: heading(texts.headlineLarge),
          headlineMedium: heading(texts.headlineMedium),
          headlineSmall: heading(texts.headlineSmall),
          titleLarge: heading(texts.titleLarge),
          titleMedium: heading(texts.titleMedium),
          titleSmall: heading(texts.titleSmall),
        );
  ButtonStyle soft(ButtonStyle? style, {bool shape = true}) =>
      (style ?? const ButtonStyle()).copyWith(
        foregroundBuilder: givingWay,
        shape: shape ? softShape : null,
        animationDuration: const Duration(milliseconds: 160),
      );
  return theme.copyWith(
    colorScheme: colors,
    shadowColor: colors.shadow,
    textTheme: headings(theme.textTheme),
    pageTransitionsTheme: PageTransitionsTheme(
      builders: {
        for (final platform in TargetPlatform.values)
          if (platform != TargetPlatform.iOS)
            platform: const GrowTransitionsBuilder(),
      },
    ),
    filledButtonTheme: FilledButtonThemeData(
      // The most important button wears the third colour.
      style: soft(
        world == null || tints.containsKey(Part.accent)
            ? theme.filledButtonTheme.style
            : FilledButton.styleFrom(
                backgroundColor: world.accent,
                foregroundColor: Color.lerp(world.main, Colors.black, .82),
              ).merge(theme.filledButtonTheme.style),
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: soft(theme.elevatedButtonTheme.style),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: soft(theme.outlinedButtonTheme.style),
    ),
    textButtonTheme: TextButtonThemeData(
      style: soft(theme.textButtonTheme.style),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: soft(theme.iconButtonTheme.style, shape: false),
    ),
    // What is chosen in a menu has the same round corners as the menu.
    menuTheme: MenuThemeData(
      style: (theme.menuTheme.style ?? const MenuStyle()).copyWith(
        padding: const WidgetStatePropertyAll(EdgeInsets.all(6)),
        side: WidgetStatePropertyAll(edge),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        ),
      ),
    ),
    menuButtonTheme: MenuButtonThemeData(
      style: (theme.menuButtonTheme.style ?? const ButtonStyle()).copyWith(
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        ),
      ),
    ),
    // Hints look like the rest of the app instead of flashing up inverted.
    snackBarTheme: theme.snackBarTheme.copyWith(
      behavior: SnackBarBehavior.floating,
      backgroundColor: colors.surfaceContainerHigh,
      contentTextStyle: theme.textTheme.bodyMedium?.copyWith(
        color: colors.onSurface,
      ),
      actionTextColor: colors.primary,
      closeIconColor: colors.onSurfaceVariant,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: edge,
      ),
    ),
    tooltipTheme: theme.tooltipTheme.copyWith(
      decoration: BoxDecoration(
        color: colors.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(10),
        border: Border.fromBorderSide(edge),
      ),
      textStyle: theme.textTheme.bodySmall?.copyWith(color: colors.onSurface),
    ),
    tabBarTheme: const TabBarThemeData(tabAlignment: TabAlignment.center),
    dropdownMenuTheme: DropdownMenuThemeData(
      inputDecorationTheme: defaultDropdownInputDecorationTheme(),
    ),
    // Let mouse drags grab the thumb at the edge of a desktop viewport.
    scrollbarTheme: switch (theme.platform) {
      TargetPlatform.linux || TargetPlatform.macOS || TargetPlatform.windows =>
        theme.scrollbarTheme.copyWith(crossAxisMargin: 0),
      _ => null,
    },
    sliderTheme: theme.sliderTheme.copyWith(year2023: false),
    progressIndicatorTheme: theme.progressIndicatorTheme.copyWith(
      year2023: false,
    ),
  );
}

InputDecorationTheme defaultDropdownInputDecorationTheme() {
  return const InputDecorationTheme(filled: true);
}

FlexSchemeColor getFlexThemeColor(String name, bool dark) {
  final color = FlexColor.schemesList.firstWhere(
    (scheme) => scheme.name == name,
    orElse: () => kClassicThemeData,
  );
  if (dark) return color.dark;
  return color.light;
}

List<String> getThemes() {
  return ['Classic', ...FlexColor.schemesList.map((e) => e.name)];
}
