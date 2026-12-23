import 'dart:async';

import 'package:butterfly/services/calculator_input.dart';
import 'package:butterfly/widgets/feel.dart';
import 'package:butterfly/widgets/motion.dart';
import 'package:butterfly/services/calculator.dart';
import 'package:butterfly/services/calculator_tools.dart';
import 'package:butterfly/views/calculator_tools.dart';
import 'package:butterfly/widgets/look.dart';
import 'package:butterfly/widgets/textbook.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:butterfly/widgets/symbol.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Whether the calculator floats above the page.
final calculatorOpen = ValueNotifier(false);

typedef _Line = ({String text, CalculatorValue value});

/// What outlives closing the calculator.
final _memory = _CalculatorMemory();

class _CalculatorMemory {
  final lines = <_Line>[];
  String text = '';

  /// Whether [text] is worked out and its result stands below it.
  bool done = false;

  /// Whether results are shown as fractions and roots.
  bool exact = true;
  Offset? position;
  AngleUnit unit = .degrees;
  bool loaded = false;

  /// Whether everything a scientific calculator knows is open.
  bool expanded = false;
  CalculatorMode mode = .basic;
  final inputs = CalculatorInputs();
}

const _degreesKey = 'rechner_grad';
const _unitKey = 'rechner_winkel';
const _expandedKey = 'rechner_erweitert';
const _width = 316.0;
const _expandedWidth = 640.0;

/// A calculator that can be dragged anywhere above the page.
class CalculatorLayer extends StatelessWidget {
  const CalculatorLayer({super.key});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: calculatorOpen,
    builder: (context, open, _) => open
        ? LayoutBuilder(
            builder: (context, constraints) =>
                _CalculatorWindow(room: constraints.biggest),
          )
        : const SizedBox.shrink(),
  );
}

class _CalculatorWindow extends StatefulWidget {
  final Size room;
  const _CalculatorWindow({required this.room});

  @override
  State<_CalculatorWindow> createState() => _CalculatorWindowState();
}

class _CalculatorWindowState extends State<_CalculatorWindow> {
  late Offset _position =
      _memory.position ?? Offset(widget.room.width - _width - 96, 72);

  @override
  Widget build(BuildContext context) {
    final room = widget.room;
    final width = (_memory.expanded ? _expandedWidth : _width)
        .clamp(0, room.width)
        .toDouble();
    // Stays reachable when the window gets smaller.
    final position = Offset(
      _position.dx.clamp(0, (room.width - width).clamp(0, double.infinity)),
      _position.dy.clamp(0, (room.height - 120).clamp(0, double.infinity)),
    );
    return Stack(
      children: [
        Positioned(
          left: position.dx,
          top: position.dy,
          width: width,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: room.height - position.dy),
            child: Calculator(
              onDrag: (delta) => setState(
                () => _memory.position = _position = position + delta,
              ),
              // Grows to the left, away from the tools.
              onResize: () => setState(
                () => _memory.position = _position = position.translate(
                  _memory.expanded
                      ? _width - _expandedWidth
                      : _expandedWidth - _width,
                  0,
                ),
              ),
              onClose: () => calculatorOpen.value = false,
            ),
          ),
        ),
      ],
    );
  }
}

class Calculator extends StatefulWidget {
  final ValueChanged<Offset>? onDrag;
  final VoidCallback? onClose;

  /// Called when more or less room is needed.
  final VoidCallback? onResize;
  const Calculator({super.key, this.onDrag, this.onClose, this.onResize});

  @override
  State<Calculator> createState() => _CalculatorState();
}

class _CalculatorState extends State<Calculator> {
  final _controller = TextEditingController(text: _memory.text);
  final _focus = FocusNode(debugLabel: 'Taschenrechner');
  final _scroll = ScrollController();
  bool _second = false;
  String? _error;

  /// Which of the older lines is shown, counted from the last one.
  int? _back;

