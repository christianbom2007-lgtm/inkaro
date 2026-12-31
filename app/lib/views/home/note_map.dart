import 'dart:async';
import 'dart:math';

import 'package:butterfly/services/folder_looks.dart';
import 'package:butterfly/services/note_map.dart';
import 'package:butterfly/widgets/feel.dart';
import 'package:butterfly/widgets/look.dart';
import 'package:butterfly/widgets/motion.dart';
import 'package:butterfly/widgets/symbol.dart';
import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart' hide TextDirection;
import 'package:material_ui/material_ui.dart';

/// All notes as a sky full of stars. Links between them are lines, folders are
/// galaxies.
class NoteMap extends StatefulWidget {
  final Future<List<NoteStar>> stars;
  final ValueChanged<String> onOpen;

  /// The picture of a notebook for the preview.
  final Future<Uint8List?> Function(String path)? pictureOf;

  /// Connects two notebooks, or parts them again. Null where nothing can be
  /// written.
  final Future<void> Function(String from, String to, bool connect)? onConnect;
  final ValueChanged<String>? onTags;

  /// Pairs that were turned down before, see [pairOf].
  final Set<String> refused;
  final ValueChanged<String>? onRefuse;

  const NoteMap({
    super.key,
    required this.stars,
    required this.onOpen,
    this.pictureOf,
    this.onConnect,
    this.onTags,
    this.refused = const {},
    this.onRefuse,
  });

  @override
  State<NoteMap> createState() => _NoteMapState();
}

class _NoteMapState extends State<NoteMap> with TickerProviderStateMixin {
  final _view = TransformationController();
  late final _rise = AnimationController(vsync: this);
  late final _time = AnimationController(vsync: this, value: 1);
  Sky? _sky;
  Size? _fitted;

  /// The star under the mouse, and the one whose card is open.
  int? _hovered, _chosen;

  /// Where a new line begins, and the point it leads to while it is drawn.
  int? _from, _target;
  Offset? _pull;
  bool _joining = false, _suggests = false, _travels = false;
  String? _tag;
  Future<Uint8List?>? _picture;

  /// How much larger each star may get without touching the next one.
  List<double> _room = const [];
  List<Suggestion> _suggestions = const [];

  /// The first day and today, as far as the notes know when they began.
  (DateTime, DateTime)? _span;

  @override
  void initState() {
    super.initState();
    _time.addListener(() => setState(() {}));
    _arrange();
  }

  @override
  void didUpdateWidget(NoteMap old) {
    super.didUpdateWidget(old);
    if (!identical(old.stars, widget.stars)) {
      _arrange();
    } else if (!setEquals(old.refused, widget.refused)) {
      _suggest();
    }
  }

  void _suggest() => _suggestions = _sky == null || widget.onConnect == null
      ? const []
      : suggestLines(_sky!, refused: widget.refused);

  Future<void> _arrange() async {
    final wanted = widget.stars;
    final stars = await wanted;
    final before = _sky;
    final renewed = before == null ? null : renewSky(before, stars);
    final Sky sky =
        renewed ??
        (stars.length < 60
            ? arrangeSky(stars)
            : await compute(arrangeSky, stars));
    if (!mounted || !identical(wanted, widget.stars)) return;
    setState(() {
      _sky = sky;
      _suggest();
      if (renewed != null) return;
      _room = [
        for (final (index, place) in sky.places.indexed)
          max(
            1,
            [
                  400.0,
                  for (final (other, to) in sky.places.indexed)
                    if (other != index) place.distanceTo(to),
                ].reduce(min) /
                140,
          ),
      ];
      final days = sky.stars.map((e) => e.created).nonNulls.toList()..sort();
      final now = DateTime.now();
      _span = days.length > 2 && now.difference(days.first).inDays > 0
          ? (days.first, now)
          : null;
      _hovered = _chosen = _from = _target = null;
      _pull = null;
      _joining = false;
      _fitted = null;
    });
    if (before != null) return;
    final time = motion(context, 1100);
    if (time == Duration.zero) {
      _rise.value = 1;
    } else {
      _rise
        ..duration = time
        ..forward();
    }
  }

