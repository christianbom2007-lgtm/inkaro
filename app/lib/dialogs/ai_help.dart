import 'dart:async';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:butterfly/bloc/document_bloc.dart';
import 'package:butterfly/cubits/settings.dart';
import 'package:butterfly/dialogs/export/batch.dart';
import 'package:butterfly/dialogs/flashcards.dart';
import 'package:butterfly/models/ai_answer.dart';
import 'package:butterfly/models/edition.dart';
import 'package:butterfly/models/flashcards.dart';
import 'package:butterfly/services/ai_marks.dart';
import 'package:butterfly/services/ai_pages.dart';
import 'package:butterfly/services/logger.dart';
import 'package:butterfly/services/note_export.dart';
import 'package:butterfly/services/readable_text.dart';
import 'package:butterfly/widgets/feel.dart';
import 'package:butterfly/widgets/motion.dart';
import 'package:butterfly/widgets/symbol.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

/// Copies a question for an AI and turns its answer into marker strokes, study
/// sheets and cards. The app itself never talks to an AI.
Future<void> showAiHelp(BuildContext context) async {
  final bloc = context.read<DocumentBloc>();
  final state = bloc.state;
  if (state is! DocumentLoadSuccess) return;
  final withCards = AppPart.cards.isOn(context.read<SettingsCubit>().state);
  final messenger = ScaffoldMessenger.maybeOf(context);
  final note = await state.saveData();
  if (!context.mounted) return;
  final result = await openDialog<AiResult>(
    context: context,
    // A long answer must not be lost by a tap beside the window.
    barrierDismissible: false,
    builder: (_) => AiHelpDialog(
      note: note,
      title: state.metadata.name,
      page: note.getPageIndex(state.pageName) ?? 0,
      paperPage: state.page,
      known: {
        for (final entry in storedCards(state.info.extra).values)
          if (entry['f'] case final String question when entry['weg'] != true)
            sameQuestion(question),
      },
      withCards: withCards,
      onPdf: () =>
          showExportDialog(context, bloc: bloc, format: .pdf, allPages: true),
    ),
  );
  if (result == null || bloc.isClosed) return;
  try {
    await takeOver(bloc, result);
  } catch (error, stackTrace) {
    talker.error('KI-Hilfe', error, stackTrace);
    messenger?.showSnackBar(
      const SnackBar(
        content: Text('Nicht alles ließ sich in das Notizbuch übernehmen.'),
      ),
    );
    return;
  }
  messenger?.showSnackBar(
    SnackBar(
      persist: false,
      content: Text('Übernommen: ${result.summary}'),
      action: result.cards.isEmpty
          ? null
          : SnackBarAction(
              label: 'Lernen',
              onPressed: () {
                if (context.mounted) unawaited(showFlashcards(context, bloc));
              },
            ),
    ),
  );
}

/// What was chosen in the preview.
class AiResult {
  final List<FoundMark> marks;
  final List<DocumentPage> sheets, cardPages;
  final Map<String, Map<String, dynamic>> cards;
  const AiResult({
    this.marks = const [],
    this.sheets = const [],
    this.cardPages = const [],
    this.cards = const {},
  });

  bool get isEmpty => marks.isEmpty && sheets.isEmpty && cards.isEmpty;

  String get summary => [
    if (marks.isNotEmpty) countOf(marks.length, 'Markierung', 'Markierungen'),
    if (sheets.isNotEmpty) 'Lernzettel',
    if (cards.isNotEmpty) countOf(cards.length, 'Karteikarte', 'Karteikarten'),
  ].join(', ');
}

String countOf(int count, String one, String many) =>
    '$count ${count == 1 ? one : many}';

