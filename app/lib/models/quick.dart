import 'dart:convert';
import 'dart:ui' show Color;

import 'package:butterfly/widgets/symbol.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:flutter/widgets.dart' show IconData;
import 'package:material_leap/material_leap.dart' show SRGBColorHelper;

/// One thing a button of somebody's own can do. There is nothing else: a
/// button from another person can never do more than this list.
enum QuickStep {
  newPage('Neue Seite', PhosphorIconsLight.filePlus),
  date('Datum oben hinschreiben', PhosphorIconsLight.calendarBlank),
  time('Uhrzeit oben hinschreiben', PhosphorIconsLight.clock),
  previousPage('Vorige Seite', PhosphorIconsLight.caretUp),
  nextPage('Nächste Seite', PhosphorIconsLight.caretDown),
  undo('Rückgängig', PhosphorIconsLight.arrowCounterClockwise),
  redo('Wiederholen', PhosphorIconsLight.arrowClockwise),
  paper('Papier wechseln', PhosphorIconsLight.article),
  darkImports('Importe hell oder dunkel', PhosphorIconsLight.moon),
  import('Datei importieren', PhosphorIconsLight.arrowSquareIn),
  scan('Scannen', PhosphorIconsLight.scan),
  link('Notiz verknüpfen', PhosphorIconsLight.link),
  peek('Seite daneben zeigen', PhosphorIconsLight.squareSplitHorizontal),
  calculator('Taschenrechner', PhosphorIconsLight.calculator),
  search('Suchen', PhosphorIconsLight.magnifyingGlass),
  resetZoom('Zoom auf 100 %', PhosphorIconsLight.magnifyingGlassMinus),
  fullScreen('Vollbild', PhosphorIconsLight.arrowsOut),
  hideBars('Leisten verstecken', PhosphorIconsLight.eyeSlash),
  pdf('Seite als PDF', PhosphorIconsLight.filePdf),
  save('Speichern', PhosphorIconsLight.floppyDisk),
  leave('Zur Startseite', PhosphorIconsLight.house);

  final String label;
  final IconData icon;
  const QuickStep(this.label, this.icon);
}

/// The pictures to choose from for a button.
const quickSymbols = <String, IconData>{
  'star': PhosphorIconsLight.star,
  'heart': PhosphorIconsLight.heart,
  'lightning': PhosphorIconsLight.lightning,
  'pen': PhosphorIconsLight.penNib,
  'pencil': PhosphorIconsLight.pencilSimple,
  'marker': PhosphorIconsLight.highlighter,
  'book': PhosphorIconsLight.bookOpen,
  'note': PhosphorIconsLight.notebook,
  'cap': PhosphorIconsLight.graduationCap,
  'function': PhosphorIconsLight.function,
  'flask': PhosphorIconsLight.flask,
  'code': PhosphorIconsLight.code,
  'globe': PhosphorIconsLight.globe,
  'music': PhosphorIconsLight.musicNote,
  'flag': PhosphorIconsLight.flag,
  'lightbulb': PhosphorIconsLight.lightbulb,
  'question': PhosphorIconsLight.question,
  'warning': PhosphorIconsLight.warning,
  'check': PhosphorIconsLight.checkCircle,
  'list': PhosphorIconsLight.listChecks,
  'calendar': PhosphorIconsLight.calendarBlank,
  'magic': PhosphorIconsLight.magicWand,
  'folder': PhosphorIconsLight.folder,
  'house': PhosphorIconsLight.house,
};

/// A button of the bar with favourites: a pen just as it was set up, several
/// steps one after another, or both.
class QuickButton {
  final String name, symbol;
  final Tool? tool;
  final List<QuickStep> steps;

  const QuickButton({
    this.name = '',
    this.symbol = '',
    this.tool,
    this.steps = const [],
  });

  /// What can be kept of the tools: those that only hold a look. A pen that
  /// draws with a picture would bring an address along.
  static bool canKeep(Object? tool) => switch (tool) {
    PenTool(:final property) =>
      _isColor(property.paint) && _isColor(property.fillPaint),
    ShapeTool(:final property) => _isColor(property.paint),
    LabelTool(:final styleSheet) => styleSheet == null,
    EraserTool() => true,
    _ => false,
  };

  static bool _isColor(ElementPaint paint) =>
      paint is SolidElementPaint || paint is GradientElementPaint;

