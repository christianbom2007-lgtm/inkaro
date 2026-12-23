import 'dart:ui' as ui;

import 'package:butterfly/models/edition.dart';
import 'package:butterfly/services/own_pictures.dart';
import 'package:butterfly/widgets/backdrop.dart';
import 'package:butterfly/main.dart';
import 'package:butterfly/models/kit.dart';
import 'package:butterfly/theme.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';

/// Colours to choose from. Any other colour works as well.
const accents = [
  ('Blau', inkaroBlue),
  ('Türkis', Color(0xFF0E8C94)),
  ('Grün', Color(0xFF2E8B57)),
  ('Orange', Color(0xFFD9661F)),
  ('Rot', Color(0xFFCB3A3A)),
  ('Pink', Color(0xFFC83D86)),
  ('Violett', Color(0xFF7A4FD0)),
  ('Graphit', Color(0xFF5B6270)),
];

/// The flag that switches the glass look on.
const glassFlag = 'glas';

/// What the person chose for the whole app: main colour and glass.
class Look extends InheritedWidget {
  final Color accent;
  final bool glass;

  /// How much shines through, from 0 to 1.
  final double strength;
  final Kit kit;
  const Look({
    super.key,
    this.kit = const Kit(),
    this.accent = inkaroBlue,
    this.glass = false,
    this.strength = .5,
    required super.child,
  });

  static Look? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<Look>();

  @override
  bool updateShouldNotify(Look oldWidget) =>
      oldWidget.accent != accent ||
      oldWidget.kit != kit ||
      oldWidget.glass != glass ||
      oldWidget.strength != strength;
}

/// The crystal in the main colour of the app.
class AppLogo extends StatelessWidget {
  final double? size;
  const AppLogo({super.key, this.size});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: OwnPicture.logo,
    builder: (context, own, _) => own == null
        ? _crystal(context)
        : ClipRRect(
            borderRadius: BorderRadius.circular((size ?? 24) * .22),
            child: RawImage(
              image: own,
              width: size,
              height: size,
              fit: BoxFit.cover,
              filterQuality: FilterQuality.medium,
            ),
          ),
  );

  Widget _crystal(BuildContext context) {
    final accent = Look.of(context)?.accent ?? inkaroBlue;
    if (accent == inkaroBlue || Edition.ownLogo) {
      return Image.asset(logoAsset, width: size, height: size);
    }
    return SvgPicture.string(crystalSvg(accent), width: size, height: size);
  }
}

const _faces = [
  ('300,40 392,150 262,170', 0xFF5A86F0),
  ('300,40 262,170 150,176', 0xFF8FB0FF),
  ('392,150 410,300 300,330', 0xFF2550B8),
  ('392,150 300,330 262,170', 0xFF3F6FE4),
  ('150,176 262,170 196,322', 0xFF6A93F5),
  ('262,170 300,330 196,322', 0xFF2F5FD0),
  ('150,176 196,322 112,340', 0xFF4A78E6),
  ('112,340 196,322 236,476', 0xFF1F47A6),
  ('196,322 300,330 236,476', 0xFFFFFFFF),
  ('300,330 410,300 236,476', 0xFFC7D6FF),
];

/// The symbol of the app with its light and shadow in another colour.
String crystalSvg(Color accent) {
  final to = HSLColor.fromColor(accent);
  final from = HSLColor.fromColor(inkaroBlue);
  String tint(int argb) {
    final face = HSLColor.fromColor(Color(argb));
    if (face.lightness > .99) return '#ffffff';
    final color = HSLColor.fromAHSL(
      1,
      (to.hue + face.hue - from.hue) % 360,
      (face.saturation * to.saturation / from.saturation).clamp(0.0, 1.0),
      (face.lightness + (to.lightness - from.lightness) * .5).clamp(.08, .95),
    ).toColor();
    return '#${(color.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';
  }

  final faces = [
    for (final (points, argb) in _faces)
      '<polygon points="$points" fill="${tint(argb)}" stroke="${tint(argb)}" '
          'stroke-width="2" stroke-linejoin="round"/>',
  ].join();
  final mark = tint(0xFF2F5FD0);
  // The ground is a very dark shade of the same colour.
  final ground = accent == inkaroBlue
      ? '#14161b'
      : writeHex(
          to
              .withSaturation(to.saturation.clamp(0, .35))
              .withLightness(.1)
              .toColor(),
        );
  return '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 512 512">'
      '<rect width="512" height="512" rx="112" fill="$ground"/>$faces'
      '<path d="M248 330L237 440" stroke="$mark" stroke-width="8" '
      'stroke-linecap="round"/><circle cx="248" cy="352" r="13" fill="$mark"/>'
      '</svg>';
}

