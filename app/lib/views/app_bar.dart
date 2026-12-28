import 'package:butterfly/services/usage.dart';
import 'package:butterfly/models/edition.dart';
import 'package:butterfly/dialogs/ai_help.dart';
import 'package:butterfly/dialogs/bars.dart';
import 'package:butterfly/dialogs/page_templates.dart';
import 'package:butterfly/dialogs/flashcards.dart';
import 'package:butterfly/widgets/feel.dart';

import 'dart:math';

import 'package:butterfly/widgets/bars.dart';
import 'package:butterfly/widgets/look.dart';
import 'package:butterfly/models/kit.dart';
import 'package:butterfly/handlers/handler.dart';
import 'package:butterfly/helpers/device_role.dart';
import 'package:butterfly/models/paper.dart';
import 'package:butterfly/views/note_links.dart';
import 'package:butterfly/views/page_peek.dart';
import 'package:butterfly/views/reader.dart';
import 'package:butterfly/views/scanner.dart';
import 'package:butterfly/actions/full_screen.dart';
import 'package:butterfly/actions/background.dart';
import 'package:butterfly/actions/change_path.dart';
import 'package:butterfly/actions/settings.dart';
import 'package:butterfly/actions/svg_export.dart';
import 'package:butterfly/api/open.dart';
import 'package:butterfly/api/save.dart';
import 'package:butterfly/cubits/editor_controller.dart';
import 'package:butterfly/cubits/transform.dart';
import 'package:butterfly/dialogs/collaboration/dialog.dart';
import 'package:butterfly/dialogs/export/batch.dart';
import 'package:butterfly/dialogs/hand_in.dart';
import 'package:butterfly/dialogs/share_link.dart';
import 'package:butterfly/dialogs/versions.dart';
import 'package:butterfly/helpers/brightness.dart';
import 'package:butterfly/services/import.dart';
import 'package:butterfly/views/calculator.dart';
import 'package:butterfly/services/network.dart';
import 'package:butterfly/views/edit.dart';
import 'package:butterfly/visualizer/asset.dart';
import 'package:butterfly/widgets/search.dart';
import 'package:butterfly/views/talk.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:butterfly/src/generated/i18n/app_localizations.dart';
import 'package:go_router/go_router.dart';
import 'package:material_leap/material_leap.dart';
import 'package:networker/networker.dart';
import 'package:butterfly/widgets/symbol.dart';
import 'package:synchronized/synchronized.dart';

import '../actions/export.dart';
import '../actions/image_export.dart';
import '../actions/new.dart';
import '../actions/packs.dart';
import '../actions/pdf_export.dart';
import '../actions/save.dart';
import '../bloc/document_bloc.dart';
import '../cubits/settings.dart';
import '../embed/action.dart';
import '../embed/embedding.dart';
import '../dialogs/paper.dart';
import 'floating_style.dart';
import 'toolbar/view.dart';
import 'navigator/view.dart';

import 'package:lw_file_system/lw_file_system.dart';

const _floatingNameBorder = UnderlineInputBorder(
  borderRadius: BorderRadius.all(Radius.circular(10)),
);

class PadAppBar extends StatelessWidget implements PreferredSizeWidget {
  final GlobalKey viewportKey;
  final ToolbarSize size;
  final bool showTools;
  final SearchController searchController;
  final EdgeInsets? padding;
  final bool inView;
  final TextDirection direction;
  final double? floatingExtent;

  /// The distance of floating bars to the edge.
  final double inset;

  PadAppBar({
    super.key,
    required this.viewportKey,
    required this.size,
    required this.searchController,
    required this.direction,
    this.showTools = true,
    this.inView = false,
    this.padding,
    this.floatingExtent,
    this.inset = kFloatingEditorInset,
  });