  /// The colour of a kept pen, to be shown on its button.
  Color? get color => switch (tool) {
    PenTool tool => tool.property.paint.previewColor.toColor(),
    ShapeTool tool => tool.property.paint.previewColor.toColor(),
    LabelTool tool => tool.foreground.toColor(),
    _ => null,
  };

  static const maxCount = 16, maxSteps = 8, _maxName = 40;

  static List<QuickButton> readAll(Object? json) => [
    if (json is List)
      for (final entry in json.take(maxCount)) ?_read(entry),
  ];

  static QuickButton? _read(Object? json) {
    if (json is! Map) return null;
    final name = json['name'], symbol = json['symbol'], steps = json['steps'];
    final button = QuickButton(
      name: name is String ? cleanLine(name, _maxName) : '',
      symbol: quickSymbols.containsKey(symbol) ? symbol as String : '',
      tool: _readTool(json['tool']),
      steps: [
        if (steps is List)
          for (final step in steps.take(maxSteps))
            ...QuickStep.values.where((e) => e.name == step),
      ],
    );
    return button.tool == null && button.steps.isEmpty ? null : button;
  }

  static Tool? _readTool(Object? json) {
    if (json is! Map) return null;
    try {
      final tool = Tool.fromJson(Map<String, dynamic>.from(json));
      if (!canKeep(tool)) return null;
      double width(double value) =>
          value.isFinite ? value.clamp(.05, 500).toDouble() : 5;
      final kept = switch (tool) {
        PenTool tool => tool.copyWith(
          property: tool.property.copyWith(
            strokeWidth: width(tool.property.strokeWidth),
          ),
        ),
        ShapeTool tool => tool.copyWith(
          property: tool.property.copyWith(
            strokeWidth: width(tool.property.strokeWidth),
          ),
        ),
        EraserTool tool => tool.copyWith(strokeWidth: width(tool.strokeWidth)),
        LabelTool tool => tool.copyWith(scale: width(tool.scale)),
        _ => tool,
      };
      return kept.copyWith(name: cleanLine(tool.name, _maxName));
    } catch (_) {
      return null;
    }
  }

  Map<String, Object?> toJson() => {
    if (name.isNotEmpty) 'name': name,
    if (symbol.isNotEmpty) 'symbol': symbol,
    if (steps.isNotEmpty) 'steps': [for (final step in steps) step.name],
    if (tool case final tool?)
      'tool': jsonDecode(jsonEncode(tool.toJson())) as Object,
  };

  QuickButton copyWith({
    String? name,
    String? symbol,
    Tool? Function()? tool,
    List<QuickStep>? steps,
  }) => QuickButton(
    name: name ?? this.name,
    symbol: symbol ?? this.symbol,
    tool: tool == null ? this.tool : tool(),
    steps: steps ?? this.steps,
  );
}

/// One short line, without signs that hide or turn text around.
String cleanLine(String text, int length) => String.fromCharCodes(
  text.runes
      .where(
        (e) =>
            e >= 0x20 &&
            !(e >= 0x7F && e < 0xA0) &&
            !(e >= 0x200B && e <= 0x200F) &&
            !(e >= 0x2028 && e <= 0x202E) &&
            !(e >= 0x2066 && e <= 0x2069) &&
            !(e >= 0xD800 && e <= 0xDFFF) &&
            e != 0xFEFF,
      )
      .take(length),
).trim();

/// The tool of the note that comes closest to [kept], so that a favourite
/// changes the right pen and not the marker beside it. -1 if there is none.
int matchingTool(List<Tool> tools, Tool kept) {
  var best = -1, points = 0;
  for (final (index, tool) in tools.indexed) {
    if (tool.runtimeType != kept.runtimeType) continue;
    var worth = 1;
    if (tool.id != null && tool.id == kept.id) worth += 8;
    if (tool.name == kept.name) worth += 2;
    if (tool.displayIcon == kept.displayIcon) worth += 1;
    if ((tool, kept) case (final PenTool a, final PenTool b)) {
      bool clear(PenTool e) => e.property.paint.previewColor.a < 250;
      if (clear(a) == clear(b)) worth += 4;
      if ((a.property.nib ?? 0) > 0 == (b.property.nib ?? 0) > 0) worth += 2;
    }
    if (worth > points) (best, points) = (index, worth);
  }
  return best;
}
