import 'dart:async';

import 'package:butterfly/bloc/document_bloc.dart';
import 'package:butterfly/cubits/editor_controller.dart';
import 'package:butterfly/helpers/brightness.dart';
import 'package:butterfly/services/graph.dart';
import 'package:butterfly/services/drawing.dart';
import 'package:butterfly/widgets/feel.dart';
import 'package:butterfly/widgets/motion.dart';
import 'package:butterfly/widgets/symbol.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';

const _graphKey = 'funktion';

/// The functions a picture on the page was drawn from, or null.
Graph? graphIn(PadElement element) =>
    element is SvgElement ? Graph.fromJson(element.extra[_graphKey]) : null;

const _onDark = ['#8fb0ff', '#ff9d7a', '#8fe0b0', '#f3c969'];
const _onLight = ['#2f5fd0', '#c8502f', '#1f7a63', '#8a6100'];

String _svgOf(Graph graph, bool dark) => graph.toSvg(
  colors: dark ? _onDark : _onLight,
  ink: dark ? '#dfe3ec' : '#20242c',
);

/// Draws functions and puts them on the page. With [old] they are changed at
/// their place.
Future<void> showGraphDialog(
  BuildContext context,
  EditorController controller,
  DocumentBloc bloc, [
  PadElement? old,
]) async {
  final state = bloc.state;
  if (state is! DocumentLoadSuccess) return;
  final dark = isDarkGround(state.page.backgrounds);
  final graph = await openDialog<Graph>(
    context: context,
    builder: (_) => GraphDialog(
      start: old == null ? const Graph() : graphIn(old) ?? const Graph(),
      dark: dark,
      isNew: old == null,
    ),
  );
  if (graph == null || bloc.isClosed) return;
  placeDrawing(
    context,
    controller,
    bloc,
    svg: _svgOf(graph, dark),
    size: const Size(560, 400),
    extra: {_graphKey: graph.toJson()},
    old: old,
    pageName: state.pageName,
  );
}

class GraphDialog extends StatefulWidget {
  final Graph start;
  final bool dark, isNew;
  const GraphDialog({
    super.key,
    required this.start,
    this.dark = true,
    this.isNew = true,
  });

  @override
  State<GraphDialog> createState() => _GraphDialogState();
}

class _GraphDialogState extends State<GraphDialog> {
  static const _keys = ['x²', '√', 'π', 'sin(', 'cos(', 'ln(', 'e^', '÷', '('];

  late final _fields = [
    for (final f in widget.start.functions) TextEditingController(text: f),
  ];
  late final _nodes = [for (final _ in _fields) FocusNode()];
  late final _range = [
    for (final value in [
      widget.start.left,
      widget.start.right,
      widget.start.bottom,
      widget.start.top,
    ])
      TextEditingController(text: value == null ? '' : _show(value)),
  ];
  late bool _grid = widget.start.grid, _marks = widget.start.marks;

  /// The last one that could be drawn stays while something is typed.
  String? _picture;
  Timer? _typing;

  static String _show(double value) => value == value.roundToDouble()
      ? '${value.round()}'
      : '$value'.replaceAll('.', ',');

  @override
  void initState() {
    super.initState();
    _draw();
  }

  @override
  void dispose() {
    _typing?.cancel();
    for (final e in [..._fields, ..._range]) {
      e.dispose();
    }
    for (final e in _nodes) {
      e.dispose();
    }
    super.dispose();
  }

  double? _number(int index) =>
      double.tryParse(_range[index].text.trim().replaceAll(',', '.'));

  /// What keeps the picture from being drawn.
  String? get _problem {
    final typed = _fields.where((e) => e.text.trim().isNotEmpty);
    if (typed.isEmpty) return 'Tippe zuerst eine Funktion ein';
    for (final field in typed) {
      if (Graph.problemOf(field.text) case final problem?) return problem;
    }
    return _graph == null ? 'Die Grenzen passen nicht zusammen' : null;
  }

  Graph? get _graph => Graph.fromJson({
    'f': [
      for (final field in _fields)
        if (field.text.trim().isNotEmpty) field.text.trim(),
    ],
    'l': _number(0),
    'r': _number(1),
    'b': _number(2),
    't': _number(3),
    'g': _grid,
    'm': _marks,
  });

  void _draw() {
    if (_problem != null) return;
    _picture = _svgOf(_graph!, widget.dark);
  }

  void _typed(String _) {
    // The hint at the button follows at once, the picture a moment later.
    setState(() {});
    _typing?.cancel();
    _typing = Timer(const Duration(milliseconds: 180), () {
      if (mounted) setState(_draw);
    });
  }

