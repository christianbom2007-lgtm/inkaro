import 'dart:math';

import 'package:butterfly/widgets/feel.dart';
import 'package:butterfly/widgets/bars.dart';
import 'package:butterfly/dialogs/bars.dart';
import 'package:butterfly/widgets/look.dart';
import 'package:butterfly/widgets/motion.dart';
import 'package:butterfly/bloc/document_bloc.dart';
import 'package:butterfly/cubits/editor_controller.dart';
import 'package:butterfly/dialogs/import/add.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:butterfly/services/import.dart';
import 'package:butterfly/visualizer/tool.dart';
import 'package:butterfly/widgets/option_button.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:butterfly/src/generated/i18n/app_localizations.dart';
import 'package:material_leap/material_leap.dart';
import 'package:butterfly/widgets/symbol.dart';
import 'package:reorderable_grid/reorderable_grid.dart';

import '../cubits/settings.dart';
import 'app_bar.dart';
import 'floating_style.dart';

class EditToolbar extends StatefulWidget {
  final bool isMobile;
  final bool? centered;
  final Axis direction;
  final bool edgeAttached;
  final double? floatingRowExtent;

  const EditToolbar({
    super.key,
    required this.isMobile,
    this.centered,
    this.direction = .horizontal,
    this.edgeAttached = false,
    this.floatingRowExtent,
  });

  @override
  State<EditToolbar> createState() => _EditToolbarState();
}

enum _MouseState { normal, multi }

/// The three groups of tools, for people who like tabs.
enum ToolTab {
  write('Schreiben', PhosphorIconsLight.penNib),
  insert('Einfügen', PhosphorIconsLight.plusSquare),
  view('Ansicht', PhosphorIconsLight.eye);

  final String label;
  final IconData icon;
  const ToolTab(this.label, this.icon);

  /// Null for what is needed everywhere.
  static ToolTab? of(Tool tool) => switch (tool) {
    UndoTool() || RedoTool() => null,
    LabelTool() ||
    ShapeTool() ||
    TableTool() ||
    ImportTool() ||
    StampTool() ||
    TextureTool() ||
    AssetTool() ||
    BarcodeTool() ||
    PolygonTool() ||
    MindmapTool() ||
    DiagramTool() => insert,
    AreaTool() ||
    FullScreenTool() ||
    PresentationTool() ||
    ExportTool() ||
    GridTool() ||
    LaserTool() ||
    CollectionTool() => view,
    _ => write,
  };
}

class _EditToolbarState extends State<EditToolbar> {
  final ScrollController _scrollController = .new();

  /// The tool that was last brought into view.
  int? _shown;

  /// With many tools the button for new ones stays at the edge of the bar.
  bool _overflows = false;

  /// A tool is being moved to another place.
  bool _dragging = false;
  final _menuKey = GlobalKey();

  _MouseState _mouseState = _MouseState.normal;

  ToolTab _tab = ToolTab.write;

  /// The tool whose tab was opened last.
  int? _tabOf;

  @override
  void initState() {
    super.initState();

    HardwareKeyboard.instance.addHandler(_handleKey);
  }

  @override
  void dispose() {
    _scrollController.dispose();
    HardwareKeyboard.instance.removeHandler(_handleKey);
    super.dispose();
  }

  bool _handleKey(KeyEvent event) {
    if (HardwareKeyboard.instance.isControlPressed) {
      _mouseState = _MouseState.multi;
    } else {
      _mouseState = _MouseState.normal;
    }
    return false;
  }

  Axis get direction => widget.isMobile ? Axis.horizontal : widget.direction;

