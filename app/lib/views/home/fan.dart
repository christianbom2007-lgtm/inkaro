import 'dart:async';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:butterfly/services/logger.dart';
import 'package:butterfly/services/note_export.dart';
import 'package:butterfly/widgets/motion.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

/// All pages of a notebook in the hand, like cards. Returns the chosen one.
Future<String?> showPageFan(BuildContext context, NoteData note, String name) =>
    Navigator.of(context, rootNavigator: true).push<String>(
      PageRouteBuilder(
        opaque: false,
        barrierColor: const Color(0xD90A0D14),
        transitionDuration: motion(context, 420),
        reverseTransitionDuration: motion(context, 240),
        pageBuilder: (_, animation, _) =>
            PageFan(note: note, name: name, spread: animation),
      ),
    );

class PageFan extends StatefulWidget {
  final NoteData note;
  final String name;
  final Animation<double> spread;
  const PageFan({
    super.key,
    required this.note,
    required this.name,
    required this.spread,
  });

  @override
  State<PageFan> createState() => _PageFanState();
}

class _PageFanState extends State<PageFan> with SingleTickerProviderStateMixin {
  /// More than this many to each side are never seen.
  static const _reach = 7;

  late final _pages = widget.note.getPagesWithNames();
  late final _at = AnimationController.unbounded(vsync: this);
  final _images = <int, ui.Image>{};
  final _failed = <int>{};
  bool _drawing = false;

  int get _middle => _at.value.round().clamp(0, max(0, _pages.length - 1));

