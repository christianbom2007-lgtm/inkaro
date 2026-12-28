import 'dart:convert';

import 'package:butterfly/models/edition.dart';
import 'package:butterfly/models/brushes.dart';
import 'package:butterfly/widgets/brush_sample.dart';
import 'package:butterfly/widgets/feel.dart';
import 'package:butterfly/dialogs/code.dart';
import 'package:butterfly/dialogs/graph.dart';
import 'package:butterfly/api/file_system.dart';
import 'package:butterfly/cubits/editor_controller.dart';
import 'package:butterfly/cubits/settings.dart';
import 'package:butterfly/handlers/handler.dart';
import 'package:butterfly/helpers/brightness.dart';
import 'package:butterfly/helpers/color.dart';
import 'package:butterfly/services/import.dart';
import 'package:butterfly/services/page_effects.dart';
import 'package:butterfly/services/usage.dart';
import 'package:butterfly/src/generated/i18n/app_localizations.dart';
import 'package:butterfly/visualizer/tool.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_leap/material_leap.dart';
import 'package:butterfly/widgets/symbol.dart';

import '../../bloc/document_bloc.dart';

/// What the dialog is sorted by. Rare things stay folded at the end.
enum _Group {
  insert('Einfügen', PhosphorIconsLight.imageSquare),
  pens('Stifte', PhosphorIconsLight.pen),
  shapes('Formen', PhosphorIconsLight.shapes),
  helpers('Hilfen', PhosphorIconsLight.ruler),
  drawing('Zeichnen', PhosphorIconsLight.paintBrush),
  more('Weitere Werkzeuge', PhosphorIconsLight.dotsThree);

  final String title;
  final IconData icon;
  const _Group(this.title, this.icon);

  static _Group of(Tool tool) => switch (tool) {
    PenTool() when isBrush(tool) => drawing,
    GuideTool() || FillTool() || SmudgeTool() => drawing,
    PenTool() || EraserTool() || TapeTool() || SecretTool() => pens,
    ShapeTool() || PolygonTool() => shapes,
    ImportTool() ||
    AssetTool() ||
    LabelTool() ||
    TableTool() ||
    MindmapTool() ||
    DiagramTool() => insert,
    SelectTool() ||
    RulerTool() ||
    GridTool() ||
    LaserTool() ||
    SpacerTool() => helpers,
    _ => more,
  };
}

/// Where the bar has this tool already, or -1. The same tool twice would only
/// fill it, while pens may differ in colour and width.
int indexOfSameTool(List<Tool> tools, Tool added) {
  // Tools have no equality of their own.
  String plain(Tool tool) =>
      jsonEncode(tool.copyWith(id: null, name: '').toJson());
  final wanted = plain(added);
  return tools.indexWhere(
    (tool) =>
        tool is MindmapTool && added is MindmapTool ||
        tool is DiagramTool && added is DiagramTool ||
        tool is TableTool && added is TableTool ||
        plain(tool) == wanted,
  );
}

class AddDialog extends StatefulWidget {
  const AddDialog({super.key});

  @override
  State<AddDialog> createState() => _AddDialogState();
}

class _AddDialogState extends State<AddDialog> {
  static const _dialogMaxWidth = 1260.0;
  static const _dialogMaxHeight = 1000.0;
  static const _tileSize = 150.0;
  static const _gap = 4.0;
  static const _headerHeight = 56.0;
  static const _chipBarHeight = 48.0;
  static const _searchMaxWidth = 350.0;

  final _keyboardFocusNode = FocusNode();
  final _chipScrollController = ScrollController();
  final _searchController = TextEditingController();
  final _searchFocusNode = FocusNode();

  late final Future<List<PackItem<Tool>>> _toolPresetsFuture;
  late final Future<(List<ImportType>, List<PackItem<Tool>>)>
  _dialogItemsFuture;

  String? _packFilter;

  @override
  void initState() {
    super.initState();
    _toolPresetsFuture = _getToolPresets();
    _dialogItemsFuture = _getDialogItems();
  }

