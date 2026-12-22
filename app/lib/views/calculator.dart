import 'package:butterfly/services/calculator.dart';
import 'package:butterfly/widgets/look.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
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
  bool degrees = true;
  bool loaded = false;
}

const _degreesKey = 'rechner_grad';
const _width = 316.0;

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
    // Stays reachable when the window gets smaller.
    final position = Offset(
      _position.dx.clamp(0, (room.width - _width).clamp(0, double.infinity)),
      _position.dy.clamp(0, (room.height - 120).clamp(0, double.infinity)),
    );
    return Stack(
      children: [
        Positioned(
          left: position.dx,
          top: position.dy,
          width: _width.clamp(0, room.width),
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: room.height - position.dy),
            child: Calculator(
              onDrag: (delta) => setState(
                () => _memory.position = _position = position + delta,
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
  const Calculator({super.key, this.onDrag, this.onClose});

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
        _memory.degrees = prefs.getBool(_degreesKey) ?? true;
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
      return calculate(text, answer: _answer, degrees: _memory.degrees);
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
        const {'+', '−', '×', '÷', '^', '²', '!', '%'}.contains(text)) {
      text = 'Ans$text';
    }
    _controller.value = TextEditingValue(
      text: value.text.replaceRange(selection.start, selection.end, text),
      selection: TextSelection.collapsed(offset: selection.start + text.length),
    );
    _focus.requestFocus();
  }

  static final _wordBefore = RegExp(r'(?:sin⁻¹|cos⁻¹|tan⁻¹|[A-Za-z]+)\(?$');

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
      final value = calculate(text, answer: _answer, degrees: _memory.degrees);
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

  Future<void> _toggleDegrees() async {
    setState(() => _memory.degrees = !_memory.degrees);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_degreesKey, _memory.degrees);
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
                ? Icon(icon, size: 20, color: textColor)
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
                    const Icon(PhosphorIconsLight.dotsSixVertical, size: 18),
                    const SizedBox(width: 6),
                    const Expanded(child: Text('Taschenrechner')),
                    TextButton(
                      onPressed: _toggleDegrees,
                      child: Text(_memory.degrees ? 'Grad' : 'Bogenmaß'),
                    ),
                    IconButton(
                      tooltip: 'Taschenrechner schließen',
                      onPressed: widget.onClose,
                      icon: const Icon(PhosphorIconsLight.x, size: 18),
                    ),
                  ],
                ),
              ),
            ),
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
                                        style: TextTheme.of(context).bodySmall,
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
                const SingleActivator(LogicalKeyboardKey.numpadEnter): _finish,
                const SingleActivator(LogicalKeyboardKey.equal): _finish,
              },
              child: TextField(
                controller: _controller,
                focusNode: _focus,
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
            for (final row in keys) _row(row),
          ],
        ),
      ),
    );
  }
}