/// The one colour of every glass surface.
Color glassFill(ColorScheme colors, double strength) =>
    colors.surfaceContainerLow.withValues(alpha: .92 - .6 * strength);

BorderSide glassEdge(ColorScheme colors) =>
    BorderSide(color: colors.onSurface.withValues(alpha: .16));

/// A bar above the page. As glass it lets the page shimmer through; the blur
/// is limited to the bar itself and costs nothing while the look is off.
class GlassCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry? margin;
  final double? elevation;
  final ShapeBorder? shape;
  final Clip? clipBehavior;

  /// Whether it wears the colours of the bars.
  final bool inBars;
  const GlassCard({
    super.key,
    required this.child,
    this.margin,
    this.elevation,
    this.shape,
    this.clipBehavior,
    this.inBars = true,
  });

  @override
  Widget build(BuildContext context) {
    if (JoinedBars._around(context)) {
      // One bar around all of them already has the ground.
      return Padding(
        padding: margin ?? EdgeInsets.zero,
        child: Material(type: MaterialType.transparency, child: child),
      );
    }
    final look = Look.of(context);
    final kit = look?.kit ?? const Kit();
    final bar = shape is BarShape;
    final outline = switch (shape ?? CardTheme.of(context).shape) {
      BarShape(:final hangs) => RoundedRectangleBorder(
        borderRadius: hangs
            ? BorderRadius.vertical(bottom: Radius.circular(kit.radius))
            : BorderRadius.circular(kit.radius),
      ),
      final OutlinedBorder border => border,
      _ => RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    };
    final theme = inBars ? barTheme(Theme.of(context), kit) : Theme.of(context);
    final colors = theme.colorScheme;
    final around =
        margin ?? CardTheme.of(context).margin ?? const EdgeInsets.all(4);
    final edge = BorderSide(color: colors.onSurface.withValues(alpha: .4));
    Widget card;
    if (kit.look == BarLook.bare && bar) {
      // Symbols alone on the page. A trace of the ground stays below them, so
      // that they can be read on any writing.
      card = Padding(
        padding: around,
        child: Material(
          color: colors.surface.withValues(alpha: .55),
          shape: outline,
          clipBehavior: clipBehavior ?? Clip.none,
          child: child,
        ),
      );
    } else if (look != null && look.glass) {
      final blur = 4 + 20 * look.strength;
      card = Padding(
        padding: around,
        child: ClipPath(
          clipper: ShapeBorderClipper(shape: outline),
          child: BackdropFilter(
            filter: ui.ImageFilter.blur(sigmaX: blur, sigmaY: blur),
            child: Material(
              color: glassFill(colors, look.strength),
              shape: outline.copyWith(side: glassEdge(colors)),
              child: child,
            ),
          ),
        ),
      );
    } else {
      final line = kit.look == BarLook.line && bar;
      card = Card(
        margin: margin,
        elevation: line
            ? 0
            : bar
            ? kit.shadow
            : elevation,
        color: line
            ? colors.surface
            : bar && kit.bars.containsKey(Part.bar)
            ? colors.surfaceContainerLow
            : null,
        shape: line
            ? outline.copyWith(side: edge)
            : bar
            ? outline
            : shape,
        clipBehavior: clipBehavior,
        child: child,
      );
    }
    return identical(theme, Theme.of(context))
        ? card
        : Theme(data: theme, child: card);
  }
}

