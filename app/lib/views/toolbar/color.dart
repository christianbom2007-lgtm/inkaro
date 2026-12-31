import 'package:butterfly/widgets/feel.dart';
import 'package:butterfly/cubits/settings.dart';
import 'package:butterfly/dialogs/art.dart';
import 'package:butterfly/models/quick_colors.dart';
import 'package:butterfly/views/toolbar/view.dart';
import 'package:butterfly/src/generated/i18n/app_localizations.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_leap/material_leap.dart';
import 'package:material_ui/material_ui.dart';
import 'package:butterfly/widgets/symbol.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../bloc/document_bloc.dart';

enum ColorPickerToolbarAction { delete, pin, eyeDropper, matching }

/// A small bar for the pen in use: a few widths, a few colours, and the whole
/// spectrum behind the plus.
class ColorToolbarView extends StatefulWidget implements PreferredSizeWidget {
  final SRGBColor color;
  final List<Widget> actions;
  final ValueChanged<SRGBColor> onChanged;
  final void Function(BuildContext)? onEyeDropper;
  final double? strokeWidth;
  final void Function(double)? onStrokeWidthChanged;

  const ColorToolbarView({
    super.key,
    required this.color,
    required this.onChanged,
    this.onEyeDropper,
    this.actions = const [],
    this.strokeWidth,
    this.onStrokeWidthChanged,
  });

  @override
  State<ColorToolbarView> createState() => _ColorToolbarViewState();

  @override
  Size get preferredSize => kToolbarSmall;
}

class _ColorToolbarViewState extends State<ColorToolbarView> {
  final ScrollController _scrollController = .new();
  List<SRGBColor> _colors = QuickColors.defaults;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final colors = QuickColors.read(await SharedPreferences.getInstance());
    if (mounted) setState(() => _colors = colors);
  }

  Future<void> _save(List<SRGBColor> colors) async {
    setState(() => _colors = colors);
    await QuickColors.write(await SharedPreferences.getInstance(), colors);
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  /// Opens the spectrum. With an [index] it changes that colour of the bar.
  Future<void> _pick(SRGBColor value, [int? index]) async {
    final settingsCubit = context.read<SettingsCubit>();
    final loc = AppLocalizations.of(context);
    final response =
        await openDialog<ColorPickerResponse<ColorPickerToolbarAction>>(
          context: context,
          builder: (context) => ColorPicker<ColorPickerToolbarAction>(
            value: value,
            suggested: settingsCubit.state.recentColors,
            secondaryActions: (close) => [
              if (index != null && _colors.length > 1)
                OutlinedButton(
                  onPressed: () => close(ColorPickerToolbarAction.delete),
                  child: Text(loc.delete),
                ),
              if (index == null && widget.onEyeDropper != null)
                OutlinedButton(
                  onPressed: () => close(ColorPickerToolbarAction.eyeDropper),
                  child: Text(loc.eyeDropper),
                ),
              if (index == null)
                Padding(
                  padding: const EdgeInsetsDirectional.only(start: 8),
                  child: OutlinedButton(
                    onPressed: () => close(ColorPickerToolbarAction.matching),
                    child: const Text('Passende Farben'),
                  ),
                ),
            ],
            primaryActions: index != null
                ? null
                : (close) => [
                    OutlinedButton(
                      onPressed: () => close(ColorPickerToolbarAction.pin),
                      child: const Text('Zur Leiste'),
                    ),
                  ],
          ),
        );
    if (response == null || !mounted) return;
    switch (response.action) {
      case .eyeDropper:
        widget.onEyeDropper?.call(context);
        return;
      case .matching:
        final color = await showMatchingColors(
          context,
          response.toColor(),
          toBar: (colors) => _save([
            ..._colors,
            for (final color in colors)
              if (!_colors.contains(color.toSRGB())) color.toSRGB(),
          ]),
        );
        if (color == null || !mounted) return;
        await settingsCubit.addRecentColors(color.toSRGB());
        widget.onChanged(color.toSRGB());
        return;
      case .delete:
        await _save([..._colors]..removeAt(index!));
        return;
      case .pin:
        await _save([..._colors, response.toSRGB()]);
      case null:
        if (index != null) {
          await _save([..._colors]..[index] = response.toSRGB());
        } else {
          await settingsCubit.addRecentColors(response.toSRGB());
        }
    }
    widget.onChanged(response.toSRGB());
  }

  @override
  Widget build(BuildContext context) {
    if (context.read<DocumentBloc>().state is! DocumentLoadSuccess) {
      return const SizedBox.shrink();
    }
    final color = widget.color.withValues(a: 255);
    final width = widget.strokeWidth;
    return Scrollbar(
      controller: _scrollController,
      child: Directionality(
        textDirection: .ltr,
        child: ListView(
          shrinkWrap: true,
          scrollDirection: .horizontal,
          controller: _scrollController,
          children: [
            if (widget.actions.isNotEmpty) ...[
              ...widget.actions,
              const VerticalDivider(),
            ],
            if (width != null && widget.onStrokeWidthChanged != null) ...[
              StrokeWidths(
                value: width,
                onChanged: widget.onStrokeWidthChanged!,
              ),
              const VerticalDivider(),
            ],
            if (!_colors.contains(color))
              ColorButton.srgb(
                color: widget.color,
                selected: true,
                onTap: () => _pick(widget.color),
              ),
            for (final (index, value) in _colors.indexed)
              ColorButton.srgb(
                color: value,
                selected: value == color,
                onTap: () => widget.onChanged(value),
                onSecondaryTap: () => _pick(value, index),
                onLongPress: () => _pick(value, index),
              ),
            IconButton(
              tooltip: 'Alle Farben',
              onPressed: () => _pick(widget.color),
              icon: const PhosphorIcon(PhosphorIconsLight.palette),
            ),
          ],
        ),
      ),
    );
  }
}

