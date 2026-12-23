import 'dart:math';

import 'package:butterfly/cubits/settings.dart';
import 'package:butterfly/models/kit.dart';
import 'package:butterfly/models/kit_presets.dart';
import 'package:butterfly/widgets/bars.dart';
import 'package:butterfly/widgets/look.dart';
import 'package:butterfly/widgets/motion.dart';
import 'package:butterfly/widgets/symbol.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

/// The bars that somebody can put elsewhere.
enum MovableBar {
  tools('Werkzeuge'),
  colors('Farben'),
  quick('Favoriten');

  final String label;
  const MovableBar(this.label);

  /// The present middle as a part of the screen. For a bar at an edge it is
  /// close to where it is drawn.
  Offset placeIn(ButterflySettings settings) {
    final kit = settings.kit;
    Offset at((double, double) place) => Offset(place.$1, place.$2);
    final part = kit.align?.part;
    return switch (this) {
      .tools => switch (settings.dock) {
        null => at(kit.place!),
        .left => Offset(0, part ?? .5),
        .right => Offset(1, part ?? .5),
        .bottom => Offset(part ?? .5, 1),
        .top => Offset(part ?? .5, 0),
        .inline => Offset(part ?? 1, 0),
      },
      .colors => switch (settings.colorsDock) {
        null => at(kit.colorsPlace!),
        .top => const Offset(.5, 0),
        .bottom => const Offset(.5, 1),
      },
      .quick => at(
        kit.quickPlace ?? (settings.dock == ToolbarPosition.left ? 1 : 0, .5),
      ),
    };
  }

  String describe(ButterflySettings settings) {
    final kit = settings.kit;
    return switch (this) {
      .tools => switch (settings.dock) {
        null => 'Frei auf dem Blatt',
        .left => 'Links, ${_along(kit.align, true)}',
        .right => 'Rechts, ${_along(kit.align, true)}',
        .bottom => 'Unten, ${_along(kit.align, false)}',
        .top => 'Oben, ${_along(kit.align, false)}',
        .inline => 'Oben, ${_along(kit.align ?? .end, false)}',
      },
      .colors => switch (settings.colorsDock) {
        null => 'Frei auf dem Blatt',
        .top => 'Oben bei den Werkzeugen',
        .bottom => 'Unten in der Mitte',
      },
      .quick => 'Frei auf dem Blatt',
    };
  }

  static String _along(BarAlign? align, bool upright) => switch (align) {
    .start => upright ? 'am oberen Ende' : 'am linken Ende',
    .end => upright ? 'am unteren Ende' : 'am rechten Ende',
    _ => 'in der Mitte',
  };

  /// [at] goes from 0 to 1 in both directions.
  Future<void> put(SettingsCubit cubit, Offset at) {
    final spot = (at.dx.clamp(0.0, 1.0), at.dy.clamp(0.0, 1.0));
    return switch (this) {
      // As if it had been dragged there on a screen of this size.
      .tools => dropBar(
        cubit,
        Offset(spot.$1 * _screen.width, spot.$2 * _screen.height),
        _screen,
      ),
      .colors =>
        spot.$2 < .16 || spot.$2 > .84
            ? cubit.changeOptionsPanelPosition(spot.$2 < .5 ? .top : .bottom)
            : cubit.changeKit((kit) => kit.copyWith(colorsPlace: () => spot)),
      .quick => cubit.changeKit((kit) => kit.copyWith(quickPlace: () => spot)),
    };
  }

  static const _screen = Size(960, 600);
}

/// The handle of the bar with the colours while it floats.
class ColorsHandle extends StatelessWidget {
  final double extent;
  const ColorsHandle({super.key, required this.extent});

  @override
  Widget build(BuildContext context) => BarHandle(
    direction: Axis.horizontal,
    edges: false,
    onDrop: (middle, size) => MovableBar.colors.put(
      context.read<SettingsCubit>(),
      Offset(middle.dx / size.width, middle.dy / size.height),
    ),
    child: Tooltip(
      message: 'Ziehen: verschieben. Tippen: Platz wählen.',
      child: Builder(
        builder: (context) => InkWell(
          onTap: () => showBars(context, MovableBar.colors),
          child: HandleDots(direction: Axis.horizontal, extent: extent),
        ),
      ),
    ),
  );
}