  void _insert(String text) {
    var index = _nodes.indexWhere((e) => e.hasFocus);
    if (index < 0) index = _fields.length - 1;
    final field = _fields[index];
    final at = field.selection.isValid
        ? field.selection
        : TextSelection.collapsed(offset: field.text.length);
    field.value = TextEditingValue(
      text: field.text.replaceRange(at.start, at.end, text),
      selection: TextSelection.collapsed(offset: at.start + text.length),
    );
    _nodes[index].requestFocus();
    _typed('');
  }

  Widget _limit(String label, int index, String hint) => SizedBox(
    width: 88,
    child: TextField(
      controller: _range[index],
      onChanged: _typed,
      keyboardType: const TextInputType.numberWithOptions(
        signed: true,
        decimal: true,
      ),
      inputFormatters: [
        FilteringTextInputFormatter.allow(RegExp(r'[-0-9.,]')),
        LengthLimitingTextInputFormatter(8),
      ],
      decoration: InputDecoration(labelText: label, hintText: hint),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final colors = ColorScheme.of(context);
    final problem = _problem;
    final palette = widget.dark ? _onDark : _onLight;
    return AlertDialog(
      title: const Text('Funktion zeichnen'),
      scrollable: true,
      content: SizedBox(
        width: 620,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            AspectRatio(
              aspectRatio: 1.4,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: Color(widget.dark ? 0xFF1F2126 : 0xFFFFFFFF),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: colors.outlineVariant),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: switch (_picture) {
                    final picture? => SvgPicture.string(
                      picture,
                      semanticsLabel: 'Vorschau der Funktionen',
                    ),
                    null => const Center(
                      child: Text(
                        'Zum Beispiel x² − 2, sin(x) oder 1/x',
                        style: TextStyle(color: Color(0xFF8D96A6)),
                      ),
                    ),
                  },
                ),
              ),
            ),
            const SizedBox(height: 16),
            for (final (index, field) in _fields.indexed)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: TextField(
                  controller: field,
                  focusNode: _nodes[index],
                  autofocus: index == 0 && widget.isNew,
                  onChanged: _typed,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: InputDecoration(
                    prefixText: '${Graph.nameOf(index)}(x) = ',
                    prefixStyle: TextStyle(
                      color: Color(
                        0xFF000000 |
                            int.parse(palette[index].substring(1), radix: 16),
                      ),
                    ),
                    errorText: field.text.trim().isEmpty
                        ? null
                        : Graph.problemOf(field.text),
                    suffixIcon: _fields.length == 1
                        ? null
                        : IconButton(
                            tooltip: 'Funktion entfernen',
                            icon: const PhosphorIcon(PhosphorIconsLight.x),
                            onPressed: () => setState(() {
                              final old = _fields.removeAt(index);
                              final node = _nodes.removeAt(index);
                              WidgetsBinding.instance.addPostFrameCallback((_) {
                                old.dispose();
                                node.dispose();
                              });
                              _draw();
                            }),
                          ),
                  ),
                ),
              ),
            SideFade(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    if (_fields.length < Graph.maxFunctions) ...[
                      Press(
                        child: TextButton.icon(
                          onPressed: () => setState(() {
                            _fields.add(TextEditingController());
                            _nodes.add(FocusNode()..requestFocus());
                          }),
                          icon: const PhosphorIcon(PhosphorIconsLight.plus),
                          label: const Text('Weitere Funktion'),
                        ),
                      ),
                      const SizedBox(width: 8),
                    ],
                    for (final key in _keys)
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ActionChip(
                          label: Text(
                            key.replaceFirst('(', key == '(' ? '(' : ''),
                          ),
                          onPressed: () => _insert(key),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                _limit('x von', 0, '-5'),
                _limit('x bis', 1, '5'),
                _limit('y von', 2, 'passend'),
                _limit('y bis', 3, 'passend'),
                FilterChip(
                  label: const Text('Gitter'),
                  selected: _grid,
                  onSelected: (value) => setState(() {
                    _grid = value;
                    _draw();
                  }),
                ),
                FilterChip(
                  label: const Text('Nullstellen, Hoch- und Tiefpunkte'),
                  selected: _marks,
                  onSelected: (value) => setState(() {
                    _marks = value;
                    _draw();
                  }),
                ),
              ],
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
          reason: problem,
          child: FilledButton(
            onPressed: problem != null
                ? null
                : () => Navigator.pop(context, _graph),
            child: Text(
              widget.isNew ? 'Auf das Blatt legen' : 'Änderung übernehmen',
            ),
          ),
        ),
      ],
    );
  }
}