/// Marks the shape of a bar. The real corners are the ones of the [Kit].
class BarShape extends RoundedRectangleBorder {
  /// Whether it hangs at the bar above and forms one shape with it.
  final bool hangs;
  const BarShape({this.hangs = false})
    : super(borderRadius: const BorderRadius.all(Radius.circular(16)));

  /// For buttons that fill a bar.
  static OutlinedBorder of(BuildContext context) => RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(Look.of(context)?.kit.radius ?? 16),
  );
}

/// Several bars in a row that look like a single one.
class JoinedBars extends StatelessWidget {
  final bool joined;
  final EdgeInsetsGeometry margin;
  final Widget child;
  const JoinedBars({
    super.key,
    required this.joined,
    this.margin = EdgeInsets.zero,
    required this.child,
  });

  static bool _around(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_Joined>()?.joined ?? false;

  @override
  Widget build(BuildContext context) => joined
      ? GlassCard(
          margin: margin,
          shape: const BarShape(),
          child: _Joined(joined: true, child: child),
        )
      : child;
}

class _Joined extends InheritedWidget {
  final bool joined;
  const _Joined({required this.joined, required super.child});

  @override
  bool updateShouldNotify(_Joined old) => old.joined != joined;
}

/// The colours of the bars, made from those of the app.
ColorScheme barScheme(ColorScheme old, Kit kit) {
  if (kit.bars.isEmpty) return old;
  Color? own(Part part) => kit.bars.containsKey(part)
      ? colorOf(part, kit.bars, (part) => usualColor(old, part))
      : null;
  final bar = own(Part.bar);
  final ground = bar ?? old.surfaceContainerLow;
  // However it was chosen, a symbol never disappears completely.
  final ink = switch (own(Part.symbol)) {
    final chosen? => readableOn(ground, chosen, least: 1.8),
    _ => readableOn(ground, old.onSurface, least: 7),
  };
  final chosenMark = own(Part.mark);
  final mark = chosenMark ?? (bar == null ? null : old.primaryContainer);
  Color step(double amount) => Color.lerp(ground, ink, amount)!;
  return old.copyWith(
    surface: bar == null ? null : ground,
    surfaceContainerLowest: bar == null ? null : ground,
    surfaceContainerLow: bar == null ? null : ground,
    surfaceContainer: bar == null ? null : step(.04),
    surfaceContainerHigh: bar == null ? null : step(.08),
    surfaceContainerHighest: bar == null ? null : step(.14),
    onSurface: ink,
    onSurfaceVariant: step(.86),
    outline: step(.5),
    outlineVariant: step(.25),
    primary: readableOn(ground, chosenMark ?? old.primary, least: 4.5),
    primaryContainer: mark,
    onPrimaryContainer: mark == null
        ? null
        : readableOn(
            mark,
            own(Part.symbol) ?? old.onPrimaryContainer,
            least: 4.5,
          ),
  );
}

(ThemeData, Kit, ThemeData)? _barTheme;

/// The colours inside the bars. Menus that open from a bar take them along, so
/// every surface is made from the same two colours.
ThemeData barTheme(ThemeData theme, Kit kit) {
  if (kit.bars.isEmpty) return theme;
  if (_barTheme case (final from, final of, final made)
      when identical(from, theme) && of == kit) {
    return made;
  }
  final colors = barScheme(theme.colorScheme, kit);
  final ink = colors.onSurface;
  final menu = theme.menuTheme.style ?? const MenuStyle();
  final made = theme.copyWith(
    colorScheme: colors,
    iconTheme: theme.iconTheme.copyWith(color: ink),
    textTheme: theme.textTheme.apply(bodyColor: ink, displayColor: ink),
    dividerColor: colors.outlineVariant,
    disabledColor: ink.withValues(alpha: .38),
    iconButtonTheme: IconButtonThemeData(
      style: (theme.iconButtonTheme.style ?? const ButtonStyle()).copyWith(
        foregroundColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.disabled)
              ? ink.withValues(alpha: .38)
              : states.contains(WidgetState.selected)
              ? colors.primary
              : ink,
        ),
      ),
    ),
    inputDecorationTheme: theme.inputDecorationTheme.copyWith(
      fillColor: ink.withValues(alpha: .07),
    ),
    menuTheme: MenuThemeData(
      style: menu.copyWith(
        backgroundColor: WidgetStatePropertyAll(colors.surfaceContainer),
      ),
    ),
  );
  _barTheme = (theme, kit, made);
  return made;
}