  @override
  void dispose() {
    _view.dispose();
    _rise.dispose();
    _time.dispose();
    super.dispose();
  }

  void _fit(Size room, Sky sky) {
    if (_fitted == room || room.isEmpty) return;
    _fitted = room;
    final scale = min(
      1.2,
      min(room.width / sky.width, room.height / sky.height),
    );
    _view.value = Matrix4.identity()
      ..translateByDouble(
        (room.width - sky.width * scale) / 2,
        (room.height - sky.height * scale) / 2,
        0,
        1,
      )
      ..scaleByDouble(scale, scale, 1, 1);
  }

  /// Far away the names keep their size on the screen as long as there is room.
  double _growth(int index) =>
      (1 / _view.value.entry(0, 0)).clamp(1, _room[index]).toDouble();

  static double _sizeOf(NoteStar star) =>
      5 + 3.2 * min(4, log(star.pages.toDouble()) + .4);

  /// The day the slider stands on. Null for today.
  DateTime? get _day {
    final span = _span;
    if (span == null || !_travels || _time.value == 1) return null;
    final (first, last) = span;
    return first.add(last.difference(first) * _time.value);
  }

  bool _isThere(NoteStar star, DateTime? day) =>
      day == null || star.created == null || !star.created!.isAfter(day);

  /// Moves the star out from under its card, if it lies there.
  void _reveal(int index) {
    final room = _fitted, sky = _sky!;
    if (room == null) return;
    final wide = room.width >= _wide;
    final free = wide
        ? Rect.fromLTRB(70, 40, room.width - 370, room.height - 60)
        : Rect.fromLTRB(60, 40, room.width - 60, room.height * .38);
    final place = Offset(sky.places[index].x, sky.places[index].y);
    final at = MatrixUtils.transformPoint(_view.value, place);
    if (free.isEmpty || free.contains(at)) return;
    final to = Offset(
      at.dx.clamp(free.left, free.right),
      at.dy.clamp(free.top, free.bottom),
    );
    final move = to - at;
    _view.value = Matrix4.translationValues(move.dx, move.dy, 0)
      ..multiply(_view.value);
  }

  /// From this width on the preview stands beside the sky.
  static const _wide = 640.0;

  void _choose(int? index) => setState(() {
    if (index != null) _reveal(index);
    if (_chosen != index) {
      _picture = index == null
          ? null
          : widget.pictureOf?.call(_sky!.stars[index].path);
    }
    _chosen = index;
    _joining = false;
  });

  void _tap(int index) {
    final from = _chosen;
    if (_joining && from != null) {
      if (from != index) _connect(from, index);
      return setState(() => _joining = false);
    }
    // The second tap opens it.
    if (from == index) return widget.onOpen(_sky!.stars[index].path);
    _choose(index);
  }

  void _connect(int a, int b, [bool connect = true]) {
    final sky = _sky!;
    if (connect && sky.neighbours(a).contains(b)) return;
    unawaited(
      widget.onConnect?.call(sky.stars[a].path, sky.stars[b].path, connect),
    );
  }

  void _pullTo(Offset point) {
    final sky = _sky!;
    // A finger is not exact, and far away the stars stand close together.
    var nearest = 44 / _view.value.entry(0, 0);
    int? target;
    for (final (index, place) in sky.places.indexed) {
      final distance = (Offset(place.x, place.y) - point).distance;
      if (index == _from ||
          distance > nearest ||
          !_isThere(sky.stars[index], _day)) {
        continue;
      }
      nearest = distance;
      target = index;
    }
    setState(() {
      _pull = point;
      _target = target;
    });
  }

  void _letGo() {
    final from = _from, target = _target;
    setState(() {
      _from = _target = null;
      _pull = null;
    });
    if (from != null && target != null) _connect(from, target);
  }

  void _play() {
    if (_time.isAnimating) return _time.stop();
    _time
      ..duration = const Duration(seconds: 8)
      ..forward(from: _time.value == 1 ? 0 : _time.value);
  }

