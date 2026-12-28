import 'package:butterfly/bloc/document_bloc.dart';
import 'package:butterfly/cubits/settings.dart';
import 'package:butterfly/services/jump_back.dart';
import 'package:butterfly/views/app_bar.dart';
import 'package:butterfly/views/page_bar.dart';
import 'package:butterfly/widgets/bars.dart';
import 'package:butterfly/widgets/look.dart';
import 'package:butterfly/widgets/symbol.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// Leads back to the place somebody jumped away from. Only there after a jump.
class JumpBackButton extends StatelessWidget {
  const JumpBackButton({super.key});

  /// The name of the notebook that a link was followed from, if it still lies
  /// open right below this one.
  static String? _noteBehind(BuildContext context) {
    final place = jumpPlaces.value.lastOrNull;
    final all = GoRouter.maybeOf(context)?.routerDelegate.currentConfiguration;
    if (place == null || all == null || all.matches.length < 2) return null;
    final behind = all.matches[all.matches.length - 2];
    final parameters = behind is ImperativeRouteMatch
        ? behind.matches.pathParameters
        : all.pathParameters;
    return all.matches.last is ImperativeRouteMatch &&
            parameters['path'] == place.note
        ? place.note.split('/').last.replaceFirst(RegExp(r'\.bfly$'), '')
        : null;
  }

  @override
  Widget build(BuildContext context) {
    final bloc = context.read<DocumentBloc>();
    final below = PageBar.heightBelow(
      context.select<SettingsCubit, ButterflySettings>((e) => e.state),
      MediaQuery.sizeOf(context).width,
    );
    return ValueListenableBuilder(
      valueListenable: jumpPlaces,
      builder: (context, _, _) {
        final page = jumpBackPage(bloc);
        final other = page == null ? _noteBehind(context) : null;
        if (page == null && other == null) return const SizedBox.shrink();
        return Align(
          alignment: Alignment.bottomCenter,
          child: SafeArea(
            // Above the page bar, which also needs the lower edge on a phone.
            minimum: EdgeInsets.fromLTRB(
              8,
              8,
              8,
              // The bars themselves stand above the edge the system takes.
              64 + below + MediaQuery.paddingOf(context).bottom,
            ),
            child: YieldsToPen(
              child: GlassCard(
                margin: EdgeInsets.zero,
                shape: const StadiumBorder(),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: TextButton.icon(
                          icon: const PhosphorIcon(
                            PhosphorIconsLight.arrowUUpLeft,
                          ),
                          label: Text(
                            page == null
                                ? 'Zurück zu „$other“'
                                : 'Zurück zu Seite ${page + 1}',
                            overflow: TextOverflow.ellipsis,
                          ),
                          onPressed: () => page == null
                              ? leaveNote(context)
                              : jumpBack(bloc),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Hier bleiben',
                        icon: const PhosphorIcon(PhosphorIconsLight.x),
                        onPressed: () => jumpPlaces.value = const [],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
