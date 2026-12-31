import 'dart:async';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:butterfly/bloc/document_bloc.dart';
import 'package:butterfly/dialogs/anki_export.dart';
import 'package:butterfly/helpers/device_role.dart';
import 'package:butterfly/models/flashcards.dart';
import 'package:butterfly/renderers/renderer.dart';
import 'package:butterfly/services/card_pictures.dart';
import 'package:butterfly/services/logger.dart';
import 'package:butterfly/widgets/feel.dart';
import 'package:butterfly/widgets/motion.dart';
import 'package:butterfly/widgets/picture_viewer.dart';
import 'package:butterfly/widgets/swipe_to_rate.dart';
import 'package:butterfly/widgets/symbol.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:collection/collection.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Asks what stands on [renderers]. The question is typed, or left empty: then
/// the answer is covered at its place.
Future<void> showNewCardDialog(
  BuildContext context,
  DocumentBloc bloc,
  List<Renderer<PadElement>> renderers,
) async {
  final state = bloc.state;
  final elements = [
    for (final renderer in renderers)
      if (renderer.element.id != null) renderer.element,
  ];
  Rect? rect;
  for (final renderer in renderers) {
    final own = renderer.expandedRect;
    if (own != null) rect = rect?.expandToInclude(own) ?? own;
  }
  if (state is! DocumentLoadSuccess || elements.isEmpty || rect == null) return;
  final messenger = ScaffoldMessenger.maybeOf(context);
  final question = await openDialog<String>(
    context: context,
    builder: (_) => const _NewCardDialog(),
  );
  final now = bloc.state;
  if (question == null || now is! DocumentLoadSuccess) return;
  bloc.add(
    NoteExtraChanged(flashcardsKey, {
      ...storedCards(now.info.extra),
      createUniqueId(): newCard(
        page: state.pageName,
        elements: elements,
        rect: rect.inflate(6),
        question: question,
        today: dayNumber(DateTime.now()),
      ),
    }),
  );
  messenger?.showSnackBar(
    SnackBar(
      persist: false,
      content: const Text('Karteikarte angelegt'),
      action: SnackBarAction(
        label: 'Lernen',
        onPressed: () {
          if (context.mounted) unawaited(showFlashcards(context, bloc));
        },
      ),
    ),
  );
}

class _NewCardDialog extends StatefulWidget {
  const _NewCardDialog();

  @override
  State<_NewCardDialog> createState() => _NewCardDialogState();
}

class _NewCardDialogState extends State<_NewCardDialog> {
  final _question = TextEditingController();

  @override
  void dispose() {
    _question.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Als Karteikarte'),
    content: SizedBox(
      width: 420,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Das Ausgewählte ist die Antwort.'),
          const SizedBox(height: 16),
          TextField(
            controller: _question,
            autofocus: true,
            maxLines: 3,
            minLines: 1,
            maxLength: 300,
            textInputAction: TextInputAction.done,
            onSubmitted: (value) => Navigator.pop(context, value),
            decoration: const InputDecoration(
              labelText: 'Frage',
              helperText:
                  'Ohne Frage wird die Antwort an ihrer Stelle verdeckt.',
              helperMaxLines: 2,
            ),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Abbrechen'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, _question.text),
        child: const Text('Karte anlegen'),
      ),
    ],
  );
}

/// Goes through the cards of the open notebook.
Future<void> showFlashcards(BuildContext context, DocumentBloc bloc) async {
  final state = bloc.state;
  if (state is! DocumentLoadSuccess) return;
  final today = dayNumber(DateTime.now());
  final note = await state.saveData();
  final (cards, stored) = await findCards(note, state.info.extra, today);
  if (!context.mounted || bloc.isClosed) return;
  // From the first look on the day page counts them as well.
  if (cards.isNotEmpty &&
      !const DeepCollectionEquality().equals(
        stored,
        storedCards(state.info.extra),
      )) {
    bloc.add(NoteExtraChanged(flashcardsKey, stored));
  }
  await openDialog<void>(
    context: context,
    builder: (_) => FlashcardsDialog(
      note: note,
      cards: cards,
      today: today,
      onChanged: (id, change) {
        final now = bloc.state;
        if (now is! DocumentLoadSuccess) return;
        // On top of what stands there now: a change from another device may
        // have arrived meanwhile.
        final all = storedCards(now.info.extra);
        bloc.add(
          NoteExtraChanged(flashcardsKey, {
            ...all,
            id: {...?stored[id], ...?all[id], ...change},
          }),
        );
      },
    ),
  );
}

class FlashcardsDialog extends StatefulWidget {
  final NoteData note;
  final List<Flashcard> cards;
  final int today;
  final void Function(String id, Map<String, dynamic> change) onChanged;

  /// The notebook that follows. The dialog returns true to go on with it.
  final String? next;