  @override
  void initState() {
    super.initState();
    _at.addListener(_draw);
    // Drawing right away would make the first pictures of the way jerk.
    widget.spread.addStatusListener(_onSpread);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (widget.spread.isCompleted) _draw();
    });
  }

  void _onSpread(AnimationStatus status) {
    if (status == AnimationStatus.completed) _draw();
  }

  @override
  void dispose() {
    widget.spread.removeStatusListener(_onSpread);
    _at.dispose();
    for (final image in _images.values) {
      image.dispose();
    }
    super.dispose();
  }

  /// One page after the other, the nearest first. Only what is near is kept.
  Future<void> _draw() async {
    if (_drawing) return;
    _drawing = true;
    try {
      while (mounted) {
        final middle = _middle;
        _images.removeWhere((i, image) {
          if ((i - middle).abs() <= _reach + 2) return false;
          image.dispose();
          return true;
        });
        final next =
            [
                  for (var d = 0; d <= _reach; d++) ...{middle + d, middle - d},
                ]
                .where(
                  (i) =>
                      i >= 0 &&
                      i < _pages.length &&
                      !_images.containsKey(i) &&
                      !_failed.contains(i),
                )
                .firstOrNull;
        if (next == null) return;
        try {
          final page = widget.note.getPage(_pages[next].$2);
          if (page == null) throw StateError('Seite fehlt');
          final image = await drawPage(
            widget.note,
            page,
            scaleFor: (bounds) => 620 / bounds.longestSide,
          );
          if (!mounted) return image.dispose();
          setState(() => _images[next] = image);
        } catch (error, stackTrace) {
          talker.warning('Seitenfächer', error, stackTrace);
          _failed.add(next);
        }
      }
    } finally {
      _drawing = false;
    }
  }

  void _go(double target) {
    final end = target.clamp(0, max(0, _pages.length - 1)).toDouble();
    if (motion(context, 1) == Duration.zero) {
      _at.value = end;
    } else {
      _at.animateTo(
        end,
        duration: const Duration(milliseconds: 320),
        curve: Curves.easeOutCubic,
      );
    }
  }

  KeyEventResult _onKey(FocusNode _, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    switch (event.logicalKey) {
      case LogicalKeyboardKey.arrowLeft:
        _go(_middle - 1);
      case LogicalKeyboardKey.arrowRight:
        _go(_middle + 1);
      case LogicalKeyboardKey.enter:
        _pick(_middle);
      case LogicalKeyboardKey.escape:
        Navigator.pop(context);
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  void _pick(int index) {
    if (index < _pages.length) Navigator.pop(context, _pages[index].$2);
  }

  Widget _card(int index, double height, double spread, double gap) {
    final d = index - _at.value;
    final image = _images[index];
    final ratio = image == null ? .72 : image.width / image.height;
    // Landscape pages stay as wide as the others are high.
    final size = ratio > 1
        ? Size(height * .9, height * .9 / ratio)
        : Size(height * ratio, height);
    final far = d.abs();
    final colors = ColorScheme.of(context);
    return Transform(
      key: ValueKey(index),
      alignment: Alignment.bottomCenter,
      transform: Matrix4.identity()
        ..translateByDouble(
          (d * gap + d.sign * min(far, 1) * gap * .55) * spread,
          (pow(far, 1.6) * 9 - (far < .5 ? 14 * (1 - 2 * far) : 0)) * spread,
          0,
          1,
        )
        ..rotateZ(d * .055 * spread)
        ..scaleByDouble(1 - min(.3, far * .035), 1 - min(.3, far * .035), 1, 1),
      child: Semantics(
        button: true,
        label: 'Seite ${_pages[index].$1} öffnen',
        excludeSemantics: true,
        onTap: () => _pick(index),
        child: GestureDetector(
          onTap: () => far < .5 ? _pick(index) : _go(index.toDouble()),
          child: Container(
            width: size.width,
            height: size.height,
            decoration: BoxDecoration(
              color: colors.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: far < .5 ? colors.primary : colors.outlineVariant,
                width: far < .5 ? 2 : 1,
              ),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x80000000),
                  blurRadius: 14,
                  offset: Offset(0, 6),
                ),
              ],
            ),
            clipBehavior: Clip.antiAlias,
            child: image == null
                ? Center(
                    child: Text(
                      '${index + 1}',
                      style: TextTheme.of(context).headlineMedium,
                    ),
                  )
                : RawImage(image: image, fit: BoxFit.cover),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final texts = TextTheme.of(context);
    return Focus(
      autofocus: true,
      onKeyEvent: _onKey,
      child: Material(
        type: MaterialType.transparency,
        child: SafeArea(
          child: LayoutBuilder(
            builder: (context, room) {
              final height = min(room.maxHeight * .56, room.maxWidth * .62);
              final gap = (room.maxWidth / 9).clamp(44.0, 120.0);
              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => Navigator.pop(context),
                onHorizontalDragUpdate: (details) =>
                    _at.value = (_at.value - details.delta.dx / gap).clamp(
                      -.4,
                      _pages.length - .6,
                    ),
                onHorizontalDragEnd: (details) => _go(
                  (_at.value - (details.primaryVelocity ?? 0) / gap * .22)
                      .roundToDouble(),
                ),
                child: AnimatedBuilder(
                  animation: Listenable.merge([_at, widget.spread]),
                  builder: (context, _) {
                    final spread = Curves.easeOutBack.transform(
                      widget.spread.value,
                    );
                    // What is farther from the middle lies below.
                    final order =
                        [
                          for (var i = 0; i < _pages.length; i++)
                            if ((i - _at.value).abs() <= _reach) i,
                        ]..sort(
                          (a, b) => (b - _at.value).abs().compareTo(
                            (a - _at.value).abs(),
                          ),
                        );
                    return Column(
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(28, 20, 16, 0),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  widget.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: texts.headlineSmall?.copyWith(
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                              IconButton(
                                tooltip: 'Schließen',
                                color: Colors.white,
                                icon: const Icon(PhosphorIconsLight.x),
                                onPressed: () => Navigator.pop(context),
                              ),
                            ],
                          ),
                        ),
                        Expanded(
                          child: Stack(
                            alignment: Alignment.center,
                            clipBehavior: Clip.none,
                            children: [
                              for (final i in order)
                                _card(i, height, spread, gap),
                            ],
                          ),
                        ),
                        if (_pages.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 28),
                            child: Text(
                              '${_pages[_middle].$1}'
                              ' (${_middle + 1} von ${_pages.length})',
                              style: texts.titleMedium?.copyWith(
                                color: Colors.white,
                              ),
                            ),
                          ),
                      ],
                    );
                  },
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