/// Opens the places of the bars, growing out of what was tapped.
Future<void> showBars(
  BuildContext context, [
  MovableBar bar = MovableBar.tools,
]) {
  final navigator = Navigator.of(context);
  final area = navigator.context.findRenderObject()! as RenderBox;
  final box = context.findRenderObject()! as RenderBox;
  final source = box.localToGlobal(Offset.zero, ancestor: area) & box.size;
  final from = Alignment(
    (source.center.dx / area.size.width * 2 - 1).clamp(-1, 1),
    (source.center.dy / area.size.height * 2 - 1).clamp(-1, 1),
  );
  return showGeneralDialog(
    context: context,
    barrierDismissible: true,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    // The bars stay visible, because they move at once.
    barrierColor: Colors.transparent,
    transitionDuration: motion(context, 220),
    transitionBuilder: (context, animation, _, child) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
        reverseCurve: Curves.easeInCubic,
      );
      return FadeTransition(
        opacity: curved,
        child: ScaleTransition(
          alignment: from,
          scale: Tween(begin: .6, end: 1.0).animate(curved),
          child: child,
        ),
      );
    },
    pageBuilder: (context, _, _) => SafeArea(
      minimum: const EdgeInsets.all(76),
      child: Align(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 380),
          child: MenuGround(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 12, 12, 16),
              child: Column(
                mainAxisSize: .min,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Leisten',
                          style: TextTheme.of(context).titleLarge,
                        ),
                      ),
                      IconButton(
                        tooltip: MaterialLocalizations.of(context)
                            .closeButtonTooltip,
                        icon: const PhosphorIcon(PhosphorIconsLight.x),
                        onPressed: () => Navigator.pop(context),
                      ),
                    ],
                  ),
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: BarsArranger(
                      bar: bar,
                      onFold: () => Navigator.pop(context),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// The screen in small: a bar goes where it is tapped or dragged to.
class BarsArranger extends StatefulWidget {
  final MovableBar bar;

  /// Called after the tools were folded. Without it there is no such button.
  final VoidCallback? onFold;
  const BarsArranger({super.key, this.bar = MovableBar.tools, this.onFold});

  @override
  State<BarsArranger> createState() => _BarsArrangerState();
}

class _BarsArrangerState extends State<BarsArranger> {
  late MovableBar _bar = widget.bar;
  int _refused = 0;

  /// The spot under the finger while it is on the picture.
  Offset? _held;

  void _hold(Offset at, Size size) {
    if (context.read<SettingsCubit>().state.kit.locked) return;
    setState(
      () => _held = Offset(
        (at.dx / size.width).clamp(0, 1),
        (at.dy / size.height).clamp(0, 1),
      ),
    );
  }

  Future<void> _drop() async {
    final held = _held;
    final cubit = context.read<SettingsCubit>();
    if (cubit.state.kit.locked) {
      HapticFeedback.heavyImpact();
      setState(() => _refused++);
      return;
    }
    if (held == null) return;
    setState(() => _held = null);
    HapticFeedback.selectionClick();
    await _bar.put(cubit, held);
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsCubit>().state;
    final cubit = context.read<SettingsCubit>();
    final kit = settings.kit, colors = ColorScheme.of(context);
    final bars = [
      for (final bar in MovableBar.values)
        if (bar != MovableBar.quick || kit.quick.isNotEmpty) bar,
    ];
    if (!bars.contains(_bar)) _bar = MovableBar.tools;
    return Column(
      mainAxisSize: .min,
      crossAxisAlignment: .stretch,
      children: [
        SegmentedButton<MovableBar>(
          showSelectedIcon: false,
          segments: [
            for (final bar in bars)
              ButtonSegment(value: bar, label: Text(bar.label)),
          ],
          selected: {_bar},
          onSelectionChanged: (value) => setState(() => _bar = value.single),
        ),
        const SizedBox(height: 12),
        AspectRatio(
          aspectRatio: 16 / 10,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: LayoutBuilder(
              builder: (context, box) {
                final size = box.biggest;
                return Semantics(
                  label: '${_bar.label}: ${_bar.describe(settings)}',
                  child: MouseRegion(
                    cursor: kit.locked
                        ? SystemMouseCursors.forbidden
                        : SystemMouseCursors.click,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTapDown: (e) => _hold(e.localPosition, size),
                      onTapUp: (_) => _drop(),
                      onPanStart: (e) => _hold(e.localPosition, size),
                      onPanUpdate: (e) => _hold(e.localPosition, size),
                      onPanEnd: (_) => _drop(),
                      onPanCancel: () => setState(() => _held = null),
                      child: Stack(
                        fit: .expand,
                        children: [
                          AnimatedOpacity(
                            opacity: kit.locked ? .5 : 1,
                            duration: motion(context, 180),
                            child: CustomPaint(
                              painter: KitPainter(
                                kit: kit,
                                position: settings.toolbarPosition,
                                panel: settings.optionsPanelPosition,
                                glass: settings.hasFlag(glassFlag),
                                colors: colors,
                                shrink: 1200 / size.width,
                              ),
                            ),
                          ),
                          if (kit.locked)
                            Center(
                              child: PhosphorIcon(
                                PhosphorIconsFill.lockSimple,
                                size: 32,
                                color: colors.onSurface,
                              ),
                            )
                          else
                            TweenAnimationBuilder<Offset>(
                              tween: Tween(
                                end: _held ?? _bar.placeIn(settings),
                              ),
                              duration: motion(
                                context,
                                _held == null ? 260 : 60,
                              ),
                              curve: _held == null
                                  ? Curves.easeOutBack
                                  : Curves.linear,
                              builder: (context, at, _) => CustomPaint(
                                painter: _PlacesPainter(
                                  bar: _bar,
                                  at: at,
                                  held: _held != null,
                                  color: colors.primary,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          kit.locked ? 'Festgesetzt' : _bar.describe(settings),
          style: TextTheme.of(context).titleSmall,
        ),
        Text(
          kit.locked
              ? 'Zum Verschieben erst lösen.'
              : 'Tippe oder ziehe im Bild dorthin, wo sie liegen soll.',
          style: TextTheme.of(context).bodySmall,
        ),
        const SizedBox(height: 4),
        Shake(
          trigger: _refused == 0 ? null : _refused,
          child: SwitchListTile(
            contentPadding: EdgeInsets.zero,
            secondary: PhosphorIcon(
              kit.locked
                  ? PhosphorIconsFill.lockSimple
                  : PhosphorIconsLight.lockSimpleOpen,
            ),
            title: const Text('Leisten festsetzen'),
            subtitle: const Text('Nichts verrutscht mehr aus Versehen'),
            value: kit.locked,
            onChanged: (value) =>
                cubit.changeKit((kit) => kit.copyWith(locked: value)),
          ),
        ),
        Wrap(
          spacing: 8,
          children: [
            if (_bar == MovableBar.tools && kit.place != null && !kit.locked)
              TextButton.icon(
                icon: const PhosphorIcon(PhosphorIconsLight.arrowClockwise),
                label: Text(kit.upright ? 'Quer legen' : 'Hochkant stellen'),
                onPressed: () => cubit.changeKit(
                  (kit) => kit.copyWith(upright: !kit.upright),
                ),
              ),
            if (widget.onFold case final onFold?
                when _bar == MovableBar.tools && !kit.folded)
              TextButton.icon(
                icon: const PhosphorIcon(PhosphorIconsLight.arrowsInSimple),
                label: const Text('Einklappen'),
                onPressed: () {
                  onFold();
                  cubit.changeKit(
                    (kit) => kit.copyWith(folded: true),
                    remember: false,
                  );
                },
              ),
            if (!kit.locked)
              TextButton.icon(
                icon: const PhosphorIcon(
                  PhosphorIconsLight.arrowCounterClockwise,
                ),
                label: const Text('Ursprüngliche Plätze'),
                onPressed: () => cubit.changeKit(
                  (kit) => kit.copyWith(
                    place: () => null,
                    align: () => null,
                    colorsPlace: () => null,
                    quickPlace: () => null,
                    upright: false,
                  ),
                  position: ToolbarPosition.right,
                  panel: OptionsPanelPosition.top,
                ),
              ),
          ],
        ),
      ],
    );
  }
}

/// Where a bar may rest, and the spot of the one that is being moved.
class _PlacesPainter extends CustomPainter {
  final MovableBar bar;
  final Offset at;
  final bool held;
  final Color color;
  const _PlacesPainter({
    required this.bar,
    required this.at,
    required this.held,
    required this.color,
  });

  static const _edge = 12.0;

  Offset _inside(Offset part, Size size) => Offset(
    _edge + part.dx * (size.width - 2 * _edge),
    _edge + part.dy * (size.height - 2 * _edge),
  );

  @override
  void paint(Canvas canvas, Size size) {
    final spots = switch (bar) {
      .tools => [
        for (final part in const [.0, .5, 1.0]) ...[
          Offset(part, 0),
          Offset(part, 1),
        ],
        for (final part in const [.18, .5, .82]) ...[
          Offset(0, part),
          Offset(1, part),
        ],
      ],
      .colors => const [Offset(.5, 0), Offset(.5, 1)],
      .quick => const <Offset>[],
    };
    final quiet = Paint()..color = color.withValues(alpha: held ? .7 : .35);
    for (final spot in spots) {
      canvas.drawCircle(_inside(spot, size), 3, quiet);
    }
    final middle = _inside(at, size), radius = held ? 13.0 : 10.0;
    canvas
      ..drawCircle(
        middle,
        radius + 4,
        Paint()..color = color.withValues(alpha: .25),
      )
      ..drawCircle(middle, radius, Paint()..color = color);
    final arrow = Paint()
      ..color = color.computeLuminance() > .4 ? Colors.black : Colors.white
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < 4; i++) {
      final way = Offset.fromDirection(i * pi / 2, radius * .55);
      final side = Offset.fromDirection(i * pi / 2 + pi * .75, radius * .28);
      final other = Offset.fromDirection(i * pi / 2 - pi * .75, radius * .28);
      canvas
        ..drawLine(middle, middle + way, arrow)
        ..drawLine(middle + way, middle + way + side, arrow)
        ..drawLine(middle + way, middle + way + other, arrow);
    }
  }

  @override
  bool shouldRepaint(_PlacesPainter old) =>
      old.at != at || old.bar != bar || old.held != held || old.color != color;
}