  const FlashcardsDialog({
    super.key,
    required this.note,
    required this.cards,
    required this.today,
    required this.onChanged,
    this.next,
  });

  @override
  State<FlashcardsDialog> createState() => _FlashcardsDialogState();
}

class _FlashcardsDialogState extends State<FlashcardsDialog> {
  late List<Flashcard> _all = widget.cards;
  late final List<Flashcard> _open = _due;
  late int _count = _open.length;
  int _done = 0, _known = 0, _turn = 0;

  /// Stays the same for one round, so that the buttons keep their promise.
  late final double _pace = paceOfCards(widget.cards);
  bool _shown = false;

  /// Cards that are not due yet are only practised.
  bool _practice = false;

  final _pictures = <(String, bool), Future<ui.Image?>>{};

  List<Flashcard> get _due => [
    for (final card in _all)
      if (card.progress.due <= widget.today) card,
  ];

  @override
  void dispose() {
    for (final picture in _pictures.values) {
      unawaited(picture.then((e) => e?.dispose()));
    }
    super.dispose();
  }

  /// On a phone a whole row of a large sheet would be too small to read.
  bool _phone = false;

  Future<ui.Image?> _picture(Flashcard card, bool answer) =>
      _pictures.putIfAbsent(
        (card.id, answer),
        () => _draw(card, answer).then<ui.Image?>(
          (e) => e,
          onError: (Object error, StackTrace stackTrace) {
            talker.error('Karteikarte', error, stackTrace);
            return null;
          },
        ),
      );

  Future<ui.Image> _draw(Flashcard card, bool answer, {bool whole = false}) =>
      drawCard(widget.note, card, answer: answer, readable: _phone && !whole);

  /// The whole row, to look closer with two fingers.
  Future<void> _enlarge(Flashcard card) => showPicture(
    context,
    card.question.isEmpty ? 'Frage' : card.question,
    _draw(card, _shown, whole: true),
  );

  void _show() {
    if (_open.isEmpty || _shown) return;
    setState(() => _shown = true);
  }

  void _rate(Known known) {
    if (_open.isEmpty || !_shown) return;
    unawaited(HapticFeedback.selectionClick());
    setState(() {
      final card = _open.removeAt(0);
      // Practice may show that something is forgotten. Knowing it shortly
      // after it was asked says nothing yet.
      final counts = !_practice || known == Known.no;
      final progress = counts
          ? card.progress.next(known, widget.today, pace: _pace)
          : card.progress;
      final after = card.withProgress(progress);
      _all = [for (final e in _all) e.id == card.id ? after : e];
      if (counts) {
        widget.onChanged(card.id, progress.toEntry());
      }
      if (known == Known.no) {
        // Not right away, or only the last seconds would be remembered.
        _open.insert(min(3, _open.length), after);
      } else {
        _done++;
        if (card.progress.step > 0) _known++;
      }
      _shown = false;
      _turn++;
    });
    if (_open.isEmpty) celebrate(context, 'Geschafft');
  }

  void _drop() {
    setState(() {
      final card = _open.removeAt(0);
      _all = [
        for (final e in _all)
          if (e.id != card.id) e,
      ];
      widget.onChanged(card.id, const {'x': true});
      _count--;
      _shown = false;
      _turn++;
    });
  }

  void _startPractice() => setState(() {
    _practice = true;
    _open.addAll([..._all]..shuffle());
    _count = _open.length;
    _done = _known = 0;
    _turn++;
  });

