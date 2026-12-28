import 'package:butterfly/bloc/document_bloc.dart';
import 'package:butterfly/cubits/settings.dart';
import 'package:butterfly/services/jump_back.dart';
import 'package:butterfly/views/page_bar.dart';
import 'package:butterfly/widgets/bars.dart';
import 'package:butterfly/widgets/look.dart';
import 'package:butterfly/widgets/symbol.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

/// Leads back to the place somebody jumped away from. Only there after a jump.
class JumpBackButton extends StatelessWidget {
  const JumpBackButton({super.key});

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
        if (page == null) return const SizedBox.shrink();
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
                      TextButton.icon(
                        icon: const PhosphorIcon(
                          PhosphorIconsLight.arrowUUpLeft,
                        ),
                        label: Text('Zurück zu Seite ${page + 1}'),
                        onPressed: () => jumpBack(bloc),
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