  Color _colorOf(ColorScheme colors, List<String> galaxies, String folder) {
    if (folder.isEmpty) return colors.primary;
    // What was chosen for a folder also holds for those in it.
    for (var path = folder; ; path = path.substring(0, path.lastIndexOf('/'))) {
      if (FolderLooks.of(path).color?.color case final color?) return color;
      if (!path.contains('/')) break;
    }
    final own = HSLColor.fromColor(colors.primary);
    return own
        .withHue(
          (own.hue + 47 * galaxies.indexOf(folder.split('/').first)) % 360,
        )
        .withSaturation(max(.45, own.saturation))
        .toColor();
  }

  @override
  Widget build(BuildContext context) {
    final sky = _sky;
    if (sky == null) return const Loading();
    if (sky.stars.isEmpty) {
      return const Center(
        child: Text('Mit der ersten Notiz geht hier ein Stern auf.'),
      );
    }
    final colors = ColorScheme.of(context);
    final galaxies = {for (final star in sky.stars) star.galaxy}.toList();
    Color colorOf(String folder) => _colorOf(colors, galaxies, folder);
    final day = _day;
    final shown = [for (final star in sky.stars) _isThere(star, day)];
    final lit = _from ?? _hovered ?? _chosen;
    final tag = _tag?.toLowerCase();
    final near = _joining
        ? null
        : lit != null
        ? {lit, ...sky.neighbours(lit), ?_target}
        : tag != null
        ? {
            for (final (index, star) in sky.stars.indexed)
              if (star.tags.any((e) => e.toLowerCase() == tag)) index,
          }
        : null;
    final chosen = _chosen;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _tools(sky),
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final room = constraints.biggest;
              _fit(room, sky);
              final wide = room.width >= _wide;
              return Stack(
                children: [
                  Positioned.fill(
                    child: ClipRect(
                      child: InteractiveViewer(
                        transformationController: _view,
                        constrained: false,
                        boundaryMargin: const EdgeInsets.all(400),
                        minScale: .08,
                        maxScale: 4,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => _choose(null),
                          child: SizedBox(
                            width: sky.width,
                            height: sky.height,
                            child: Stack(
                              clipBehavior: Clip.none,
                              children: [
                                Positioned.fill(
                                  child: RepaintBoundary(
                                    child: CustomPaint(
                                      painter: _SkyPainter(
                                        sky,
                                        _rise,
                                        _view,
                                        growth: _growth,
                                        shown: shown,
                                        lit: lit,
                                        near: near,
                                        pull: _pull,
                                        target: _target,
                                        suggestions: _suggests
                                            ? _suggestions
                                            : const [],
                                        colors: colors,
                                        style: TextTheme.of(context)
                                            .titleLarge!,
                                        colorOf: colorOf,
                                      ),
                                    ),
                                  ),
                                ),
                                for (final (index, star) in sky.stars.indexed)
                                  if (shown[index])
                                    _placed(sky, index, star, near),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (_suggests && _suggestions.isNotEmpty)
                    Positioned(
                      left: 12,
                      top: 8,
                      width: min(320, room.width - 24),
                      child: _list(sky, room.height * (wide ? .8 : .45)),
                    ),
                  if (chosen != null)
                    Positioned(
                      right: 12,
                      left: wide ? null : 12,
                      top: wide ? 8 : null,
                      bottom: wide ? null : 8,
                      width: wide ? 288 : null,
                      child: _StarCard(
                        key: ValueKey(sky.stars[chosen].path),
                        sky: sky,
                        index: chosen,
                        picture: _picture,
                        height: wide ? room.height - 16 : room.height * .6,
                        wide: wide,
                        joining: _joining,
                        onOpen: () => widget.onOpen(sky.stars[chosen].path),
                        onClose: () => _choose(null),
                        onTags: widget.onTags == null
                            ? null
                            : () => widget.onTags!(sky.stars[chosen].path),
                        onJoin: widget.onConnect == null
                            ? null
                            : () => setState(() => _joining = !_joining),
                        onPart: widget.onConnect == null
                            ? null
                            : (other) => _connect(chosen, other, false),
                        onChosen: _choose,
                      ),
                    ),
                ],
              );
            },
          ),
        ),
        if (_travels && _span != null) _slider(sky, shown),
        Padding(
          padding: const EdgeInsets.fromLTRB(28, 8, 28, 16),
          child: Text(
            _joining
                ? 'Tippe jetzt auf die Notiz, die dazugehört.'
                : widget.onConnect == null
                ? 'Tippe auf einen Stern für die Vorschau, noch einmal zum '
                      'Öffnen.'
                : 'Tippe auf einen Stern für die Vorschau, noch einmal zum '
                      'Öffnen. Halte ihn gedrückt und ziehe zu einem anderen, '
                      'um beide zu verbinden.',
            textAlign: TextAlign.center,
            style: TextStyle(color: colors.onSurfaceVariant),
          ),
        ),
      ],
    );
  }

  Widget _placed(Sky sky, int index, NoteStar star, Set<int>? near) {
    final corner = Offset(sky.places[index].x - 70, sky.places[index].y - 28);
    const middle = Offset(70, 28);
    return Positioned(
      key: ValueKey(star.path),
      left: corner.dx,
      top: corner.dy,
      width: 140,
      child: ListenableBuilder(
        listenable: _view,
        builder: (context, child) => Transform.scale(
          scale: _growth(index),
          alignment: Alignment.topLeft,
          origin: middle,
          child: child,
        ),
        child: _Star(
          star: star,
          faded: near != null && !near.contains(index),
          rise: _rise,
          start: index / sky.stars.length * .6,
          onHover: (on) => setState(
            () => _hovered = on
                ? index
                : _hovered == index
                ? null
                : _hovered,
          ),
          onTap: () => _tap(index),
          onOpen: () => widget.onOpen(star.path),
          onPullStart: () => setState(() {
            _from = index;
            _joining = false;
          }),
          onPull: widget.onConnect == null
              ? null
              : (point) => _pullTo(
                  corner + middle + (point - middle) * _growth(index),
                ),
          onPullEnd: _letGo,
        ),
      ),
    );
  }

  /// What can be shown on the map. Nothing of it is there without a use.
  Widget _tools(Sky sky) {
    final tags = <String, String>{}, count = <String, int>{};
    for (final star in sky.stars) {
      for (final tag in star.tags) {
        tags.putIfAbsent(tag.toLowerCase(), () => tag);
        count.update(tag.toLowerCase(), (e) => e + 1, ifAbsent: () => 1);
      }
    }
    final names = tags.keys.toList()
      ..sort((a, b) {
        final more = count[b]!.compareTo(count[a]!);
        return more == 0 ? a.compareTo(b) : more;
      });
    final chips = [
      if (_span != null)
        FilterChip(
          avatar: const PhosphorIcon(PhosphorIconsLight.clock),
          label: const Text('Zeitreise'),
          selected: _travels,
          showCheckmark: false,
          onSelected: (on) {
            _travels = on;
            _time
              ..stop()
              ..value = 1;
            setState(() {});
          },
        ),
      if (_suggestions.isNotEmpty)
        FilterChip(
          avatar: const PhosphorIcon(PhosphorIconsLight.sparkle),
          label: Text(
            _suggestions.length == 1
                ? '1 Vorschlag'
                : '${_suggestions.length} Vorschläge',
          ),
          selected: _suggests,
          showCheckmark: false,
          onSelected: (on) => setState(() => _suggests = on),
        ),
      for (final name in names.take(20))
        FilterChip(
          label: Text('#${tags[name]}'),
          selected: _tag?.toLowerCase() == name,
          showCheckmark: false,
          onSelected: (on) => setState(() => _tag = on ? tags[name] : null),
        ),
    ];
    if (chips.isEmpty) return const SizedBox.shrink();
    return SizedBox(
      height: 48,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 28),
        itemCount: chips.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (_, index) => Center(child: chips[index]),
      ),
    );
  }

  Widget _slider(Sky sky, List<bool> shown) {
    final (first, last) = _span!;
    final day = _day ?? last;
    final count = shown.where((e) => e).length;
    final text =
        '${DateFormat('dd.MM.yyyy').format(day)}, '
        '${count == 1 ? '1 Notiz' : '$count Notizen'}';
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Row(
        children: [
          IconButton(
            icon: PhosphorIcon(
              _time.isAnimating
                  ? PhosphorIconsLight.pause
                  : PhosphorIconsLight.play,
            ),
            tooltip: _time.isAnimating ? 'Anhalten' : 'Abspielen',
            onPressed: () => setState(_play),
          ),
          Expanded(
            child: Slider(
              value: _time.value,
              semanticFormatterCallback: (_) => text,
              onChanged: (value) => _time
                ..stop()
                ..value = value,
            ),
          ),
          SizedBox(
            width: 170,
            child: Text(
              text,
              textAlign: TextAlign.end,
              style: const TextStyle(
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _list(Sky sky, double height) => ConstrainedBox(
    constraints: BoxConstraints(maxHeight: height),
    child: GlassCard(
      margin: EdgeInsets.zero,
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.symmetric(vertical: 8),
        children: [
          for (final entry in _suggestions)
            Padding(
              key: ValueKey((entry.a, entry.b)),
              padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${sky.stars[entry.a].name} und ${sky.stars[entry.b].name}',
                    style: TextTheme.of(context).titleSmall,
                  ),
                  const SizedBox(height: 2),
                  Text(entry.reason, style: TextTheme.of(context).bodySmall),
                  Wrap(
                    children: [
                      TextButton(
                        onPressed: () => _connect(entry.a, entry.b),
                        child: const Text('Verbinden'),
                      ),
                      if (widget.onRefuse != null)
                        TextButton(
                          onPressed: () => widget.onRefuse!(
                            pairOf(
                              sky.stars[entry.a].path,
                              sky.stars[entry.b].path,
                            ),
                          ),
                          child: const Text('Passt nicht'),
                        ),
                    ],
                  ),
                ],
              ),
            ),
        ],
      ),
    ),
  );
}

class _Star extends StatelessWidget {
  final NoteStar star;
  final double start;
  final bool faded;
  final Animation<double> rise;
  final ValueChanged<bool> onHover;
  final VoidCallback onTap, onOpen, onPullStart, onPullEnd;

  /// Null where nothing can be connected.
  final ValueChanged<Offset>? onPull;
  const _Star({
    required this.star,
    required this.start,
    required this.faded,
    required this.rise,
    required this.onHover,
    required this.onTap,
    required this.onOpen,
    required this.onPullStart,
    required this.onPull,
    required this.onPullEnd,
  });

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: '${star.name}, ${star.pages} Seiten',
    excludeSemantics: true,
    onTap: onOpen,
    child: MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => onHover(true),
      onExit: (_) => onHover(false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        onLongPressStart: (_) => onPullStart(),
        onLongPressMoveUpdate: (details) => onPull?.call(details.localPosition),
        onLongPressEnd: (_) => onPullEnd(),
        onLongPressCancel: onPullEnd,
        child: AnimatedOpacity(
          opacity: faded ? .25 : 1,
          duration: motion(context, 180),
          child: FadeTransition(
            opacity: CurvedAnimation(
              parent: rise,
              curve: Interval(start, start + .4, curve: Curves.easeOut),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // The star itself is painted below, this is its tap target.
                const SizedBox(height: 46),
                Text(
                  star.name,
                  maxLines: 2,
                  textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 13, height: 1.2),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

/// A look into a notebook without opening it.
class _StarCard extends StatelessWidget {
  final Sky sky;
  final int index;
  final Future<Uint8List?>? picture;
  final double height;
  final bool wide, joining;
  final VoidCallback onOpen, onClose;
  final VoidCallback? onTags, onJoin;
  final ValueChanged<int>? onPart;
  final ValueChanged<int> onChosen;
  const _StarCard({
    super.key,
    required this.sky,
    required this.index,
    required this.picture,
    required this.height,
    required this.wide,
    required this.joining,
    required this.onOpen,
    required this.onClose,
    required this.onTags,
    required this.onJoin,
    required this.onPart,
    required this.onChosen,
  });

  @override
  Widget build(BuildContext context) {
    final star = sky.stars[index];
    final texts = TextTheme.of(context), colors = ColorScheme.of(context);
    final quiet = texts.bodySmall?.copyWith(color: colors.onSurfaceVariant);
    final others = sky.neighbours(index).toList()
      ..sort((a, b) => sky.stars[a].name.compareTo(sky.stars[b].name));
    final image = picture == null
        ? null
        : FutureBuilder(
            future: picture,
            builder: (context, snapshot) {
              final bytes = snapshot.data;
              if (bytes == null || bytes.isEmpty) {
                return const SizedBox.shrink();
              }
              return ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Image.memory(
                  bytes,
                  height: wide ? min(220, height * .35) : 96,
                  fit: BoxFit.contain,
                  gaplessPlayback: true,
                  errorBuilder: (_, _, _) => const SizedBox.shrink(),
                ),
              );
            },
          );
    final facts = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(star.name, style: texts.titleMedium),
        const SizedBox(height: 2),
        Text(
          [
            if (star.folder.isNotEmpty) star.folder,
            star.pages == 1 ? '1 Seite' : '${star.pages} Seiten',
            if (star.created case final day?)
              'seit ${DateFormat('dd.MM.yyyy').format(day)}',
          ].join(' · '),
          style: quiet,
        ),
      ],
    );
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: height),
      child: Appear(
        index: 0,
        child: GlassCard(
          margin: EdgeInsets.zero,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Align(
                alignment: Alignment.centerRight,
                child: IconButton(
                  icon: const PhosphorIcon(PhosphorIconsLight.x),
                  tooltip: 'Vorschau schließen',
                  onPressed: onClose,
                ),
              ),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (wide) ...[
                        if (image != null) ...[
                          image,
                          const SizedBox(height: 12),
                        ],
                        facts,
                      ] else
                        Row(
                          spacing: 12,
                          children: [
                            ?image,
                            Expanded(child: facts),
                          ],
                        ),
                      if (star.tags.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Text(
                          star.tags.map((e) => '#$e').join('  '),
                          style: texts.bodyMedium?.copyWith(
                            color: colors.primary,
                          ),
                        ),
                      ],
                      if (others.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        Text('Verbunden mit', style: texts.labelLarge),
                        const SizedBox(height: 4),
                        Wrap(
                          spacing: 8,
                          children: [
                            for (final other in others)
                              InputChip(
                                label: Text(sky.stars[other].name),
                                onPressed: () => onChosen(other),
                                deleteButtonTooltipMessage: 'Verbindung lösen',
                                deleteIcon: const PhosphorIcon(
                                  PhosphorIconsLight.x,
                                  size: 14,
                                ),
                                // Links on a page can only be erased there.
                                onDeleted:
                                    onPart != null &&
                                        sky.bonds.contains((
                                          min(index, other),
                                          max(index, other),
                                        ))
                                    ? () => onPart!(other)
                                    : null,
                              ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
                child: Wrap(
                  alignment: WrapAlignment.end,
                  children: [
                    if (onTags != null)
                      IconButton(
                        icon: const PhosphorIcon(PhosphorIconsLight.hash),
                        tooltip: 'Schlagwörter',
                        onPressed: onTags,
                      ),
                    if (onJoin != null)
                      IconButton(
                        icon: const PhosphorIcon(PhosphorIconsLight.link),
                        tooltip: 'Mit einer anderen Notiz verbinden',
                        isSelected: joining,
                        onPressed: onJoin,
                      ),
                    const SizedBox(width: 8),
                    FilledButton(
                      onPressed: onOpen,
                      child: const Text('Öffnen'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SkyPainter extends CustomPainter {
  final Sky sky;
  final Animation<double> rise;
  final Matrix4 Function() _camera;
  final double Function(int index) growth;

  /// Which notes exist on the day that is shown.
  final List<bool> shown;

  /// The star whose lines are lit, and all that do not fade.
  final int? lit;
  final Set<int>? near;

  /// The loose end of a line that is being drawn, and the star it would reach.
  final Offset? pull;
  final int? target;
  final List<Suggestion> suggestions;
  final ColorScheme colors;
  final TextStyle style;
  final Color Function(String folder) colorOf;
  _SkyPainter(
    this.sky,
    this.rise,
    TransformationController view, {
    required this.growth,
    required this.shown,
    required this.lit,
    required this.near,
    required this.pull,
    required this.target,
    required this.suggestions,
    required this.colors,
    required this.style,
    required this.colorOf,
  }) : _camera = (() => view.value),
       super(repaint: Listenable.merge([rise, view]));

  Offset _at(int index) => Offset(sky.places[index].x, sky.places[index].y);

  double _of(double start, double length) => Curves.easeOutBack.transform(
    ((rise.value - start) / length).clamp(0.0, 1.0),
  );

  @override
  void paint(Canvas canvas, Size size) {
    final dark = colors.brightness == Brightness.dark;
    // Far stars that only make it a sky.
    final random = Random(7);
    final dust = Paint();
    for (var i = 0; i < 160; i++) {
      dust.color = colors.onSurface.withValues(
        alpha: (dark ? .28 : .16) * random.nextDouble() * rise.value,
      );
      canvas.drawCircle(
        Offset(
          (random.nextDouble() * 1.6 - .3) * size.width,
          (random.nextDouble() * 1.6 - .3) * size.height,
        ),
        .5 + random.nextDouble(),
        dust,
      );
    }
    _galaxies(canvas);
    final drawn = Curves.easeInOut.transform(
      ((rise.value - .5) / .5).clamp(0, 1),
    );
    for (final (a, b) in sky.lines) {
      if (!shown[a] || !shown[b]) continue;
      final own = lit != null && (a == lit || b == lit);
      final bright =
          own ||
          (lit == null &&
              (near == null || (near!.contains(a) && near!.contains(b))));
      canvas.drawLine(
        _at(a),
        Offset.lerp(_at(a), _at(b), drawn)!,
        Paint()
          ..strokeWidth = own ? 2.4 : 1.4
          ..strokeCap = StrokeCap.round
          ..color = colors.primary.withValues(alpha: bright ? .7 : .12),
      );
    }
    for (final entry in suggestions) {
      if (!shown[entry.a] || !shown[entry.b]) continue;
      _dashed(canvas, _at(entry.a), _at(entry.b));
    }
    if (lit case final from? when pull != null) {
      final to = target == null ? pull! : _at(target!);
      canvas.drawLine(
        _at(from),
        to,
        Paint()
          ..strokeWidth = 3
          ..strokeCap = StrokeCap.round
          ..color = colors.tertiary,
      );
      canvas.drawCircle(
        to,
        target == null ? 6 : 26,
        Paint()..color = colors.tertiary.withValues(alpha: .35),
      );
    }
    for (final (index, star) in sky.stars.indexed) {
      if (!shown[index]) continue;
      final grown = _of(index / sky.stars.length * .6, .4);
      if (grown <= 0) continue;
      final faded = near != null && !near!.contains(index);
      final radius =
          _NoteMapState._sizeOf(star) *
          growth(index) *
          grown *
          (index == lit ? 1.3 : 1);
      final color = colorOf(star.folder);
      final center = _at(index);
      if (dark && !faded) {
        canvas.drawCircle(
          center,
          radius * 3.4,
          Paint()
            ..shader =
                RadialGradient(
                  colors: [
                    color.withValues(alpha: .45),
                    color.withValues(alpha: 0),
                  ],
                ).createShader(
                  Rect.fromCircle(center: center, radius: radius * 3.4),
                ),
        );
      }
      canvas.drawPath(
        _star(center, radius * 1.5),
        Paint()
          ..color = Color.lerp(
            color,
            Colors.white,
            dark ? .35 : 0,
          )!.withValues(alpha: faded ? .25 : 1),
      );
    }
  }

  /// Four soft points.
  Path _star(Offset center, double radius) {
    final path = Path()..moveTo(center.dx, center.dy - radius);
    for (var i = 1; i <= 4; i++) {
      final to = center + Offset.fromDirection(i * pi / 2 - pi / 2, radius);
      final between =
          center + Offset.fromDirection(i * pi / 2 - pi * .75, radius * .2);
      path.quadraticBezierTo(between.dx, between.dy, to.dx, to.dy);
    }
    return path..close();
  }

  void _dashed(Canvas canvas, Offset from, Offset to) {
    final way = to - from, length = way.distance;
    if (length == 0) return;
    final paint = Paint()
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round
      ..color = colors.tertiary.withValues(alpha: .8);
    for (var at = 0.0; at < length; at += 14) {
      canvas.drawLine(
        from + way * (at / length),
        from + way * (min(at + 7, length) / length),
        paint,
      );
    }
  }

  void _galaxies(Canvas canvas) {
    final members = <String, List<int>>{};
    for (final (index, star) in sky.stars.indexed) {
      if (star.folder.isNotEmpty && shown[index]) {
        (members[star.galaxy] ??= []).add(index);
      }
    }
    // Far away only the names of the galaxies are left to read.
    final far = (1 / _camera().entry(0, 0)).clamp(1.0, 2.6);
    for (final MapEntry(key: name, value: stars) in members.entries) {
      var center = Offset.zero;
      for (final index in stars) {
        center += _at(index) / stars.length.toDouble();
      }
      final reach =
          90 + stars.map((e) => (_at(e) - center).distance).reduce(max);
      final color = colorOf(name);
      _nebula(
        canvas,
        center,
        reach,
        far,
        color,
        name.codeUnits.fold(7, (a, b) => a * 31 + b),
      );
      final top = stars.map((e) => _at(e).dy).reduce(min);
      final text = TextPainter(
        text: TextSpan(
          text: name,
          style: style.copyWith(
            fontSize: 22 * far,
            fontWeight: FontWeight.w600,
            color: color.withValues(alpha: .75 * rise.value),
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      text.paint(
        canvas,
        Offset(center.dx - text.width / 2, top - 46 - text.height),
      );
      text.dispose();
    }
  }

  /// A soft glow with two arms of dust. The same folder always looks the same.
  void _nebula(
    Canvas canvas,
    Offset center,
    double reach,
    double far,
    Color color,
    int seed,
  ) {
    final dark = colors.brightness == Brightness.dark;
    final glow = Rect.fromCircle(center: center, radius: reach);
    canvas.drawCircle(
      center,
      reach,
      Paint()
        ..shader = RadialGradient(
          colors: [
            color.withValues(alpha: (dark ? .3 : .2) * rise.value),
            color.withValues(alpha: (dark ? .1 : .08) * rise.value),
            color.withValues(alpha: 0),
          ],
          stops: const [0, .55, 1],
        ).createShader(glow),
    );
    final random = Random(seed), turn = random.nextDouble() * 2 * pi;
    final dust = Paint();
    final grains = min(420, 120 + reach ~/ 2);
    for (var i = 0; i < grains; i++) {
      final way = sqrt(random.nextDouble());
      final angle =
          turn +
          (i.isEven ? 0 : pi) +
          way * 3.6 * (.6 + rise.value * .4) +
          (random.nextDouble() + random.nextDouble() - 1) * .55;
      dust.color =
          Color.lerp(
            color,
            dark ? Colors.white : Colors.black,
            random.nextDouble() * .4,
          )!.withValues(
            alpha:
                (dark ? .9 : .6) *
                (1 - way * .7) *
                random.nextDouble() *
                rise.value,
          );
      canvas.drawCircle(
        center + Offset.fromDirection(angle, way * reach),
        (.8 + random.nextDouble() * 1.6) * min(far, 1.8),
        dust,
      );
    }
  }

  @override
  bool shouldRepaint(_SkyPainter old) =>
      old.sky != sky ||
      old.lit != lit ||
      !setEquals(old.near, near) ||
      !listEquals(old.shown, shown) ||
      old.pull != pull ||
      old.target != target ||
      old.suggestions != suggestions ||
      old.colors != colors;
}
