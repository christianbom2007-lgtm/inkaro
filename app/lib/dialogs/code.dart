import 'dart:async';
import 'dart:math';

import 'package:butterfly/bloc/document_bloc.dart';
import 'package:butterfly/cubits/editor_controller.dart';
import 'package:butterfly/helpers/brightness.dart';
import 'package:butterfly/services/code_note.dart';
import 'package:butterfly/services/convert/code.dart';
import 'package:butterfly/services/drawing.dart';
import 'package:butterfly/services/run/runner.dart';
import 'package:butterfly/widgets/feel.dart';
import 'package:butterfly/widgets/motion.dart';
import 'package:butterfly/widgets/symbol.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

const _codeKey = 'programm';

bool get _hasKeyboard => switch (defaultTargetPlatform) {
  .windows || .linux || .macOS => true,
  _ => false,
};

/// The program a picture on the page shows, or null.
CodeNote? codeIn(PadElement element) =>
    element is SvgElement ? CodeNote.fromJson(element.extra[_codeKey]) : null;

/// Writes and runs a small program and puts it on the page. With [old] it is
/// changed at its place. Nothing runs before somebody asks for it here.
Future<void> showCodeDialog(
  BuildContext context,
  EditorController controller,
  DocumentBloc bloc, [
  PadElement? old,
]) async {
  final state = bloc.state;
  if (state is! DocumentLoadSuccess) return;
  final dark = isDarkGround(state.page.backgrounds);
  final note = await openDialog<CodeNote>(
    context: context,
    builder: (_) => CodeDialog(
      start: old == null ? const CodeNote() : codeIn(old) ?? const CodeNote(),
      isNew: old == null,
    ),
  );
  if (note == null || bloc.isClosed) return;
  final picture = note.toSvg(dark: dark);
  placeDrawing(
    context,
    controller,
    bloc,
    svg: picture.svg,
    size: Size(picture.width, picture.height),
    extra: {_codeKey: note.toJson()},
    old: old,
    pageName: state.pageName,
  );
}

const _style = TextStyle(
  fontFamily: 'RobotoMono',
  fontFamilyFallback: ['Roboto', 'sans-serif'],
  fontSize: 14,
  height: 1.45,
  letterSpacing: 0,
);

/// Colours the program while it is typed.
class _CodeController extends TextEditingController {
  CodeLanguage language;
  bool dark = true;
  (String, CodeLanguage, bool)? _key;
  List<TextSpan> _spans = const [];
  _CodeController({super.text, required this.language});

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final key = (text, language, dark);
    if (key != _key) {
      _key = key;
      _spans = [
        for (final (i, line) in colourCode(
          text,
          language.extension,
        ).indexed) ...[
          if (i > 0) const TextSpan(text: '\n'),
          for (final span in line)
            TextSpan(
              text: span.text,
              style: TextStyle(
                color: Color(
                  0xFF000000 |
                      int.parse(
                        CodeNote.colourOf(span.color, dark).substring(1),
                        radix: 16,
                      ),
                ),
                fontWeight: span.bold ? FontWeight.w700 : null,
              ),
            ),
        ],
      ];
    }
    return TextSpan(style: style, children: _spans);
  }
}

/// Keeps the indent on a new line, one step deeper after what opens a block.
class _Indent extends TextInputFormatter {
  final CodeLanguage Function() language;
  _Indent(this.language);

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue old,
    TextEditingValue now,
  ) {
    final at = now.selection.baseOffset;
    if (now.text.length != old.text.length + 1 ||
        !now.selection.isCollapsed ||
        at < 1 ||
        now.text[at - 1] != '\n' ||
        now.composing.isValid) {
      return now;
    }
    final before = now.text.substring(0, at - 1);
    final line = before.substring(before.lastIndexOf('\n') + 1);
    var indent = RegExp(r'^[ \t]*').stringMatch(line)!;
    final end = line.trimRight();
    if (language() == .python ? end.endsWith(':') : end.endsWith('{')) {
      indent += _step(language());
    }
    if (indent.isEmpty) return now;
    return TextEditingValue(
      text: now.text.replaceRange(at, at, indent),
      selection: TextSelection.collapsed(offset: at + indent.length),
    );
  }
}

String _step(CodeLanguage language) => language == .python ? '    ' : '  ';

class CodeDialog extends StatefulWidget {
  final CodeNote start;
  final bool isNew;
  const CodeDialog({super.key, required this.start, this.isNew = true});

  @override
  State<CodeDialog> createState() => _CodeDialogState();
}

class _CodeDialogState extends State<CodeDialog> {
  static const _keys = {
    CodeLanguage.python: ['⇥', ':', '(', ')', '[', ']', '=', '"', '#', '_'],
    CodeLanguage.javascript: ['⇥', '{', '}', '(', ')', '=', ';', '"', '=>'],
  };

