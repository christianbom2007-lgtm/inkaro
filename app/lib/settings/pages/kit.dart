part of '../home.dart';

Future<void> _kit(
  BuildContext context,
  Kit Function(Kit kit) change, {
  ToolbarPosition? position,
}) => context.read<SettingsCubit>().changeKit(change, position: position);

final _kitSettingsPage = SettingsLeapPage<ButterflySettings>(
  displayName: (context) => 'Baukasten',
  icon: PhosphorIconsLight.layout,
  onReset: (context, state) => context.read<SettingsCubit>().resetKit(),
  sections: {
    'preset': SettingsLeapSection(
      settings: [
        SettingsLeapCustomSetting(
          id: 'kitPresets',
          displayName: (context) => 'Vorlagen',
          keywords: const ['Leiste', 'Layout', 'Linke Hand', 'Anordnung'],
          builder: (context, state) => _KitPresets(state),
        ),
      ],
    ),
    'place': SettingsLeapSection(
      displayName: (context) => 'Platz',
      settings: [
        SettingsLeapEnumSetting<ButterflySettings, ToolbarPosition?>(
          id: 'toolbarPosition',
          displayName: (context) =>
              AppLocalizations.of(context).toolbarPosition,
          hintBuilder: (context) => 'Geht auch in der Notiz: Leiste an den Punkten greifen und ziehen',
          icon: PhosphorIconsLight.toolbox,
          values: const [...ToolbarPosition.values, null],
          read: (state) => state.dock,
          write: (context, value) => _kit(
            context,
            (kit) => kit.copyWith(
              place: () => value == null ? kit.place ?? (.5, .75) : null,
            ),
            position: value,
          ),
          valueLabel: (context, value) =>
              value?.getLocalizedName(context) ?? 'Frei schwebend',
        ),
        SettingsLeapBoolSetting(
          id: 'kitUpright',
          displayName: (context) => 'Freie Leiste hochkant',
          icon: PhosphorIconsLight.arrowsVertical,
          enabled: (context, state) => state.kit.place != null,
          read: (state) => state.kit.upright,
          write: (context, value) =>
              _kit(context, (kit) => kit.copyWith(upright: value)),
        ),
        SettingsLeapBoolSetting(
          id: 'kitMerged',
          displayName: (context) => 'Leisten verschmelzen',
          hintBuilder: (context) =>
              'Was am selben Rand liegt, wird eine einzige Leiste',
          icon: PhosphorIconsLight.unite,
          read: (state) => state.kit.merged,
          write: (context, value) =>
              _kit(context, (kit) => kit.copyWith(merged: value)),
        ),
        SettingsLeapBoolSetting(
          id: 'kitHandle',
          displayName: (context) => 'Griff an der Werkzeugleiste',
          hintBuilder: (context) =>
              'Ziehen verschiebt sie, Tippen klappt sie ein',
          icon: PhosphorIconsLight.dotsSixVertical,
          read: (state) => state.kit.handle,
          write: (context, value) =>
              _kit(context, (kit) => kit.copyWith(handle: value)),
        ),
        SettingsLeapEnumSetting(
          displayName: (context) => AppLocalizations.of(context).toolbarSize,
          icon: PhosphorIconsLight.resize,
          values: ToolbarSize.values,
          read: (state) => state.toolbarSize,
          write: (context, value) =>
              context.read<SettingsCubit>().changeToolbarSize(value),
          valueLabel: (context, value) => value.getLocalizedName(context),
        ),
        SettingsLeapCustomSetting(
          displayName: (context) => AppLocalizations.of(context).toolbarRows,
          builder: _toolbarRowsSetting,
        ),
      ],
    ),
    'use': SettingsLeapSection(
      displayName: (context) => 'Verhalten',
      settings: [
        SettingsLeapEnumSetting(
          id: 'kitWriting',
          displayName: (context) => 'Leisten beim Schreiben',
          hintBuilder: (context) =>
              context.read<SettingsCubit>().state.kit.writing.hint,
          icon: PhosphorIconsLight.penNib,
          values: WhileWriting.values,
          read: (state) => state.kit.writing,
          write: (context, value) =>
              _kit(context, (kit) => kit.copyWith(writing: value)),
          valueLabel: (context, value) => value.label,
        ),
        SettingsLeapEnumSetting(
          displayName: (context) =>
              AppLocalizations.of(context).optionsPanelPosition,
          hintBuilder: (context) =>
              AppLocalizations.of(context).optionsPanelPositionDescription,
          icon: PhosphorIconsLight.palette,
          values: OptionsPanelPosition.values,
          read: (state) => state.optionsPanelPosition,
          write: (context, value) =>
              context.read<SettingsCubit>().changeOptionsPanelPosition(value),
          valueLabel: (context, value) => value.getLocalizedName(context),
        ),
        SettingsLeapEnumSetting(
          id: 'kitOptions',
          displayName: (context) => 'Einstellungen eines Werkzeugs',
          hintBuilder: (context) =>
              'Wo das Fenster aufgeht, wenn du ein Werkzeug zweimal antippst',
          icon: PhosphorIconsLight.sliders,
          values: OptionsPlace.values,
          read: (state) => state.kit.options,
          write: (context, value) =>
              _kit(context, (kit) => kit.copyWith(options: value)),
          valueLabel: (context, value) => value.label,
        ),
        SettingsLeapEnumSetting(
          displayName: (context) => 'Welche Ecke',
          icon: PhosphorIconsLight.frameCorners,
          values: ZoomPosition.values,
          enabled: (context, state) => state.kit.options == OptionsPlace.corner,
          read: (state) => state.propertyPosition,
          write: (context, value) =>
              context.read<SettingsCubit>().changePropertyPosition(value),
          valueLabel: (context, value) => value.getLocalizedName(context),
        ),
      ],
    ),
    'shape': SettingsLeapSection(
      displayName: (context) => 'Form',
      settings: [
        SettingsLeapEnumSetting(
          id: 'kitLook',
          displayName: (context) => 'Fläche der Leisten',
          hintBuilder: (context) => 'Glas steht unter Personalisierung',
          icon: PhosphorIconsLight.square,
          values: BarLook.values,
          read: (state) => state.kit.look,
          write: (context, value) =>
              _kit(context, (kit) => kit.copyWith(look: value)),
          valueLabel: (context, value) => value.label,
        ),
        for (final (id, name, icon, range, usual, read, write) in _kitNumbers)
          SettingsLeapCustomSetting(
            id: id,
            displayName: (context) => name,
            builder: (context, state) => ExactSlider(
              header: Text(name),
              leading: PhosphorIcon(icon),
              value: read(state.kit),
              defaultValue: usual,
              min: range.$1,
              max: range.$2,
              sliderStep: 1,
              fractionDigits: 0,
              headerWidth: 250,
              divide: true,
              onChangeEnd: (value) => _kit(context, (kit) => write(kit, value)),
            ),
          ),
      ],
    ),
    'colors': SettingsLeapSection(
      displayName: (context) => 'Farben der Leisten',
      settings: [
        SettingsLeapCustomSetting(
          id: 'kitColors',
          displayName: (context) => 'Farben der Leisten',
          builder: (context, state) => _KitColors(state.kit),
        ),
      ],
    ),
    'buttons': SettingsLeapSection(
      displayName: (context) => 'Knöpfe neben dem Titel',
      settings: [
        SettingsLeapCustomSetting(
          id: 'kitButtons',
          displayName: (context) => 'Knöpfe neben dem Titel',
          builder: (context, state) => _KitButtons(state.kit),
        ),
      ],
    ),
  },
);

