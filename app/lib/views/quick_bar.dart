import 'dart:math' show Point;

import 'package:butterfly/actions/background.dart';
import 'package:butterfly/actions/full_screen.dart';
import 'package:butterfly/actions/hide_ui.dart';
import 'package:butterfly/actions/next_page.dart';
import 'package:butterfly/actions/pdf_export.dart';
import 'package:butterfly/actions/previous_page.dart';
import 'package:butterfly/actions/redo.dart';
import 'package:butterfly/actions/save.dart';
import 'package:butterfly/actions/undo.dart';
import 'package:butterfly/actions/zoom.dart';
import 'package:butterfly/bloc/document_bloc.dart';
import 'package:butterfly/cubits/editor_controller.dart';
import 'package:butterfly/cubits/settings.dart';
import 'package:butterfly/dialogs/quick.dart';
import 'package:butterfly/helpers/brightness.dart';
import 'package:butterfly/models/kit.dart';
import 'package:butterfly/models/paper.dart';
import 'package:butterfly/models/quick.dart';
import 'package:butterfly/services/logger.dart';
import 'package:butterfly/services/page_strip.dart';
import 'package:butterfly/views/app_bar.dart';
import 'package:butterfly/views/floating_style.dart';
import 'package:butterfly/visualizer/tool.dart';
import 'package:butterfly/widgets/bars.dart';
import 'package:butterfly/dialogs/bars.dart';
import 'package:butterfly/widgets/look.dart';
import 'package:butterfly/widgets/motion.dart';
import 'package:butterfly/widgets/search.dart';
import 'package:butterfly/widgets/symbol.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:butterfly_api/butterfly_text.dart' as text;
import 'package:dart_leap/dart_leap.dart' show SRGBColor;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

IconData quickIcon(QuickButton button) =>
    quickSymbols[button.symbol] ??
    button.tool?.icon(filled: true) ??
    button.steps.firstOrNull?.icon ??
    PhosphorIconsLight.star;

String quickName(BuildContext context, QuickButton button) =>
    button.name.isNotEmpty
    ? button.name
    : [
        for (final step in button.steps) step.label,
        ?button.tool?.getDisplay(context),
      ].join(', ');

/// Keeps the tool as it is now as a favourite.
Future<void> keepTool(BuildContext context, Tool tool) async {
  final cubit = context.read<SettingsCubit>();
  final messenger = ScaffoldMessenger.maybeOf(context);
  final name = tool.getDisplay(context);
  final full = cubit.state.kit.quick.length >= QuickButton.maxCount;
  if (!full) {
    await cubit.changeKit(
      (kit) => kit.copyWith(
        quick: [
          ...kit.quick,
          QuickButton(tool: tool),
        ],
      ),
    );
  }
  messenger?.showSnackBar(
    SnackBar(
      persist: false,
      content: Text(
        full
            ? 'In die Favoritenleiste passen ${QuickButton.maxCount} Knöpfe.'
            : '„$name“ steht jetzt in der Favoritenleiste.',
      ),
      action: full
          ? null
          : SnackBarAction(label: 'Rückgängig', onPressed: cubit.undoKit),
    ),
  );
}

/// Whether the note is being written with [kept] right now.
bool isInUse(Tool? current, Tool? kept) => switch ((current, kept)) {
  (final PenTool a, final PenTool b) => a.property == b.property,
  (final ShapeTool a, final ShapeTool b) => a.property == b.property,
  (final EraserTool a, final EraserTool b) =>
    a.mode == b.mode && a.strokeWidth == b.strokeWidth,
  (final LabelTool a, final LabelTool b) =>
    a.foreground == b.foreground && a.scale == b.scale && a.mode == b.mode,
  _ => false,
};

bool _running = false;

