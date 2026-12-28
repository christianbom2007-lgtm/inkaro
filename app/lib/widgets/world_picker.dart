import 'dart:math';

import 'package:butterfly/models/kit.dart';
import 'package:butterfly/services/worlds.dart';
import 'package:butterfly/theme.dart';
import 'package:butterfly/widgets/motion.dart';
import 'package:butterfly/widgets/symbol.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Sixty worlds of colours, but only one group of them at a time.
class WorldPicker extends StatefulWidget {
  final String design;
  final ValueChanged<String> onDesign;
  final Future<Trio?> Function(Trio start) pickTrio;

  /// Null where a world of the seasons makes no sense.
  final bool? seasons;
  final ValueChanged<bool>? onSeasons;
  const WorldPicker({
    super.key,
    required this.design,
    required this.onDesign,
    required this.pickTrio,
    this.seasons,
    this.onSeasons,
  });

  @override
  State<WorldPicker> createState() => _WorldPickerState();
}

class _WorldPickerState extends State<WorldPicker> {
  /// Null stands for the ones somebody likes.
  late Mood? _mood = ColorWorld.of(widget.design)?.mood ?? Mood.calm;
  final _search = TextEditingController();
  final _random = Random();
  int _turns = 0;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _surprise() {
    HapticFeedback.lightImpact();
    setState(() => _turns++);
    widget.onDesign(Trio.surprise(_random).design);
  }

  Future<void> _mix() async {
    final chosen = await widget.pickTrio(
      Trio.of(widget.design) ?? ColorWorld.velvet.trio,
    );
    if (chosen != null) widget.onDesign(chosen.design);
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: Worlds.liked,
    builder: (context, liked, _) {
      final words = _search.text.trim().toLowerCase();
      final own =
          ColorWorld.of(widget.design) == null && Trio.of(widget.design) != null
          ? widget.design
          : null;
      final shown = [
        if (words.isNotEmpty)
          for (final e in ColorWorld.values)
            if ('${e.label} ${e.mood.label}'.toLowerCase().contains(words))
              e.design,
        if (words.isEmpty && _mood == null) ...liked,
        if (words.isEmpty && _mood != null)
          for (final e in ColorWorld.values)
            if (e.mood == _mood) e.design,
      ];
      // An own mixture stands in front, wherever somebody looks.
      if (own != null && words.isEmpty && !shown.contains(own)) {
        shown.insert(0, own);
      }
      final seasons = widget.seasons ?? false;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final mood in [...Mood.values, null])
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      avatar: mood != null
                          ? null
                          : const PhosphorIcon(PhosphorIconsLight.heart),
                      label: Text(mood?.label ?? 'Favoriten'),
                      selected: words.isEmpty && _mood == mood,
                      onSelected: (_) => setState(() {
                        _search.clear();
                        _mood = mood;
                      }),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          AnimatedSize(
            duration: motion(context, 220),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topLeft,
            child: AnimatedOpacity(
              // The seasons choose now, so the tiles step back.
              opacity: seasons ? .45 : 1,
              duration: motion(context, 200),
              child: shown.isEmpty
                  ? SizedBox(
                      width: double.infinity,
                      height: 76,
                      child: Center(
                        child: Text(
                          words.isEmpty
                              ? 'Tippe bei einer Farbwelt auf das Herz.'
                              : 'Keine Farbwelt heißt so.',
                        ),
                      ),
                    )
                  : Wrap(
                      spacing: 12,
                      runSpacing: 12,
                      children: [
                        for (final design in shown)
                          WorldTile(
                            key: ValueKey(design),
                            label: ColorWorld.of(design)?.label ?? 'Eigene',
                            trio: Trio.of(design)!,
                            selected: !seasons && design == widget.design,
                            liked: liked.contains(design),
                            onLike: () =>
                                Worlds.like(design, !liked.contains(design)),
                            onTap: () {
                              if (seasons) widget.onSeasons?.call(false);
                              widget.onDesign(design);
                            },
                          ),
                      ],
                    ),
            ),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              FilledButton.tonalIcon(
                onPressed: seasons ? null : _surprise,
                icon: AnimatedRotation(
                  turns: _turns / 2,
                  duration: motion(context, 420),
                  curve: Curves.easeOutBack,
                  child: const PhosphorIcon(PhosphorIconsLight.diceFive),
                ),
                label: const Text('Überrasch mich'),
              ),
              OutlinedButton.icon(
                onPressed: seasons ? null : _mix,
                icon: const PhosphorIcon(PhosphorIconsLight.palette),
                label: const Text('Selbst mischen'),
              ),
              SizedBox(
                width: 224,
                child: TextField(
                  controller: _search,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(vertical: 10),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(20),
                    ),
                    hintText: 'Farbwelt suchen',
                    prefixIcon: const PhosphorIcon(
                      PhosphorIconsLight.magnifyingGlass,
                    ),
                    suffixIcon: _search.text.isEmpty
                        ? null
                        : IconButton(
                            tooltip: 'Suche leeren',
                            icon: const PhosphorIcon(PhosphorIconsLight.x),
                            onPressed: () => setState(_search.clear),
                          ),
                  ),
                ),
              ),
            ],
          ),
          if (widget.onSeasons case final onSeasons?)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Mit den Jahreszeiten'),
              subtitle: Text(
                'Die Farben wechseln von selbst, jetzt '
                '„${ColorWorld.ofSeason(DateTime.now()).label}“',
              ),
              value: seasons,
              onChanged: onSeasons,
            ),
        ],
      );
    },
  );
}