/// Windows and menus of the glass look. Their text has to stay readable, so
/// less shines through than in the bars.
class GlassTheme extends StatelessWidget {
  final Widget child;
  const GlassTheme({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    if (look == null || !look.glass) return child;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final edge = glassEdge(colors);
    // The same glass as the bars, only thicker, so that text can be read.
    final ground = Color.alphaBlend(
      glassFill(colors, look.strength),
      colors.surface,
    );
    final menu = ground.withValues(alpha: .98 - .06 * look.strength);
    return Theme(
      data: theme.copyWith(
        dialogTheme: theme.dialogTheme.copyWith(
          backgroundColor: ground.withValues(alpha: .97 - .2 * look.strength),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(28),
            side: edge,
          ),
        ),
        popupMenuTheme: theme.popupMenuTheme.copyWith(
          color: menu,
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: edge,
          ),
        ),
        menuTheme: MenuThemeData(
          style: (theme.menuTheme.style ?? const MenuStyle()).copyWith(
            backgroundColor: WidgetStatePropertyAll(menu),
            surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
            side: WidgetStatePropertyAll(edge),
          ),
        ),
      ),
      child: child,
    );
  }
}

/// What a menu of the app lies on, the same surface as the menus of the
/// system.
class MenuGround extends StatelessWidget {
  final Widget child;
  const MenuGround({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), glass = Look.of(context)?.glass ?? false;
    return Material(
      elevation: 8,
      color:
          (glass ? theme.popupMenuTheme.color : null) ??
          theme.colorScheme.surfaceContainerHigh,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: glass ? glassEdge(theme.colorScheme) : BorderSide.none,
      ),
      clipBehavior: Clip.antiAlias,
      child: child,
    );
  }
}

/// The ground of the start screen. Nothing moves behind it, so the glass is
/// a tint in the main colour and needs no blur.
class GlassGround extends StatelessWidget {
  final Widget child;
  const GlassGround({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    final plain = look == null || look.kit.backdrop == Backdrop.plain;
    if (look?.glass != true && plain) return child;
    final surface = ColorScheme.of(context).surface;
    return BackdropGround(
      ground: look?.glass != true
          ? surface
          : Color.alphaBlend(
              look!.accent.withValues(alpha: .04 + .14 * look.strength),
              surface,
            ),
      calm: true,
      child: child,
    );
  }
}

/// Main colour and glass, used in the settings and in the introduction.
class LookPicker extends StatelessWidget {
  final String design;
  final bool glass;
  final ValueChanged<String> onDesign;
  final ValueChanged<bool> onGlass;
  final double strength;
  final ValueChanged<double> onStrength;
  final Future<Color?> Function() pickColor;
  final Future<Trio?> Function(Trio start) pickTrio;
  const LookPicker({
    super.key,
    required this.design,
    required this.glass,
    required this.onDesign,
    required this.onGlass,
    required this.strength,
    required this.onStrength,
    required this.pickColor,
    required this.pickTrio,
  });

