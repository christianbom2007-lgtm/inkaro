import 'package:butterfly/widgets/feel.dart';
import 'package:butterfly/widgets/motion.dart';
import 'package:butterfly/services/calculator.dart';
import 'package:butterfly/services/calculator_tools.dart';
import 'package:butterfly/views/calculator_tools.dart';
import 'package:butterfly/widgets/look.dart';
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
  bool _asFraction = false, _second = false;
  String? _error;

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
      _error = null;
    });
  }

  CalculatorValue? get _answer => _memory.lines.lastOrNull?.value;

  /// The result while typing. Half-typed lines stay silent.
  CalculatorValue? get _preview {
    final text = _controller.text.trim();
    if (text.isEmpty || RegExp(r'^[.,\d]+$').hasMatch(text)) return null;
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

  void _insert(String text) {
    final value = _controller.value;
    final selection = value.selection.isValid
        ? value.selection
        : TextSelection.collapsed(offset: value.text.length);
    // Going on after a result works with the result.
    if (value.text.isEmpty &&
        _answer != null &&
        const {
          '+',
          '−',
          '×',
          '÷',
          '^',
          '²',
          '³',
          '⁻¹',
          '!',
          '%',
        }.contains(text)) {
      text = 'Ans$text';
    }
    _controller.value = TextEditingValue(
      text: value.text.replaceRange(selection.start, selection.end, text),
      selection: TextSelection.collapsed(offset: selection.start + text.length),
    );
    _focus.requestFocus();
  }

  static final _wordBefore = RegExp(
    r'(?:sin⁻¹|cos⁻¹|tan⁻¹|logₐ|ʸ√|d/dx|Ran#|⁻¹|[A-Za-z]{2,}|[∫ΣΠ](?=\()|[A-Za-z])\(?$',
  );

  void _backspace() {
    final value = _controller.value;
    final selection = value.selection;
    if (!selection.isValid || selection.end == 0) return;
    var start = selection.start;
    if (selection.isCollapsed) {
      final word = _wordBefore.firstMatch(value.text.substring(0, start));
      start = word?.start ?? start - 1;
    }
    _controller.value = TextEditingValue(
      text: value.text.replaceRange(start, selection.end, ''),
      selection: TextSelection.collapsed(offset: start),
    );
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
    if (text.isEmpty) return;
    try {
      final value = calculate(
        text,
        answer: _answer,
        unit: _memory.unit,
        variables: _memory.inputs.variables,
      );
      _memory.lines.add((text: text, value: value));
      if (_memory.lines.length > 50) _memory.lines.removeAt(0);
      _controller.clear();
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

  String _show(CalculatorValue value) =>
      (_asFraction ? value.fraction : null) ?? value.decimal;

  Future<void> _copy(_Line line) async {
    await Clipboard.setData(
      ClipboardData(text: '${line.text} = ${_show(line.value)}'),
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
  }) {
    final colors = ColorScheme.of(context);
    Widget button = Material(
      color: color ?? colors.surfaceContainerHighest.withValues(alpha: .6),
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        canRequestFocus: false,
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: SizedBox(
          height: 40,
          child: Center(
            child: icon != null
                ? PhosphorIcon(icon, size: 20, color: textColor)
                : Text(
                    label,
                    style: TextStyle(
                      fontSize: label.length > 4 ? 13 : 17,
                      color: textColor ?? colors.onSurface,
                    ),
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
    Widget Function(String label, [String? text]) type,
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
        type('∫', '∫('),
        type('d/dx', 'd/dx('),
        type('Σ', 'Σ('),
        type('Π', 'Π('),
        type(';'),
      ],
      [
        type('logₐ', 'logₐ('),
        type('ʸ√', 'ʸ√('),
        type('x⁻¹', '⁻¹'),
        type('×10ˣ', 'ᴇ'),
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
    Widget type(String label, [String? text]) =>
        _key(label, () => _insert(text ?? label));
    Widget sign(String label, [String? text]) => _key(
      label,
      () => _insert(text ?? label),
      color: colors.secondaryContainer,
      textColor: colors.onSecondaryContainer,
    );
    final keys = [
      [
        _key(
          '2nd',
          () => setState(() => _second = !_second),
          color: _second ? colors.primaryContainer : null,
          textColor: _second ? colors.onPrimaryContainer : null,
          tooltip: 'Weitere Funktionen',
        ),
        if (_second) ...[
          type('sin⁻¹', 'sin⁻¹('),
          type('cos⁻¹', 'cos⁻¹('),
          type('tan⁻¹', 'tan⁻¹('),
          type('e'),
        ] else ...[
          type('sin', 'sin('),
          type('cos', 'cos('),
          type('tan', 'tan('),
          type('π'),
        ],
      ],
      if (_second)
        [
          type('∛'),
          type('x³', '³'),
          type('nCr', 'C'),
          type('nPr', 'P'),
          type('eˣ', 'e^'),
        ]
      else
        [
          type('√'),
          type('x²', '²'),
          type('xʸ', '^'),
          type('ln', 'ln('),
          type('log', 'log('),
        ],
      [type('n!', '!'), type('%'), type('('), type(')'), type('Ans')],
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
            _controller.clear();
            _focus.requestFocus();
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
        _key(
          'a/b',
          () => setState(() => _asFraction = !_asFraction),
          tooltip: 'Ergebnis als Bruch oder Dezimalzahl',
          color: _asFraction ? colors.primaryContainer : null,
          textColor: _asFraction ? colors.onPrimaryContainer : null,
        ),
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
                child: _memory.lines.isEmpty
                    ? Center(
                        child: Text(
                          'Fertige Rechnungen stehen hier.',
                          style: TextTheme.of(context).bodySmall,
                        ),
                      )
                    : ListView(
                        controller: _scroll,
                        children: [
                          for (final line in _memory.lines)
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
                                        child: Text(
                                          line.text,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextTheme.of(context)
                                              .bodySmall,
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Text('= ${_show(line.value)}'),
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
                },
                child: TextField(
                  controller: _controller,
                  focusNode: _focus,
                  // On a computer the next key would replace everything.
                  selectAllOnFocus: false,
                  // Its own keys are enough; a real keyboard works as well.
                  keyboardType: TextInputType.none,
                  autocorrect: false,
                  enableSuggestions: false,
                  textAlign: TextAlign.end,
                  style: const TextStyle(fontSize: 22),
                  decoration: InputDecoration(
                    isDense: true,
                    // The last result stays in view until the next key.
                    hintText: _answer == null ? '0' : _show(_answer!),
                    hintStyle: _answer == null
                        ? null
                        : TextStyle(fontSize: 22, color: colors.onSurface),
                    filled: false,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                  ),
                  onSubmitted: (_) => _finish(),
                ),
              ),
              SizedBox(
                height: 20,
                child: Shake(
                  trigger: _error,
                  child: Text(
                    _error ?? (preview == null ? '' : '= ${_show(preview)}'),
                    textAlign: TextAlign.end,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: _error != null
                          ? colors.error
                          : colors.onSurfaceVariant,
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