/// Puts everything into the open notebook. New sheets come at the end, so that
/// the numbers of the others stay as the AI knows them.
Future<void> takeOver(DocumentBloc bloc, AiResult result) async {
  final start = bloc.state;
  if (start is! DocumentLoadSuccess) return;
  // Every change starts from the state before it, so each one has to be done
  // before the next begins.
  Future<void> change(
    DocumentEvent event,
    bool Function(DocumentLoadSuccess state) isDone,
  ) async {
    bool done(DocumentState state) =>
        state is! DocumentLoadSuccess || isDone(state);
    final waiting = bloc.stream
        .firstWhere(done)
        .timeout(const Duration(seconds: 20));
    bloc.add(event);
    await waiting;
  }

  final strokes = <String, List<PadElement>>{};
  for (final mark in result.marks) {
    (strokes[mark.page] ??= []).addAll(markerStrokes(mark, start.info.tools));
  }
  for (final MapEntry(key: page, value: elements) in strokes.entries) {
    final id = elements.last.id;
    await change(
      ElementsCreated(elements, pageName: page),
      (state) =>
          (state.pageName == page ? state.page : state.data.getPage(page))
              ?.content
              .any((e) => e.id == id) ??
          true,
    );
  }
  final pages = [
    for (final page in result.sheets) ('Lernzettel', page),
    for (final page in result.cardPages) ('Karteikarten', page),
  ];
  final now = bloc.state;
  if (pages.isNotEmpty && now is DocumentLoadSuccess) {
    final count = now.data.getPages().length + pages.length;
    await change(
      PagesAdded([
        for (final (name, page) in pages)
          PageAddedDetails(name: name, page: page, addNumber: false),
      ]),
      (state) => state.data.getPages().length >= count,
    );
  }
  final last = bloc.state;
  if (result.cards.isNotEmpty && last is DocumentLoadSuccess) {
    bloc.add(
      NoteExtraChanged(flashcardsKey, {
        ...storedCards(last.info.extra),
        ...result.cards,
      }),
    );
  }
}

enum _Scope {
  page('Diese Seite'),
  part('Auswahl'),
  all('Alles');

  final String label;
  const _Scope(this.label);
}

/// What the answer brought, before anything is changed.
class _Preview {
  final List<(AiMark, FoundMark?)> marks;
  final List<DocumentPage> sheets;
  final List<ui.Image> pictures;
  final List<AiCard> cards;
  const _Preview(this.marks, this.sheets, this.pictures, this.cards);
}

class AiHelpDialog extends StatefulWidget {
  final NoteData note;
  final String title;

  /// The open page, counted from 0, and how it looks.
  final int page;
  final DocumentPage paperPage;

  /// Questions the notebook asks already, see [sameQuestion].
  final Set<String> known;
  final bool withCards;
  final Future<void> Function() onPdf;

  const AiHelpDialog({
    super.key,
    required this.note,
    required this.title,
    required this.page,
    required this.paperPage,
    required this.onPdf,
    this.known = const {},
    this.withCards = true,
  });

  @override
  State<AiHelpDialog> createState() => _AiHelpDialogState();
}

class _AiHelpDialogState extends State<AiHelpDialog> {
  /// Most AIs refuse longer messages, and so does the clipboard of Android.
  static const _mostText = 150000;

  late final int _count = max(1, widget.note.getPages().length);
  late final _paper = paperLike(widget.paperPage);
  late final _tasks = {
    for (final task in AiTask.values)
      if (task != AiTask.cards || widget.withCards) task,
  };
  late _Scope _scope = _count == 1 ? _Scope.page : _Scope.all;
  late var _range = RangeValues(1, _count.toDouble());
  bool _withText = true, _copying = false, _copied = false, _working = false;
  String? _problem;

  /// Pages with handwriting or pictures, which the text says nothing about.
  List<int> _drawn = const [];

  int _step = 0;
  final _answer = TextEditingController();
  AiAnswer _parsed = const AiAnswer();
  String _last = '';

  _Preview? _preview;
  final _withoutMarks = <int>{}, _withoutCards = <int>{};
  bool _withSheet = true;

  @override
  void initState() {
    super.initState();
    _answer.addListener(_changed);
  }

  @override
  void dispose() {
    _answer.dispose();
    _dropPreview();
    super.dispose();
  }

  void _dropPreview() {
    for (final picture in _preview?.pictures ?? const <ui.Image>[]) {
      picture.dispose();
    }
    _preview = null;
  }

  void _changed() {
    if (_answer.text == _last) return;
    setState(() {
      _last = _answer.text;
      final parsed = isAiPrompt(_last)
          ? const AiAnswer()
          : AiAnswer.parse(_last);
      _parsed = widget.withCards
          ? parsed
          : AiAnswer(marks: parsed.marks, sheet: parsed.sheet);
      _dropPreview();
    });
  }