  @override
  void initState() {
    super.initState();
    _controller.selection = TextSelection.collapsed(
      offset: _controller.text.length,
    );
    _controller.addListener(_onText);
    if (!_memory.loaded) {
      SharedPreferences.getInstance().then((prefs) {
        _memory.loaded = true;
        _memory.expanded = prefs.getBool(_expandedKey) ?? false;
        _memory.unit =
            AngleUnit.values.asNameMap()[prefs.getString(_unitKey)] ??
            (prefs.getBool(_degreesKey) ?? true ? .degrees : .radians);
        if (_memory.expanded) widget.onResize?.call();
        if (mounted) setState(() {});
      });
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _onText() {
    if (_memory.text == _controller.text) return;
    setState(() {
      _memory.text = _controller.text;
      _memory.done = false;
      _error = null;
    });
  }

  CalculatorValue? get _answer => _memory.lines.lastOrNull?.value;

  /// The result while typing. Half-typed lines stay silent.
  CalculatorValue? get _preview {
    final text = _controller.text.trim();
    if (text.isEmpty || RegExp(r'^[.,\d]+$').hasMatch(text)) return null;
    if (_memory.done) return _answer;
    try {
      return calculate(
        text,
        answer: _answer,
        unit: _memory.unit,
        variables: _memory.inputs.variables,
      );
    } on CalculatorException {
      return null;
    }
  }

  CalculatorInput get _input {
    final selection = _controller.selection;
    return (
      text: _controller.text,
      at: selection.isValid ? selection.end : _controller.text.length,
    );
  }

  void _show(CalculatorInput input) {
    _controller.value = TextEditingValue(
      text: input.text,
      selection: TextSelection.collapsed(offset: input.at),
    );
    _focus.requestFocus();
  }

  /// Signs that go on with the result after it is worked out.
  static final _goesOn = RegExp(r'^(?:[+−×÷^²³!%*/ᴇCP-]|⁻¹)');

  /// What [text] is written into, and what is really written. After a result
  /// something new begins.
  (CalculatorInput, String) _begin(String text) {
    var input = _input;
    if (_memory.done) input = (text: '', at: 0);
    final selection = _controller.selection;
    if (!_memory.done && selection.isValid && !selection.isCollapsed) {
      input = (
        text: input.text.replaceRange(selection.start, selection.end, ''),
        at: selection.start,
      );
    }
    final goesOn =
        input.text.isEmpty && _answer != null && _goesOn.hasMatch(text);
    return (input, goesOn ? 'Ans' : '');
  }

  void _insert(String text, [int? inside]) {
    final (input, before) = _begin(text);
    _back = null;
    _show(
      writeInto(
        input,
        '$before$text',
        inside == null ? null : before.length + inside,
      ),
    );
  }

  void _fraction() {
    _back = null;
    if (_memory.done) return _show(writeFraction((text: 'Ans', at: 3)));
    _show(writeFraction(_begin('').$1));
  }

  void _backspace() {
    final selection = _controller.selection;
    if (selection.isValid && !selection.isCollapsed) {
      return _show((
        text: _controller.text.replaceRange(selection.start, selection.end, ''),
        at: selection.start,
      ));
    }
    _show(eraseBefore(_input));
  }

  /// Walks through the calculation. After a result it opens it again.
  void _walk(int by) {
    final text = _controller.text;
    if (_memory.done) {
      setState(() => _memory.done = false);
      return _show((text: text, at: by < 0 ? text.length : 0));
    }
    final next = TextbookLayout(text, _style).step(_input.at, by);
    _show((text: text, at: next ?? (by < 0 ? text.length : 0)));
  }

  /// Between the parts of a fraction, or through what was worked out before.
  void _climb(int by) {
    if (!_memory.done && _back == null) {
      final other = TextbookLayout(
        _controller.text,
        _style,
      ).beside(_input.at, by);
      if (other != null) return _show((text: _controller.text, at: other));
    }
    final lines = _memory.lines;
    final now = _back ?? (_memory.done ? 0 : -1);
    final back = now - by;
    if (back >= lines.length || lines.isEmpty) {
      return setState(() => _error = 'Weiter zurück steht nichts');
    }
    if (back < 0) {
      _back = null;
      return _show((text: '', at: 0));
    }
    final text = lines[lines.length - 1 - back].text;
    _show((text: text, at: text.length));
    _back = back;
  }

  Future<void> _finish() async {
    // Enter arrives before the letters that the system still works on.
    String before;
    do {
      before = _controller.text;
      await Future<void>.delayed(const Duration(milliseconds: 40));
      if (!mounted) return;
    } while (before != _controller.text);
    final text = _controller.text.trim();
    if (text.isEmpty || _memory.done) return;
    try {
      final value = calculate(
        text,
        answer: _answer,
        unit: _memory.unit,
        variables: _memory.inputs.variables,
      );
      _memory.lines.add((text: text, value: value));
      if (_memory.lines.length > 50) _memory.lines.removeAt(0);
      _back = null;
      setState(() {
        _memory.done = true;
        _error = null;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients) {
          _scroll.jumpTo(_scroll.position.maxScrollExtent);
        }
      });
    } on CalculatorException catch (error) {
      setState(() => _error = error.message);
    }
    _focus.requestFocus();
  }

  static const _style = TextStyle(fontSize: 24);

  /// A real keyboard writes after a result like the keys do.
  late final _formatter = TextInputFormatter.withFunction((old, now) {
    if (!_memory.done || !now.text.startsWith(old.text)) return now;
    final added = now.text.substring(old.text.length);
    if (added.isEmpty) return now;
    final text = '${_goesOn.hasMatch(added) ? 'Ans' : ''}$added';
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  });

  Future<void> _nextUnit() async {
    setState(
      () => _memory.unit =
          AngleUnit.values[(_memory.unit.index + 1) % AngleUnit.values.length],
    );
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_unitKey, _memory.unit.name);
  }

