import 'package:butterfly/cubits/settings.dart';
import 'package:butterfly/services/open_tabs.dart';
import 'package:butterfly/widgets/symbol.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:lw_file_system/lw_file_system.dart';
import 'package:material_leap/material_leap.dart';
import 'package:material_ui/material_ui.dart';

/// The open notebooks in a row above the page, with the one in front marked.
class NoteTabs extends StatefulWidget {
  static const height = 40.0;

  final List<AssetLocation> tabs;

  /// The notebook in front. It may be none of the tabs.
  final AssetLocation? current;

  /// At the top of a window without a frame of the system.
  final bool windowButtons;
  final ValueChanged<AssetLocation> onOpen, onClose, onCloseOthers;
  final VoidCallback onAdd;

  const NoteTabs({
    super.key,
    required this.tabs,
    required this.current,
    this.windowButtons = false,
    required this.onOpen,
    required this.onClose,
    required this.onCloseOthers,
    required this.onAdd,
  });

  @override
  State<NoteTabs> createState() => _NoteTabsState();
}

class _NoteTabsState extends State<NoteTabs> {
  static const _narrowest = 112.0, _widest = 230.0;
  final _scroll = ScrollController();
  double _width = _widest;

  int get _current => switch (widget.current) {
    final current? => OpenTabs.indexOf(current, widget.tabs),
    null => -1,
  };

  @override
  void initState() {
    super.initState();
    _showCurrent();
  }

  @override
  void didUpdateWidget(NoteTabs oldWidget) {
    super.didUpdateWidget(oldWidget);
    _showCurrent();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _showCurrent() => WidgetsBinding.instance.addPostFrameCallback((_) {
    final index = _current;
    if (!mounted || !_scroll.hasClients || index < 0) return;
    final position = _scroll.position;
    final start = index * _width, end = start + _width;
    final to = start < position.pixels
        ? start
        : end > position.pixels + position.viewportDimension
        ? end - position.viewportDimension
        : null;
    if (to == null) return;
    _scroll.jumpTo(to.clamp(0, position.maxScrollExtent));
  });

  @override
  Widget build(BuildContext context) {
    final colors = ColorScheme.of(context);
    return Material(
      color: colors.surfaceContainerHigh,
      child: SafeArea(
        bottom: false,
        child: SizedBox(
          height: NoteTabs.height,
          child: Row(
            children: [
              Expanded(
                child: Stack(
                  children: [
                    const Positioned.fill(
                      child:
                          WindowFreeSpace<SettingsCubit, ButterflySettings>(),
                    ),
                    LayoutBuilder(
                      builder: (context, constraints) {
                        const plus = NoteTabs.height, inset = 6.0;
                        _width =
                            ((constraints.maxWidth - plus - inset) /
                                    widget.tabs.length)
                                .clamp(_narrowest, _widest);
                        return Row(
                          children: [
                            const SizedBox(width: inset),
                            Flexible(
                              child: SingleChildScrollView(
                                controller: _scroll,
                                scrollDirection: .horizontal,
                                child: Row(
                                  children: [
                                    for (final (index, tab)
                                        in widget.tabs.indexed)
                                      SizedBox(
                                        width: _width,
                                        child: _Tab(
                                          key: ValueKey((tab.remote, tab.path)),
                                          tab: tab,
                                          withFolder: widget.tabs.any(
                                            (e) =>
                                                e != tab &&
                                                OpenTabs.nameOf(e) ==
                                                    OpenTabs.nameOf(tab),
                                          ),
                                          selected: index == _current,
                                          onOpen: () => widget.onOpen(tab),
                                          onClose: () => widget.onClose(tab),
                                          onCloseOthers: () =>
                                              widget.onCloseOthers(tab),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                            SizedBox.square(
                              dimension: plus,
                              child: IconButton(
                                tooltip: 'Weiteres Heft öffnen',
                                iconSize: 18,
                                padding: EdgeInsets.zero,
                                icon: const PhosphorIcon(
                                  PhosphorIconsLight.plus,
                                ),
                                onPressed: widget.onAdd,
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ],
                ),
              ),
              if (widget.windowButtons && isWindow && !kIsWeb)
                const WindowButtons<SettingsCubit, ButterflySettings>(
                  height: NoteTabs.height,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Tab extends StatefulWidget {
  final AssetLocation tab;
  final bool selected;

  /// Two notebooks of one name are told apart by their folders.
  final bool withFolder;
  final VoidCallback onOpen, onClose, onCloseOthers;

  const _Tab({
    super.key,
    required this.tab,
    required this.selected,
    required this.withFolder,
    required this.onOpen,
    required this.onClose,
    required this.onCloseOthers,
  });

  @override
  State<_Tab> createState() => _TabState();
}

class _TabState extends State<_Tab> {
  final _menu = MenuController();

  @override
  Widget build(BuildContext context) {
    final colors = ColorScheme.of(context);
    final selected = widget.selected;
    final color = selected ? colors.onSurface : colors.onSurfaceVariant;
    final folder = OpenTabs.folderOf(widget.tab);
    final name = [
      OpenTabs.nameOf(widget.tab),
      if (widget.withFolder && folder.isNotEmpty) folder,
    ].join(' · ');
    const shape = BorderRadius.vertical(top: .circular(10));
    return MenuAnchor(
      controller: _menu,
      menuChildren: [
        MenuItemButton(
          leadingIcon: const PhosphorIcon(PhosphorIconsLight.x),
          onPressed: widget.onClose,
          child: const Text('Tab schließen'),
        ),
        MenuItemButton(
          leadingIcon: const PhosphorIcon(PhosphorIconsLight.tabs),
          onPressed: widget.onCloseOthers,
          child: const Text('Alle anderen schließen'),
        ),
      ],
      child: Padding(
        padding: const EdgeInsets.fromLTRB(1, 4, 1, 0),
        child: Semantics(
          selected: selected,
          button: true,
          child: Material(
            color: selected ? colors.surface : Colors.transparent,
            borderRadius: shape,
            child: GestureDetector(
              onTertiaryTapUp: (_) => widget.onClose(),
              child: InkWell(
                borderRadius: shape,
                onTap: selected ? null : widget.onOpen,
                onLongPress: _menu.open,
                onSecondaryTap: _menu.open,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: shape,
                    border: selected
                        ? Border(
                            top: BorderSide(color: colors.primary, width: 2),
                          )
                        : null,
                  ),
                  child: Row(
                    children: [
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          name,
                          maxLines: 1,
                          overflow: .ellipsis,
                          style: TextTheme.of(context).labelLarge?.copyWith(
                            color: color,
                            fontWeight: selected ? .w600 : .w400,
                          ),
                        ),
                      ),
                      SizedBox.square(
                        dimension: 34,
                        child: IconButton(
                          tooltip: 'Tab schließen',
                          iconSize: 14,
                          padding: EdgeInsets.zero,
                          color: color,
                          icon: const PhosphorIcon(PhosphorIconsLight.x),
                          onPressed: widget.onClose,
                        ),
                      ),
                    ],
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