  @override
  void dispose() {
    _keyboardFocusNode.dispose();
    _chipScrollController.dispose();
    _searchController.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  void _handleKeyEvent(KeyEvent event) {
    if (event is! KeyDownEvent || _searchFocusNode.hasFocus) return;

    final character = event.character;
    final isPrintable = character != null && character.trim().isNotEmpty;
    final isNavigationKey = event.logicalKey.keyLabel.startsWith('Arrow');

    if (isPrintable && !isNavigationKey) {
      _searchFocusNode.requestFocus();
    }
  }

  Future<List<PackItem<Tool>>> _getToolPresets() async {
    final presets = <PackItem<Tool>>[];

    void addPack(NoteData pack, String packName) {
      for (final preset in pack.getNamedToolPresets()) {
        presets.add(preset.toPack(pack, packName));
      }
    }

    final fileSystem = context.read<ButterflyFileSystem>();
    final settings = context.read<SettingsCubit>().state;
    final packs = await fileSystem.getCoreAndUserPacks();
    for (final pack in packs) {
      addPack(pack.$2, pack.$1);
    }
    if (!PageEffect.secret.isOn(settings)) {
      presets.removeWhere((e) => e.item is SecretTool);
    }
    presets.removeWhere(
      (e) => switch (e.item) {
        MindmapTool() => !AppPart.mindmap.isOn(settings),
        DiagramTool() => !AppPart.diagram.isOn(settings),
        final tool =>
          _Group.of(tool) == _Group.drawing && !AppPart.drawing.isOn(settings),
      },
    );
    return presets;
  }

  Future<List<ImportType>> _getAvailableImports() async {
    final imports = await Future.wait(
      const [
        ImportType.file,
        ImportType.oneNote,
        ImportType.camera,
      ].map((type) async => (type, await type.isAvailable())),
    );

    return imports
        .where((import) => import.$2)
        .map((import) => import.$1)
        .toList();
  }

  Future<(List<ImportType>, List<PackItem<Tool>>)> _getDialogItems() async {
    final imports = await _getAvailableImports();

    try {
      return (imports, await _toolPresetsFuture);
    } catch (_) {
      return (imports, <PackItem<Tool>>[]);
    }
  }

  @override
  Widget build(BuildContext context) {
    return KeyboardListener(
      focusNode: _keyboardFocusNode,
      autofocus: true,
      onKeyEvent: _handleKeyEvent,
      child: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final isMobile = constraints.maxWidth < LeapBreakpoints.compact;

            return ResponsiveDialog(
              constraints: const BoxConstraints(
                maxWidth: _dialogMaxWidth,
                maxHeight: _dialogMaxHeight,
              ),
              child: Column(
                crossAxisAlignment: .stretch,
                children: [
                  _buildHeader(context, isMobile: isMobile),
                  if (isMobile) _buildMobileSearchBar(context),
                  _buildSourceFilterBar(context),
                  Expanded(
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 200),
                      child: BlocBuilder<SettingsCubit, ButterflySettings>(
                        buildWhen: (previous, current) =>
                            previous.favoriteTools != current.favoriteTools,
                        builder: (context, state) => _buildBody(state),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildHeader(BuildContext context, {required bool isMobile}) {
    final textTheme = Theme.of(context).textTheme;

    return Padding(
      padding: const EdgeInsets.all(_gap),
      child: SizedBox(
        height: _headerHeight,
        child: NavigationToolbar(
          leading: Row(
            mainAxisSize: .min,
            spacing: 8,
            children: [
              IconButton.outlined(
                onPressed: () => Navigator.of(context).pop(),
                icon: const PhosphorIcon(PhosphorIconsLight.x),
                tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
              ),
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: isMobile ? 220 : 360),
                child: Text(
                  'Hinzufügen',
                  overflow: .ellipsis,
                  style: textTheme.headlineSmall,
                ),
              ),
            ],
          ),
          middle: isMobile ? null : _buildSearchBar(context),
        ),
      ),
    );
  }

  Widget _buildSearchBar(BuildContext context) {
    return SearchBar(
      controller: _searchController,
      focusNode: _searchFocusNode,
      constraints: const BoxConstraints(
        maxWidth: _searchMaxWidth,
        minHeight: 50,
      ),
      leading: const PhosphorIcon(PhosphorIconsLight.magnifyingGlass),
      hintText: AppLocalizations.of(context).search,
    );
  }

  Widget _buildMobileSearchBar(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(_gap, 0, _gap, _gap),
      child: _buildSearchBar(context),
    );
  }

  Widget _buildSourceFilterBar(BuildContext context) {
    return FutureBuilder<List<PackItem<Tool>>>(
      future: _toolPresetsFuture,
      builder: (context, snapshot) {
        final presets = snapshot.data ?? <PackItem<Tool>>[];
        final sources = <String, String>{};

        for (final preset in presets) {
          sources[preset.location.namespace] = getPackDisplayName(
            preset.pack,
            preset.location.namespace,
          );
        }

        if (sources.length <= 1) return const SizedBox.shrink();

        return SizedBox(
          height: _chipBarHeight,
          child: Scrollbar(
            controller: _chipScrollController,
            child: SingleChildScrollView(
              controller: _chipScrollController,
              scrollDirection: .horizontal,
              padding: const EdgeInsets.symmetric(horizontal: _gap),
              child: Row(
                children: [
                  for (final source in sources.entries)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: ChoiceChip(
                        label: Text(source.value),
                        showCheckmark: false,
                        avatar: const PhosphorIcon(PhosphorIconsLight.package),
                        selected: _packFilter == source.key,
                        onSelected: (selected) {
                          setState(() {
                            _packFilter = selected ? source.key : null;
                          });
                        },
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildBody(ButterflySettings settings) {
    final bloc = context.read<DocumentBloc>();
    final editorController = context.read<EditorController>();
    final favorites = settings.favoriteTools;

    final settingsCubit = context.read<SettingsCubit>();

    bool isFavorite(PackItem<Tool> preset) =>
        favorites.contains(preset.location);

    void addTool(Tool tool, {bool updateDefaultColor = true}) {
      final state = bloc.state;
      if (state is! DocumentLoaded) return;

      final background = isDarkGround(state.page.backgrounds)
          ? SRGBColor.black
          : SRGBColor.white;
      final copyTool = tool.copyWith(id: tool.id ?? createUniqueId());
      final defaultTool = updateDefaultColor
          ? updateToolDefaultColor(copyTool, background)
          : copyTool;

      final tools = state.info.tools;
      final existing = indexOfSameTool(tools, defaultTool);
      final toolCubit = editorController.toolCubit;
      if (existing < 0) bloc.add(ToolCreated(defaultTool));

      // A ruler that lies on the page already would be put away again.
      final isOut = toolCubit.state.toggleableHandlers.containsKey(existing);
      if (!defaultTool.isAction() && !isOut) {
        toolCubit.changeTool(
          editorController,
          bloc,
          index: existing < 0 ? tools.length : existing,
          context: context,
          handler: Handler.fromTool(
            existing < 0 ? defaultTool : tools[existing],
          ),
        );
      }

      Navigator.of(context).pop();
    }

    String keyOf(PackItem<Tool> preset) =>
        'werkzeug:${preset.location.namespace}/${preset.location.key}';

    Widget buildTool(PackItem<Tool> preset, {bool showFavorite = true}) {
      final tool = preset.item;
      final handler = Handler.fromTool(tool);
      final caption = tool.getLocalizedCaption(context);
      final status = handler.getStatus(bloc);
      final useCoreLayout = preset.pack.parent != null;
      // „Kreis“ says enough, „Kreis Form“ does not say more.
      final namedByCaption =
          useCoreLayout && tool is ShapeTool && caption.isNotEmpty;
      final title = namedByCaption
          ? caption
          : useCoreLayout
          ? tool.getDisplay(context)
          : preset.key;
      final type = tool.getLocalizedName(context);
      final details = [
        if (!useCoreLayout && type != title) type,
        if (caption.isNotEmpty && !namedByCaption) caption,
      ].join(' - ');

      return BoxTile(
        size: _tileSize,
        title: Text(title, textAlign: .center),
        subtitle: details.isEmpty
            ? null
            : Text(
                details,
                maxLines: 2,
                overflow: .ellipsis,
                textAlign: .center,
              ),
        icon: Padding(
          padding: const EdgeInsets.all(4),
          child: isBrush(tool)
              ? SizedBox(
                  width: 72,
                  child: BrushSample(
                    (tool as PenTool).property,
                    color: ColorScheme.of(context).onSurface,
                    height: 32,
                  ),
                )
              : PhosphorIcon(
                  handler.getIcon(bloc) ?? tool.icon(),
                  color: status == .disabled
                      ? Theme.of(context).disabledColor
                      : null,
                  textDirection: .ltr,
                ),
        ),
        leading: showFavorite
            ? IconButton(
                onPressed: () =>
                    settingsCubit.toggleFavoriteTool(preset.location),
                isSelected: isFavorite(preset),
                selectedIcon: PhosphorIcon(PhosphorIconsFill.star),
                icon: PhosphorIcon(PhosphorIconsLight.star),
              )
            : null,
        trailing: tool.isAction()
            ? IconButton(
                onPressed: () {
                  Navigator.of(context).pop();
                  handler.onSelected(context, false);
                },
                icon: const PhosphorIcon(
                  PhosphorIconsLight.playCircle,
                  textDirection: .ltr,
                ),
                tooltip: AppLocalizations.of(context).play,
              )
            : null,
        onTap: () {
          Usage.press(keyOf(preset));
          addTool(tool);
        },
      );
    }

    Widget buildImport(ImportType type) {
      return BoxTile(
        size: _tileSize,
        title: Text(type.getLocalizedName(context), textAlign: .center),
        trailing: IconButton(
          onPressed: () => addTool(Tool.asset(importType: type)),
          tooltip: AppLocalizations.of(context).pin,
          icon: const PhosphorIcon(
            PhosphorIconsLight.pushPin,
            textDirection: .ltr,
          ),
        ),
        icon: PhosphorIcon(type.icon(), textDirection: .ltr),
        onTap: () async {
          final bloc = context.read<DocumentBloc>();
          final importService = context.read<ImportService>();
          Usage.press('import:${type.name}');

          Navigator.of(context).pop();
          await showImportAssetWizard(type, context, bloc, importService);
        },
      );
    }

    /// Things that open a window of their own instead of becoming a tool.
    final extras = [
      if (AppPart.graph.isOn(settings))
        (
          'Funktion zeichnen',
          PhosphorIconsLight.function,
          const ['graph', 'plotter', 'mathe', 'kurve', 'formel'],
          (BuildContext root) => showGraphDialog(root, editorController, bloc),
        ),
      if (AppPart.code.isOn(settings))
        (
          'Code',
          PhosphorIconsLight.code,
          const ['programm', 'python', 'javascript', 'informatik', 'ausführen'],
          (BuildContext root) => showCodeDialog(root, editorController, bloc),
        ),
    ];

    return Material(
      key: ValueKey(('add-dialog-body', _packFilter)),
      type: .transparency,
      child: ValueListenableBuilder<TextEditingValue>(
        valueListenable: _searchController,
        builder: (context, value, _) {
          return FutureBuilder<(List<ImportType>, List<PackItem<Tool>>)>(
            future: _dialogItemsFuture,
            builder: (context, snapshot) {
              if (snapshot.connectionState != .done) {
                return const Loading();
              }

              if (snapshot.hasError) {
                return _buildErrorState(context);
              }

              final (imports, presets) =
                  snapshot.data ?? const (<ImportType>[], <PackItem<Tool>>[]);
              final search = value.text.trim().toLowerCase();

              final importItems = imports
                  .where((type) => _packFilter == null)
                  .where(
                    (type) => type
                        .getLocalizedName(context)
                        .toLowerCase()
                        .contains(search),
                  )
                  .map(buildImport)
                  .toList();

              final toolPresets = presets
                  .where(
                    (preset) =>
                        _packFilter == null ||
                        preset.location.namespace == _packFilter,
                  )
                  .where((preset) => _matchesSearch(context, preset, search))
                  .toList();

              final favoriteTiles = toolPresets
                  .where(isFavorite)
                  .map((preset) => buildTool(preset, showFavorite: false))
                  .toList();

              final groups = {
                for (final group in _Group.values) group: <PackItem<Tool>>[],
              };

              for (final preset in toolPresets) {
                groups[_Group.of(preset.item)]!.add(preset);
              }

              // What was taken before is taken again. Without a search word
              // it stands in front.
              final counts = Usage.counts.value;
              final often = <(int, Widget Function())>[
                if (search.isEmpty && _packFilter == null) ...[
                  for (final preset in toolPresets)
                    if (counts[keyOf(preset)] case final count?)
                      if (!isFavorite(preset)) (count, () => buildTool(preset)),
                  for (final type in imports)
                    if (counts['import:${type.name}'] case final count?)
                      (count, () => buildImport(type)),
                ],
              ]..sort((a, b) => b.$1.compareTo(a.$1));
              final simple = !settings.showsEverything;

              final sections = <Widget>[
                if (often.length > 1)
                  _buildSection(
                    context,
                    title: 'Oft benutzt',
                    icon: PhosphorIconsLight.clockCounterClockwise,
                    children: [for (final e in often.take(6)) e.$2()],
                  ),
                if (favoriteTiles.isNotEmpty)
                  _buildSection(
                    context,
                    title: 'Favoriten',
                    icon: PhosphorIconsLight.star,
                    children: favoriteTiles,
                  ),
                for (final group in _Group.values)
                  _buildSection(
                    context,
                    title: group.title,
                    icon: group.icon,
                    folded:
                        (group == .more ||
                            group == .drawing ||
                            // Simple means one row to choose from.
                            simple && group != .insert) &&
                        search.isEmpty,
                    children: [
                      if (group == .insert) ...[
                        ...importItems,
                        if (_packFilter == null)
                          for (final (title, icon, words, open) in extras)
                            if (title.toLowerCase().contains(search) ||
                                words.any((e) => e.startsWith(search)))
                              BoxTile(
                                size: _tileSize,
                                title: Text(title, textAlign: .center),
                                icon: PhosphorIcon(icon),
                                onTap: () {
                                  Usage.press('fenster:$title');
                                  final root = Navigator.of(context).context;
                                  Navigator.of(context).pop();
                                  open(root);
                                },
                              ),
                      ],
                      ...groups[group]!.map(buildTool),
                    ],
                  ),
              ].where((section) => section is! SizedBox).toList();

              if (sections.isEmpty) return _buildEmptyState(context);

              return ListView(
                padding: const EdgeInsets.only(bottom: 16),
                children: sections,
              );
            },
          );
        },
      ),
    );
  }

  bool _matchesSearch(
    BuildContext context,
    PackItem<Tool> preset,
    String search,
  ) {
    if (search.isEmpty) return true;

    final tool = preset.item;
    return preset.key.toLowerCase().contains(search) ||
        tool.getDisplay(context).toLowerCase().contains(search) ||
        tool.getLocalizedName(context).toLowerCase().contains(search) ||
        tool.getLocalizedCaption(context).toLowerCase().contains(search);
  }

  Widget _buildEmptyState(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 64),
        child: Text(
          AppLocalizations.of(context).noElements,
          textAlign: .center,
          style: Theme.of(context).textTheme.bodyLarge,
        ),
      ),
    );
  }

  Widget _buildErrorState(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 64),
        child: Text(
          'Die Werkzeuge konnten nicht geladen werden.',
          textAlign: .center,
          style: Theme.of(context).textTheme.bodyLarge,
        ),
      ),
    );
  }

  Widget _buildSection(
    BuildContext context, {
    required String title,
    required IconData icon,
    required List<Widget> children,
    bool folded = false,
  }) {
    if (children.isEmpty) return const SizedBox.shrink();
    if (folded) {
      return ExpansionTile(
        leading: PhosphorIcon(icon, size: 18),
        title: Text(title),
        shape: const Border(),
        children: [Wrap(spacing: _gap, runSpacing: _gap, children: children)],
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final sectionWidth =
              constraints.maxWidth -
              ((constraints.maxWidth + _gap) % (_tileSize + _gap));

          return Align(
            alignment: AlignmentDirectional.center,
            child: SizedBox(
              width: sectionWidth,
              child: Column(
                crossAxisAlignment: .start,
                children: [
                  Row(
                    mainAxisSize: .min,
                    spacing: 8,
                    children: [
                      PhosphorIcon(icon, size: 18),
                      Text(
                        title,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ],
                  ),
                  const SizedBox(height: _gap),
                  Wrap(spacing: _gap, runSpacing: _gap, children: children),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