  bool _isWanted(int index) => switch (_scope) {
    _Scope.page => index == widget.page,
    _Scope.all => true,
    _Scope.part =>
      index + 1 >= _range.start.round() && index + 1 <= _range.end.round(),
  };

  Future<void> _copy() async {
    setState(() {
      _copying = true;
      _problem = null;
    });
    String? problem;
    var drawn = const <int>[];
    try {
      final notes = await notebookMarkdown(
        widget.note,
        widget.title,
        only: _isWanted,
        between: () => Future<void>.delayed(Duration.zero),
      );
      drawn = [
        for (final match in RegExp(
          r'^\*[^*\n]+: siehe Seite (\d+) der PDF-Datei',
          multiLine: true,
        ).allMatches(notes))
          int.parse(match[1]!),
      ];
      if (_withText && notes.length > _mostText) {
        problem =
            'Das sind ${(notes.length / 1000).round()}.000 Zeichen, zu viel '
            'für eine Nachricht. Wähle weniger Seiten oder schalte „Text '
            'mitgeben“ aus und hänge das PDF an.';
      } else {
        await Clipboard.setData(
          ClipboardData(
            text: aiPrompt(
              tasks: _tasks,
              title: widget.title,
              text: _withText ? notes : null,
            ),
          ),
        );
      }
    } catch (error, stackTrace) {
      talker.error('KI-Hilfe', error, stackTrace);
      problem = 'Der Prompt ließ sich nicht kopieren.';
    }
    if (!mounted) return;
    setState(() {
      _copying = false;
      _problem = problem;
      if (problem != null) return;
      _drawn = drawn;
      _copied = true;
      _step = 1;
    });
  }

  Future<void> _paste() async {
    final text = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
    if (!mounted || text == null || text.trim().isEmpty) return;
    _answer.text = text;
  }

  Future<void> _look() async {
    if (_preview != null) return setState(() => _step = 2);
    final answer = _parsed, source = _last;
    setState(() {
      _working = true;
      _problem = null;
    });
    final finder = MarkFinder(widget.note);
    final pictures = <ui.Image>[];
    _Preview? preview;
    try {
      final marks = [
        for (final mark in answer.marks) (mark, await finder.find(mark)),
      ];
      final sheets = answer.sheet.isEmpty
          ? const <DocumentPage>[]
          : await buildStudySheet(answer.sheet, _paper, note: widget.note);
      // The first ones show well enough what it will look like.
      for (final sheet in sheets.take(6)) {
        pictures.add(
          await drawPage(
            widget.note,
            sheet,
            part: _written(sheet),
            scaleFor: (bounds) => 1100 / bounds.longestSide,
          ),
        );
      }
      preview = _Preview(marks, sheets, pictures, answer.cards);
    } catch (error, stackTrace) {
      talker.error('KI-Hilfe, Vorschau', error, stackTrace);
    } finally {
      await finder.dispose();
    }
    if (!mounted || source != _last || preview == null) {
      for (final picture in pictures) {
        picture.dispose();
      }
      if (mounted) {
        setState(() {
          _working = false;
          if (preview == null) {
            _problem = 'Die Antwort ließ sich nicht verarbeiten.';
          }
        });
      }
      return;
    }
    setState(() {
      _working = false;
      _preview = preview;
      _withSheet = true;
      _withoutMarks.clear();
      _withoutCards
        ..clear()
        ..addAll([
          for (final (index, card) in answer.cards.indexed)
            if (widget.known.contains(sameQuestion(card.question))) index,
        ]);
      _step = 2;
    });
  }

  /// The sheet without its empty lower part, so that it can be read.
  static Rect _written(DocumentPage sheet) {
    final area = sheet.areas.single;
    final lowest = sheet.content
        .whereType<TextElement>()
        .map((e) => e.position.y)
        .fold(0.0, max);
    return Rect.fromLTWH(
      0,
      0,
      area.width,
      min(area.height, max(area.width * .6, lowest + 120)),
    );
  }

  List<FoundMark> get _chosenMarks => [
    for (final (index, (_, found)) in (_preview?.marks ?? const []).indexed)
      if (found != null && !_withoutMarks.contains(index)) found,
  ];

