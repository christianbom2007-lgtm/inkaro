import 'dart:ui' as ui;

import 'package:butterfly/main.dart';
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
  const Look({
    super.key,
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
      oldWidget.glass != glass ||
      oldWidget.strength != strength;
}

/// The crystal in the main colour of the app.
class AppLogo extends StatelessWidget {
  final double? size;
  const AppLogo({super.key, this.size});

  @override
  Widget build(BuildContext context) {
    final accent = Look.of(context)?.accent ?? inkaroBlue;
    if (accent == inkaroBlue) {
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
  return '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 512 512">'
      '<rect width="512" height="512" rx="112" fill="#14161b"/>$faces'
      '<path d="M248 330L237 440" stroke="$mark" stroke-width="8" '
      'stroke-linecap="round"/><circle cx="248" cy="352" r="13" fill="$mark"/>'
      '</svg>';
}

/// A bar above the page. As glass it lets the page shimmer through; the blur
/// is limited to the bar itself and costs nothing while the look is off.
class GlassCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry? margin;
  final double? elevation;
  final ShapeBorder? shape;
  final Clip? clipBehavior;
  const GlassCard({
    super.key,
    required this.child,
    this.margin,
    this.elevation,
    this.shape,
    this.clipBehavior,
  });

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    if (look == null || !look.glass) {
      return Card(
        margin: margin,
        elevation: elevation,
        shape: shape,
        clipBehavior: clipBehavior,
        child: child,
      );
    }
    final colors = ColorScheme.of(context);
    final outline = switch (shape ?? CardTheme.of(context).shape) {
      final OutlinedBorder border => border,
      _ => RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    };
    final edge = colors.onSurface.withValues(alpha: .16);
    final blur = 4 + 20 * look.strength;
    return Padding(
      padding:
          margin ?? CardTheme.of(context).margin ?? const EdgeInsets.all(4),
      child: ClipPath(
        clipper: ShapeBorderClipper(shape: outline),
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: blur, sigmaY: blur),
          child: Material(
            color: colors.surfaceContainerLow.withValues(
              alpha: .92 - .6 * look.strength,
            ),
            shape: outline.copyWith(side: BorderSide(color: edge)),
            child: child,
          ),
        ),
      ),
    );
  }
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
    final edge = BorderSide(color: colors.onSurface.withValues(alpha: .16));
    final ground = Color.alphaBlend(
      look.accent.withValues(alpha: .06),
      colors.surfaceContainerHigh,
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
        popupMenuTheme: theme.popupMenuTheme.copyWith(color: menu),
        menuTheme: MenuThemeData(
          style: (theme.menuTheme.style ?? const MenuStyle()).copyWith(
            backgroundColor: WidgetStatePropertyAll(menu),
            side: WidgetStatePropertyAll(edge),
          ),
        ),
      ),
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
    if (look?.glass != true) return child;
    return ColoredBox(
      color: Color.alphaBlend(
        look!.accent.withValues(alpha: .04 + .14 * look.strength),
        ColorScheme.of(context).surface,
      ),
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
  const LookPicker({
    super.key,
    required this.design,
    required this.glass,
    required this.onDesign,
    required this.onGlass,
    required this.strength,
    required this.onStrength,
    required this.pickColor,
  });

  @override
  Widget build(BuildContext context) {
    final current = accentOfDesign(design);
    final world = ColorWorld.of(design);
    final own = world == null && !accents.any((e) => e.$2 == current);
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
                world: e,
                selected: e == world,
                onTap: () => onDesign(e.design),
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
                world == null && color == current,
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

/// One [ColorWorld], each colour as large as it is used.
class _WorldTile extends StatelessWidget {
  final ColorWorld world;
  final bool selected;
  final VoidCallback onTap;
  const _WorldTile({
    required this.world,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = ColorScheme.of(context);
    return Semantics(
      button: true,
      selected: selected,
      label: 'Farbwelt ${world.label}',
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        color: world.main,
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
                      world.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
                SizedBox(
                  height: 26,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(flex: 3, child: ColoredBox(color: world.paper)),
                      Expanded(child: ColoredBox(color: world.accent)),
                    ],
                  ),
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
