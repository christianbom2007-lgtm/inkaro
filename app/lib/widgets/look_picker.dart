import 'package:butterfly/cubits/settings.dart';
import 'package:butterfly/dialogs/trio.dart';
import 'package:butterfly/services/worlds.dart';
import 'package:butterfly/theme.dart';
import 'package:butterfly/widgets/app_style.dart';
import 'package:butterfly/widgets/feel.dart';
import 'package:butterfly/widgets/look.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_leap/material_leap.dart';
import 'package:material_ui/material_ui.dart';

/// Any colour, without transparency.
Future<Color?> pickLookColor(BuildContext context, Color start) async {
  final response = await openDialog<ColorPickerResponse<void>>(
    context: context,
    builder: (_) => ColorPicker<void>(value: start.toSRGB()),
  );
  return response?.toSRGB().withValues(a: 255).toColor();
}

/// The [LookPicker] connected with the settings.
class SettingsLookPicker extends StatelessWidget {
  final ButterflySettings state;
  const SettingsLookPicker({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<SettingsCubit>();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const LookTitle('Stil'),
        AppStylePicker(state: state),
        const SizedBox(height: 24),
        LookPicker(
          design: state.design,
          glass: state.hasFlag(glassFlag),
          strength: state.glassStrength,
          onStrength: cubit.changeGlassStrength,
          onDesign: cubit.changeDesign,
          onGlass: (glass) =>
              glass ? cubit.addFlag(glassFlag) : cubit.removeFlag(glassFlag),
          pickTrio: (start) => editTrio(context, start),
          seasons: state.hasFlag(Worlds.seasonFlag),
          onSeasons: (on) => on
              ? cubit.addFlag(Worlds.seasonFlag)
              : cubit.removeFlag(Worlds.seasonFlag),
          pickColor: () => pickLookColor(context, accentOfDesign(state.design)),
        ),
      ],
    );
  }
}