  Future<void> _toggleExpanded() async {
    setState(() {
      _memory.expanded = !_memory.expanded;
      _memory.mode = .basic;
    });
    widget.onResize?.call();
    _focus.requestFocus();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_expandedKey, _memory.expanded);
  }

  void _setMode(CalculatorMode mode) {
    setState(() => _memory.mode = mode);
    if (mode == .basic) _focus.requestFocus();
  }

  /// Adds the result to M, or takes it away.
  void _addToMemory(int sign) {
    final value = _preview ?? _answer;
    if (value == null) return;
    final variables = _memory.inputs.variables;
    final old = variables['M'] ?? CalculatorValue.zero;
    setState(() => variables['M'] = sign > 0 ? old + value : old - value);
    _focus.requestFocus();
  }

  String _write(CalculatorValue value) =>
      _memory.exact ? value.exact : value.decimal;

  void _switchForm() {
    final value = _preview ?? _answer;
    setState(() {
      _memory.exact = !_memory.exact;
      _error = value != null && value.exact == value.decimal
          ? 'Dieses Ergebnis hat nur eine Form'
          : null;
    });
  }

  Future<void> _copy(_Line line) async {
    await Clipboard.setData(
      ClipboardData(text: '${line.text} = ${line.value.decimal}'),
    );
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          content: Text('Rechnung kopiert'),
          duration: Duration(seconds: 2),
          persist: false,
        ),
      );
  }

  Widget _key(
    String label,
    VoidCallback onTap, {
    Color? color,
    Color? textColor,
    IconData? icon,
    String? tooltip,

    /// What the key does behind SHIFT, shown small above its own label.
    (String, VoidCallback)? second,
    Widget? face,
  }) {
    final colors = ColorScheme.of(context);
    final shifted = _second && second != null;
    final shown = shifted ? second.$1 : label;
    Widget button = Press(
      child: Material(
        color: shifted
            ? colors.primaryContainer
            : color ?? colors.surfaceContainerHighest.withValues(alpha: .6),
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          canRequestFocus: false,
          borderRadius: BorderRadius.circular(10),
          onTap: () {
            if (!shifted) return onTap();
            second.$2();
            setState(() => _second = false);
          },
          child: SizedBox(
            height: 44,
            child: Stack(
              alignment: Alignment.center,
              children: [
                if (second != null && !shifted)
                  Positioned(
                    top: 2,
                    right: 6,
                    child: ExcludeSemantics(
                      child: Text(
                        second.$1,
                        style: TextStyle(
                          fontSize: 10,
                          height: 1.2,
                          color: colors.primary,
                        ),
                      ),
                    ),
                  ),
                Padding(
                  padding: EdgeInsets.only(
                    top: second != null && !shifted ? 7 : 0,
                  ),
                  child: face != null && !shifted
                      ? face
                      : icon != null
                      ? PhosphorIcon(icon, size: 20, color: textColor)
                      : Text(
                          shown,
                          style: TextStyle(
                            fontSize: switch (shown) {
                              '+' || '−' || '×' || '÷' || '=' => 24,
                              _ => shown.length > 4 ? 13 : 17,
                            },
                            height: 1.1,
                            color: shifted
                                ? colors.onPrimaryContainer
                                : textColor ?? colors.onSurface,
                          ),
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (tooltip != null) button = Tooltip(message: tooltip, child: button);
    return Expanded(child: button);
  }

  Widget _row(List<Widget> keys) => Padding(
    padding: const EdgeInsets.only(top: 6),
    child: Row(spacing: 6, children: keys),
  );

  Widget _buildModes() => SideFade(
    child: SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        spacing: 6,
        children: [
          for (final mode in CalculatorMode.values)
            ChoiceChip(
              avatar: PhosphorIcon(mode.icon, size: 16),
              label: Text(mode.title),
              showCheckmark: false,
              selected: _memory.mode == mode,
              onSelected: (_) => _setMode(mode),
            ),
        ],
      ),
    ),
  );

  List<List<Widget>> _moreKeys(
    Widget Function(String label, [String? text, int? inside]) type,
  ) {
    Widget letter(String name) => Expanded(
      child: _LetterKey(
        name: name,
        value: _memory.inputs.variables[name],
        onTap: () => _insert(name),
        onStore: () {
          final value = _preview ?? _answer;
          if (value == null) return;
          setState(() => _memory.inputs.variables[name] = value);
        },
      ),
    );
    return [
      [
        type('∫', '∫(;;)', 2),
        type('d/dx', 'd/dx(;)', 5),
        type('Σ', 'Σ(;;)', 2),
        type('Π', 'Π(;;)', 2),
        type(';'),
      ],
      [
        type('logₐ', 'logₐ(;)', 5),
        type('ʸ√', 'ʸ√(;)', 3),
        type('x⁻¹', '⁻¹'),
        type('nPr', 'P'),
        type('° \' "', '°'),
      ],
      [
        type('sinh', 'sinh('),
        type('cosh', 'cosh('),
        type('tanh', 'tanh('),
        type('|x|', 'abs('),
        type("'"),
      ],
      [
        type('sinh⁻¹', 'asinh('),
        type('cosh⁻¹', 'acosh('),
        type('tanh⁻¹', 'atanh('),
        type('Int', 'Int('),
        type('Intg', 'Intg('),
      ],
      [
        type('ggT', 'ggT('),
        type('kgV', 'kgV('),
        type('Rnd', 'Rnd('),
        type('Ran#'),
        type('RanInt', 'RanInt('),
      ],
      [
        for (final name in const ['A', 'B', 'C', 'D', 'E']) letter(name),
      ],
      [
        for (final name in const ['F', 'x', 'y', 'M']) letter(name),
        _key('M+', () => _addToMemory(1), tooltip: 'Zu M dazuzählen'),
        _key('M−', () => _addToMemory(-1), tooltip: 'Von M abziehen'),
        Expanded(child: _FormsKey(_preview ?? _answer)),
      ],
    ];
  }

  @override
  Widget build(BuildContext context) {
    final colors = ColorScheme.of(context);
    final preview = _preview;
    final done = _memory.done && _answer != null;
    // The line that is still in view needs no second place.
    final lines = done
        ? _memory.lines.sublist(0, _memory.lines.length - 1)
        : _memory.lines;
    Widget type(String label, [String? text, int? inside]) =>
        _key(label, () => _insert(text ?? label, inside));
    // A key with a second meaning behind SHIFT.
    Widget both(
      String label,
      (String, int?) first,
      String other,
      (String, int?) second, {
      bool strong = false,
      Widget? face,
      VoidCallback? onTap,
      String? tooltip,
    }) => _key(
      label,
      onTap ?? () => _insert(first.$1, first.$2),
      second: (other, () => _insert(second.$1, second.$2)),
      color: strong ? colors.secondaryContainer : null,
      textColor: strong ? colors.onSecondaryContainer : null,
      face: face,
      tooltip: tooltip,
    );
    Widget sign(String label) => _key(
      label,
      () => _insert(label),
      color: colors.secondaryContainer,
      textColor: colors.onSecondaryContainer,
    );
    Widget arrow(IconData icon, String tooltip, VoidCallback onTap) =>
        _key(tooltip, onTap, icon: icon, tooltip: tooltip);
    final keys = [
      [
        _key(
          'SHIFT',
          () => setState(() => _second = !_second),
          color: _second ? colors.primary : null,
          textColor: _second ? colors.onPrimary : colors.primary,
          tooltip: 'Die kleinen Beschriftungen, für eine Taste',
        ),
        arrow(PhosphorIconsLight.caretLeft, 'Nach links', () => _walk(-1)),
        arrow(PhosphorIconsLight.caretUp, 'Nach oben', () => _climb(-1)),
        arrow(PhosphorIconsLight.caretDown, 'Nach unten', () => _climb(1)),
        arrow(PhosphorIconsLight.caretRight, 'Nach rechts', () => _walk(1)),
      ],
      [
        both(
          'Bruch',
          ('', null),
          'x⁻¹',
          ('⁻¹', null),
          onTap: _fraction,
          tooltip: 'Bruch',
          face: Semantics(
            label: 'Bruch',
            child: CustomPaint(
              size: const Size(16, 26),
              painter: _FractionSign(colors.onSurface),
            ),
          ),
        ),
        both('√', ('√()', 2), '∛', ('∛()', 2)),
        both('x²', ('²', null), 'x³', ('³', null)),
        both('xʸ', ('^()', 2), 'ʸ√', ('ʸ√(;)', 3)),
        both('n!', ('!', null), 'nCr', ('C', null)),
      ],
      [
        both('sin', ('sin(', null), 'sin⁻¹', ('sin⁻¹(', null)),
        both('cos', ('cos(', null), 'cos⁻¹', ('cos⁻¹(', null)),
        both('tan', ('tan(', null), 'tan⁻¹', ('tan⁻¹(', null)),
        both('ln', ('ln(', null), 'eˣ', ('e^()', 3)),
        both('log', ('log(', null), '10ˣ', ('10^()', 4)),
      ],
      [
        type('('),
        type(')'),
        both('π', ('π', null), 'e', ('e', null)),
        both('Ans', ('Ans', null), '%', ('%', null)),
        _key(
          'S⇔D',
          _switchForm,
          tooltip: 'Genau oder als Dezimalzahl',
          color: _memory.exact ? null : colors.primaryContainer,
          textColor: _memory.exact ? null : colors.onPrimaryContainer,
        ),
      ],
      [
        type('7'),
        type('8'),
        type('9'),
        _key(
          'Löschen',
          _backspace,
          icon: PhosphorIconsLight.backspace,
          tooltip: 'Zeichen löschen',
          color: colors.secondaryContainer,
          textColor: colors.onSecondaryContainer,
        ),
        _key(
          'AC',
          () {
            _back = null;
            _show((text: '', at: 0));
          },
          tooltip: 'Eingabe leeren',
          color: colors.secondaryContainer,
          textColor: colors.onSecondaryContainer,
        ),
      ],
      [type('4'), type('5'), type('6'), sign('×'), sign('÷')],
      [type('1'), type('2'), type('3'), sign('+'), sign('−')],
      [
        type('0'),
        type(','),
        type('×10ˣ', 'ᴇ'),
        _key('=', _finish, color: colors.primary, textColor: colors.onPrimary),
      ],
    ];
    return GlassCard(
      margin: EdgeInsets.zero,
      elevation: 6,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      clipBehavior: Clip.antiAlias,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            MouseRegion(
              cursor: SystemMouseCursors.move,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onPanUpdate: (details) => widget.onDrag?.call(details.delta),
                child: Row(
                  children: [
                    const PhosphorIcon(
                      PhosphorIconsLight.dotsSixVertical,
                      size: 18,
                    ),
                    const SizedBox(width: 6),
                    const Expanded(child: Text('Taschenrechner')),
                    TextButton(
                      onPressed: _nextUnit,
                      child: Text(_memory.unit.title),
                    ),
                    IconButton(
                      tooltip: _memory.expanded
                          ? 'Einfacher Taschenrechner'
                          : 'Alle Funktionen',
                      isSelected: _memory.expanded,
                      onPressed: _toggleExpanded,
                      icon: PhosphorIcon(
                        _memory.expanded
                            ? PhosphorIconsLight.arrowsInSimple
                            : PhosphorIconsLight.arrowsOutSimple,
                        size: 18,
                      ),
                    ),
                    IconButton(
                      tooltip: 'Taschenrechner schließen',
                      onPressed: widget.onClose,
                      icon: const PhosphorIcon(PhosphorIconsLight.x, size: 18),
                    ),
                  ],
                ),
              ),
            ),
            if (_memory.expanded) _buildModes(),
            if (_memory.mode != .basic)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: CalculatorPanel(
                  key: ValueKey(_memory.mode),
                  mode: _memory.mode,
                  inputs: _memory.inputs,
                  unit: _memory.unit,
                  answer: _answer,
                  onInsert: (text) {
                    _setMode(.basic);
                    _insert(text);
                  },
                ),
              )
            else ...[
              SizedBox(
                height: 76,
                child: lines.isEmpty
                    ? Center(
                        child: Text(
                          'Fertige Rechnungen stehen hier.',
                          style: TextTheme.of(context).bodySmall,
                        ),
                      )
                    : ListView(
                        controller: _scroll,
                        children: [
                          for (final line in lines)
                            InkWell(
                              canRequestFocus: false,
                              onTap: () => _insert(line.text),
                              onLongPress: () => _copy(line),
                              child: Tooltip(
                                message:
                                    'Tippen zum Einsetzen, halten zum Kopieren',
                                waitDuration: const Duration(seconds: 1),
                                triggerMode: TooltipTriggerMode.manual,
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 3,
                                  ),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Align(
                                          alignment: Alignment.centerLeft,
                                          child: TextbookText(
                                            line.text,
                                            style: TextTheme.of(context)
                                                .bodySmall,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Flexible(
                                        child: TextbookText(
                                          '=${_write(line.value)}',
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
              CallbackShortcuts(
                bindings: {
                  const SingleActivator(LogicalKeyboardKey.escape): () =>
                      widget.onClose?.call(),
                  const SingleActivator(LogicalKeyboardKey.enter): _finish,
                  const SingleActivator(LogicalKeyboardKey.numpadEnter):
                      _finish,
                  const SingleActivator(LogicalKeyboardKey.equal): _finish,
                  const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
                      _walk(-1),
                  const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
                      _walk(1),
                  const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
                      _climb(-1),
                  const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
                      _climb(1),
                  const SingleActivator(LogicalKeyboardKey.backspace):
                      _backspace,
                },
                child: _Display(
                  controller: _controller,
                  focus: _focus,
                  style: _style.copyWith(color: colors.onSurface),
                  done: done,
                  formatter: _formatter,
                  onSubmitted: _finish,
                  onTap: () {
                    if (done) setState(() => _memory.done = false);
                  },
                ),
              ),
              SizedBox(
                height: 48,
                child: Shake(
                  trigger: _error,
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: _error != null
                        ? Text(
                            _error!,
                            textAlign: TextAlign.end,
                            style: TextStyle(color: colors.error),
                          )
                        : preview == null
                        ? null
                        : AnimatedScale(
                            // The result steps forward once it is asked for.
                            scale: done ? 1 : .72,
                            alignment: Alignment.centerRight,
                            duration: motion(context, 220),
                            curve: Curves.easeOutBack,
                            child: TextbookText(
                              '=${_write(preview)}',
                              style: TextStyle(
                                fontSize: 24,
                                color: done
                                    ? colors.onSurface
                                    : colors.onSurfaceVariant,
                              ),
                            ),
                          ),
                  ),
                ),
              ),
              LayoutBuilder(
                builder: (context, constraints) {
                  final simple = Column(
                    children: [for (final row in keys) _row(row)],
                  );
                  if (!_memory.expanded) return simple;
                  final more = Column(
                    children: [for (final row in _moreKeys(type)) _row(row)],
                  );
                  return constraints.maxWidth < 520
                      ? Column(children: [more, simple])
                      : Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          spacing: 10,
                          children: [
                            Expanded(child: more),
                            Expanded(child: simple),
                          ],
                        );
                },
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Holds a number: a tap uses it, holding keeps the result in it.
class _LetterKey extends StatelessWidget {
  final String name;
  final CalculatorValue? value;
  final VoidCallback onTap, onStore;

  const _LetterKey({
    required this.name,
    required this.value,
    required this.onTap,
    required this.onStore,
  });

  @override
  Widget build(BuildContext context) {
    final colors = ColorScheme.of(context);
    return Tooltip(
      message: value == null
          ? '$name: halten zum Ablegen'
          : '$name = ${value!.decimal}, halten zum Ablegen',
      triggerMode: TooltipTriggerMode.manual,
      child: Material(
        color: value == null
            ? colors.surfaceContainerHighest.withValues(alpha: .6)
            : colors.tertiaryContainer,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          canRequestFocus: false,
          borderRadius: BorderRadius.circular(10),
          onTap: onTap,
          onLongPress: onStore,
          child: SizedBox(
            height: 40,
            child: Center(
              child: Text(
                name,
                style: TextStyle(
                  fontSize: 17,
                  fontStyle: FontStyle.italic,
                  color: value == null
                      ? colors.onSurface
                      : colors.onTertiaryContainer,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Shows the result as fraction, root, with powers of ten and so on.
class _FormsKey extends StatelessWidget {
  final CalculatorValue? value;
  const _FormsKey(this.value);

  @override
  Widget build(BuildContext context) {
    final colors = ColorScheme.of(context);
    final value = this.value;
    return MenuAnchor(
      menuChildren: [
        if (value == null)
          const MenuItemButton(child: Text('Noch kein Ergebnis'))
        else
          for (final (name, text) in [...value.forms, ..._factors(value)])
            MenuItemButton(
              onPressed: () => Clipboard.setData(ClipboardData(text: text)),
              trailingIcon: Text(text),
              child: Text(name),
            ),
      ],
      builder: (context, menu, _) => Tooltip(
        message: 'Ergebnis anders schreiben',
        child: Material(
          color: colors.surfaceContainerHighest.withValues(alpha: .6),
          borderRadius: BorderRadius.circular(10),
          child: InkWell(
            canRequestFocus: false,
            borderRadius: BorderRadius.circular(10),
            onTap: () => menu.isOpen ? menu.close() : menu.open(),
            child: const SizedBox(
              height: 40,
              child: Center(
                child: PhosphorIcon(PhosphorIconsLight.swap, size: 20),
              ),
            ),
          ),
        ),
      ),
    );
  }

  static List<(String, String)> _factors(CalculatorValue value) =>
      !value.isInteger || value.value < 2 || value.value > 1e12
      ? const []
      : [
          (
            'Primfaktoren',
            [
              for (final (prime, count) in primeFactors(value.value.toInt()))
                count == 1 ? '$prime' : '$prime^$count',
            ].join(' × '),
          ),
        ];
}

/// The sign on the key for fractions.
class _FractionSign extends CustomPainter {
  final Color color;
  const _FractionSign(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final pen = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.3;
    final middle = size.height / 2;
    for (final top in [1.0, middle + 3.5]) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(3.5, top, size.width - 7, middle - 4.5),
          const Radius.circular(2),
        ),
        pen,
      );
    }
    canvas.drawLine(Offset(0, middle), Offset(size.width, middle), pen);
  }

  @override
  bool shouldRepaint(_FractionSign old) => old.color != color;
}

/// The calculation like in a textbook. The real text field lies under it and
/// takes what a keyboard writes.
class _Display extends StatefulWidget {
  final TextEditingController controller;
  final FocusNode focus;
  final TextStyle style;
  final bool done;
  final TextInputFormatter formatter;
  final VoidCallback onSubmitted, onTap;

  const _Display({
    required this.controller,
    required this.focus,
    required this.style,
    required this.done,
    required this.formatter,
    required this.onSubmitted,
    required this.onTap,
  });

  @override
  State<_Display> createState() => _DisplayState();
}

class _DisplayState extends State<_Display> {
  static const _tallest = 150.0;
  Timer? _blink;
  bool _seen = true;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_restart);
    widget.focus.addListener(_restart);
    _restart();
  }

  @override
  void dispose() {
    widget.controller.removeListener(_restart);
    widget.focus.removeListener(_restart);
    _blink?.cancel();
    super.dispose();
  }

  /// The caret stays while somebody writes and only blinks while they think.
  void _restart() {
    _blink?.cancel();
    if (mounted) setState(() => _seen = true);
    if (!widget.focus.hasFocus) return;
    _blink = Timer.periodic(const Duration(milliseconds: 530), (_) {
      if (mounted) setState(() => _seen = !_seen);
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = ColorScheme.of(context);
    final text = widget.controller.text;
    final selection = widget.controller.selection;
    final layout = TextbookLayout(
      text,
      DefaultTextStyle.of(context).style.merge(widget.style),
    );
    final caret = selection.isValid ? selection.end : text.length;
    final whole = selection.isValid && !selection.isCollapsed;
    return Stack(
      children: [
        // Out of sight, but there for the keyboard and for screen readers.
        Positioned.fill(
          child: Opacity(
            opacity: 0,
            alwaysIncludeSemantics: true,
            child: TextField(
              controller: widget.controller,
              focusNode: widget.focus,
              // On a computer the next key would replace everything.
              selectAllOnFocus: false,
              // Its own keys are enough; a real keyboard works as well.
              keyboardType: TextInputType.none,
              autocorrect: false,
              enableSuggestions: false,
              inputFormatters: [widget.formatter],
              decoration: const InputDecoration(
                isDense: true,
                filled: false,
                border: InputBorder.none,
              ),
              onSubmitted: (_) => widget.onSubmitted(),
            ),
          ),
        ),
        LayoutBuilder(
          builder: (context, constraints) {
            final room = constraints.maxWidth;
            final scale = (_tallest / layout.size.height).clamp(.4, 1.0);
            final size = layout.size * scale;
            final at = (layout.caret(caret)?.left ?? 0) * scale;
            // The caret always stays in view.
            final shift = size.width <= room
                ? 0.0
                : (at - room * .7).clamp(0.0, size.width - room);
            return MouseRegion(
              cursor: SystemMouseCursors.text,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                excludeFromSemantics: true,
                onTapDown: (details) {
                  widget.onTap();
                  widget.focus.requestFocus();
                  widget.controller.selection = TextSelection.collapsed(
                    offset: layout.nearest(
                      (details.localPosition + Offset(shift, -6)) / scale,
                    ),
                  );
                },
                child: AnimatedContainer(
                  duration: motion(context, 160),
                  curve: Curves.easeOutCubic,
                  height: size.height + 12,
                  width: double.infinity,
                  child: ClipRect(
                    child: CustomPaint(
                      painter: _DisplayPainter(
                        layout,
                        scale: scale,
                        shift: shift,
                        caret: !widget.done && _seen && widget.focus.hasFocus
                            ? caret
                            : null,
                        color: colors.primary,
                        marked: whole,
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}

class _DisplayPainter extends CustomPainter {
  final TextbookLayout layout;
  final double scale, shift;
  final int? caret;
  final Color color;
  final bool marked;

  const _DisplayPainter(
    this.layout, {
    required this.scale,
    required this.shift,
    required this.caret,
    required this.color,
    required this.marked,
  });

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..translate(-shift, 6)
      ..scale(scale);
    if (marked) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Offset.zero & layout.size,
          const Radius.circular(4),
        ),
        Paint()..color = color.withValues(alpha: .25),
      );
    }
    TextbookPainter(layout, caret: caret, color: color).paint(canvas, size);
  }

  @override
  bool shouldRepaint(_DisplayPainter old) => true;
}