  List<AiCard> get _chosenCards => [
    for (final (index, card) in (_preview?.cards ?? const <AiCard>[]).indexed)
      if (!_withoutCards.contains(index)) card,
  ];

  bool get _hasChosen =>
      _chosenMarks.isNotEmpty ||
      _chosenCards.isNotEmpty ||
      _withSheet && (_preview?.sheets.isNotEmpty ?? false);

  Future<void> _take() async {
    final preview = _preview;
    if (preview == null || _working) return;
    setState(() => _working = true);
    try {
      final chosen = _chosenCards;
      final cards = chosen.isEmpty
          ? null
          : await buildCardPages(
              chosen,
              _paper,
              note: widget.note,
              today: dayNumber(DateTime.now()),
            );
      if (!mounted) return;
      Navigator.pop(
        context,
        AiResult(
          marks: _chosenMarks,
          sheets: _withSheet ? preview.sheets : const [],
          cardPages: cards?.pages ?? const [],
          cards: cards?.cards ?? const {},
        ),
      );
    } catch (error, stackTrace) {
      talker.error('KI-Hilfe, Karten', error, stackTrace);
      if (!mounted) return;
      setState(() {
        _working = false;
        _problem = 'Die Karteikarten ließen sich nicht anlegen.';
      });
    }
  }

  // What is seen.

  Widget _title(String text) => Padding(
    padding: const EdgeInsets.only(top: 20, bottom: 8),
    child: Text(text, style: TextTheme.of(context).titleSmall),
  );