/// Fixed widths as dots, and any other width behind the slider button.
class StrokeWidths extends StatelessWidget {
  final double value;
  final ValueChanged<double> onChanged;
  final List<double>? widths;
  const StrokeWidths({
    super.key,
    required this.value,
    required this.onChanged,
    this.widths,
  });

  static const fine = [1.3, 1.9, 2.6, 4.0];
  static const broad = [12.0, 18.0, 26.0, 40.0];

  @override
  Widget build(BuildContext context) {
    final widths = this.widths ?? (value > 8 ? broad : fine);
    final colors = ColorScheme.of(context);
    return Row(
      mainAxisSize: .min,
      children: [
        for (final (index, width) in widths.indexed)
          IconButton(
            tooltip: 'Dicke ${width.toString().replaceAll('.', ',')}',
            isSelected: (width - value).abs() < .05,
            onPressed: () => onChanged(width),
            icon: SizedBox.square(
              dimension: 20,
              child: Center(
                child: Container(
                  width: 5.0 + index * 4,
                  height: 5.0 + index * 4,
                  decoration: BoxDecoration(
                    shape: .circle,
                    color: (width - value).abs() < .05
                        ? colors.primary
                        : colors.onSurface,
                  ),
                ),
              ),
            ),
          ),
        MenuAnchor(
          menuChildren: [
            Padding(
              padding: const EdgeInsets.all(8),
              child: SizedBox(
                width: 260,
                child: ExactSlider(
                  header: const Text('Dicke'),
                  value: value,
                  min: .1,
                  max: 70,
                  defaultValue: widths[2],
                  onChangeEnd: onChanged,
                ),
              ),
            ),
          ],
          builder: (context, controller, _) => IconButton(
            tooltip: 'Eigene Dicke',
            onPressed: () =>
                controller.isOpen ? controller.close() : controller.open(),
            icon: const PhosphorIcon(PhosphorIconsLight.slidersHorizontal),
          ),
        ),
      ],
    );
  }
}

/// Whole strokes or only the touched spot, and how large the eraser is.
class EraserToolbarView extends StatelessWidget implements PreferredSizeWidget {
  final EraserTool tool;
  final ValueChanged<EraserTool> onChanged;
  const EraserToolbarView({
    super.key,
    required this.tool,
    required this.onChanged,
  });

  @override
  Size get preferredSize => kToolbarSmall;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    scrollDirection: .horizontal,
    child: Row(
      mainAxisSize: .min,
      children: [
        SegmentedButton<EraserMode>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(
              value: .stroke,
              icon: PhosphorIcon(PhosphorIconsLight.eraser),
              label: Text('Nur die Stelle'),
            ),
            ButtonSegment(
              value: .path,
              icon: PhosphorIcon(PhosphorIconsLight.broom),
              label: Text('Ganzer Strich'),
            ),
          ],
          selected: {tool.mode},
          onSelectionChanged: (value) =>
              onChanged(tool.copyWith(mode: value.single)),
        ),
        const SizedBox(width: 6),
        const _OnlyMarkers(),
        const SizedBox(width: 2),
        StrokeWidths(
          value: tool.strokeWidth,
          widths: const [5, 12, 25, 45],
          onChanged: (value) => onChanged(tool.copyWith(strokeWidth: value)),
        ),
      ],
    ),
  );
}

/// Takes the markings off a page and leaves the writing. It counts for every
/// eraser, so the button on the pen does the same as the one in the bar.
class _OnlyMarkers extends StatelessWidget {
  const _OnlyMarkers();

  @override
  Widget build(BuildContext context) {
    final colors = ColorScheme.of(context);
    final on = context.select<SettingsCubit, bool>(
      (cubit) => cubit.state.erasesOnlyMarkers,
    );
    final color = on ? colors.onPrimary : colors.onSurface;
    return FilterChip(
      avatar: PhosphorIcon(PhosphorIconsLight.highlighter, color: color),
      showCheckmark: false,
      visualDensity: .compact,
      padding: const .symmetric(horizontal: 4),
      labelPadding: const .symmetric(horizontal: 4),
      label: Text('Nur Marker', style: TextStyle(color: color)),
      tooltip: 'Radiert nur Markierungen, die Schrift bleibt',
      selectedColor: colors.primary,
      selected: on,
      onSelected: (value) => context.read<SettingsCubit>().setFlags({
        ButterflySettings.onlyMarkersFlag: value,
      }),
    );
  }
}