  static const _examples = {
    CodeLanguage.python: {
      'Schleife': 'for i in range(1, 6):\n    print(i, "mal 7 ist", i * 7)',
      'Funktion':
          'def fakultaet(n):\n'
          '    if n <= 1:\n'
          '        return 1\n'
          '    return n * fakultaet(n - 1)\n\n'
          'for n in range(1, 8):\n'
          '    print(f"{n}! = {fakultaet(n)}")',
      'Sortieren':
          'zahlen = [42, 7, 19, 3, 25]\n\n'
          'for ende in range(len(zahlen) - 1, 0, -1):\n'
          '    for i in range(ende):\n'
          '        if zahlen[i] > zahlen[i + 1]:\n'
          '            zahlen[i], zahlen[i + 1] = zahlen[i + 1], zahlen[i]\n'
          '    print(zahlen)',
    },
    CodeLanguage.javascript: {
      'Schleife':
          'for (let i = 1; i <= 5; i++) {\n'
          r'  console.log(`${i} mal 7 ist ${i * 7}`);'
          '\n}',
      'Funktion':
          'const quadrat = (x) => x * x;\n\n'
          'const zahlen = [1, 2, 3, 4];\n'
          'console.log(zahlen.map(quadrat));',
      'Klasse':
          'class Konto {\n'
          '  stand = 0;\n'
          '  einzahlen(betrag) {\n'
          '    this.stand += betrag;\n'
          '    return this;\n'
          '  }\n'
          '}\n\n'
          'console.log(new Konto().einzahlen(20).einzahlen(5));',
    },
  };

  late CodeLanguage _language = widget.start.language;
  late final _code = _CodeController(
    text: widget.start.source,
    language: _language,
  );
  final _node = FocusNode(), _along = ScrollController();
  final _outputKey = GlobalKey();
  CodeRun? _run;
  RunResult? _result;

  /// The source the result belongs to. After a change it is out of date.
  String? _ran;
  late bool _withOutput =
      widget.isNew ||
      widget.start.output != null ||
      widget.start.problem != null;

  @override
  void initState() {
    super.initState();
    if (widget.start case CodeNote(:final output, :final problem)
        when output != null || problem != null) {
      _result = RunResult(output ?? '', problem);
      _ran = widget.start.source;
    }
    _node.onKeyEvent = _key;
    _code.addListener(_changed);
  }

  String _last = '';
  void _changed() {
    if (_code.text == _last) return;
    setState(() => _last = _code.text);
  }

  @override
  void dispose() {
    _run?.stop();
    _code.dispose();
    _node.dispose();
    _along.dispose();
    super.dispose();
  }

  bool get _isNow => _ran == _code.text && _result != null;

  String? get _problem => _code.text.trim().isEmpty
      ? 'Schreibe zuerst ein paar Zeilen'
      : _code.text.length > CodeNote.maxLength
      ? 'Das Programm ist zu lang'
      : null;

  KeyEventResult _key(FocusNode _, KeyEvent event) {
    if (event is KeyUpEvent) return .ignored;
    final keys = HardwareKeyboard.instance;
    if (event.logicalKey == LogicalKeyboardKey.enter &&
        (keys.isControlPressed || keys.isMetaPressed)) {
      if (_problem == null) _start();
      return .handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.tab && !keys.isControlPressed) {
      keys.isShiftPressed ? _outdent() : _insert(_step(_language));
      return .handled;
    }
    return .ignored;
  }

  void _insert(String text) {
    final at = _code.selection.isValid
        ? _code.selection
        : TextSelection.collapsed(offset: _code.text.length);
    _code.value = TextEditingValue(
      text: _code.text.replaceRange(at.start, at.end, text),
      selection: TextSelection.collapsed(offset: at.start + text.length),
    );
    _node.requestFocus();
  }

  void _outdent() {
    final at = _code.selection.start;
    if (at < 0) return;
    final from = at == 0 ? 0 : _code.text.lastIndexOf('\n', at - 1) + 1;
    final blank = RegExp('^ {1,${_step(_language).length}}')
        .stringMatch(_code.text.substring(from));
    if (blank == null) return;
    _code.value = TextEditingValue(
      text: _code.text.replaceRange(from, from + blank.length, ''),
      selection: TextSelection.collapsed(offset: max(from, at - blank.length)),
    );
  }