  Widget _hint(String text, {IconData? icon, bool isProblem = false}) {
    final colors = ColorScheme.of(context);
    final color = isProblem ? colors.onErrorContainer : colors.onSurfaceVariant;
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isProblem
            ? colors.errorContainer
            : colors.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          PhosphorIcon(
            icon ??
                (isProblem
                    ? PhosphorIconsLight.warning
                    : PhosphorIconsLight.info),
            size: 20,
            color: color,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(text, style: TextStyle(color: color)),
          ),
        ],
      ),
    );
  }

  Widget _asking() => ListView(
    children: [
      const Text(
        'Inkaro schreibt den Prompt, du gibst ihn einer KI deiner Wahl. Ihre '
        'Antwort kommt danach hier hinein.',
      ),
      _title('Was möchtest du haben?'),
      for (final task in AiTask.values)
        if (task != AiTask.cards || widget.withCards)
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            title: Text(task.label),
            subtitle: Text(task.hint),
            value: _tasks.contains(task),
            onChanged: (value) =>
                setState(() => value! ? _tasks.add(task) : _tasks.remove(task)),
          ),
      if (_count > 1) ...[
        _title('Welche Seiten?'),
        SegmentedButton<_Scope>(
          showSelectedIcon: false,
          segments: [
            for (final scope in _Scope.values)
              ButtonSegment(value: scope, label: Text(scope.label)),
          ],
          selected: {_scope},
          onSelectionChanged: (value) => setState(() {
            _scope = value.first;
            _problem = null;
          }),
        ),
        if (_scope == _Scope.part)
          Row(
            children: [
              Expanded(
                child: RangeSlider(
                  min: 1,
                  max: _count.toDouble(),
                  divisions: _count - 1,
                  values: _range,
                  labels: RangeLabels(
                    '${_range.start.round()}',
                    '${_range.end.round()}',
                  ),
                  onChanged: (value) => setState(() {
                    _range = value;
                    _problem = null;
                  }),
                ),
              ),
              SizedBox(
                width: 110,
                child: Text(
                  'Seite ${_range.start.round()} bis ${_range.end.round()}',
                  textAlign: TextAlign.end,
                ),
              ),
            ],
          ),
      ],
      const SizedBox(height: 8),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Text mitgeben'),
        subtitle: Text(
          _withText
              ? 'Getipptes und der Text aus PDFs stehen im Prompt.'
              : 'Der Prompt verweist auf das PDF, das du selbst anhängst.',
        ),
        value: _withText,
        onChanged: (value) => setState(() {
          _withText = value;
          _problem = null;
        }),
      ),
      _hint(
        'Die App verschickt nichts. Was du in eine KI einfügst, liest aber ihr '
        'Anbieter mit.',
        icon: PhosphorIconsLight.shieldCheck,
      ),
      if (_problem case final problem?) _hint(problem, isProblem: true),
    ],
  );

  Widget _answering() {
    final isPrompt = isAiPrompt(_last);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          _copied
              ? 'Der Prompt ist kopiert. Füge ihn in ChatGPT, Claude oder eine '
                    'andere KI ein und kopiere die ganze Antwort hierher.'
              : 'Füge hier die ganze Antwort der KI ein.',
        ),
        if (_copied && (!_withText || _drawn.isNotEmpty)) ...[
          _hint(
            _withText
                ? '${_drawn.length == 1 ? 'Auf Seite ${_drawn.single} stehen' : 'Auf ${_drawn.length} Seiten stehen'} '
                      'Handschrift oder Bilder. Die KI sieht sie nur, wenn du '
                      'das PDF anhängst.'
                : 'Hänge das PDF des ganzen Notizbuchs an.',
            icon: PhosphorIconsLight.paperclip,
          ),
          TextButton.icon(
            onPressed: widget.onPdf,
            icon: const PhosphorIcon(PhosphorIconsLight.filePdf),
            label: const Text('PDF speichern'),
          ),
        ],
        const SizedBox(height: 12),
        Expanded(
          child: TextField(
            controller: _answer,
            expands: true,
            maxLines: null,
            textAlignVertical: TextAlignVertical.top,
            decoration: InputDecoration(
              hintText: 'Antwort der KI',
              border: const OutlineInputBorder(),
              suffixIcon: _last.isEmpty
                  ? null
                  : Align(
                      alignment: Alignment.topRight,
                      widthFactor: 1,
                      child: IconButton(
                        tooltip: 'Leeren',
                        onPressed: _answer.clear,
                        icon: const PhosphorIcon(PhosphorIconsLight.x),
                      ),
                    ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Press(
              child: OutlinedButton.icon(
                onPressed: _paste,
                icon: const PhosphorIcon(PhosphorIconsLight.clipboardText),
                label: const Text('Einfügen'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                isPrompt
                    ? 'Das ist noch der Prompt, nicht die Antwort.'
                    : _last.trim().isEmpty
                    ? ''
                    : _parsed.isEmpty
                    ? 'Darin steht nichts, was sich übernehmen lässt.'
                    : 'Erkannt: ${[if (_parsed.marks.isNotEmpty) countOf(_parsed.marks.length, 'Stelle', 'Stellen'), if (_parsed.sheet.isNotEmpty) 'Lernzettel', if (_parsed.cards.isNotEmpty) countOf(_parsed.cards.length, 'Karte', 'Karten')].join(', ')}',
              ),
            ),
          ],
        ),
        if (_problem case final problem?) _hint(problem, isProblem: true),
      ],
    );
  }

  Widget _looking(_Preview preview) {
    final missing = preview.marks.where((e) => e.$2 == null).length;
    final quiet = TextStyle(color: ColorScheme.of(context).onSurfaceVariant);
    return CustomScrollView(
      slivers: [
        if (preview.sheets.isNotEmpty) ...[
          SliverToBoxAdapter(
            child: SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Lernzettel'),
              subtitle: Text(
                '${countOf(preview.sheets.length, 'Seite', 'Seiten')} am Ende '
                'des Notizbuchs, zum Weiterschreiben',
              ),
              value: _withSheet,
              onChanged: (value) => setState(() => _withSheet = value),
            ),
          ),
          SliverToBoxAdapter(
            child: AnimatedOpacity(
              opacity: _withSheet ? 1 : .35,
              duration: motion(context, 200),
              child: SizedBox(
                height: 300,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: preview.pictures.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 12),
                  itemBuilder: (context, index) => Semantics(
                    label: 'Lernzettel, Seite ${index + 1}',
                    image: true,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: RawImage(
                        image: preview.pictures[index],
                        height: 300,
                        fit: BoxFit.contain,
                        filterQuality: FilterQuality.medium,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
        if (preview.marks.isNotEmpty) ...[
          SliverToBoxAdapter(
            child: _title(
              missing == 0
                  ? 'Markierungen'
                  : 'Markierungen, ${preview.marks.length - missing} von '
                        '${preview.marks.length} gefunden',
            ),
          ),
          SliverList.builder(
            itemCount: preview.marks.length,
            itemBuilder: (context, index) {
              final (mark, found) = preview.marks[index];
              return CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: Text(mark.quote),
                subtitle: Text(
                  found != null
                      ? 'Seite ${found.number}'
                      : 'Steht so nicht im Text, vielleicht in Handschrift '
                            'oder einem Bild',
                ),
                value: found != null && !_withoutMarks.contains(index),
                onChanged: found == null
                    ? null
                    : (value) => setState(
                        () => value!
                            ? _withoutMarks.remove(index)
                            : _withoutMarks.add(index),
                      ),
              );
            },
          ),
        ],
        if (preview.cards.isNotEmpty) ...[
          SliverToBoxAdapter(child: _title('Karteikarten')),
          SliverList.builder(
            itemCount: preview.cards.length,
            itemBuilder: (context, index) {
              final card = preview.cards[index];
              final isKnown = widget.known.contains(
                sameQuestion(card.question),
              );
              return CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: Text(card.question),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      AiAnswer.blocksOf(card.answer)
                          .map((e) => '${e.bullet} ${e.text}'.trim())
                          .join('\n'),
                      maxLines: 6,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (isKnown)
                      Text('Diese Frage gibt es schon.', style: quiet),
                  ],
                ),
                value: !_withoutCards.contains(index),
                onChanged: (value) => setState(
                  () => value!
                      ? _withoutCards.remove(index)
                      : _withoutCards.add(index),
                ),
              );
            },
          ),
        ],
        if (_problem case final problem?)
          SliverToBoxAdapter(child: _hint(problem, isProblem: true)),
      ],
    );
  }

  Widget _button(String label, bool busy, String? reason, VoidCallback press) =>
      SaysWhy(
        reason: reason,
        child: FilledButton(
          onPressed: reason != null || busy ? null : press,
          child: busy
              ? const SizedBox.square(
                  dimension: 20,
                  child: CircularProgressIndicator(strokeWidth: 2.2),
                )
              : Text(label),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final preview = _preview;
    final narrow = MediaQuery.sizeOf(context).width < 600;
    return Dialog(
      clipBehavior: Clip.antiAlias,
      insetPadding: narrow
          ? const EdgeInsets.all(12)
          : const EdgeInsets.symmetric(horizontal: 40, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720, maxHeight: 760),
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            narrow ? 16 : 24,
            12,
            narrow ? 16 : 24,
            16,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'KI-Hilfe',
                      style: TextTheme.of(context).titleLarge,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Schließen',
                    onPressed: () => Navigator.pop(context),
                    icon: const PhosphorIcon(PhosphorIconsLight.x),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              SegmentedButton<int>(
                showSelectedIcon: false,
                segments: [
                  const ButtonSegment(value: 0, label: Text('1. Prompt')),
                  const ButtonSegment(value: 1, label: Text('2. Antwort')),
                  ButtonSegment(
                    value: 2,
                    enabled: preview != null,
                    label: const Text('3. Vorschau'),
                  ),
                ],
                selected: {_step},
                onSelectionChanged: (value) => setState(() {
                  _step = value.first;
                  _problem = null;
                }),
              ),
              const SizedBox(height: 16),
              Expanded(
                child: AnimatedSwitcher(
                  duration: motion(context, 220),
                  child: KeyedSubtree(
                    key: ValueKey(_step),
                    child: switch (_step) {
                      0 => _asking(),
                      2 when preview != null => _looking(preview),
                      _ => _answering(),
                    },
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Align(
                alignment: Alignment.centerRight,
                child: switch (_step) {
                  0 => _button(
                    'Prompt kopieren',
                    _copying,
                    _tasks.isEmpty
                        ? 'Wähle zuerst, was du haben möchtest'
                        : null,
                    _copy,
                  ),
                  2 when preview != null => _button(
                    'Übernehmen',
                    _working,
                    _hasChosen ? null : 'Es ist nichts ausgewählt',
                    _take,
                  ),
                  _ => _button(
                    'Vorschau',
                    _working,
                    _parsed.isEmpty ? 'Füge zuerst die Antwort ein' : null,
                    _look,
                  ),
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}
