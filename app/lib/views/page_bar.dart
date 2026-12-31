import 'package:butterfly/dialogs/page_templates.dart';
import 'package:butterfly/bloc/document_bloc.dart';
import 'package:butterfly/cubits/editor_controller.dart';
import 'package:butterfly/cubits/settings.dart';
import 'package:butterfly/services/page_strip.dart';
import 'package:butterfly/views/app_bar.dart';
import 'package:butterfly/views/navigator/view.dart';
import 'package:butterfly/widgets/bars.dart';
import 'package:butterfly/widgets/look.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_leap/material_leap.dart';
import 'package:material_ui/material_ui.dart';
import 'package:butterfly/widgets/symbol.dart';

/// A small bar at the lower edge: where you are, one page up or down, and a new
/// sheet right behind the current one.
class PageBar extends StatelessWidget {
  final DocumentLoaded state;
  const PageBar({super.key, required this.state});

  /// The height of the bars that lie on the lower edge.
  static double heightBelow(ButterflySettings settings, double width) {
    // On narrow screens the tools are always there.
    if (width < LeapBreakpoints.compact) {
      final tools = settings.toolbarSize.size * settings.toolbarRows + 14;
      return settings.colorsDock == OptionsPanelPosition.bottom
          ? tools + 68
          : tools;
    }
    if (settings.dock != ToolbarPosition.bottom ||
        !settings.hasFlag('floatingEditor') ||
        width < LeapBreakpoints.expanded) {
      return 0;
    }
    final tools =
        (settings.toolbarSize.size + 4) * settings.toolbarRows +
        2 * settings.kit.inset +
        8;
    return settings.colorsDock == OptionsPanelPosition.bottom
        ? tools + 68
        : tools;
  }

  double _below(BuildContext context) {
    final below = heightBelow(
      context.select<SettingsCubit, ButterflySettings>((e) => e.state),
      MediaQuery.sizeOf(context).width,
    );
    // The bars themselves stand above the edge the system takes.
    return below == 0 ? 0 : below + MediaQuery.paddingOf(context).bottom;
  }

  @override
  Widget build(BuildContext context) {
    final state = this.state;
    final save = context.read<EditorController>().saveCubit.state;
    if (state is! DocumentLoadSuccess ||
        save.embedding != null ||
        !context.select<SettingsCubit, bool>((e) => e.state.showPageBar)) {
      return const SizedBox.shrink();
    }
    final pages = state.data.getPages(true);
    final index = pages.indexOf(state.pageName);
    if (index < 0 || pages.length < 2 && sheetOf(state.page) == null) {
      return const SizedBox.shrink();
    }
    void go(int target) {
      final bloc = context.read<DocumentBloc>();
      final strip = bloc.transformCubit.strip;
      if (strip != null && strip.active) return strip.go(target);
      bloc.add(PageChanged(pages[target]));
    }

    void toggle(NavigatorPage page) {
      final view = context.read<EditorViewCubit>();
      final open =
          view.state.navigatorEnabled && view.state.navigatorPage == page;
      final aside =
          MediaQuery.sizeOf(context).width >= LeapBreakpoints.expanded;
      view.setNavigator(page: page, enabled: aside && !open);
      if (!aside) showNavigatorPanel(context);
    }

    return Align(
      alignment: Alignment.bottomLeft,
      child: SafeArea(
        minimum: EdgeInsets.fromLTRB(
          8 +
              (context.read<DocumentBloc>().transformCubit.strip?.insets.left ??
                  0),
          8,
          8,
          8 + _below(context),
        ),
        child: YieldsToPen(
          child: GlassCard(
            margin: EdgeInsets.zero,
            shape: const StadiumBorder(),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              // Five buttons are too many for the narrowest phones.
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: 'Eine Seite zurück',
                      icon: const PhosphorIcon(PhosphorIconsLight.caretUp),
                      onPressed: index > 0 ? () => go(index - 1) : null,
                    ),
                    Tooltip(
                      message: 'Alle Seiten zeigen',
                      child: TextButton(
                        onPressed: () => toggle(.pages),
                        child: Text('${index + 1} / ${pages.length}'),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Eine Seite weiter',
                      icon: const PhosphorIcon(PhosphorIconsLight.caretDown),
                      onPressed: index < pages.length - 1
                          ? () => go(index + 1)
                          : null,
                    ),
                    IconButton(
                      tooltip: 'Kapitel',
                      icon: const PhosphorIcon(
                        PhosphorIconsLight.bookmarkSimple,
                      ),
                      onPressed: () => toggle(.chapters),
                    ),
                    GestureDetector(
                      onSecondaryTap: () => showPageTemplates(context),
                      child: IconButton(
                        tooltip: 'Neue Seite dahinter',
                        icon: const PhosphorIcon(PhosphorIconsLight.filePlus),
                        onPressed: () =>
                            addSheet(context, index: indexBehind(state)),
                        onLongPress: () => showPageTemplates(context),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