  Future<void> _start() async {
    _run?.stop();
    final source = _code.text;
    final run = CodeRun(
      _language,
      source,
      onOutput: (output) {
        if (mounted) setState(() => _result = RunResult(output));
      },
    );
    setState(() {
      _run = run;
      _result = null;
      _ran = source;
      _withOutput = true;
    });
    final result = await run.result;
    if (!mounted || _run != run) return;
    setState(() {
      _run = null;
      _result = result;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_outputKey.currentContext case final context? when context.mounted) {
        Scrollable.ensureVisible(
          context,
          alignmentPolicy: .keepVisibleAtEnd,
          duration: motion(context, 260),
          curve: Curves.easeOutCubic,
        );
      }
    });
  }

  void _take() => Navigator.pop(
    context,
    CodeNote(
      language: _language,
      source: _code.text.trimRight(),
      output: _withOutput && _isNow ? _result!.output : null,
      problem: _withOutput && _isNow ? _shownProblem : null,
    ),
  );

  String? get _shownProblem {
    final result = _result;
    if (result?.problem == null) return null;
    return result!.line == null
        ? result.problem
        : 'Zeile ${result.line}: ${result.problem}';
  }

  @override
  Widget build(BuildContext context) {
    final colors = ColorScheme.of(context);
    final dark = Theme.brightnessOf(context) == Brightness.dark;
    _code.dark = dark;
    final running = _run != null, problem = _problem;
    final touch =
        defaultTargetPlatform == .android || defaultTargetPlatform == .iOS;
    return AlertDialog(
      title: const Text('Code'),
      scrollable: true,
      content: SizedBox(
        width: 720,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                SegmentedButton<CodeLanguage>(
                  showSelectedIcon: false,
                  segments: [
                    for (final language in CodeLanguage.values)
                      ButtonSegment(
                        value: language,
                        label: Text(language.label),
                      ),
                  ],
                  selected: {_language},
                  onSelectionChanged: (value) => setState(() {
                    _language = _code.language = value.single;
                    _ran = null;
                  }),
                ),
                const Spacer(),
                AnimatedSwitcher(
                  duration: motion(context, 180),
                  child: running
                      ? Press(
                          key: const ValueKey('stop'),
                          child: OutlinedButton.icon(
                            onPressed: () => _run?.stop(),
                            icon: const SizedBox.square(
                              dimension: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                            label: const Text('Anhalten'),
                          ),
                        )
                      : SaysWhy(
                          key: const ValueKey('start'),
                          reason: problem,
                          child: Press(
                            child: FilledButton.tonalIcon(
                              onPressed: problem == null ? _start : null,
                              icon: const PhosphorIcon(PhosphorIconsLight.play),
                              label: const Text('Ausführen'),
                            ),
                          ),
                        ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            _editor(colors, dark),
            if (_code.text.isEmpty) ...[
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    'Zum Anfangen:',
                    style: TextStyle(color: colors.onSurfaceVariant),
                  ),
                  for (final (i, MapEntry(:key, :value))
                      in _examples[_language]!.entries.indexed)
                    Appear(
                      index: i,
                      child: ActionChip(
                        label: Text(key),
                        onPressed: () {
                          _code.text = value;
                          _node.requestFocus();
                        },
                      ),
                    ),
                ],
              ),
            ] else if (touch) ...[
              const SizedBox(height: 8),
              SideFade(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final key in _keys[_language]!)
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: ActionChip(
                            tooltip: key == '⇥' ? 'Einrücken' : null,
                            label: key == '⇥'
                                ? const PhosphorIcon(
                                    PhosphorIconsLight.arrowLineRight,
                                    size: 18,
                                  )
                                : Text(key, style: _style),
                            onPressed: () =>
                                _insert(key == '⇥' ? _step(_language) : key),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
            AnimatedSize(
              duration: motion(context, 240),
              curve: Curves.easeOutCubic,
              alignment: Alignment.topCenter,
              child: _result == null && !running
                  ? const SizedBox(width: double.infinity)
                  : _output(colors, running),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Abbrechen'),
        ),
        SaysWhy(
          reason: running ? 'Das Programm läuft noch' : problem,
          child: FilledButton(
            onPressed: running || problem != null ? null : _take,
            child: Text(
              widget.isNew ? 'Auf das Blatt legen' : 'Änderung übernehmen',
            ),
          ),
        ),
      ],
    );
  }

  Widget _editor(ColorScheme colors, bool dark) {
    final lines = '\n'.allMatches(_code.text).length + 1;
    final longest = _code.text
        .split('\n')
        .fold(0, (most, line) => max(most, line.length));
    final wrong = _isNow ? _result?.line : null;
    final scale = MediaQuery.textScalerOf(context);
    final column = scale.scale(_style.fontSize!) * .6001;
    // A dialog cannot ask how wide its parts are, so this is worked out: the
    // edges of the window and the dialog, then the numbers.
    final room =
        min(720.0, MediaQuery.sizeOf(context).width - 128) -
        20 -
        '$lines'.length * column;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: dark ? const Color(0xFF17191E) : const Color(0xFFF7F8FB),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 4, 12),
            child: ExcludeSemantics(
              child: Text.rich(
                TextSpan(
                  children: [
                    for (var i = 1; i <= lines; i++)
                      TextSpan(
                        text: '$i${i == lines ? '' : '\n'}',
                        style: i == wrong
                            ? TextStyle(
                                color: colors.error,
                                fontWeight: FontWeight.w700,
                              )
                            : null,
                      ),
                  ],
                ),
                textAlign: TextAlign.right,
                style: _style.copyWith(
                  color: colors.onSurfaceVariant.withValues(alpha: .7),
                ),
                strutStyle: StrutStyle.fromTextStyle(
                  _style,
                  forceStrutHeight: true,
                ),
              ),
            ),
          ),
          Expanded(
            // Lines do not break here, so that their numbers fit.
            child: Scrollbar(
              controller: _along,
              child: SingleChildScrollView(
                controller: _along,
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(8, 12, 0, 12),
                child: SizedBox(
                  width: max(room - 8, (longest + 4) * column + 24),
                  child: TextField(
                    controller: _code,
                    focusNode: _node,
                    // On a tablet the keyboard would cover what is there.
                    autofocus: widget.isNew || _hasKeyboard,
                    minLines: 8,
                    maxLines: null,
                    keyboardType: TextInputType.multiline,
                    autocorrect: false,
                    enableSuggestions: false,
                    smartDashesType: SmartDashesType.disabled,
                    smartQuotesType: SmartQuotesType.disabled,
                    inputFormatters: [_Indent(() => _language)],
                    scrollPadding: const EdgeInsets.all(48),
                    style: _style,
                    strutStyle: StrutStyle.fromTextStyle(
                      _style,
                      forceStrutHeight: true,
                    ),
                    decoration: InputDecoration.collapsed(
                      hintText: _language == .python
                          ? 'print("Hallo")'
                          : 'console.log("Hallo");',
                      hintStyle: _style.copyWith(
                        color: colors.onSurfaceVariant.withValues(alpha: .6),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _output(ColorScheme colors, bool running) {
    final result = _result, problem = _shownProblem;
    final old = !running && !_isNow;
    return Column(
      key: _outputKey,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 16),
        Row(
          children: [
            Text('Ausgabe', style: TextTheme.of(context).titleSmall),
            const SizedBox(width: 8),
            if (old)
              Text(
                'von vor der letzten Änderung',
                style: TextStyle(color: colors.onSurfaceVariant),
              ),
            const Spacer(),
            if (!running && result != null && result.output.isNotEmpty)
              CopyButton(
                tooltip: 'Ausgabe kopieren',
                icon: const PhosphorIcon(PhosphorIconsLight.copy),
                onCopy: () =>
                    Clipboard.setData(ClipboardData(text: result.output)),
              ),
          ],
        ),
        const SizedBox(height: 4),
        AnimatedOpacity(
          duration: motion(context, 160),
          opacity: old ? .5 : 1,
          child: Shake(
            trigger: running ? null : problem,
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: colors.surfaceContainerHighest.withValues(alpha: .5),
                borderRadius: BorderRadius.circular(12),
              ),
              child: SelectionArea(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (result != null && result.output.isNotEmpty)
                      Text(_shorten(result.output), style: _style)
                    else if (running)
                      Text(
                        'Läuft …',
                        style: TextStyle(color: colors.onSurfaceVariant),
                      )
                    else if (problem == null)
                      Text(
                        'Fertig, ohne etwas auszugeben.',
                        style: TextStyle(color: colors.onSurfaceVariant),
                      ),
                    if (problem != null)
                      Padding(
                        padding: EdgeInsets.only(
                          top: result!.output.isEmpty ? 0 : 8,
                        ),
                        child: Semantics(
                          liveRegion: true,
                          child: Text(
                            problem,
                            style: TextStyle(color: colors.error),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: SaysWhy(
            reason: old ? 'Führe das Programm zuerst neu aus' : null,
            child: FilterChip(
              label: const Text('Ausgabe mit auf das Blatt'),
              selected: _withOutput && !old,
              onSelected: old || running
                  ? null
                  : (value) => setState(() => _withOutput = value),
            ),
          ),
        ),
      ],
    );
  }

  /// Very long output would make every frame slow.
  static String _shorten(String text) {
    final lines = text.trimRight().split('\n');
    if (lines.length <= 400) return lines.join('\n');
    return '${lines.take(400).join('\n')}\n'
        '… und ${lines.length - 400} weitere Zeilen';
  }
}