/// Three colours, each as large as it is used.
class WorldTile extends StatelessWidget {
  final String label;
  final Trio trio;
  final bool selected, liked;
  final VoidCallback onTap;
  final VoidCallback? onLike;
  const WorldTile({
    super.key,
    required this.label,
    required this.trio,
    required this.selected,
    this.liked = false,
    required this.onTap,
    this.onLike,
  });

  @override
  Widget build(BuildContext context) {
    final colors = ColorScheme.of(context);
    final ink = readableOn(trio.main, Colors.white, least: 4.5);
    return Press(
      child: Material(
        color: trio.main,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
            color: selected ? colors.onSurface : colors.outlineVariant,
            width: selected ? 3 : 1,
          ),
        ),
        child: SizedBox(
          width: 136,
          height: 80,
          child: Stack(
            fit: StackFit.expand,
            children: [
              Semantics(
                button: true,
                selected: selected,
                label: 'Farbwelt $label',
                excludeSemantics: true,
                onTap: onTap,
                child: InkWell(
                  onTap: onTap,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        child: Padding(
                          padding: EdgeInsets.fromLTRB(
                            12,
                            9,
                            onLike == null ? 8 : 34,
                            0,
                          ),
                          child: Text(
                            label,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: ink,
                              height: 1.1,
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
                            Expanded(
                              flex: 3,
                              child: ColoredBox(color: trio.paper),
                            ),
                            Expanded(child: ColoredBox(color: trio.accent)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (onLike case final onLike?)
                Positioned(
                  top: 0,
                  right: 0,
                  child: Semantics(
                    button: true,
                    toggled: liked,
                    label: '$label als Favorit',
                    excludeSemantics: true,
                    onTap: onLike,
                    child: InkResponse(
                      radius: 20,
                      onTap: onLike,
                      child: SizedBox.square(
                        dimension: 40,
                        child: Center(
                          child: TweenAnimationBuilder(
                            // Pops when it is liked and just goes when not.
                            key: ValueKey(liked),
                            tween: Tween(begin: liked ? .3 : 1.0, end: 1.0),
                            duration: motion(context, 420),
                            curve: Curves.elasticOut,
                            builder: (_, scale, child) =>
                                Transform.scale(scale: scale, child: child),
                            child: PhosphorIcon(
                              liked
                                  ? PhosphorIconsFill.heart
                                  : PhosphorIconsLight.heart,
                              size: 18,
                              color: liked
                                  ? trio.accent
                                  : ink.withValues(alpha: .75),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
