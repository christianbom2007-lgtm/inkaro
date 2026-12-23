import 'dart:async';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:butterfly/bloc/document_bloc.dart';
import 'package:butterfly/models/talk_notes.dart';
import 'package:butterfly/services/logger.dart';
import 'package:butterfly/services/note_export.dart';
import 'package:butterfly/services/projector.dart';
import 'package:butterfly/widgets/feel.dart';
import 'package:butterfly/widgets/motion.dart';
import 'package:butterfly/widgets/symbol.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

/// Shows the open notebook to others, starting with the open page.
Future<void> startTalk(BuildContext context) async {
  final bloc = context.read<DocumentBloc>();
  final state = bloc.state;
  if (state is! DocumentLoadSuccess) return;
  final navigator = Navigator.of(context, rootNavigator: true);
  final note = await state.saveData();
  final pages = note.getPages(true);
  if (pages.isEmpty) return;
  await navigator.push<void>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => TalkView(
        note: note,
        start: max(0, pages.indexOf(state.pageName)),
        onNotes: (page, text) => bloc.add(
          NoteExtraChanged(
            talkNotesKey,
            text.isEmpty ? null : text,
            pageName: page,
          ),
        ),
      ),
    ),
  );
}

class TalkView extends StatefulWidget {
  final NoteData note;
  final int start;
  final void Function(String page, String text) onNotes;
  final Projector? projector;
  final DateTime Function() now;

  const TalkView({
    super.key,
    required this.note,
    required this.start,
    required this.onNotes,
    this.projector,
    this.now = DateTime.now,
  });

  @override
  State<TalkView> createState() => _TalkViewState();
}

class _TalkViewState extends State<TalkView> {
  late final _projector = widget.projector ?? Projector();
  late final _pages = widget.note.getPages(true);
  late int _index = widget.start;
  late DateTime _started = widget.now();
  final _pictures = <int, Future<ui.Image?>>{};
  final _notes = TextEditingController();
  final _notesFocus = FocusNode();

  /// What was typed here already, since the note does not follow.
  final _typed = <int, String>{};
  Timer? _clock, _saving;
  bool _black = false, _alone = false;
  int _shown = 0;

  @override
  void initState() {
    super.initState();
    _notes.text = _notesOf(_index);
    _projector.screen.addListener(_screenChanged);
    unawaited(_projector.start());
    _clock = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _saveNotes();
    _clock?.cancel();
    _projector.screen.removeListener(_screenChanged);
    unawaited(_projector.close());
    for (final picture in _pictures.values) {
      unawaited(picture.then((e) => e?.dispose()));
    }
    _notes.dispose();
    _notesFocus.dispose();
    super.dispose();
  }

  String _notesOf(int index) =>
      _typed[index] ?? talkNotesOf(widget.note.getPage(_pages[index]));

  void _saveNotes() {
    if (_saving == null) return;
    _saving!.cancel();
    _saving = null;
    widget.onNotes(_pages[_index], _typed[_index] ?? '');
  }

  void _notesTyped(String text) {
    _typed[_index] = text;
    _saving?.cancel();
    _saving = Timer(const Duration(seconds: 1), _saveNotes);
  }

  void _screenChanged() {
    if (!mounted) return;
    // Another screen may be sharper than the one before.
    _forget((_) => true);
    setState(() {});
    unawaited(_project());
  }

  void _forget(bool Function(int index) which) {
    for (final index in _pictures.keys.where(which).toList()) {
      final old = _pictures.remove(index)!;
      // It may still be on this screen for one frame.
      unawaited(
        old.then((image) {
          WidgetsBinding.instance.addPostFrameCallback((_) => image?.dispose());
        }),
      );
    }
  }

  Future<ui.Image?> _picture(int index) =>
      _pictures.putIfAbsent(index, () async {
        final page = widget.note.getPage(_pages[index]);
        if (page == null) return null;
        final size = _projector.screen.value ?? const Size(1920, 1200);
        try {
          return await drawPage(
            widget.note,
            page,
            scaleFor: (bounds) => min(
              4,
              min(size.width / bounds.width, size.height / bounds.height),
            ),
          );
        } catch (error, stackTrace) {
          talker.error('Vortrag', error, stackTrace);
          return null;
        }
      });

  /// Sends what the others should see.
  Future<void> _project() async {
    if (_projector.screen.value == null) return;
    final turn = ++_shown;
    final ui.Image? image;
    if (_black) {
      final recorder = ui.PictureRecorder();
      ui.Canvas(recorder).drawColor(const Color(0xFF000000), BlendMode.src);
      final picture = recorder.endRecording();
      image = await picture.toImage(2, 2);
      picture.dispose();
    } else {
      image = (await _picture(_index))?.clone();
    }
    // Whoever turns quickly only sends the last page.
    if (image != null && mounted && turn == _shown) {
      await _projector.show(image);
    }
    image?.dispose();
  }