  @override
  Widget build(BuildContext context) {
    final toolbar = Directionality(
      textDirection: .ltr,
      child: BlocBuilder<SettingsCubit, ButterflySettings>(
        buildWhen: (previous, current) =>
            previous.inputConfiguration != current.inputConfiguration ||
            previous.toolbarSize != current.toolbarSize ||
            previous.toolbarRows != current.toolbarRows ||
            previous.kitData != current.kitData ||
            previous.erasesOnlyMarkers != current.erasesOnlyMarkers ||
            previous.toolbarPosition != current.toolbarPosition,
        builder: (context, settings) {
          final shortcuts = settings.inputConfiguration.getShortcuts();
          final size = settings.toolbarSize.size;
          return BlocBuilder<DocumentBloc, DocumentState>(
            builder: (context, state) {
              if (state is! DocumentLoadSuccess) return Container();
              final tools = state.info.tools;

              return BlocBuilder<ToolCubit, ToolRuntimeState>(
                buildWhen: (previous, current) =>
                    previous.index != current.index ||
                    previous.handler != current.handler ||
                    previous.toggleableHandlers != current.toggleableHandlers ||
                    previous.temporaryHandler != current.temporaryHandler ||
                    previous.selection != current.selection,
                builder: (context, toolState) =>
                    BlocBuilder<DocumentSaveCubit, DocumentSaveState>(
                      buildWhen: (previous, current) =>
                          previous.embedding != current.embedding ||
                          previous.fullScreen != current.fullScreen,
                      builder: (context, saveState) {
                        return YieldsToPen(
                          child: MarksPlace(
                            place: toolBarPlace,
                            child: GlassCard(
                              margin: widget.edgeAttached
                                  ? EdgeInsets.zero
                                  : null,
                              elevation: widget.edgeAttached ? 6 : 10,
                              shape: widget.edgeAttached
                                  ? kFloatingEditorShape
                                  : null,
                              clipBehavior: widget.edgeAttached
                                  ? Clip.antiAlias
                                  : null,
                              child: _buildBody(
                                state,
                                toolState,
                                saveState,
                                settings,
                                tools,
                                shortcuts,
                                size,
                              ),
                            ),
                          ),
                        );
                      },
                    ),
              );
            },
          );
        },
      ),
    );
    return toolbar;
  }