  @override
  Widget build(BuildContext context) {
    final current = accentOfDesign(design);
    final world = ColorWorld.of(design);
    final trio = world == null ? Trio.of(design) : null;
    final own =
        world == null && trio == null && !accents.any((e) => e.$2 == current);
    Widget dot(
      String name,
      Color color,
      bool selected,
      VoidCallback onTap, {
      Widget? child,
    }) => Tooltip(
      message: name,
      child: Semantics(
        button: true,
        selected: selected,
        label: name,
        child: InkResponse(
          onTap: onTap,
          radius: 26,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: color,
              border: Border.all(
                width: selected ? 3 : 1,
                color: selected
                    ? ColorScheme.of(context).onSurface
                    : ColorScheme.of(context).outlineVariant,
              ),
            ),
            child: child,
          ),
        ),
      ),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const LookTitle('Farbwelt'),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            for (final e in ColorWorld.values)
              _WorldTile(
                label: e.label,
                trio: e.trio,
                selected: e == world,
                onTap: () => onDesign(e.design),
              ),
            _WorldTile(
              label: 'Eigene',
              trio: trio,
              selected: trio != null,
              onTap: () async {
                final chosen = await pickTrio(
                  trio ?? world?.trio ?? ColorWorld.velvet.trio,
                );
                if (chosen != null) onDesign(chosen.design);
              },
            ),
          ],
        ),
        const SizedBox(height: 24),
        const LookTitle('Oder eine einzelne Farbe'),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            for (final (name, color) in accents)
              dot(
                name,
                color,
                world == null && trio == null && color == current,
                () => onDesign(designOfAccent(color)),
              ),
            dot(
              'Eigene Farbe',
              own ? current : Colors.transparent,
              own,
              () async {
                final color = await pickColor();
                if (color != null) onDesign(designOfAccent(color));
              },
              child: own ? null : const Icon(Icons.add, size: 20),
            ),
          ],
        ),
        const SizedBox(height: 12),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Glas'),
          subtitle: const Text('Leisten lassen das Blatt durchscheinen'),
          value: glass,
          onChanged: onGlass,
        ),
        if (glass)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Stärke'),
            subtitle: Slider(
              value: strength,
              divisions: 10,
              label: '${(strength * 100).round()} %',
              onChanged: onStrength,
            ),
          ),
      ],
    );
  }
}

/// The name of a group of choices, on the same edge as the choices.
class LookTitle extends StatelessWidget {
  final String text;
  const LookTitle(this.text, {super.key});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Text(text, style: TextTheme.of(context).titleSmall),
  );
}

/// Three colours, each as large as it is used. Without any it is a place for
/// own ones.
class _WorldTile extends StatelessWidget {
  final String label;
  final Trio? trio;
  final bool selected;
  final VoidCallback onTap;
  const _WorldTile({
    required this.label,
    required this.trio,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = ColorScheme.of(context);
    return Semantics(
      button: true,
      selected: selected,
      label: 'Farbwelt $label',
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        color: trio?.main ?? colors.surfaceContainerHigh,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
            color: selected ? colors.onSurface : colors.outlineVariant,
            width: selected ? 3 : 1,
          ),
        ),
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            width: 124,
            height: 76,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 8, 0),
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: trio == null
                            ? colors.onSurface
                            : readableOn(trio!.main, Colors.white, least: 4.5),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
                SizedBox(
                  height: 26,
                  child: switch (trio) {
                    null => const Center(child: Icon(Icons.add, size: 20)),
                    final trio => Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(flex: 3, child: ColoredBox(color: trio.paper)),
                        Expanded(child: ColoredBox(color: trio.accent)),
                      ],
                    ),
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Counts the open windows, so that the page behind them can turn soft.
class GlassObserver extends NavigatorObserver {
  static final open = ValueNotifier(0);

  final _routes = <Route<dynamic>>{};

  void _change(Route<dynamic>? gone, Route<dynamic>? come) {
    if (gone != null) _routes.remove(gone);
    if (come is DialogRoute) _routes.add(come);
    final count = _routes.length;
    if (open.value == count) return;
    // A route can change while the frame is built.
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => open.value = _routes.length,
    );
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _change(null, route);

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _change(route, null);

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _change(route, null);

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) =>
      _change(oldRoute, newRoute);
}

/// A page that turns soft while a window of glass is open in front of it.
class GlassBackdrop extends StatelessWidget {
  final Widget child;
  const GlassBackdrop({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    final sigma = look?.glass == true ? 3 + 9 * look!.strength : 0.0;
    return ValueListenableBuilder(
      valueListenable: GlassObserver.open,
      child: RepaintBoundary(child: child),
      builder: (_, open, child) => ImageFiltered(
        enabled: sigma > 0 && open > 0,
        imageFilter: ui.ImageFilter.blur(
          sigmaX: sigma,
          sigmaY: sigma,
          tileMode: TileMode.clamp,
        ),
        child: child,
      ),
    );
  }
}