  void _go(int index) {
    if (index < 0 || index >= _pages.length || index == _index) return;
    _saveNotes();
    _projector.point(null);
    setState(() {
      _index = index;
      _black = false;
      _notes.text = _notesOf(index);
      _forget((e) => (e - index).abs() > 1);
    });
    unawaited(_project());
  }

  void _toggleBlack() {
    setState(() => _black = !_black);
    unawaited(_project());
  }

  KeyEventResult _key(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent || _notesFocus.hasFocus) {
      return KeyEventResult.ignored;
    }
    switch (event.logicalKey) {
      // Remote controls for talks send page up and page down.
      case LogicalKeyboardKey.arrowRight ||
          LogicalKeyboardKey.arrowDown ||
          LogicalKeyboardKey.pageDown ||
          LogicalKeyboardKey.space ||
          LogicalKeyboardKey.enter:
        _go(_index + 1);
      case LogicalKeyboardKey.arrowLeft ||
          LogicalKeyboardKey.arrowUp ||
          LogicalKeyboardKey.pageUp:
        _go(_index - 1);
      case LogicalKeyboardKey.home:
        _go(0);
      case LogicalKeyboardKey.end:
        _go(_pages.length - 1);
      case LogicalKeyboardKey.keyB || LogicalKeyboardKey.period:
        _toggleBlack();
      case LogicalKeyboardKey.escape:
        _alone ? setState(() => _alone = false) : Navigator.maybePop(context);
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  Widget _page(int index, {bool points = false}) => FutureBuilder(
    key: ValueKey(index),
    future: _picture(index),
    builder: (context, snapshot) {
      final image = snapshot.data;
      if (image == null) {
        return Center(
          child: snapshot.connectionState == ConnectionState.done
              ? const Text('Diese Seite ließ sich nicht zeichnen.')
              : const Loading(),
        );
      }
      return Center(
        child: AspectRatio(
          aspectRatio: image.width / image.height,
          child: points
              ? _Pointer(
                  onPoint: _projector.point,
                  child: RawImage(image: image, fit: BoxFit.fill),
                )
              : RawImage(image: image, fit: BoxFit.fill),
        ),
      );
    },
  );

  Widget _current({required bool points}) => AnimatedSwitcher(
    duration: motion(context, 220),
    child: _black
        ? const ColoredBox(
            key: ValueKey('schwarz'),
            color: Color(0xFF000000),
            child: SizedBox.expand(
              child: Center(
                child: Text(
                  'Der Bildschirm ist schwarz',
                  style: TextStyle(color: Color(0xFF8D96A6)),
                ),
              ),
            ),
          )
        : _page(_index, points: points),
  );

  /// Only the page, for a tablet that is mirrored or handed around.
  Widget _whole() => Stack(
    children: [
      Positioned.fill(
        child: LayoutBuilder(
          builder: (context, size) => GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: (details) => _go(
              details.localPosition.dx < size.maxWidth / 3
                  ? _index - 1
                  : _index + 1,
            ),
            child: _black
                ? const ColoredBox(
                    color: Color(0xFF000000),
                    child: SizedBox.expand(),
                  )
                : _page(_index),
          ),
        ),
      ),
      Positioned(
        top: 12,
        right: 12,
        child: SafeArea(
          child: IconButton.filledTonal(
            tooltip: 'Zurück zu den Notizen',
            onPressed: () => setState(() => _alone = false),
            icon: const PhosphorIcon(PhosphorIconsLight.x),
          ),
        ),
      ),
    ],
  );