  KeyEventResult _key(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent || _open.isEmpty) return KeyEventResult.ignored;
    switch (event.logicalKey) {
      case LogicalKeyboardKey.space || LogicalKeyboardKey.enter:
        _shown ? _rate(Known.yes) : _show();
      case LogicalKeyboardKey.digit1 || LogicalKeyboardKey.numpad1:
        _rate(Known.no);
      case LogicalKeyboardKey.digit2 || LogicalKeyboardKey.numpad2:
        _rate(Known.yes);
      case LogicalKeyboardKey.digit3 || LogicalKeyboardKey.numpad3:
        _rate(Known.easy);
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  /// Tells why the pauses are not the usual ones.
  String? get _paceText {
    final percent = ((_pace - 1) * 20).round() * 5;
    if (percent == 0) return null;
    return percent > 0
        ? 'Du merkst dir dieses Heft besser als üblich, '
              'die Abstände sind $percent % länger.'
        : 'Dieses Heft vergisst du schneller als üblich, '
              'die Abstände sind ${-percent} % kürzer.';
  }

  void _toAnki() => unawaited(
    showAnkiExport(context, note: widget.note, cards: _all, pace: _pace),
  );

  Widget _end(BuildContext context) {
    final texts = TextTheme.of(context);
    final next = _all.isEmpty
        ? null
        : _all.map((e) => e.progress.due).reduce(min) - widget.today;
    final (icon, title, text) = _all.isEmpty
        ? (
            PhosphorIconsLight.cards,
            'Noch keine Karteikarten',
            'Decke etwas mit Klebeband ab. Oder kreise eine Stelle ein, halte '
                'sie gedrückt und wähle „Als Karteikarte“.',
          )
        : (
            PhosphorIconsLight.confetti,
            _done > 0 ? 'Fertig für heute' : 'Heute ist nichts fällig',
            [
              if (_done > 0)
                '$_done ${_done == 1 ? 'Karte' : 'Karten'} gelernt'
                    '${_known > 0 ? ', $_known davon schon öfter gewusst' : ''}.',
              if (next != null) 'Die nächste Karte kommt ${pauseText(next)}.',
              ?_paceText,
            ].join('\n'),
          );
    return Center(
      child: Appear(
        index: 0,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            PhosphorIcon(
              icon,
              size: 56,
              color: ColorScheme.of(context).primary,
            ),
            const SizedBox(height: 16),
            Text(title, style: texts.headlineSmall),
            const SizedBox(height: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Text(text, textAlign: TextAlign.center),
            ),
            if (widget.next case final next?) ...[
              const SizedBox(height: 24),
              Press(
                child: FilledButton(
                  onPressed: () => Navigator.pop(context, true),
                  child: Text('Weiter mit „$next“'),
                ),
              ),
            ],
            if (_all.isNotEmpty) ...[
              const SizedBox(height: 24),
              Press(
                child: OutlinedButton(
                  onPressed: _startPractice,
                  child: const Text('Trotzdem alle üben'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _picturePart(Flashcard card, bool answer) => FutureBuilder(
    future: _picture(card, answer),
    builder: (context, snapshot) => switch (snapshot) {
      AsyncSnapshot(:final data?) => ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: RawImage(image: data, fit: BoxFit.contain),
      ),
      AsyncSnapshot(connectionState: ConnectionState.done) => const Text(
        'Diese Seite ließ sich nicht zeichnen.',
      ),
      _ => const Skeleton(radius: 8),
    },
  );

  Widget _side(Flashcard card, bool answer) {
    final colors = ColorScheme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Center(
          child: card.question.isEmpty
              ? _picturePart(card, answer)
              : answer
              ? Column(
                  children: [
                    Text(
                      card.question,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: TextTheme.of(context).titleSmall,
                    ),
                    const SizedBox(height: 12),
                    Expanded(child: Center(child: _picturePart(card, true))),
                  ],
                )
              : SingleChildScrollView(
                  child: Text(
                    card.question,
                    textAlign: TextAlign.center,
                    style: TextTheme.of(context).headlineSmall,
                  ),
                ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final texts = TextTheme.of(context);
    final colors = ColorScheme.of(context);
    final card = _open.firstOrNull;
    _phone = isPhone(context);
    if (_open.elementAtOrNull(1) case final next?) {
      // Ready before it is needed.
      unawaited(_picture(next, next.question.isNotEmpty));
    }
    if (card != null) unawaited(_picture(card, true));
    return _CardsFrame(
      phone: _phone,
      child: ConstrainedBox(
        constraints: _phone
            ? const BoxConstraints()
            : const BoxConstraints(maxWidth: 860, maxHeight: 680),
        child: Focus(
          autofocus: true,
          onKeyEvent: _key,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        _practice ? 'Üben' : 'Karteikarten',
                        style: texts.titleLarge,
                      ),
                    ),
                    if (card != null) ...[
                      Text(
                        '${_done + 1} von $_count',
                        style: texts.bodyMedium?.copyWith(
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      if (_phone && (_shown || card.question.isEmpty))
                        IconButton(
                          tooltip: 'Größer ansehen',
                          onPressed: () => _enlarge(card),
                          icon: const PhosphorIcon(
                            PhosphorIconsLight.magnifyingGlassPlus,
                          ),
                        ),
                    ],
                    if (_all.isNotEmpty)
                      MenuAnchor(
                        menuChildren: [
                          if (card != null)
                            MenuItemButton(
                              leadingIcon: const PhosphorIcon(
                                PhosphorIconsLight.eyeSlash,
                              ),
                              onPressed: _drop,
                              child: const Text(
                                'Diese Stelle nicht mehr abfragen',
                              ),
                            ),
                          MenuItemButton(
                            leadingIcon: const PhosphorIcon(
                              PhosphorIconsLight.export,
                            ),
                            onPressed: _toAnki,
                            child: const Text('Nach Anki ausgeben'),
                          ),
                        ],
                        builder: (_, menu, _) => IconButton(
                          tooltip: 'Mehr',
                          onPressed: () =>
                              menu.isOpen ? menu.close() : menu.open(),
                          icon: const PhosphorIcon(
                            PhosphorIconsLight.dotsThreeVertical,
                          ),
                        ),
                      ),
                    IconButton(
                      tooltip: 'Schließen',
                      onPressed: () => Navigator.pop(context),
                      icon: const PhosphorIcon(PhosphorIconsLight.x),
                    ),
                  ],
                ),
                if (_count > 0)
                  Padding(
                    padding: const EdgeInsets.only(top: 4, bottom: 16),
                    child: TweenAnimationBuilder<double>(
                      tween: Tween(end: _done / _count),
                      duration: motion(context, 420),
                      curve: Curves.easeOutCubic,
                      builder: (_, value, _) => LinearProgressIndicator(
                        value: value,
                        minHeight: 6,
                        borderRadius: BorderRadius.circular(3),
                        semanticsLabel: 'Fortschritt',
                      ),
                    ),
                  ),
                Expanded(
                  child: AnimatedSwitcher(
                    duration: motion(context, 280),
                    switchInCurve: Curves.easeOutCubic,
                    switchOutCurve: Curves.easeInCubic,
                    transitionBuilder: (child, animation) => FadeTransition(
                      opacity: animation,
                      child: SlideTransition(
                        position: Tween(
                          // The old one leaves to the other side.
                          begin: Offset(
                            child.key == ValueKey(_turn) ? .12 : -.12,
                            0,
                          ),
                          end: Offset.zero,
                        ).animate(animation),
                        child: child,
                      ),
                    ),
                    child: card == null
                        ? KeyedSubtree(
                            key: ValueKey(_turn),
                            child: _end(context),
                          )
                        : Semantics(
                            key: ValueKey(_turn),
                            button: !_shown,
                            label: _shown ? 'Antwort' : 'Frage, umdrehen',
                            child: SwipeToRate(
                              enabled: _phone && _shown,
                              onLeft: () => _rate(Known.no),
                              onRight: () => _rate(Known.yes),
                              child: GestureDetector(
                                onTap: _show,
                                child: Flip(
                                  turned: _shown,
                                  front: _side(card, false),
                                  back: _side(card, true),
                                ),
                              ),
                            ),
                          ),
                  ),
                ),
                if (card != null) ...[
                  const SizedBox(height: 16),
                  SizedBox(
                    height: 60,
                    child: AnimatedSwitcher(
                      duration: motion(context, 180),
                      child: !_shown
                          ? SizedBox.expand(
                              key: const ValueKey('zeigen'),
                              child: Press(
                                child: FilledButton(
                                  onPressed: _show,
                                  child: const Text('Antwort zeigen'),
                                ),
                              ),
                            )
                          : Row(
                              key: const ValueKey('werten'),
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              spacing: 10,
                              children: [
                                for (final known in Known.values)
                                  Expanded(
                                    child: Press(
                                      child: FilledButton(
                                        style: FilledButton.styleFrom(
                                          padding: EdgeInsets.zero,
                                          // What most people press most often
                                          // stands out.
                                          backgroundColor: known == Known.yes
                                              ? null
                                              : colors.surfaceContainerHighest,
                                          foregroundColor: known == Known.yes
                                              ? null
                                              : colors.onSurface,
                                        ),
                                        onPressed: () => _rate(known),
                                        child: Column(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Text(known.label),
                                            if (!_practice || known == Known.no)
                                              Text(
                                                pauseText(
                                                  card.progress
                                                          .next(
                                                            known,
                                                            widget.today,
                                                            pace: _pace,
                                                          )
                                                          .due -
                                                      widget.today,
                                                ),
                                                style: const TextStyle(
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.w400,
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// On a phone the cards need the whole screen.
class _CardsFrame extends StatelessWidget {
  final bool phone;
  final Widget child;
  const _CardsFrame({required this.phone, required this.child});

  @override
  Widget build(BuildContext context) => phone
      ? Dialog.fullscreen(child: SafeArea(child: child))
      : Dialog(clipBehavior: Clip.antiAlias, child: child);
}

/// A card that turns over. It can be turned back halfway.
class Flip extends StatelessWidget {
  final bool turned;
  final Widget front, back;
  const Flip({
    super.key,
    required this.turned,
    required this.front,
    required this.back,
  });

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(end: turned ? 1 : 0),
    duration: motion(context, 460),
    curve: Curves.easeInOutCubic,
    builder: (context, value, _) {
      final showsBack = value > .5;
      // Lifted a little while it turns.
      final lift = 1 - .05 * sin(value * pi);
      return Transform(
        alignment: Alignment.center,
        transform: Matrix4.identity()
          ..setEntry(3, 2, .0008)
          ..scaleByDouble(lift, lift, 1, 1)
          ..rotateY(value * pi),
        child: showsBack ? Transform.flip(flipX: true, child: back) : front,
      );
    },
  );
}
