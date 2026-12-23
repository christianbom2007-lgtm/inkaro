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
    : ColorWorld.of(design)?.main ??
          _ownColor(design) ??
          getFlexThemeColor(design, false).primary;

/// Three colours that belong together: one that carries, a light one to rest on
/// and a third, strong one that is only used where something matters.
enum ColorWorld {
  velvet('Samt', Color(0xFF6B587C), Color(0xFFF1ECF3), Color(0xFFF3BF4C)),
  forest('Waldrand', Color(0xFF2D493B), Color(0xFFF3EADB), Color(0xFFFF7F50)),
  harbour('Hafen', Color(0xFF1B274A), Color(0xFFF0E5CE), Color(0xFFF38C2B)),
  north('Nordsee', Color(0xFF1F4E5F), Color(0xFFE3ECEB), Color(0xFFFFB35C)),
  berry('Beere', Color(0xFF5E2342), Color(0xFFF7E9E6), Color(0xFFF4A259)),
  coffee('Espresso', Color(0xFF4A3428), Color(0xFFF1E7DA), Color(0xFF6FC2B4)),
  ink('Tinte', Color(0xFF23314F), Color(0xFFEAEEF6), Color(0xFF7FB4FF)),
  wine('Bordeaux', Color(0xFF5B1A24), Color(0xFFF6EAE2), Color(0xFFE6B35A)),
  moss('Moos', Color(0xFF474F2C), Color(0xFFF0EEDC), Color(0xFFE8B93E)),
  lagoon('Lagune', Color(0xFF0F5257), Color(0xFFE0F0EC), Color(0xFFFF8A73)),
  lavender('Lavendel', Color(0xFF4E4887), Color(0xFFEEEBF8), Color(0xFFFFB7A1)),
  desert('Wüste', Color(0xFF8A4B2D), Color(0xFFF8EADB), Color(0xFF4FBDB4)),
  glacier('Gletscher', Color(0xFF2C5F7C), Color(0xFFE6F1F6), Color(0xFFF4C95D)),
  graphite('Graphit', Color(0xFF3A3F47), Color(0xFFECEDEF), Color(0xFFB7E04B)),
  cherry(
    'Kirschblüte',
    Color(0xFF7A3B55),
    Color(0xFFFBECEF),
    Color(0xFF8ED1B2),
  ),
  fir('Tanne', Color(0xFF173F35), Color(0xFFE6F0E8), Color(0xFFE9C46A)),
  dusk('Dämmerung', Color(0xFF3B2A5A), Color(0xFFF1EAF5), Color(0xFFFF8F6B)),
  brass('Messing', Color(0xFF2B2B28), Color(0xFFF2EDE1), Color(0xFFD9A441));

  final String label;
  final Color main, paper, accent;
  const ColorWorld(this.label, this.main, this.paper, this.accent);

  /// What stands in the setting of the design.
  String get design => 'welt:$name';

  static ColorWorld? of(String design) =>
      values.where((e) => e.design == design).firstOrNull;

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
        primary: main,
        onPrimary: Colors.white,
        primaryContainer: main,
        onPrimaryContainer: Colors.white,
        secondary: mix(main, paper, .3),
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
]) {
  final color = getFlexThemeColor(name, dark);
  if (name.isEmpty) overridden ??= dark ? inkaroDark : inkaroLight;
  final own = _ownColor(name);
  final world = ColorWorld.of(name);
  if (world != null) overridden ??= world.scheme(dark);
  if (own != null) overridden ??= schemeOfAccent(own, dark);
  final override =
      overridden != null && (name.isEmpty || own != null || world != null);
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
  ButtonStyle soft(ButtonStyle? style, {bool shape = true}) =>
      (style ?? const ButtonStyle()).copyWith(
        foregroundBuilder: givingWay,
        shape: shape ? softShape : null,
        // Whoever moves with the Tab key sees where they are.
        side: WidgetStateProperty.resolveWith(
          (states) =>
              states.contains(WidgetState.focused) &&
                  FocusManager.instance.highlightMode ==
                      FocusHighlightMode.traditional
              ? BorderSide(color: colors.onSurface, width: 2)
              : style?.side?.resolve(states),
        ),
        animationDuration: const Duration(milliseconds: 160),
      );
  return theme.copyWith(
    colorScheme: colors,
    shadowColor: colors.shadow,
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
        world == null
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