/// Does what a button holds, one step after another and then the pen.
Future<void> runQuick(BuildContext context, QuickButton button) async {
  // A second tap while the first is at work would mix up the pages.
  if (_running) return;
  _running = true;
  try {
    for (final step in button.steps) {
      if (!context.mounted) return;
      await _step(context, step);
    }
    if (!context.mounted) return;
    if (button.tool case final tool?) await _take(context, tool);
  } catch (error, stackTrace) {
    talker.error('Eigene Aktion', error, stackTrace);
  } finally {
    _running = false;
  }
}

/// The page is loaded in the background after such a step.
Future<void> _untilOtherPage(DocumentBloc bloc, VoidCallback change) async {
  final renderer = bloc.editorController.rendererCubit;
  final before = switch (bloc.state) {
    DocumentLoadSuccess state => state.pageName,
    _ => null,
  };
  final arrived = bloc.stream
      .firstWhere((e) => e is DocumentLoadSuccess && e.pageName != before)
      .timeout(const Duration(seconds: 2), onTimeout: () => bloc.state);
  change();
  try {
    await arrived;
  } on StateError {
    // The note was closed meanwhile.
  }
  // What is written before its page is drawn would not be seen.
  for (var i = 0; i < 100 && !bloc.isClosed; i++) {
    final state = bloc.state;
    if (state is! DocumentLoadSuccess ||
        renderer.renderedPage == state.pageName) {
      return;
    }
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}

Future<void> _step(BuildContext context, QuickStep step) async {
  final bloc = context.read<DocumentBloc>();
  void press(Intent intent) => Actions.maybeInvoke(context, intent);
  switch (step) {
    case .newPage:
      await _untilOtherPage(bloc, () => addSheet(context));
    case .nextPage:
      await _untilOtherPage(bloc, () => press(const NextPageIntent()));
    case .previousPage:
      await _untilOtherPage(bloc, () => press(const PreviousPageIntent()));
    case .date:
      await _write(bloc, DateFormat('dd.MM.yyyy').format(DateTime.now()));
    case .time:
      await _write(bloc, DateFormat('HH:mm').format(DateTime.now()));
    case .undo:
      press(const UndoIntent());
    case .redo:
      press(const RedoIntent());
    case .paper:
      press(const BackgroundIntent());
    case .darkImports:
      if (bloc.state case DocumentLoadSuccess state) {
        bloc.add(DarkImportsChanged(!hasDarkImports(state.info)));
      }
    case .import:
      pressTitleButton(context, TitleButton.import);
    case .scan:
      pressTitleButton(context, TitleButton.scan);
    case .link:
      pressTitleButton(context, TitleButton.link);
    case .peek:
      pressTitleButton(context, TitleButton.peek);
    case .calculator:
      pressTitleButton(context, TitleButton.calculator);
    case .search:
      press(const SearchIntent());
    case .resetZoom:
      press(const ZoomIntent(reset: true));
    case .fullScreen:
      press(const FullScreenIntent());
    case .hideBars:
      press(const HideUIIntent());
    case .pdf:
      press(PdfExportIntent());
    case .save:
      press(SaveIntent());
    case .leave:
      await leaveNote(context);
  }
}

/// A short text in the upper right corner. A second one goes to its left.
Future<void> _write(DocumentBloc bloc, String value) async {
  final state = bloc.state;
  if (state is! DocumentLoadSuccess) return;
  const mm = unitsPerMm;
  final area = state.currentArea ?? sheetAreaOf(state.page);
  final dark = area == null
      ? isDarkGround(state.page.backgrounds)
      : isDarkPaper(state.page.backgrounds);
  final color = SRGBColor(dark ? 0xFFE8EAF0 : 0xFF1F2126);
  final right =
      (area?.position.x ?? 0) + (area == null ? 0 : area.width - 34 * mm);
  final top = (area?.position.y ?? 0) + 6 * mm;
  var place = 0;
  while (state.page.content.any(
    (e) =>
        e is TextElement &&
        (e.position.x - (right - place * 30 * mm)).abs() < 1 &&
        (e.position.y - top).abs() < 1,
  )) {
    place++;
  }
  final arrived = bloc.stream
      .firstWhere(
        (e) =>
            e is DocumentLoadSuccess &&
            e.page.content.length > state.page.content.length,
      )
      .timeout(const Duration(seconds: 2), onTimeout: () => bloc.state);
  bloc.add(
    ElementsCreated([
      PadElement.text(
        id: createUniqueId(),
        position: Point(right - place * 30 * mm, top),
        foreground: color,
        area: text.TextArea(
          paragraph: text.TextParagraph(
            textSpans: [
              text.InlineSpan.text(
                text: value,
                property: text.SpanProperty.defined(size: 18, color: color),
              ),
            ],
          ),
        ),
      ),
    ], pageName: state.pageName),
  );
  await arrived;
}

Future<void> _take(BuildContext context, Tool kept) async {
  final bloc = context.read<DocumentBloc>();
  final controller = context.read<EditorController>();
  final state = bloc.state;
  if (state is! DocumentLoadSuccess) return;
  var index = matchingTool(state.info.tools, kept);
  if (index < 0) {
    final arrived = bloc.stream
        .firstWhere(
          (e) =>
              e is DocumentLoadSuccess &&
              e.info.tools.length > state.info.tools.length,
        )
        .timeout(const Duration(seconds: 2), onTimeout: () => bloc.state);
    bloc.add(ToolCreated(kept.copyWith(id: createUniqueId())));
    final after = await arrived;
    if (after is! DocumentLoadSuccess) return;
    index = after.info.tools.length - 1;
  } else {
    final old = state.info.tools[index];
    if (!isInUse(old, kept)) {
      final id = old.id ?? createUniqueId();
      final next = kept.copyWith(
        id: id,
        name: old.name,
        displayIcon: old.displayIcon,
      );
      final arrived = bloc.stream
          .firstWhere(
            (e) =>
                e is DocumentLoadSuccess &&
                isInUse(e.info.tools.elementAtOrNull(index), kept),
          )
          .timeout(const Duration(seconds: 2), onTimeout: () => bloc.state);
      bloc.add(ToolsChanged([next]));
      await arrived;
    }
  }
  if (!context.mounted) return;
  controller.toolCubit.resetSelection();
  if (controller.toolCubit.state.index != index ||
      controller.toolCubit.state.temporaryHandler != null) {
    await controller.toolCubit.changeTool(
      controller,
      bloc,
      index: index,
      context: context,
    );
  }
}

/// The second bar: favourite pens and buttons of somebody's own.
class QuickBar extends StatelessWidget {
  const QuickBar({super.key});

  /// Away from the tools, until somebody moves it.
  static (double, double) placeOf(ButterflySettings settings) =>
      settings.kit.quickPlace ??
      (settings.dock == ToolbarPosition.left ? 1 : 0, .5);

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsCubit>().state;
    final kit = settings.kit;
    final place = placeOf(settings);
    final upright = place.$1 < .12 || place.$1 > .88;
    final axis = upright ? Axis.vertical : Axis.horizontal;
    final size = settings.toolbarSize.size + 4;
    return FreeBar(
      place: place,
      child: Padding(
        padding: EdgeInsets.all(kit.inset),
        child: YieldsToPen(
          child: GlassCard(
            margin: EdgeInsets.zero,
            elevation: 6,
            shape: kFloatingEditorShape,
            clipBehavior: Clip.antiAlias,
            child: Flex(
              direction: axis,
              mainAxisSize: MainAxisSize.min,
              children: [
                BarHandle(
                  direction: axis,
                  edges: false,
                  onDrop: (at, size) => context.read<SettingsCubit>().changeKit(
                    (kit) => kit.copyWith(
                      quickPlace: () => (
                        (at.dx / size.width).clamp(0, 1),
                        (at.dy / size.height).clamp(0, 1),
                      ),
                    ),
                  ),
                  child: Builder(
                    builder: (context) => InkWell(
                      onTap: () => showBars(context, MovableBar.quick),
                      child: HandleDots(direction: axis, extent: size),
                    ),
                  ),
                ),
                Flexible(
                  child: SingleChildScrollView(
                    scrollDirection: axis,
                    child: Flex(
                      direction: axis,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (final (index, button) in kit.quick.indexed)
                          _QuickBarButton(
                            index: index,
                            button: button,
                            size: size,
                          ),
                      ],
                    ),
                  ),
                ),
                SizedBox.square(
                  dimension: size,
                  child: _AddButton(size: size),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _AddButton extends StatelessWidget {
  final double size;
  const _AddButton({required this.size});

  @override
  Widget build(BuildContext context) => MenuAnchor(
    menuChildren: [
      BlocBuilder<ToolCubit, ToolRuntimeState>(
        builder: (_, state) {
          final tool = state.handler.data;
          final can = QuickButton.canKeep(tool);
          return MenuItemButton(
            leadingIcon: PhosphorIcon(
              can ? (tool as Tool).icon() : PhosphorIconsLight.penNib,
            ),
            onPressed: can ? () => keepTool(context, tool as Tool) : null,
            child: Text(
              can
                  ? '${(tool as Tool).getDisplay(context)} so merken'
                  : 'Erst einen Stift wählen',
            ),
          );
        },
      ),
      MenuItemButton(
        leadingIcon: const PhosphorIcon(PhosphorIconsLight.lightning),
        onPressed: () => addQuick(context),
        child: const Text('Eigene Aktion bauen'),
      ),
    ],
    builder: (context, menu, _) => IconButton(
      tooltip: 'Favorit hinzufügen',
      icon: PhosphorIcon(PhosphorIconsLight.plus, size: size * 3 / 7),
      onPressed: () => menu.isOpen ? menu.close() : menu.open(),
    ),
  );
}

class _QuickBarButton extends StatelessWidget {
  final int index;
  final QuickButton button;
  final double size;
  const _QuickBarButton({
    required this.index,
    required this.button,
    required this.size,
  });

  @override
  Widget build(BuildContext context) {
    final colors = ColorScheme.of(context);
    final chosen = context.select<ToolCubit, bool>(
      (e) =>
          button.tool != null &&
          e.state.handler.data is Tool &&
          isInUse(e.state.handler.data as Tool, button.tool),
    );
    void edit() => changeQuick(context, index);
    return SizedBox.square(
      dimension: size,
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Tooltip(
          message: quickName(context, button),
          triggerMode: TooltipTriggerMode.manual,
          child: Press(
            child: Material(
              color: chosen ? colors.primaryContainer : Colors.transparent,
              borderRadius: BorderRadius.circular(12),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => runQuick(context, button),
                onLongPress: edit,
                onSecondaryTap: edit,
                child: Semantics(
                  button: true,
                  selected: chosen,
                  label: quickName(context, button),
                  child: QuickFace(
                    button,
                    size: size * 3 / 7,
                    color: chosen
                        ? colors.onPrimaryContainer
                        : colors.onSurface,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The picture on a button and, for a pen, its colour below.
class QuickFace extends StatelessWidget {
  final QuickButton button;
  final double size;
  final Color? color;
  const QuickFace(this.button, {super.key, this.size = 22, this.color});

  @override
  Widget build(BuildContext context) => Column(
    mainAxisAlignment: MainAxisAlignment.center,
    mainAxisSize: MainAxisSize.min,
    children: [
      PhosphorIcon(quickIcon(button), size: size, color: color),
      if (button.color case final ink?)
        Container(
          width: size,
          height: 5,
          margin: const EdgeInsets.only(top: 2),
          decoration: BoxDecoration(
            color: ink.withValues(alpha: 1),
            borderRadius: BorderRadius.circular(3),
            // Black on a dark bar would not be seen otherwise.
            border: Border.all(
              color: (color ?? ColorScheme.of(context).onSurface).withValues(
                alpha: .55,
              ),
              width: .8,
            ),
          ),
        ),
    ],
  );
}