const _kitNumbers =
    <
      (
        String,
        String,
        IconData,
        (double, double),
        double,
        double Function(Kit),
        Kit Function(Kit, double),
      )
    >[
      (
        'kitRadius',
        'Rundung',
        PhosphorIconsLight.cornersOut,
        Kit.radiusRange,
        16,
        _radius,
        _setRadius,
      ),
      (
        'kitInset',
        'Abstand zum Rand',
        PhosphorIconsLight.arrowsInLineHorizontal,
        Kit.insetRange,
        6,
        _inset,
        _setInset,
      ),
      (
        'kitShadow',
        'Schatten',
        PhosphorIconsLight.stack,
        Kit.shadowRange,
        6,
        _shadow,
        _setShadow,
      ),
    ];

double _radius(Kit kit) => kit.radius;
double _inset(Kit kit) => kit.inset;
double _shadow(Kit kit) => kit.shadow;
Kit _setRadius(Kit kit, double value) => kit.copyWith(radius: value);
Kit _setInset(Kit kit, double value) => kit.copyWith(inset: value);
Kit _setShadow(Kit kit, double value) => kit.copyWith(shadow: value);

/// The present arrangement as a picture, one step back and the presets.
class _KitPresets extends StatelessWidget {
  final ButterflySettings state;
  const _KitPresets(this.state);