  Widget _head(BuildContext context) {
    final texts = TextTheme.of(context);
    const figures = [FontFeature.tabularFigures(), FontFeature.slashedZero()];
    final now = widget.now(), spent = now.difference(_started);
    String two(int value) => '$value'.padLeft(2, '0');
    final screen = _projector.screen.value;
    return Row(
      children: [
        IconButton(
          tooltip: 'Vortrag beenden',
          onPressed: () => Navigator.maybePop(context),
          icon: const PhosphorIcon(PhosphorIconsLight.x),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Seite ${_index + 1} von ${_pages.length}',
                style: texts.titleMedium?.copyWith(fontFeatures: figures),
              ),
              Text(
                screen != null
                    ? 'Auf dem zweiten Bildschirm steht nur die Seite'
                    : 'Kein zweiter Bildschirm angeschlossen',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: texts.bodySmall?.copyWith(
                  color: ColorScheme.of(context).onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        Tooltip(
          message: 'Zeit neu starten',
          child: TextButton.icon(
            onPressed: () => setState(() => _started = widget.now()),
            icon: const PhosphorIcon(PhosphorIconsLight.timer),
            label: Text(
              '${spent.inMinutes}:${two(spent.inSeconds % 60)}',
              style: texts.titleLarge?.copyWith(fontFeatures: figures),
            ),
          ),
        ),
        const SizedBox(width: 12),
        Text(
          DateFormat('HH:mm').format(now),
          style: texts.titleLarge?.copyWith(fontFeatures: figures),
        ),
        const SizedBox(width: 12),
      ],
    );
  }

  Widget _foot() => SizedBox(
    height: 60,
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 10,
      children: [
        Expanded(
          child: Press(
            child: FilledButton.tonalIcon(
              onPressed: _index > 0 ? () => _go(_index - 1) : null,
              icon: const PhosphorIcon(PhosphorIconsLight.caretLeft),
              label: const Text('Zurück'),
            ),
          ),
        ),
        IconButton.filledTonal(
          tooltip: _black ? 'Seite wieder zeigen' : 'Bildschirm schwarz (B)',
          isSelected: _black,
          onPressed: _toggleBlack,
          constraints: const BoxConstraints.tightFor(width: 60),
          icon: const PhosphorIcon(PhosphorIconsLight.monitor),
        ),
        IconButton.filledTonal(
          tooltip: 'Nur die Seite auf diesem Gerät zeigen',
          onPressed: () => setState(() => _alone = true),
          constraints: const BoxConstraints.tightFor(width: 60),
          icon: const PhosphorIcon(PhosphorIconsLight.cornersOut),
        ),
        Expanded(
          flex: 2,
          child: Press(
            child: FilledButton.icon(
              onPressed: _index < _pages.length - 1
                  ? () => _go(_index + 1)
                  : null,
              icon: const PhosphorIcon(PhosphorIconsLight.caretRight),
              label: Text(
                _index < _pages.length - 1 ? 'Weiter' : 'Letzte Seite',
              ),
            ),
          ),
        ),
      ],
    ),
  );

  Widget _aside(BuildContext context) {
    final texts = TextTheme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Danach', style: texts.labelLarge),
        const SizedBox(height: 8),
        Expanded(
          flex: 2,
          child: _index < _pages.length - 1
              ? _page(_index + 1)
              : const Center(child: Text('Das war die letzte Seite.')),
        ),
        const SizedBox(height: 16),
        Text('Notizen, nur für dich', style: texts.labelLarge),
        const SizedBox(height: 8),
        Expanded(
          flex: 3,
          child: TextField(
            controller: _notes,
            focusNode: _notesFocus,
            onChanged: _notesTyped,
            expands: true,
            maxLines: null,
            maxLength: 5000,
            textAlignVertical: TextAlignVertical.top,
            style: texts.titleMedium?.copyWith(height: 1.5),
            decoration: const InputDecoration(
              hintText: 'Stichworte zu dieser Seite',
              counterText: '',
              border: OutlineInputBorder(),
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Focus(
      autofocus: true,
      onKeyEvent: _key,
      child: _alone
          ? _whole()
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  children: [
                    _head(context),
                    const SizedBox(height: 12),
                    Expanded(
                      child: LayoutBuilder(
                        builder: (context, size) {
                          final upright = size.maxWidth < size.maxHeight;
                          final gap = upright
                              ? const SizedBox(height: 16)
                              : const SizedBox(width: 20);
                          return Flex(
                            direction: upright
                                ? Axis.vertical
                                : Axis.horizontal,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Expanded(flex: 5, child: _current(points: true)),
                              gap,
                              Expanded(flex: 3, child: _aside(context)),
                            ],
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: 12),
                    _foot(),
                  ],
                ),
              ),
            ),
    ),
  );
}

/// A finger, pen or pressed mouse on the page is a red dot for the others.
class _Pointer extends StatefulWidget {
  final ValueChanged<Offset?> onPoint;
  final Widget child;
  const _Pointer({required this.onPoint, required this.child});

  @override
  State<_Pointer> createState() => _PointerState();
}

class _PointerState extends State<_Pointer> {
  Offset? _place;

  void _set(Offset? local, Size size) {
    final place = local == null
        ? null
        : Offset(
            (local.dx / size.width).clamp(0, 1),
            (local.dy / size.height).clamp(0, 1),
          );
    setState(() => _place = place);
    widget.onPoint(place);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final size = constraints.biggest;
      final place = _place;
      return Listener(
        onPointerDown: (e) => _set(e.localPosition, size),
        onPointerMove: (e) => _set(e.localPosition, size),
        onPointerUp: (_) => _set(null, size),
        onPointerCancel: (_) => _set(null, size),
        child: Stack(
          fit: StackFit.expand,
          children: [
            widget.child,
            if (place != null)
              Positioned(
                left: place.dx * size.width - 8,
                top: place.dy * size.height - 8,
                child: const IgnorePointer(
                  child: SizedBox.square(
                    dimension: 16,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: Color(0xFFFF3B30),
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(color: Color(0x88FF3B30), blurRadius: 12),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      );
    },
  );
}