  late final windowTitleBar = _buildWindowTitleBar();
  bool get floating => floatingExtent != null;

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: Directionality(
        textDirection: .ltr,
        child: floating ? _buildFloatingBar(context) : windowTitleBar,
      ),
    );
  }

  Widget _buildFloatingBar(BuildContext context) {
    final nativeTitleBar = context.select<SettingsCubit, bool>(
      (cubit) => cubit.state.nativeTitleBar,
    );
    final merged = Look.of(context)?.kit.merged ?? false;
    return SafeArea(
      bottom: false,
      child: SizedBox(
        height: preferredSize.height,
        child: Stack(
          // Card shadows must continue onto the canvas below the header.
          clipBehavior: Clip.none,
          children: [
            const Positioned.fill(
              child: WindowFreeSpace<SettingsCubit, ButterflySettings>(),
            ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (!merged) ...[
                  Padding(
                    padding: EdgeInsets.only(top: inset),
                    child: YieldsToPen(child: _buildLeading()),
                  ),
                  const SizedBox(width: kFloatingEditorInset),
                ] else
                  SizedBox(width: inset),
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(top: inset),
                    child: MediaQuery.withClampedTextScaling(
                      // Keep the standard app-bar title scaling limit.
                      maxScaleFactor: kFloatingEditorMaxTitleScale,
                      child: !merged
                          ? _buildTitle()
                          : YieldsToPen(
                              child: JoinedBars(
                                joined: true,
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    _buildLeading(),
                                    Expanded(child: _buildTitle()),
                                  ],
                                ),
                              ),
                            ),
                    ),
                  ),
                ),
                SizedBox(width: inset),
                if (isWindow && !inView && !nativeTitleBar)
                  Align(
                    alignment: Alignment.topRight,
                    child: Material(
                      color: ColorScheme.of(context).surfaceContainer,
                      clipBehavior: Clip.antiAlias,
                      shape: RoundedRectangleBorder(
                        borderRadius: const BorderRadius.only(
                          bottomLeft: kFloatingEditorRadius,
                        ),
                        side: BorderSide(
                          color: ColorScheme.of(context).outlineVariant,
                        ),
                      ),
                      child:
                          const WindowButtons<SettingsCubit, ButterflySettings>(
                            height: 40,
                          ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  WindowTitleBar _buildWindowTitleBar() =>
      WindowTitleBar<SettingsCubit, ButterflySettings>(
        leadingWidth: 60,
        height: max(70, showTools ? size.size + 20 : 0),
        titleIgnorePointer: false,
        inView: inView,
        leading: _buildLeading(),
        title: _buildTitle(),
      );

  Widget _buildLeading() => Directionality(
    textDirection: direction,
    child: Padding(
      padding: EdgeInsets.only(left: floating ? inset : 8),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final menu =
              context.select<DocumentSaveCubit, bool>(
                (cubit) => cubit.state.embedding == null,
              )
              ? HomeButton(floating: floating)
              : MainPopupMenu(
                  viewportKey: viewportKey,
                  padding: padding,
                  floating: floating,
                );
          return floating
              ? SizedBox.square(
                  dimension: floatingExtent,
                  child: GlassCard(
                    margin: EdgeInsets.zero,
                    shape: kFloatingEditorShape,
                    elevation: 6,
                    child: Center(child: menu),
                  ),
                )
              : menu;
        },
      ),
    ),
  );

  Widget _buildTitle() => Directionality(
    textDirection: direction,
    child: LayoutBuilder(
      builder: (context, constraints) {
        // Below this the buttons would leave no room for the name.
        final isMobile = MediaQuery.sizeOf(context).width < 760;
        return _AppBarTitle(
          isMobile: isMobile,
          camera: isMobile && isPhone(context) && constraints.maxWidth >= 210,
          searchController: searchController,
          floatingExtent: floatingExtent,
          showTools: showTools,
          viewportKey: viewportKey,
          padding: padding,
        );
      },
    ),
  );

  @override
  Size get preferredSize => floating
      ? Size.fromHeight(floatingExtent! + inset)
      : windowTitleBar.preferredSize;
}

class _AppBarTitle extends StatefulWidget {
  final SearchController searchController;
  final double? floatingExtent;
  final bool showTools;
  bool get floating => floatingExtent != null;

  final GlobalKey viewportKey;
  final EdgeInsets? padding;

  const _AppBarTitle({
    required this.viewportKey,
    this.padding,
    required this.isMobile,
    this.camera = false,
    required this.searchController,
    this.floatingExtent,
    this.showTools = true,
  });

  final bool isMobile;

  /// Whether there is room for a camera, which is what a phone is taken out
  /// for.
  final bool camera;

  @override
  State<_AppBarTitle> createState() => _AppBarTitleState();
}

class _AppBarTitleState extends State<_AppBarTitle> {
  final _nameSubmitLock = Lock();
  final TextEditingController _nameController = .new(),
      _areaController = TextEditingController();
  final FocusNode _nameFocusNode = .new(), _areaFocusNode = FocusNode();

  @override
  void dispose() {
    _nameController.dispose();
    _areaController.dispose();
    _nameFocusNode.dispose();
    _areaFocusNode.dispose();
    super.dispose();
  }

  String _titleFilePath(
    DocumentState state,
    EditorController controller,
    String name,
  ) {
    if (state is! DocumentLoaded) return name;
    final location = controller.saveCubit.state.location;
    return state.fileSystem
        .buildDocumentSystem(
          controller.settingsCubit.getRemote(location.remote),
        )
        .convertNameToFileSystem(
          name: name,
          suffix: location.fileType == .textNote ? '.tbfly' : '.bfly',
          directory: location.parent,
        );
  }

  /// A sheet without a title of its own is called like its file.
  String? _fileTitle(DocumentSaveState save) {
    final name = save.location.fileName.replaceFirst(
      RegExp(r'\.t?bfly$', caseSensitive: false),
      '',
    );
    return name.trim().isEmpty ? null : name;
  }

  Future<void> _submitTitle(
    DocumentBloc bloc,
    String? value, {
    Area? area,
    String? areaName,
  }) => _nameSubmitLock.synchronized(() async {
    final submitted =
        value ?? (area == null ? _nameController.text : _areaController.text);
    final currentState = bloc.state;
    if (currentState is! DocumentLoadSuccess) return;
    if (area != null && areaName != null) {
      bloc.add(
        AreaChanged(
          areaName,
          area.copyWith(name: submitted),
          false,
          currentState.pageName,
        ),
      );
      return;
    }
    if (submitted == currentState.metadata.name) return;
    final controller = bloc.editorController;
    final saveState = controller.saveCubit.state;
    if (saveState.embedding != null) {
      bloc.add(DocumentDescriptionChanged(name: submitted));
      return;
    }
    final location = saveState.location;
    if (saveState.isCreating && (location.fileType?.isNote() ?? false)) {
      final savedLocation = await controller.saveCubit.save(
        bloc,
        controller.networkingService,
        location: location.copyWith(
          path: _titleFilePath(currentState, controller, submitted),
        ),
        name: submitted,
        force: true,
        editorSessionCubit: controller.editorSessionCubit,
      );
      if (!location.isEmpty &&
          !savedLocation.isEmpty &&
          (location.path != savedLocation.path ||
              location.remote != savedLocation.remote)) {
        final documentSystem = currentState.fileSystem.buildDocumentSystem(
          controller.settingsCubit.getRemote(location.remote),
        );
        await documentSystem.deleteAsset(location.path);
        await controller.settingsCubit.moveAssetReferences(
          location,
          savedLocation,
        );
      }
    }
    bloc.add(DocumentDescriptionChanged(name: submitted));
  });

  @override
  Widget build(BuildContext context) {
    final bloc = context.read<DocumentBloc>();
    return BlocBuilder<DocumentSaveCubit, DocumentSaveState>(
      buildWhen: (previous, current) =>
          previous.location != current.location ||
          previous.absolute != current.absolute ||
          previous.saved != current.saved ||
          previous.isCreating != current.isCreating ||
          previous.isSaveDelayed != current.isSaveDelayed ||
          previous.embedding?.save != current.embedding?.save ||
          previous.embedding?.editable != current.embedding?.editable ||
          previous.embedding?.fileName != current.embedding?.fileName,
      builder: (context, currentIndex) => BlocBuilder<DocumentBloc, DocumentState>(
        buildWhen: (previous, current) {
          if (previous is! DocumentLoadSuccess &&
              current is DocumentLoadSuccess) {
            return true;
          }
          if (previous is! DocumentLoadSuccess ||
              current is! DocumentLoadSuccess) {
            return true;
          }
          return previous.currentAreaName != current.currentAreaName ||
              previous.metadata != current.metadata;
        },
        builder: (context, state) {
          // A sheet of paper is the page itself, so the title stays.
          final area =
              state is DocumentLoadSuccess && !isPaper(state.page.backgrounds)
              ? state.currentArea
              : null;
          final areaName = state is DocumentLoadSuccess
              ? state.currentAreaName
              : null;
          final displayedName = state is DocumentLoaded
              ? state.metadata.name
              : '';
          if (!_nameFocusNode.hasFocus &&
              displayedName != _nameController.text) {
            _nameController.text = displayedName;
          }
          if (!_areaFocusNode.hasFocus &&
              _areaController.text != (area?.name ?? '')) {
            _areaController.text = area?.name ?? '';
          }
          return BlocBuilder<SettingsCubit, ButterflySettings>(
            buildWhen: (previous, current) =>
                previous.flags != current.flags ||
                previous.kitData != current.kitData ||
                previous.showSaveButton != current.showSaveButton,
            builder: (context, settings) => LayoutBuilder(
              builder: (context, constraints) => Row(
                textDirection: .ltr,
                crossAxisAlignment: widget.floating
                    ? CrossAxisAlignment.start
                    : CrossAxisAlignment.center,
                children: [
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: (constraints.maxWidth - 16).clamp(
                        100.0,
                        // Wide screens have room for longer names, and so has
                        // a bar without tools in it.
                        !widget.floating &&
                                !settings.isInline &&
                                !optionsInHeader(context, settings)
                            ? 620.0
                            : constraints.maxWidth > 1000
                            ? 500.0
                            : 440.0,
                      ),
                    ),
                    child: widget.floating
                        ? SearchButton(
                            controller: widget.searchController,
                            viewShape: kFloatingEditorShape,
                            isFullScreen: false,
                            anchorBuilder: (context, searchButton) =>
                                YieldsToPen(
                                  child: GlassCard(
                                    margin: EdgeInsets.zero,
                                    shape: kFloatingEditorShape,
                                    elevation: 6,
                                    child: SizedBox(
                                      height: widget.floatingExtent,
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 12,
                                          vertical:
                                              kFloatingEditorTitleVerticalInset,
                                        ),
                                        child: _buildAppBar(
                                          state,
                                          area,
                                          areaName,
                                          bloc,
                                          currentIndex,
                                          context,
                                          settings,
                                          searchButton: searchButton,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                          )
                        : _buildAppBar(
                            state,
                            area,
                            areaName,
                            bloc,
                            currentIndex,
                            context,
                            settings,
                          ),
                  ),
                  SizedBox(width: widget.floating ? kFloatingEditorInset : 8),
                  if (!widget.isMobile)
                    Flexible(
                      child: BlocBuilder<SettingsCubit, ButterflySettings>(
                        buildWhen: (previous, current) =>
                            previous.toolbarPosition !=
                                current.toolbarPosition ||
                            previous.kitData != current.kitData ||
                            previous.toolbarRows != current.toolbarRows ||
                            previous.optionsPanelPosition !=
                                current.optionsPanelPosition,
                        builder: (context, settings) => Stack(
                          children: [
                            const WindowFreeSpace<
                              SettingsCubit,
                              ButterflySettings
                            >(),
                            settings.isInline &&
                                    (!widget.floating || widget.showTools)
                                ? Align(
                                    alignment: Alignment(
                                      (settings.kit.align?.part ?? 1) * 2 - 1,
                                      widget.floating ? -1 : 0,
                                    ),
                                    child: EditToolbar(
                                      isMobile: false,
                                      edgeAttached: widget.floating,
                                      floatingRowExtent: widget.floatingExtent,
                                    ),
                                  )
                                : widget.floating &&
                                      optionsInHeader(context, settings)
                                ? OverflowBox(
                                    alignment: Alignment.topCenter,
                                    maxHeight: 96,
                                    child: ToolbarView(
                                      edgeAttached: true,
                                      headerExtent: widget.floatingExtent,
                                    ),
                                  )
                                : const SizedBox.shrink(),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildAppBar(
    DocumentState state,
    Area? area,
    String? areaName,
    DocumentBloc bloc,
    DocumentSaveState currentIndex,
    BuildContext context,
    ButterflySettings settings, {
    Widget? searchButton,
  }) {
    final cubit = context.read<EditorController>();
    return Row(
      textDirection: .ltr,
      children: [
        Flexible(
          child: StreamBuilder<NetworkState?>(
            stream: context.read<EditorController>().networkingService.stream,
            builder: (context, snapshot) {
              return StatefulBuilder(
                builder: (context, setState) {
                  Future<void> submit(String? value) =>
                      _submitTitle(bloc, value, area: area, areaName: areaName);
                  final readOnly = currentIndex.embedding?.editable == false;
                  Widget titleDetail(Widget child) => Padding(
                    padding: widget.floating
                        ? const EdgeInsets.symmetric(horizontal: 12)
                        : EdgeInsets.zero,
                    child: child,
                  );

                  Widget title = Column(
                    mainAxisAlignment: .start,
                    crossAxisAlignment: .stretch,
                    mainAxisSize: .min,
                    children: [
                      Focus(
                        onFocusChange: (hasFocus) {
                          if (!hasFocus) submit(null);
                        },
                        child: TextFormField(
                          controller: area == null
                              ? _nameController
                              : _areaController,
                          focusNode: area == null
                              ? _nameFocusNode
                              : _areaFocusNode,
                          onFieldSubmitted: submit,
                          onSaved: submit,
                          readOnly: readOnly,
                          decoration: InputDecoration(
                            filled: !widget.floating || !readOnly,
                            border: widget.floating
                                ? _floatingNameBorder
                                : null,
                            enabledBorder: widget.floating
                                ? _floatingNameBorder.copyWith(
                                    borderSide: BorderSide.none,
                                  )
                                : null,
                            hintText:
                                _fileTitle(currentIndex) ??
                                AppLocalizations.of(context).untitled,
                          ),
                        ),
                      ),
                      if (snapshot.data?.connection is NetworkerClient) ...[
                        titleDetail(
                          Text(
                            AppLocalizations.of(context).collaboration,
                            style: TextTheme.of(context).bodySmall,
                            maxLines: widget.floating ? 1 : null,
                            overflow: widget.floating
                                ? TextOverflow.ellipsis
                                : null,
                          ),
                        ),
                      ] else
                        ListenableBuilder(
                          listenable: Listenable.merge([
                            _nameController,
                            _nameFocusNode,
                          ]),
                          builder: (context, child) {
                            final currentNameFilePath = _titleFilePath(
                              state,
                              cubit,
                              _nameController.text,
                            );
                            var showCurrentNameFilePath =
                                currentIndex.isCreating &&
                                area == null &&
                                _nameFocusNode.hasFocus &&
                                currentNameFilePath !=
                                    currentIndex.location.path;
                            // The same name twice says nothing.
                            final sameName =
                                currentIndex.location.pathWithoutLeadingSlash
                                    .replaceFirst(RegExp(r'\.t?bfly$'), '') ==
                                _nameController.text;
                            if (!showCurrentNameFilePath &&
                                (widget.floating ||
                                    sameName ||
                                    currentIndex.location.isEmpty &&
                                        area == null)) {
                              return SizedBox();
                            }
                            return Tooltip(
                              message: currentIndex.location.identifier,
                              child: titleDetail(
                                Text(
                                  showCurrentNameFilePath
                                      ? currentNameFilePath
                                      : ((currentIndex.absolute &&
                                                    currentIndex
                                                        .location
                                                        .path
                                                        .isEmpty)
                                                ? currentIndex.location.fileType
                                                      ?.getLocalizedName(
                                                        context,
                                                      )
                                                : currentIndex
                                                      .location
                                                      .pathWithoutLeadingSlash) ??
                                            AppLocalizations.of(context)
                                                .document,
                                  style: TextTheme.of(context).bodySmall
                                      ?.copyWith(
                                        fontStyle: showCurrentNameFilePath
                                            ? FontStyle.italic
                                            : FontStyle.normal,
                                      ),
                                  maxLines: widget.floating ? 1 : null,
                                  overflow: widget.floating
                                      ? TextOverflow.ellipsis
                                      : null,
                                ),
                              ),
                            );
                          },
                        ),
                    ],
                  );
                  return title;
                },
              );
            },
          ),
        ),
        SizedBox(width: widget.floating ? kFloatingEditorInset : 8),
        if (state is DocumentLoadSuccess) ...[
          if ((!cubit.saveCubit.hasAutosave(cubit.networkingService) ||
                  settings.showSaveButton) &&
              currentIndex.embedding?.save != false &&
              // A phone keeps this room for the name while all is saved.
              !(widget.isMobile &&
                  isPhone(context) &&
                  currentIndex.saved == .saved &&
                  !currentIndex.isSaveDelayed))
            SizedBox(
              width: 42,
              child: Builder(
                builder: (context) {
                  Widget icon = PhosphorIcon(switch (currentIndex.saved) {
                    .saving => PhosphorIconsLight.download,
                    _ when currentIndex.isSaveDelayed =>
                      PhosphorIconsLight.clock,
                    .saved => PhosphorIconsFill.floppyDisk,
                    .unsaved || .absoluteRead => PhosphorIconsLight.floppyDisk,
                  });
                  String tooltip = switch (currentIndex.saved) {
                    .saving => AppLocalizations.of(context).saving,
                    _ when currentIndex.isSaveDelayed => AppLocalizations.of(
                      context,
                    ).saveDelayed,
                    .saved => AppLocalizations.of(context).saved,
                    .unsaved => AppLocalizations.of(context).unsaved,
                    .absoluteRead => AppLocalizations.of(context).readOnly,
                  };
                  final canSave =
                      currentIndex.saved == .unsaved ||
                      currentIndex.isSaveDelayed;
                  return SaysWhy(
                    reason: canSave ? null : tooltip,
                    child: IconButton(
                      icon: icon,
                      tooltip: tooltip,
                      onPressed: canSave
                          ? () {
                              Actions.maybeInvoke<SaveIntent>(
                                context,
                                SaveIntent(),
                              );
                            }
                          : null,
                    ),
                  );
                },
              ),
            ),
          if (widget.camera &&
              !state.absolute &&
              currentIndex.embedding == null)
            IconButton(
              icon: const PhosphorIcon(PhosphorIconsLight.camera),
              tooltip: 'Foto in diese Notiz',
              onPressed: () => pressTitleButton(context, .scan),
            ),
          if (!widget.isMobile)
            for (final button in settings.titleButtons)
              if (!button.isOn(settings))
                const SizedBox.shrink()
              else if (button == TitleButton.calculator)
                ValueListenableBuilder(
                  valueListenable: calculatorOpen,
                  builder: (context, open, _) => IconButton(
                    icon: PhosphorIcon(titleButtonIcon(button)),
                    isSelected: open,
                    tooltip: button.label,
                    onPressed: () => pressTitleButton(context, button),
                  ),
                )
              else if (!state.absolute)
                IconButton(
                  icon: PhosphorIcon(titleButtonIcon(button)),
                  tooltip: button.label,
                  onPressed: () => pressTitleButton(context, button),
                ),
          if (state.currentAreaName.isNotEmpty &&
              !(isPaper(state.page.backgrounds)))
            IconButton(
              icon: const PhosphorIcon(PhosphorIconsLight.signOut),
              tooltip: AppLocalizations.of(context).exitArea,
              onPressed: () {
                context.read<DocumentBloc>().add(
                  CurrentAreaChanged('', pageName: state.pageName),
                );
              },
            ),
          if (state.absolute)
            IconButton(
              icon: PhosphorIcon(currentIndex.location.fileType.icon()),
              tooltip: AppLocalizations.of(context).export,
              onPressed: () => context.read<ImportService>().export(),
            ),
          searchButton ?? SearchButton(controller: widget.searchController),
        ],
        if (currentIndex.embedding == null)
          MainPopupMenu(
            viewportKey: widget.viewportKey,
            padding: widget.padding,
            floating: widget.floating,
            compact: widget.isMobile,
          ),
      ],
    );
  }
}

IconData titleButtonIcon(TitleButton button) => switch (button) {
  .link => PhosphorIconsLight.link,
  .import => PhosphorIconsLight.downloadSimple,
  .scan => PhosphorIconsLight.scan,
  .peek => PhosphorIconsLight.pictureInpicture,
  .calculator => PhosphorIconsLight.calculator,
};

void pressTitleButton(BuildContext context, TitleButton button) {
  Usage.press(Usage.ofButton(button));
  switch (button) {
    case .link:
      insertNoteLink(context);
    case .import:
      importIntoNote(context);
    case .scan:
      scanIntoNote(context);
    case .peek:
      choosePagePeek(context);
    case .calculator:
      calculatorOpen.value = !calculatorOpen.value;
  }
}

/// Tablets have no keys to show.
MenuSerializableShortcut? _keys(MenuSerializableShortcut shortcut) =>
    isWritingDevice ? null : shortcut;

/// Saves the note and goes back to the start page.
Future<void> leaveNote(BuildContext context) async {
  final router = GoRouter.of(context);
  await context.read<DocumentBloc>().save();
  if (router.canPop()) {
    router.pop();
  } else {
    router.go('/');
  }
}

/// The small crystal at the corner: one tap and the note is closed.
class HomeButton extends StatelessWidget {
  final bool floating;
  const HomeButton({super.key, this.floating = false});

  @override
  Widget build(BuildContext context) {
    final button = IconButton(
      icon: const AppLogo(size: 24),
      style: IconButton.styleFrom(
        shape: floating ? BarShape.of(context) : null,
      ),
      tooltip: 'Zur Startseite',
      onPressed: () => leaveNote(context),
    );
    // The whole card can be tapped, not just the picture.
    return floating ? SizedBox.expand(child: button) : button;
  }
}

class MainPopupMenu extends StatelessWidget {
  final GlobalKey viewportKey;
  final EdgeInsets? padding;
  final bool floating;

  /// On narrow screens the menu also holds what has no room in the title row.
  final bool compact;

  const MainPopupMenu({
    super.key,
    required this.viewportKey,
    this.padding,
    this.floating = false,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    final page = context;
    final cubit = context.read<EditorController>();
    final windowCubit = context.read<WindowCubit>();
    final loaded = context.select<DocumentBloc, bool>(
      (bloc) => bloc.state is DocumentLoadSuccess,
    );
    return BlocSelector<
      SettingsCubit,
      ButterflySettings,
      ({
        bool collaboration,
        List<AssetLocation> history,
        bool navigationRail,
        List<TitleButton> buttons,
        bool calculator,
        bool cards,
        bool ai,
        bool talk,
      })
    >(
      selector: (state) => (
        collaboration: state.hasFlag('collaboration'),
        history: state.history,
        navigationRail: state.navigationRail,
        buttons: state.titleButtons,
        calculator: AppPart.calculator.isOn(state),
        cards: AppPart.cards.isOn(state),
        ai: AppPart.ai.isOn(state),
        talk: AppPart.talk.isOn(state),
      ),
      builder: (context, settings) {
        return BlocSelector<WindowCubit, WindowState, bool>(
          selector: (state) => state.fullScreen,
          builder: (context, fullScreen) {
            return BlocSelector<
              DocumentSaveCubit,
              DocumentSaveState,
              ({
                Embedding? embedding,
                bool fullScreen,
                bool hasPath,
                SaveState saved,
              })
            >(
              selector: (state) => (
                embedding: state.embedding,
                fullScreen: state.fullScreen,
                hasPath: state.location.path.isNotEmpty,
                saved: state.saved,
              ),
              builder: (context, saveState) {
                return BlocSelector<
                  EditorInputCubit,
                  EditorInputState,
                  HideState
                >(
                  selector: (state) => state.hideUi,
                  builder: (context, hideUi) {
                    final size = MediaQuery.sizeOf(context);
                    final navigatorRailEnabled =
                        settings.navigationRail || saveState.embedding != null;
                    final effectiveFullScreen =
                        fullScreen || saveState.fullScreen;
                    final openNavigatorAsSidebar =
                        effectiveFullScreen ||
                        (!navigatorRailEnabled &&
                            size.width >= LeapBreakpoints.expanded);
                    final showNavigatorDialog =
                        MediaQuery.sizeOf(context).width <
                            LeapBreakpoints.expanded ||
                        !navigatorRailEnabled ||
                        effectiveFullScreen ||
                        hideUi != .visible;
                    return MenuAnchor(
                      alignmentOffset: floating
                          ? const Offset(0, kFloatingEditorInset)
                          : Offset.zero,
                      menuChildren: [
                        ...[
                          // The context of a menu item is gone when it is
                          // chosen, so these use the one of the menu.
                          if (loaded)
                            for (final button in TitleButton.values)
                              if ((compact ||
                                      !settings.buttons.contains(button)) &&
                                  (button != TitleButton.calculator ||
                                      settings.calculator))
                                MenuItemButton(
                                  leadingIcon: PhosphorIcon(
                                    titleButtonIcon(button),
                                  ),
                                  onPressed: () =>
                                      pressTitleButton(page, button),
                                  child: Text(button.label),
                                ),
                          if (loaded &&
                              (compact ||
                                  settings.buttons.length <
                                      TitleButton.values.length))
                            const Divider(),
                          if (loaded &&
                              saveState.hasPath &&
                              saveState.embedding == null)
                            MenuItemButton(
                              leadingIcon: const PhosphorIcon(
                                PhosphorIconsLight.folder,
                                textDirection: .ltr,
                              ),
                              onPressed: () =>
                                  Actions.maybeInvoke<ChangePathIntent>(
                                    context,
                                    const ChangePathIntent(),
                                  ),
                              child: Text(
                                AppLocalizations.of(context).changeDocumentPath,
                              ),
                            ),
                          if (loaded &&
                              saveState.hasPath &&
                              saveState.embedding == null &&
                              !kIsWeb)
                            MenuItemButton(
                              leadingIcon: const PhosphorIcon(
                                PhosphorIconsLight.clockCounterClockwise,
                              ),
                              onPressed: () => showVersionsOfOpenNote(context),
                              child: const Text('Ältere Fassungen'),
                            ),
                          if (loaded)
                            MenuItemButton(
                              leadingIcon: const PhosphorIcon(
                                PhosphorIconsLight.copy,
                              ),
                              onPressed: () => showPageTemplates(context),
                              child: const Text('Seitenvorlagen'),
                            ),
                          if (loaded && settings.cards)
                            MenuItemButton(
                              leadingIcon: const PhosphorIcon(
                                PhosphorIconsLight.cards,
                              ),
                              onPressed: () => showFlashcards(
                                context,
                                context.read<DocumentBloc>(),
                              ),
                              child: const Text('Karteikarten lernen'),
                            ),
                          if (loaded && settings.ai)
                            MenuItemButton(
                              leadingIcon: const PhosphorIcon(
                                PhosphorIconsLight.sparkle,
                              ),
                              onPressed: () => showAiHelp(context),
                              child: const Text('KI-Hilfe'),
                            ),
                          if (loaded && isPhone(context))
                            MenuItemButton(
                              leadingIcon: const PhosphorIcon(
                                PhosphorIconsLight.bookOpenText,
                              ),
                              onPressed: () => readOpenNote(page),
                              child: const Text('Als Text lesen'),
                            ),
                          if (loaded && settings.talk)
                            MenuItemButton(
                              leadingIcon: const PhosphorIcon(
                                PhosphorIconsLight.monitorPlay,
                              ),
                              onPressed: () => startTalk(context),
                              child: const Text('Vortrag starten'),
                            ),
                          MenuItemButton(
                            leadingIcon: const PhosphorIcon(
                              PhosphorIconsLight.image,
                            ),
                            shortcut: _keys(
                              const SingleActivator(
                                LogicalKeyboardKey.keyB,
                                control: true,
                              ),
                            ),
                            onPressed: () {
                              Actions.maybeInvoke<BackgroundIntent>(
                                context,
                                BackgroundIntent(),
                              );
                            },
                            child: Text(
                              canChangePaper(context.read<DocumentBloc>().state)
                                  ? 'Papier wechseln'
                                  : AppLocalizations.of(context).background,
                            ),
                          ),
                          if (loaded)
                            BlocSelector<DocumentBloc, DocumentState, bool>(
                              selector: (state) =>
                                  state is DocumentLoadSuccess &&
                                  hasDarkImports(state.info),
                              // The context of the menu item is gone when it is chosen.
                              builder: (_, dark) => MenuItemButton(
                                leadingIcon: PhosphorIcon(
                                  dark
                                      ? PhosphorIconsFill.moon
                                      : PhosphorIconsLight.moon,
                                ),
                                trailingIcon: dark
                                    ? const PhosphorIcon(
                                        PhosphorIconsLight.check,
                                      )
                                    : null,
                                onPressed: () => context
                                    .read<DocumentBloc>()
                                    .add(DarkImportsChanged(!dark)),
                                child: const Text('Importe dunkel'),
                              ),
                            ),
                          SubMenu(
                            menuChildren: [
                              MenuItemButton(
                                leadingIcon: const PhosphorIcon(
                                  PhosphorIconsLight.archive,
                                ),
                                shortcut: _keys(
                                  const SingleActivator(
                                    LogicalKeyboardKey.keyE,
                                    control: true,
                                  ),
                                ),
                                onPressed: () async {
                                  Actions.maybeInvoke<ExportIntent>(
                                    context,
                                    ExportIntent(),
                                  );
                                },
                                child: Text(
                                  AppLocalizations.of(context).packagedFile,
                                ),
                              ),
                              MenuItemButton(
                                leadingIcon: const PhosphorIcon(
                                  PhosphorIconsLight.file,
                                  textDirection: .ltr,
                                ),
                                shortcut: _keys(
                                  const SingleActivator(
                                    LogicalKeyboardKey.keyE,
                                    control: true,
                                    shift: true,
                                  ),
                                ),
                                onPressed: () async {
                                  Actions.maybeInvoke<ExportIntent>(
                                    context,
                                    ExportIntent(isText: true),
                                  );
                                },
                                child: Text(
                                  AppLocalizations.of(context).rawFile,
                                ),
                              ),
                              MenuItemButton(
                                leadingIcon: const PhosphorIcon(
                                  PhosphorIconsLight.fileSvg,
                                  textDirection: .ltr,
                                ),
                                shortcut: _keys(
                                  const SingleActivator(
                                    LogicalKeyboardKey.keyE,
                                    alt: true,
                                    control: true,
                                  ),
                                ),
                                onPressed: () async {
                                  Actions.maybeInvoke<SvgExportIntent>(
                                    context,
                                    SvgExportIntent(),
                                  );
                                },
                                child: Text(AppLocalizations.of(context).svg),
                              ),
                              MenuItemButton(
                                leadingIcon: const PhosphorIcon(
                                  PhosphorIconsLight.fileImage,
                                  textDirection: .ltr,
                                ),
                                shortcut: _keys(
                                  const SingleActivator(
                                    LogicalKeyboardKey.keyE,
                                    alt: true,
                                    control: true,
                                    shift: true,
                                  ),
                                ),
                                onPressed: () {
                                  Actions.maybeInvoke<ImageExportIntent>(
                                    context,
                                    ImageExportIntent(),
                                  );
                                },
                                child: Text(AppLocalizations.of(context).image),
                              ),
                              MenuItemButton(
                                leadingIcon: const PhosphorIcon(
                                  PhosphorIconsLight.filePdf,
                                  textDirection: .ltr,
                                ),
                                shortcut: _keys(
                                  const SingleActivator(
                                    LogicalKeyboardKey.keyP,
                                    shift: true,
                                    control: true,
                                  ),
                                ),
                                onPressed: () {
                                  Actions.maybeInvoke<PdfExportIntent>(
                                    context,
                                    PdfExportIntent(),
                                  );
                                },
                                child: const Text('Diese Seite als PDF'),
                              ),
                              MenuItemButton(
                                leadingIcon: const PhosphorIcon(
                                  PhosphorIconsLight.books,
                                ),
                                onPressed: () => showExportDialog(
                                  context,
                                  format: .pdf,
                                  allPages: true,
                                ),
                                child: const Text('Ganzes Notizbuch als PDF'),
                              ),
                              if (loaded)
                                MenuItemButton(
                                  leadingIcon: const PhosphorIcon(
                                    PhosphorIconsLight.checks,
                                  ),
                                  onPressed: () => showHandInDialog(context),
                                  child: const Text('Abgabe als PDF'),
                                ),
                              if (loaded && !kIsWeb)
                                MenuItemButton(
                                  leadingIcon: const PhosphorIcon(
                                    PhosphorIconsLight.link,
                                  ),
                                  onPressed: () => shareOpenNote(context),
                                  child: const Text('Als Link teilen'),
                                ),
                              MenuItemButton(
                                leadingIcon: const PhosphorIcon(
                                  PhosphorIconsLight.notebook,
                                ),
                                onPressed: () async {
                                  final bloc = context.read<DocumentBloc>();
                                  final state = bloc.state;
                                  if (state is! DocumentLoadSuccess) return;
                                  final data = await state.saveData();
                                  if (!context.mounted) return;
                                  exportXopp(
                                    context,
                                    xoppExporter(data),
                                    fileName: state.metadata.name,
                                  );
                                },
                                child: const Text('Xournal++'),
                              ),
                            ],
                            leadingIcon: const PhosphorIcon(
                              PhosphorIconsLight.paperPlaneRight,
                            ),
                            child: Text(AppLocalizations.of(context).export),
                          ),
                        ],
                        SubMenu(
                          leadingIcon: const PhosphorIcon(
                            PhosphorIconsLight.eye,
                          ),
                          menuChildren: [
                            if (showNavigatorDialog) ...[
                              ...NavigatorPage.of(
                                context.read<DocumentBloc>().state,
                                embedded: saveState.embedding != null,
                              ).map(
                                (e) => MenuItemButton(
                                  leadingIcon: PhosphorIcon(e.icon()),
                                  child: Text(e.getLocalizedName(context)),
                                  onPressed: () {
                                    final viewCubit = context
                                        .read<EditorViewCubit>();
                                    viewCubit.setNavigator(
                                      page: e,
                                      enabled: openNavigatorAsSidebar
                                          ? true
                                          : null,
                                    );
                                    if (openNavigatorAsSidebar) return;
                                    showNavigatorPanel(context);
                                  },
                                ),
                              ),
                            ],

                            if (saveState.embedding == null)
                              MenuItemButton(
                                leadingIcon: const PhosphorIcon(
                                  PhosphorIconsLight.eyeSlash,
                                ),
                                shortcut: _keys(
                                  const SingleActivator(LogicalKeyboardKey.f12),
                                ),
                                onPressed: () {
                                  context
                                      .read<EditorInputCubit>()
                                      .enterTouchHideUI();
                                },
                                child: Text(
                                  AppLocalizations.of(context).hideUI,
                                ),
                              ),

                            if (saveState.embedding?.fullScreen.canToggle !=
                                false)
                              BlocBuilder<WindowCubit, WindowState>(
                                buildWhen: (previous, current) =>
                                    previous.fullScreen != current.fullScreen,
                                builder: (context, windowState) {
                                  final isFullScreen =
                                      saveState.embedding != null
                                      ? saveState.fullScreen
                                      : windowState.fullScreen;
                                  return MenuItemButton(
                                    leadingIcon: isFullScreen
                                        ? const PhosphorIcon(
                                            PhosphorIconsLight.arrowsIn,
                                          )
                                        : const PhosphorIcon(
                                            PhosphorIconsLight.arrowsOut,
                                          ),
                                    shortcut: _keys(
                                      const SingleActivator(
                                        LogicalKeyboardKey.f11,
                                      ),
                                    ),
                                    onPressed: () async {
                                      await toggleFullScreen(
                                        cubit,
                                        windowCubit,
                                      );
                                    },
                                    child: Text(
                                      LeapLocalizations.of(context).fullScreen,
                                    ),
                                  );
                                },
                              ),
                          ],
                          child: const Text('Ansicht'),
                        ),
                        if (saveState.embedding == null)
                          SubMenu(
                            leadingIcon: const PhosphorIcon(
                              PhosphorIconsLight.filePlus,
                              textDirection: .ltr,
                            ),
                            menuChildren: [
                              MenuItemButton(
                                leadingIcon: const PhosphorIcon(
                                  PhosphorIconsLight.filePlus,
                                  textDirection: .ltr,
                                ),
                                shortcut: _keys(
                                  const SingleActivator(
                                    LogicalKeyboardKey.keyN,
                                    control: true,
                                  ),
                                ),
                                onPressed: () {
                                  Actions.maybeInvoke<NewIntent>(
                                    context,
                                    NewIntent(),
                                  );
                                },
                                child: Text(
                                  AppLocalizations.of(context).newContent,
                                ),
                              ),
                              MenuItemButton(
                                leadingIcon: const PhosphorIcon(
                                  PhosphorIconsLight.file,
                                  textDirection: .ltr,
                                ),
                                shortcut: _keys(
                                  const SingleActivator(
                                    LogicalKeyboardKey.keyN,
                                    shift: true,
                                    control: true,
                                  ),
                                ),
                                onPressed: () {
                                  Actions.maybeInvoke<NewIntent>(
                                    context,
                                    NewIntent(fromTemplate: true),
                                  );
                                },
                                child: Text(
                                  AppLocalizations.of(context).templates,
                                ),
                              ),

                              SubMenu(
                                menuChildren: settings.history
                                    .map(
                                      (e) => MenuItemButton(
                                        child: Text(e.identifier),
                                        onPressed: () =>
                                            openFile(context, true, e),
                                      ),
                                    )
                                    .toList(),
                                leadingIcon: const PhosphorIcon(
                                  PhosphorIconsLight.clock,
                                ),
                                child: Text(
                                  AppLocalizations.of(context).recentFiles,
                                ),
                              ),

                              MenuItemButton(
                                leadingIcon: const PhosphorIcon(
                                  PhosphorIconsLight.package,
                                ),
                                shortcut: _keys(
                                  const SingleActivator(
                                    LogicalKeyboardKey.keyP,
                                    control: true,
                                    alt: true,
                                  ),
                                ),
                                onPressed: () {
                                  Actions.maybeInvoke<PacksIntent>(
                                    context,
                                    PacksIntent(),
                                  );
                                },
                                child: Text(AppLocalizations.of(context).packs),
                              ),
                            ],
                            child: const Text('Neu und zuletzt benutzt'),
                          )
                        else
                          MenuItemButton(
                            leadingIcon: const PhosphorIcon(
                              PhosphorIconsLight.package,
                            ),
                            shortcut: _keys(
                              const SingleActivator(
                                LogicalKeyboardKey.keyP,
                                control: true,
                                alt: true,
                              ),
                            ),
                            onPressed: () {
                              Actions.maybeInvoke<PacksIntent>(
                                context,
                                PacksIntent(),
                              );
                            },
                            child: Text(AppLocalizations.of(context).packs),
                          ),

                        if (saveState.embedding == null &&
                            settings.collaboration)
                          BlocBuilder<NetworkingService, NetworkState?>(
                            bloc: context
                                .read<EditorController>()
                                .networkingService,
                            builder: (_, state) {
                              final isOpen = state?.connection.isOpen ?? false;
                              return MenuItemButton(
                                leadingIcon: isOpen
                                    ? PhosphorIcon(
                                        PhosphorIconsFill.users,
                                        color: ColorScheme.of(context).primary,
                                      )
                                    : PhosphorIcon(PhosphorIconsLight.users),
                                onPressed: () =>
                                    showCollaborationDialog(context),
                                child: Text(
                                  AppLocalizations.of(context).collaboration,
                                  style: TextStyle(
                                    color: isOpen
                                        ? ColorScheme.of(context).primary
                                        : null,
                                  ),
                                ),
                              );
                            },
                          ),
                        if (saveState.embedding == null) ...[
                          MenuItemButton(
                            leadingIcon: const PhosphorIcon(
                              PhosphorIconsLight.layout,
                            ),
                            onPressed: () => openKit(context),
                            child: const Text('Baukasten'),
                          ),
                          if (MediaQuery.sizeOf(context).width >=
                              LeapBreakpoints.compact)
                            MenuItemButton(
                              leadingIcon: const PhosphorIcon(
                                PhosphorIconsLight.arrowsOutCardinal,
                              ),
                              onPressed: () => showBars(context),
                              child: const Text('Leisten anordnen'),
                            ),
                          if (context.read<SettingsCubit>().state.designs
                              case final designs when designs.isNotEmpty)
                            SubMenu(
                              leadingIcon: const PhosphorIcon(
                                PhosphorIconsLight.swatches,
                              ),
                              menuChildren: [
                                for (final design in designs)
                                  MenuItemButton(
                                    onPressed: () => context
                                        .read<SettingsCubit>()
                                        .applyDesign(design),
                                    child: Text(design.name),
                                  ),
                              ],
                              child: const Text('Design wechseln'),
                            ),
                          MenuItemButton(
                            leadingIcon: const PhosphorIcon(
                              PhosphorIconsLight.gear,
                            ),
                            shortcut: _keys(
                              const SingleActivator(
                                LogicalKeyboardKey.keyS,
                                alt: true,
                                control: true,
                              ),
                            ),
                            onPressed: () => openSettings(context),
                            child: Text(AppLocalizations.of(context).settings),
                          ),
                        ],
                        if (saveState.embedding?.onOpen != null) ...[
                          MenuItemButton(
                            leadingIcon: const PhosphorIcon(
                              PhosphorIconsLight.folder,
                            ),
                            onPressed: saveState.embedding?.onOpen,
                            child: Text(AppLocalizations.of(context).open),
                          ),
                        ],
                        if (saveState.embedding != null) ...[
                          MenuItemButton(
                            leadingIcon: const PhosphorIcon(
                              PhosphorIconsLight.door,
                            ),
                            child: Text(AppLocalizations.of(context).exit),
                            onPressed: () async {
                              final embedding = saveState.embedding!;
                              if (embedding.isInternal) {
                                embedding.onExit?.call();
                                return;
                              }
                              final bloc = context.read<DocumentBloc>();
                              final documentState = bloc.state;
                              if (documentState is! DocumentLoaded) return;
                              sendEmbedMessage(
                                'exit',
                                await documentState.saveBytes(),
                              );
                            },
                          ),
                        ],
                      ],
                      // One long entry would push the others over the edge.
                      crossAxisUnconstrained: false,
                      style: MenuStyle(
                        maximumSize: WidgetStateProperty.all(
                          Size(
                            (size.width - 32).clamp(100.0, 300.0),
                            (size.height - 70 - (padding?.bottom ?? 0) * 1.5)
                                .clamp(100.0, double.infinity),
                          ),
                        ),
                      ),
                      builder: (context, controller, child) => Align(
                        widthFactor: 1,
                        child: SizedBox.square(
                          dimension: kMinInteractiveDimension,
                          child: IconButton(
                            icon: PhosphorIcon(
                              PhosphorIconsLight.dotsThreeCircle,
                              size: floating ? 24 : null,
                            ),
                            style: IconButton.styleFrom(
                              shape: floating ? BarShape.of(context) : null,
                              backgroundColor: controller.isOpen
                                  ? ColorScheme.of(context)
                                        .surfaceContainerHighest
                                  : null,
                            ),
                            tooltip: 'Menü der Notiz',
                            onPressed: controller.toggle,
                          ),
                        ),
                      ),
                    );
                  },
                );
              },
            );
          },
        );
      },
    );
  }
}

/// The navigator as a dialog, for screens without room for it at the side.
Future<void> showNavigatorPanel(BuildContext context) {
  final cubit = context.read<EditorController>();
  final bloc = context.read<DocumentBloc>();
  final transformCubit = context.read<TransformCubit>();
  return openDialog(
    context: context,
    builder: (context) => MultiBlocProvider(
      providers: [
        BlocProvider.value(value: bloc),
        BlocProvider.value(value: transformCubit),
        if (cubit.editorSessionCubit != null)
          BlocProvider.value(value: cubit.editorSessionCubit!),
        BlocProvider.value(value: cubit.rendererCubit),
        BlocProvider.value(value: cubit.toolCubit),
        BlocProvider.value(value: cubit.inputCubit),
        BlocProvider.value(value: cubit.saveCubit),
        BlocProvider.value(value: cubit.viewCubit),
      ],
      child: RepositoryProvider.value(
        value: cubit,
        child: DocumentNavigator(asDialog: true),
      ),
    ),
  );
}