  /// A chosen tool never stays hidden, also when a key or the pen chose it.
  void _show(int? index, double extent) {
    if (index == _shown) return;
    _shown = index;
    if (index == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;
      final position = _scrollController.position;
      final start = index * extent;
      final first = min(start, start + extent - position.viewportDimension);
      final double target = min(
        position.pixels.clamp(first, start).toDouble(),
        position.maxScrollExtent,
      ).clamp(0.0, double.infinity);
      if (target == position.pixels) return;
      _scrollController.animateTo(
        target,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      );
    });
  }

  Widget _buildIcon(
    PhosphorIconData data,
    double size, [
    Color? color,
    bool onlyMarkers = false,
  ]) {
    final icon = PhosphorIcon(data, size: size * (6 / 16), color: color);
    if (!onlyMarkers) return icon;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        icon,
        Positioned(
          right: -size * .14,
          bottom: -size * .1,
          child: PhosphorIcon(
            PhosphorIconsFill.highlighter,
            size: size * .22,
            color: const Color(0xFFFFC93C),
          ),
        ),
      ],
    );
  }

  Widget _buildBody(
    DocumentLoadSuccess state,
    ToolRuntimeState currentIndex,
    DocumentSaveState saveState,
    ButterflySettings settings,
    List<Tool> tools,
    Set<InputMapping> shortcuts,
    double size,
  ) {
    final rowExtent = size + 4;
    final fullSize =
        (widget.floatingRowExtent ?? rowExtent) * settings.toolbarRows;
    // Without an extent of its own, the bar is as wide as one tool is long.
    final toolExtent = rowExtent;
    final tabs = settings.kit.tabs;
    if (tabs && currentIndex.index != _tabOf) {
      // A key or the pen may choose a tool of another tab.
      _tabOf = currentIndex.index;
      final tool = _tabOf == null ? null : tools.elementAtOrNull(_tabOf!);
      if (tool != null) _tab = ToolTab.of(tool) ?? _tab;
    }
    final places = [
      for (final (index, tool) in tools.indexed)
        if (!tabs || (ToolTab.of(tool) ?? _tab) == _tab) index,
    ];
    if (places.indexOf(currentIndex.index ?? -1) case final place
        when place >= 0) {
      _show(place ~/ settings.toolbarRows, toolExtent);
    }
    final bloc = context.read<DocumentBloc>();
    final cubit = context.read<EditorController>();
    final isMobile = widget.isMobile;
    final temp = currentIndex.temporaryHandler;
    final tempData = temp?.data;
    PhosphorIconData icon = PhosphorIconsLight.cube;
    PhosphorIconData iconFilled = PhosphorIconsFill.cube;
    var tooltip = tempData?.name.trim();
    if (tooltip?.isEmpty ?? false) {
      if (tempData is Tool) {
        tooltip = tempData.getLocalizedName(context);
        icon = tempData.icon();
        iconFilled = tempData.icon(filled: true);
      }
    }
    tooltip ??= '';
    final addButton = Padding(
      padding: widget.edgeAttached
          ? const EdgeInsets.all(8)
          : direction == .horizontal
          ? const EdgeInsets.only(right: 4, left: 8, top: 8, bottom: 8)
          : const EdgeInsets.only(right: 8, left: 8, top: 8, bottom: 4),
      child: Stack(
        alignment: Alignment.center,
        children: [
          AspectRatio(
            aspectRatio: 1,
            child: FloatingActionButton.small(
              tooltip: AppLocalizations.of(context).add,
              heroTag: null,
              onPressed: () {
                final importService = context.read<ImportService>();
                showGeneralDialog(
                  context: context,
                  pageBuilder: (ctx, _, _) => MultiBlocProvider(
                    providers: [BlocProvider.value(value: bloc)],
                    child: MultiRepositoryProvider(
                      providers: [
                        RepositoryProvider.value(value: cubit),
                        RepositoryProvider.value(value: importService),
                      ],
                      child: const AddDialog(),
                    ),
                  ),
                  barrierDismissible: true,
                  barrierLabel: MaterialLocalizations.of(context)
                      .modalBarrierDismissLabel,
                  transitionDuration: const Duration(milliseconds: 200),
                  transitionBuilder:
                      (context, animation, secondaryAnimation, child) {
                        // Animate the dialog from bottom to center
                        return SlideTransition(
                          position:
                              Tween<Offset>(
                                    begin: const Offset(0, 1),
                                    end: .zero,
                                  )
                                  .chain(CurveTween(curve: Curves.easeOutQuart))
                                  .animate(animation),
                          child: child,
                        );
                      },
                );
              },
              child: PhosphorIcon(PhosphorIconsLight.plus, size: size * 3 / 7),
            ),
          ),
        ],
      ),
    );
    final kit = settings.kit;
    if (kit.folded && !isMobile) {
      final index = currentIndex.index;
      final tool = index == null ? null : tools.elementAtOrNull(index);
      return SizedBox.square(
        dimension: widget.floatingRowExtent ?? rowExtent,
        child: BarHandle(
          direction: direction,
          child: IconButton(
            tooltip: 'Werkzeuge zeigen',
            icon: PhosphorIcon(
              tool?.icon(filled: true) ?? PhosphorIconsLight.pencilLine,
              size: size * 3 / 7,
            ),
            onPressed: () => context.read<SettingsCubit>().changeKit(
              (kit) => kit.copyWith(folded: false),
              remember: false,
            ),
          ),
        ),
      );
    }
    final pinned = KeyedSubtree(
      key: const ObjectKey('add-button'),
      child: addButton,
    );
    void dropped(PointerEvent _) {
      if (_dragging) setState(() => _dragging = false);
    }

    return Listener(
      onPointerUp: dropped,
      onPointerCancel: dropped,
      child: SizedBox(
        height: direction == .horizontal ? fullSize : null,
        width: direction == .horizontal ? null : fullSize,
        child: Flex(
          direction: direction,
          mainAxisSize: .min,
          children: [
            if (kit.handle && !isMobile)
              BarHandle(
                direction: direction,
                child: Tooltip(
                  message: kit.locked
                      ? 'Festgesetzt. Tippen: lösen und anordnen.'
                      : 'Ziehen: verschieben. Tippen: Platz wählen.',
                  child: Builder(
                    builder: (context) => InkWell(
                      onTap: () => showBars(context),
                      child: HandleDots(direction: direction, extent: fullSize),
                    ),
                  ),
                ),
              ),
            if (tabs && !isMobile)
              _Tabs(
                direction: direction,
                extent: fullSize,
                chosen: _tab,
                onChosen: (tab) => setState(() {
                  _tab = tab;
                  _shown = null;
                }),
              ),
            Flexible(
              child: NotificationListener<ScrollMetricsNotification>(
                onNotification: (notification) {
                  final overflows = notification.metrics.maxScrollExtent > 0;
                  if (overflows != _overflows) {
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (!mounted) return;
                      setState(() {
                        _overflows = overflows;
                        // There was nothing to scroll before.
                        _shown = null;
                      });
                    });
                  }
                  return false;
                },
                child: _WholeTools(
                  direction: direction,
                  extent: _overflows ? toolExtent : null,
                  child: Scrollbar(
                    controller: _scrollController,
                    child: CustomScrollView(
                      controller: _scrollController,
                      scrollDirection: direction,
                      physics: _overflows ? _ToolPhysics(toolExtent) : null,
                      shrinkWrap: true,
                      slivers: [
                        if (saveState.embedding?.editable ?? true) ...[
                          if (temp != null && tempData != null) ...[
                            SliverToBoxAdapter(
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 4,
                                ),
                                child: Center(
                                  child: SizedBox.square(
                                    dimension: size,
                                    child: OptionButton(
                                      tooltip: tooltip,
                                      selected: true,
                                      filled: widget.edgeAttached,
                                      highlighted:
                                          currentIndex.selection?.selected
                                              .contains(tempData) ??
                                          false,
                                      icon: _buildIcon(icon, size),
                                      selectedIcon: _buildIcon(
                                        iconFilled,
                                        size,
                                      ),
                                      onLongPressed: () => cubit.toolCubit
                                          .changeSelection(tempData),
                                      onPressed: () {
                                        if (_mouseState == _MouseState.multi) {
                                          cubit.toolCubit.insertSelection(
                                            tempData,
                                            true,
                                          );
                                        } else {
                                          cubit.toolCubit.changeSelection(
                                            tempData,
                                            true,
                                          );
                                        }
                                      },
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const SliverToBoxAdapter(child: VerticalDivider()),
                          ],
                          SliverReorderableGrid(
                            gridDelegate:
                                SliverGridDelegateWithFixedCrossAxisCount(
                                  crossAxisCount: settings.toolbarRows,
                                  childAspectRatio: 1,
                                  mainAxisExtent:
                                      widget.floatingRowExtent == null
                                      ? null
                                      : rowExtent,
                                ),
                            //itemDragEnable: (index) => index != tools.length,
                            itemCount: places.length + 1,
                            proxyDecorator: (child, index, animation) {
                              return Material(
                                color: Colors.transparent,
                                child: child,
                              );
                            },
                            itemBuilder: (context, place) {
                              if (places.length <= place) {
                                if (!_overflows) {
                                  return KeyedSubtree(
                                    key: const ObjectKey('add-button'),
                                    child: addButton,
                                  );
                                }
                                return Tooltip(
                                  key: const ValueKey('remove-tool'),
                                  message: 'Werkzeug hierher ziehen, um es zu entfernen',
                                  // Only while there is something to throw in.
                                  child: AnimatedOpacity(
                                    opacity: _dragging ? 1 : 0,
                                    duration: const Duration(milliseconds: 160),
                                    child: Center(
                                      child: PhosphorIcon(
                                        PhosphorIconsLight.trash,
                                        size: size * 3 / 7,
                                        color: ColorScheme.of(context).error,
                                      ),
                                    ),
                                  ),
                                );
                              }
                              final i = places[place];
                              final selected = i == currentIndex.index;
                              final tool = tools[i];
                              final highlighted =
                                  currentIndex.selection?.selected.any(
                                    (element) =>
                                        (element is Tool &&
                                        element.id == tool.id),
                                  ) ??
                                  false;
                              return ReorderableGridDelayedDragStartListener(
                                index: place,
                                key: ObjectKey(tool.id),
                                enabled: selected || highlighted,
                                child: Builder(
                                  builder: (context) {
                                    return cubit.toolCubit.useHandler(
                                      bloc,
                                      i,
                                      (handler) {
                                        String tooltip = tool.name.trim();
                                        if (tooltip.isEmpty) {
                                          tooltip = tool.getLocalizedName(
                                            context,
                                          );
                                        }
                                        if (tool is EraserTool) {
                                          tooltip = tool.mode == .stroke
                                              ? 'Radierer: nur die Stelle'
                                              : 'Radierer: ganzer Strich';
                                          if (settings.erasesOnlyMarkers) {
                                            tooltip += ', nur Marker';
                                          }
                                        }
                                        final status = handler.getStatus(bloc);
                                        final theme = Theme.of(context);
                                        final color = switch (status) {
                                          .normal => null,
                                          .disabled => theme.disabledColor,
                                          .selected =>
                                            theme.colorScheme.secondary,
                                        };
                                        var handlerIcon = handler.getIcon(bloc);
                                        return Padding(
                                          padding: EdgeInsets.symmetric(
                                            horizontal: 4.0,
                                            vertical: widget.edgeAttached
                                                ? 4.0
                                                : 0.0,
                                          ),
                                          child: SaysWhy(
                                            reason: status != .disabled
                                                ? null
                                                : tool is UndoTool
                                                ? 'Nichts zum Rückgängigmachen'
                                                : tool is RedoTool
                                                ? 'Nichts zum Wiederholen'
                                                : null,
                                            onLongPress: () => context
                                                .read<ToolCubit>()
                                                .insertSelection(tool, true),
                                            child: OptionButton(
                                              tooltip: tooltip,
                                              filled: widget.edgeAttached,
                                              onLongPressed:
                                                  selected || highlighted
                                                  ? null
                                                  : () => context
                                                        .read<ToolCubit>()
                                                        .insertSelection(
                                                          tool,
                                                          true,
                                                        ),
                                              onSecondaryPressed: () => context
                                                  .read<ToolCubit>()
                                                  .changeSelection(tool),
                                              focussed: shortcuts.contains(
                                                InputMapping(i),
                                              ),
                                              selected:
                                                  selected ||
                                                  currentIndex
                                                      .toggleableHandlers
                                                      .containsKey(i),
                                              showBottom:
                                                  selected && !tool.isAction(),
                                              highlighted: highlighted,
                                              bottomIcon:
                                                  selected && !tool.isAction()
                                                  ? PhosphorIcon(
                                                      tool is EraserTool
                                                          ? PhosphorIconsLight
                                                                .swap
                                                          : isMobile
                                                          ? PhosphorIconsLight
                                                                .caretUp
                                                          : switch (settings
                                                                .toolbarPosition) {
                                                              .top || .inline =>
                                                                PhosphorIconsLight
                                                                    .caretDown,
                                                              .bottom =>
                                                                PhosphorIconsLight
                                                                    .caretUp,
                                                              .left =>
                                                                PhosphorIconsLight
                                                                    .caretRight,
                                                              .right =>
                                                                PhosphorIconsLight
                                                                    .caretLeft,
                                                            },
                                                    )
                                                  : null,
                                              selectedIcon: _buildIcon(
                                                handlerIcon ??
                                                    tool.icon(filled: true),
                                                size,
                                                color,
                                                tool is EraserTool &&
                                                    settings.erasesOnlyMarkers,
                                              ),
                                              icon: _buildIcon(
                                                handlerIcon ?? tool.icon(),
                                                size,
                                                color,
                                                tool is EraserTool &&
                                                    settings.erasesOnlyMarkers,
                                              ),
                                              onPressed: () {
                                                if (_mouseState ==
                                                    _MouseState.multi) {
                                                  cubit.toolCubit
                                                      .insertSelection(
                                                        tool,
                                                        true,
                                                      );
                                                } else if (!selected ||
                                                    temp != null) {
                                                  cubit.toolCubit
                                                      .resetSelection();
                                                  cubit.toolCubit.changeTool(
                                                    cubit,
                                                    bloc,
                                                    index: i,
                                                    context: context,
                                                  );
                                                } else if (tool is EraserTool) {
                                                  // Tapping the eraser again switches between
                                                  // whole strokes and the touched spot.
                                                  bloc.add(
                                                    ToolsChanged([
                                                      tool.copyWith(
                                                        mode:
                                                            tool.mode == .stroke
                                                            ? .path
                                                            : .stroke,
                                                      ),
                                                    ]),
                                                  );
                                                } else {
                                                  cubit.toolCubit
                                                      .changeSelection(
                                                        tool,
                                                        true,
                                                      );
                                                }
                                              },
                                            ),
                                          ),
                                        );
                                      },
                                      editable:
                                          cubit
                                              .saveCubit
                                              .state
                                              .embedding
                                              ?.editable !=
                                          false,
                                    );
                                  },
                                ),
                              );
                            },
                            onReorderStart: (_) =>
                                setState(() => _dragging = true),
                            onReorder: (oldIndex, newIndex) {
                              if (oldIndex == newIndex) {
                                context.read<ToolCubit>().insertSelection(
                                  tools[places[newIndex]],
                                  true,
                                );
                                return;
                              }
                              final id = tools[places[oldIndex]].id;
                              if (id == null) return;
                              final delete = newIndex >= places.length;
                              if (delete) {
                                bloc.add(ToolsRemoved([id]));
                                return;
                              }
                              final target = places[newIndex];
                              bloc.add(
                                ToolReordered(
                                  id,
                                  oldIndex < newIndex ? target + 1 : target,
                                ),
                              );
                            },
                          ),
                          SliverToBoxAdapter(
                            child: Builder(
                              builder: (context) {
                                final children = [
                                  BlocBuilder<EditorViewCubit, EditorViewState>(
                                    builder: (context, viewState) {
                                      final locks = viewState.locks;
                                      Widget buildButton(
                                        bool selected,
                                        PersistentLockState Function() update,
                                        PhosphorIconData icon,
                                        String title,
                                      ) => CheckboxMenuButton(
                                        value: selected,
                                        trailingIcon: PhosphorIcon(icon),
                                        onChanged: (value) => context
                                            .read<EditorViewCubit>()
                                            .updateLocks(locks: update()),
                                        child: Text(title),
                                      );
                                      final menuButtonBuilder =
                                          defaultMenuButton(
                                            icon: const PhosphorIcon(
                                              PhosphorIconsLight
                                                  .dotsThreeVertical,
                                            ),
                                            tooltip: 'Mehr',
                                          );

                                      return MenuAnchor(
                                        alignmentOffset: widget.edgeAttached
                                            ? const Offset(
                                                0,
                                                kFloatingEditorInset,
                                              )
                                            : Offset.zero,
                                        menuChildren: [
                                          MenuItemButton(
                                            leadingIcon: const PhosphorIcon(
                                              PhosphorIconsLight.wrench,
                                            ),
                                            onPressed: () => cubit.toolCubit
                                                .changeSelection(cubit),
                                            child: Text(
                                              AppLocalizations.of(context)
                                                  .document,
                                            ),
                                          ),
                                          SubMenu(
                                            leadingIcon: const PhosphorIcon(
                                              PhosphorIconsLight.lockKey,
                                            ),
                                            menuChildren: [
                                              buildButton(
                                                locks.lockCollection,
                                                () => locks.copyWith(
                                                  lockCollection:
                                                      !locks.lockCollection,
                                                ),
                                                PhosphorIconsLight.folder,
                                                AppLocalizations.of(context)
                                                    .collection,
                                              ),
                                              buildButton(
                                                locks.lockLayer,
                                                () => locks.copyWith(
                                                  lockLayer: !locks.lockLayer,
                                                ),
                                                PhosphorIconsLight.folder,
                                                AppLocalizations.of(context)
                                                    .layer,
                                              ),
                                              buildButton(
                                                locks.lockZoom,
                                                () => locks.copyWith(
                                                  lockZoom: !locks.lockZoom,
                                                ),
                                                PhosphorIconsLight
                                                    .magnifyingGlassPlus,
                                                AppLocalizations.of(context)
                                                    .zoom,
                                              ),
                                              buildButton(
                                                locks.lockRotation,
                                                () {
                                                  // A locked sheet lies straight.
                                                  if (!locks.lockRotation) {
                                                    cubit.transformCubit
                                                        .straighten(
                                                          MediaQuery.sizeOf(
                                                            context,
                                                          ),
                                                        );
                                                    bloc.delayedBake();
                                                  }
                                                  return locks.copyWith(
                                                    lockRotation:
                                                        !locks.lockRotation,
                                                  );
                                                },
                                                PhosphorIconsLight
                                                    .arrowClockwise,
                                                AppLocalizations.of(context)
                                                    .rotation,
                                              ),
                                              buildButton(
                                                locks.lockHorizontal,
                                                () => locks.copyWith(
                                                  lockHorizontal:
                                                      !locks.lockHorizontal,
                                                ),
                                                PhosphorIconsLight
                                                    .arrowsHorizontal,
                                                AppLocalizations.of(context)
                                                    .horizontal,
                                              ),
                                              buildButton(
                                                locks.lockVertical,
                                                () => locks.copyWith(
                                                  lockVertical:
                                                      !locks.lockVertical,
                                                ),
                                                PhosphorIconsLight
                                                    .arrowsVertical,
                                                AppLocalizations.of(context)
                                                    .vertical,
                                              ),
                                            ],
                                            child: Text(
                                              AppLocalizations.of(context).lock,
                                            ),
                                          ),
                                        ],
                                        style: const MenuStyle(
                                          alignment: Alignment.bottomLeft,
                                        ),
                                        builder: (context, controller, child) {
                                          final button = menuButtonBuilder(
                                            context,
                                            controller,
                                            child,
                                          );
                                          if (!widget.edgeAttached) {
                                            return button;
                                          }
                                          return SizedBox(
                                            height: direction == .horizontal
                                                ? fullSize
                                                : null,
                                            width: direction == .vertical
                                                ? fullSize
                                                : null,
                                            child: Center(child: button),
                                          );
                                        },
                                      );
                                    },
                                  ),
                                ];
                                if (direction == .horizontal) {
                                  return Row(
                                    textDirection: .ltr,
                                    children: children,
                                  );
                                }
                                return Column(children: children);
                              },
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
            if (_overflows && (saveState.embedding?.editable ?? true))
              direction == .horizontal
                  ? SizedBox(height: fullSize, child: pinned)
                  : SizedBox(width: fullSize, child: pinned),
            BlocBuilder<WindowCubit, WindowState>(
              builder: (context, windowState) =>
                  windowState.fullScreen || saveState.fullScreen
                  ? MainPopupMenu(
                      viewportKey: _menuKey,
                      floating: widget.edgeAttached,
                    )
                  : const SizedBox.shrink(),
            ),
          ],
        ),
      ),
    );
  }
}

/// Words side by side, or three symbols where the bar stands upright.
class _Tabs extends StatelessWidget {
  final Axis direction;
  final double extent;
  final ToolTab chosen;
  final ValueChanged<ToolTab> onChosen;
  const _Tabs({
    required this.direction,
    required this.extent,
    required this.chosen,
    required this.onChosen,
  });

  @override
  Widget build(BuildContext context) {
    final colors = ColorScheme.of(context);
    final flat = direction == Axis.horizontal;
    return Container(
      margin: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        border: Border(
          right: flat ? BorderSide(color: colors.outlineVariant) : .none,
          bottom: flat ? .none : BorderSide(color: colors.outlineVariant),
        ),
      ),
      child: Flex(
        direction: direction,
        mainAxisSize: .min,
        children: [
          for (final tab in ToolTab.values)
            Semantics(
              selected: tab == chosen,
              button: true,
              label: tab.label,
              excludeSemantics: true,
              onTap: () => onChosen(tab),
              child: Tooltip(
                message: tab.label,
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => onChosen(tab),
                  child: ConstrainedBox(
                    constraints: flat
                        ? BoxConstraints(minHeight: extent - 8, minWidth: 44)
                        : BoxConstraints(minWidth: extent - 8, minHeight: 40),
                    child: Padding(
                      padding: EdgeInsets.symmetric(horizontal: flat ? 10 : 0),
                      child: Column(
                        mainAxisAlignment: .center,
                        mainAxisSize: .min,
                        children: [
                          if (flat)
                            Text(
                              tab.label,
                              style: TextTheme.of(context).labelLarge?.copyWith(
                                color: tab == chosen
                                    ? colors.onSurface
                                    : colors.onSurfaceVariant,
                              ),
                            )
                          else
                            PhosphorIcon(
                              tab.icon,
                              size: 20,
                              color: tab == chosen
                                  ? colors.onSurface
                                  : colors.onSurfaceVariant,
                            ),
                          const SizedBox(height: 3),
                          AnimatedContainer(
                            duration: motion(context, 180),
                            curve: Curves.easeOut,
                            height: 3,
                            width: tab == chosen ? 20 : 0,
                            decoration: BoxDecoration(
                              color: colors.primary,
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                        ],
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
}

/// Cuts the row of tools between two of them, never through one.
class _WholeTools extends StatelessWidget {
  final Axis direction;

  /// How long one tool is, or null while all of them fit.
  final double? extent;
  final Widget child;

  const _WholeTools({
    required this.direction,
    required this.extent,
    required this.child,
  });

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final extent = this.extent;
      final vertical = direction == .vertical;
      final space = vertical ? constraints.maxHeight : constraints.maxWidth;
      final whole = extent == null || !space.isFinite || space < extent
          ? space
          : (space / extent).floor() * extent;
      return ConstrainedBox(
        constraints: vertical
            ? BoxConstraints(maxHeight: whole)
            : BoxConstraints(maxWidth: whole),
        child: child,
      );
    },
  );
}

/// Comes to rest at the edge of a tool.
class _ToolPhysics extends ScrollPhysics {
  final double extent;
  const _ToolPhysics(this.extent, {super.parent});

  @override
  _ToolPhysics applyTo(ScrollPhysics? ancestor) =>
      _ToolPhysics(extent, parent: buildParent(ancestor));

  @override
  Simulation? createBallisticSimulation(
    ScrollMetrics position,
    double velocity,
  ) {
    final free = super.createBallisticSimulation(position, velocity);
    if (position.outOfRange) return free;
    final end = free?.x(double.infinity) ?? position.pixels;
    final target = ((end / extent).round() * extent).clamp(
      0.0,
      (position.maxScrollExtent / extent).floor() * extent,
    );
    if ((target - position.pixels).abs() < toleranceFor(position).distance) {
      return null;
    }
    return ScrollSpringSimulation(
      spring,
      position.pixels,
      target,
      velocity,
      tolerance: toleranceFor(position),
    );
  }
}
