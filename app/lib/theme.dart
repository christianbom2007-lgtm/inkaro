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
    : _ownColor(design) ?? getFlexThemeColor(design, false).primary;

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
  if (own != null) overridden ??= schemeOfAccent(own, dark);
  final override = overridden != null && (name.isEmpty || own != null);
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
  final colors = theme.colorScheme;
  final edge = BorderSide(color: colors.outlineVariant);
  ButtonStyle soft(ButtonStyle? style, {bool shape = true}) =>
      (style ?? const ButtonStyle()).copyWith(
        foregroundBuilder: givingWay,
        shape: shape ? softShape : null,
        animationDuration: const Duration(milliseconds: 160),
      );
  return theme.copyWith(
    pageTransitionsTheme: PageTransitionsTheme(
      builders: {
        for (final platform in TargetPlatform.values)
          if (platform != TargetPlatform.iOS)
            platform: const GrowTransitionsBuilder(),
      },
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: soft(theme.filledButtonTheme.style),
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