  @override
  Widget build(BuildContext context) {
    final colors = ColorScheme.of(context), texts = TextTheme.of(context);
    final cubit = context.read<SettingsCubit>();
    final selected = KitPreset.of(state);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Column(
        crossAxisAlignment: .start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  selected?.label ?? 'Deine eigene Anordnung',
                  style: texts.titleMedium,
                ),
              ),
              TextButton.icon(
                onPressed: cubit.canUndoKit ? cubit.undoKit : null,
                icon: const PhosphorIcon(PhosphorIconsLight.arrowUUpLeft),
                label: const Text('Schritt zurück'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: AspectRatio(
                aspectRatio: 16 / 10,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: LayoutBuilder(
                    builder: (context, box) => CustomPaint(
                      painter: KitPainter(
                        kit: state.kit,
                        position: state.toolbarPosition,
                        panel: state.optionsPanelPosition,
                        glass: state.hasFlag(glassFlag),
                        colors: colors,
                        shrink: 1200 / box.maxWidth,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 24),
          const LookTitle('Vorlagen'),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              for (final preset in KitPreset.values)
                Semantics(
                  button: true,
                  selected: preset == selected,
                  label: '${preset.label}: ${preset.hint}',
                  excludeSemantics: true,
                  onTap: () => preset.choose(cubit),
                  child: Press(
                    child: SizedBox(
                      width: 168,
                      child: Material(
                        color: preset == selected
                            ? colors.primaryContainer
                            : colors.surfaceContainer,
                        clipBehavior: Clip.antiAlias,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                          side: BorderSide(
                            color: preset == selected
                                ? colors.primary
                                : colors.outlineVariant,
                            width: preset == selected ? 2.5 : 1,
                          ),
                        ),
                        child: InkWell(
                          onTap: () => preset.choose(cubit),
                          child: Column(
                            crossAxisAlignment: .start,
                            children: [
                              RepaintBoundary(
                                child: CustomPaint(
                                  size: const Size(168, 105),
                                  painter: KitPainter(
                                    kit: preset.kit,
                                    position: preset.position,
                                    panel: preset.panel,
                                    glass: preset.glass,
                                    colors: colors,
                                    shrink: 5.6,
                                  ),
                                ),
                              ),
                              Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  12,
                                  8,
                                  12,
                                  12,
                                ),
                                child: Column(
                                  crossAxisAlignment: .start,
                                  children: [
                                    Text(preset.label, style: texts.titleSmall),
                                    Text(
                                      preset.hint,
                                      maxLines: 3,
                                      overflow: TextOverflow.ellipsis,
                                      style: texts.bodySmall?.copyWith(
                                        height: 1.25,
                                      ),
                                    ),
                                  ],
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
        ],
      ),
    );
  }
}

class _KitColors extends StatelessWidget {
  final Kit kit;
  const _KitColors(this.kit);

  @override
  Widget build(BuildContext context) {
    final colors = barTheme(Theme.of(context), kit).colorScheme;
    final ground = kit.bar ?? colors.surfaceContainerLow;
    final ink = colors.onSurface;
    final parts = [
      (
        'Leiste',
        'Die Fläche hinter den Knöpfen',
        kit.bar,
        ground,
        (Color? c) => kit.copyWith(bar: () => c),
      ),
      (
        'Symbole',
        'Knöpfe und Text',
        kit.symbol,
        ink,
        (Color? c) => kit.copyWith(symbol: () => c),
      ),
      (
        'Auswahl',
        'Das Werkzeug in der Hand',
        kit.mark,
        colors.primaryContainer,
        (Color? c) => kit.copyWith(mark: () => c),
      ),
    ];
    final faint = contrastOf(ground, ink) < 3;
    return Column(
      crossAxisAlignment: .start,
      children: [
        for (final (name, hint, own, shown, change) in parts)
          ListTile(
            leading: Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: shown,
                shape: BoxShape.circle,
                border: Border.all(
                  color: ColorScheme.of(context).outlineVariant,
                ),
              ),
            ),
            title: Text(name),
            subtitle: Text(own == null ? '$hint, wie das Design' : hint),
            trailing: own == null
                ? null
                : IconButton(
                    tooltip: 'Wieder wie das Design',
                    icon: const PhosphorIcon(
                      PhosphorIconsLight.clockCounterClockwise,
                    ),
                    onPressed: () => _kit(context, (_) => change(null)),
                  ),
            onTap: () async {
              final color = await pickLookColor(context, shown);
              if (color != null && context.mounted) {
                await _kit(context, (_) => change(color));
              }
            },
          ),
        if (faint)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: Row(
              children: [
                PhosphorIcon(
                  PhosphorIconsLight.warning,
                  color: ColorScheme.of(context).error,
                ),
                const SizedBox(width: 12),
                const Expanded(
                  child: Text('Die Symbole sind auf der Leiste kaum zu sehen.'),
                ),
                FilledButton.tonal(
                  onPressed: () => _kit(
                    context,
                    (kit) => kit.copyWith(
                      symbol: () => readableOn(ground, ink, least: 4.5),
                    ),
                  ),
                  child: const Text('Lesbar machen'),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _KitButtons extends StatelessWidget {
  final Kit kit;
  const _KitButtons(this.kit);

  @override
  Widget build(BuildContext context) {
    final shown = kit.buttons;
    final all = [
      ...shown,
      for (final button in TitleButton.values)
        if (!shown.contains(button)) button,
    ];
    return Column(
      crossAxisAlignment: .start,
      children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: Text(
            'Ziehen ordnet sie. Was aus ist, steht im Menü der Notiz.',
          ),
        ),
        ReorderableListView(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          buildDefaultDragHandles: false,
          onReorderItem: (from, to) {
            final order = [...all];
            order.insert(to, order.removeAt(from));
            _kit(
              context,
              (kit) => kit.copyWith(
                buttons: [
                  for (final button in order)
                    if (shown.contains(button)) button,
                ],
              ),
            );
          },
          children: [
            for (final (index, button) in all.indexed)
              ListTile(
                key: ValueKey(button),
                leading: ReorderableDragStartListener(
                  index: index,
                  enabled: index < shown.length,
                  child: SizedBox.square(
                    dimension: 40,
                    child: Center(
                      child: PhosphorIcon(
                        PhosphorIconsLight.dotsSixVertical,
                        color: index < shown.length
                            ? null
                            : ColorScheme.of(context).outlineVariant,
                      ),
                    ),
                  ),
                ),
                title: Row(
                  children: [
                    PhosphorIcon(titleButtonIcon(button)),
                    const SizedBox(width: 12),
                    Expanded(child: Text(button.label)),
                  ],
                ),
                trailing: Switch(
                  value: index < shown.length,
                  onChanged: (value) => _kit(
                    context,
                    (kit) => kit.copyWith(
                      buttons: value
                          ? [...shown, button]
                          : [
                              for (final e in shown)
                                if (e != button) e,
                            ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}
