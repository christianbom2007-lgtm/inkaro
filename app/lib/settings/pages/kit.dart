part of '../home.dart';

Future<void> _kit(
  BuildContext context,
  Kit Function(Kit kit) change, {
  ToolbarPosition? position,
}) => context.read<SettingsCubit>().changeKit(change, position: position);

final _kitSettingsPage = SettingsLeapPage<ButterflySettings>(
  displayName: (context) => 'Baukasten',
  icon: PhosphorIconsLight.layout,
  onReset: (context, state) async {
    final cubit = context.read<SettingsCubit>();
    for (final part in AppPart.choices) {
      if (!part.isOn(state)) await cubit.removeFlag(part.flag);
    }
    await cubit.resetKit();
  },
  sections: {
    'preset': SettingsLeapSection(
      settings: [
        SettingsLeapCustomSetting(
          id: 'kitPresets',
          displayName: (context) => 'Vorlagen',
          keywords: const ['Leiste', 'Layout', 'Linke Hand', 'Anordnung'],
          builder: (context, state) => _KitPresets(state),
        ),
        SettingsLeapCustomSetting(
          id: 'kitDesigns',
          displayName: (context) => 'Eigene Designs',
          keywords: const [
            'Speichern',
            'Teilen',
            'QR-Code',
            'Arbeitsbereich',
            'Galerie',
          ],
          builder: (context, state) => _KitDesigns(state),
        ),
      ],
    ),
    'colors': SettingsLeapSection(
      displayName: (context) => 'Farben',
      settings: [
        SettingsLeapCustomSetting(
          id: 'kitColors',
          displayName: (context) => 'Jede Farbe einzeln',
          keywords: [for (final part in Part.values) part.label],
          builder: (context, state) => _KitColors(state.kit),
        ),
      ],
    ),
    'backdrop': SettingsLeapSection(
      displayName: (context) => 'Hintergrund und Logo',
      settings: [
        SettingsLeapCustomSetting(
          id: 'kitBackdrop',
          displayName: (context) => 'Hintergrund',
          keywords: const ['Bild', 'Foto', 'Verlauf', 'Muster', 'Startseite'],
          builder: (context, state) => _KitBackdrop(state.kit),
        ),
        SettingsLeapCustomSetting(
          id: 'kitLogo',
          displayName: (context) => 'Eigenes Logo',
          builder: (context, state) => const _KitLogo(),
        ),
      ],
    ),
    'quick': SettingsLeapSection(
      displayName: (context) => 'Favoriten und eigene Aktionen',
      settings: [
        SettingsLeapCustomSetting(
          id: 'kitQuick',
          displayName: (context) => 'Favoritenleiste',
          keywords: const ['Lieblingsstift', 'Aktion', 'Makro', 'Knopf'],
          builder: (context, state) => _KitQuick(state.kit.quick),
        ),
      ],
    ),
    'symbols': SettingsLeapSection(
      displayName: (context) => 'Symbole, Schrift und Bewegung',
      settings: [
        SettingsLeapCustomSetting(
          id: 'kitSymbols',
          displayName: (context) => 'Symbole',
          builder: (context, state) => _KitSymbols(state.kit),
        ),
        SettingsLeapBoolSetting(
          id: 'kitHeadings',
          displayName: (context) => 'Überschriften in anderer Schrift',
          hintBuilder: (context) =>
              'Comfortaa und Roboto zusammen, die Schrift selbst steht unter '
              'Personalisierung',
          icon: PhosphorIconsLight.textT,
          read: (state) => state.kit.otherHeadings,
          write: (context, value) =>
              _kit(context, (kit) => kit.copyWith(otherHeadings: value)),
        ),
        SettingsLeapCustomSetting(
          id: 'kitTempo',
          displayName: (context) => 'Tempo der Bewegungen',
          builder: (context, state) => ExactSlider(
            header: const Text('Tempo der Bewegungen'),
            leading: const PhosphorIcon(PhosphorIconsLight.gauge),
            value: state.kit.tempo,
            defaultValue: 1,
            min: Kit.tempoRange.$1,
            max: Kit.tempoRange.$2,
            sliderStep: .25,
            fractionDigits: 2,
            headerWidth: 250,
            divide: true,
            onChangeEnd: (value) =>
                _kit(context, (kit) => kit.copyWith(tempo: value)),
          ),
        ),
      ],
    ),
    'place': SettingsLeapSection(
      displayName: (context) => 'Platz',
      settings: [
        SettingsLeapCustomSetting(
          id: 'kitMap',
          displayName: (context) => 'Leisten anordnen und festsetzen',
          keywords: const ['Verschieben', 'Sperren', 'Fixieren', 'Position'],
          builder: (context, state) => const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: Align(
              alignment: Alignment.centerLeft,
              child: SizedBox(width: 380, child: BarsArranger()),
            ),
          ),
        ),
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
              align: () => null,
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
          id: 'kitTabs',
          displayName: (context) => 'Werkzeuge in Reitern',
          hintBuilder: (context) =>
              'Schreiben, Einfügen und Ansicht statt einer langen Reihe',
          icon: PhosphorIconsLight.tabs,
          read: (state) => state.kit.tabs,
          write: (context, value) =>
              _kit(context, (kit) => kit.copyWith(tabs: value)),
        ),
        SettingsLeapBoolSetting(
          id: 'kitHandle',
          displayName: (context) => 'Griff an der Werkzeugleiste',
          hintBuilder: (context) =>
              'Ziehen verschiebt sie, Tippen zeigt alle Plätze',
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
    'parts': SettingsLeapSection(
      displayName: (context) => 'Funktionen',
      settings: [
        SettingsLeapCustomSetting(
          id: 'kitParts',
          displayName: (context) => 'Funktionen ein- und ausschalten',
          keywords: [for (final part in AppPart.choices) part.label],
          builder: (context, state) => _KitParts(state),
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

/// Designs somebody named and kept, and the way in for those of others.
class _KitDesigns extends StatelessWidget {
  final ButterflySettings state;
  const _KitDesigns(this.state);

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<SettingsCubit>();
    final colors = ColorScheme.of(context), texts = TextTheme.of(context);
    final designs = state.designs;
    Future<void> keep() async {
      final name = await askDesignName(context, 'Design ${designs.length + 1}');
      if (name == null) return;
      await cubit.changeDesigns([
        ...cubit.state.designs,
        Design.of(cubit.state, name),
      ]);
    }

    Future<void> replace(Design old, Design? next) => cubit.changeDesigns([
      for (final design in cubit.state.designs)
        if (!identical(design, old)) design else ?next,
    ]);

    return Padding(
      padding: const EdgeInsets.only(top: 12, bottom: 12),
      child: Column(
        crossAxisAlignment: .start,
        children: [
          const LookTitle('Eigene Designs'),
          if (designs.isEmpty)
            const Padding(
              padding: EdgeInsets.only(bottom: 12),
              child: Text(
                'Speichere Farben, Symbole und Leisten zusammen unter einem '
                'Namen, etwa eines für die Vorlesung und eines zum Zeichnen. '
                'Im Menü der Notiz wechselst du mit einem Tipp.',
              ),
            ),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              for (final design in designs)
                Press(
                  child: SizedBox(
                    width: 168,
                    child: Material(
                      color: colors.surfaceContainer,
                      clipBehavior: Clip.antiAlias,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                        side: BorderSide(
                          color: design == Design.of(state, design.name)
                              ? colors.primary
                              : colors.outlineVariant,
                          width: design == Design.of(state, design.name)
                              ? 2.5
                              : 1,
                        ),
                      ),
                      child: InkWell(
                        onTap: () => cubit.applyDesign(design),
                        child: Column(
                          crossAxisAlignment: .start,
                          children: [
                            DesignPicture(design),
                            Row(
                              children: [
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Text(
                                    design.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: texts.titleSmall,
                                  ),
                                ),
                                MenuAnchor(
                                  menuChildren: [
                                    MenuItemButton(
                                      leadingIcon: const PhosphorIcon(
                                        PhosphorIconsLight.floppyDisk,
                                      ),
                                      onPressed: () => replace(
                                        design,
                                        Design.of(cubit.state, design.name),
                                      ),
                                      child: const Text(
                                        'Mit jetzigem Stand überschreiben',
                                      ),
                                    ),
                                    MenuItemButton(
                                      leadingIcon: const PhosphorIcon(
                                        PhosphorIconsLight.textT,
                                      ),
                                      onPressed: () async {
                                        final name = await askDesignName(
                                          context,
                                          design.name,
                                        );
                                        if (name != null) {
                                          await replace(
                                            design,
                                            design.renamed(name),
                                          );
                                        }
                                      },
                                      child: const Text('Umbenennen'),
                                    ),
                                    MenuItemButton(
                                      leadingIcon: const PhosphorIcon(
                                        PhosphorIconsLight.qrCode,
                                      ),
                                      onPressed: () =>
                                          showDesignCode(context, design),
                                      child: const Text('QR-Code und Link'),
                                    ),
                                    if (supportsShare())
                                      MenuItemButton(
                                        leadingIcon: const PhosphorIcon(
                                          PhosphorIconsLight.shareNetwork,
                                        ),
                                        onPressed: () =>
                                            exportDesign(context, design, true),
                                        child: const Text('Teilen'),
                                      ),
                                    MenuItemButton(
                                      leadingIcon: const PhosphorIcon(
                                        PhosphorIconsLight.export,
                                      ),
                                      onPressed: () =>
                                          exportDesign(context, design, false),
                                      child: const Text('Als Datei speichern'),
                                    ),
                                    MenuItemButton(
                                      leadingIcon: const PhosphorIcon(
                                        PhosphorIconsLight.trash,
                                      ),
                                      onPressed: () {
                                        final before = cubit.state.designs;
                                        replace(design, null);
                                        ScaffoldMessenger.of(
                                          context,
                                        ).showSnackBar(
                                          SnackBar(
                                            persist: false,
                                            content: Text(
                                              '„${design.name}“ gelöscht.',
                                            ),
                                            action: SnackBarAction(
                                              label: 'Rückgängig',
                                              onPressed: () =>
                                                  cubit.changeDesigns(before),
                                            ),
                                          ),
                                        );
                                      },
                                      child: const Text('Löschen'),
                                    ),
                                  ],
                                  builder: (context, menu, _) => IconButton(
                                    tooltip: 'Mehr zu ${design.name}',
                                    icon: const PhosphorIcon(
                                      PhosphorIconsLight.dotsThreeVertical,
                                    ),
                                    onPressed: () => menu.isOpen
                                        ? menu.close()
                                        : menu.open(),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.tonalIcon(
                onPressed: designs.length >= Design.maxCount ? null : keep,
                icon: const PhosphorIcon(PhosphorIconsLight.floppyDisk),
                label: const Text('Jetzigen Stand speichern'),
              ),
              TextButton.icon(
                onPressed: () => showDesignGallery(context),
                icon: const PhosphorIcon(PhosphorIconsLight.squaresFour),
                label: const Text('Galerie'),
              ),
              TextButton.icon(
                onPressed: () => openDesignFile(context),
                icon: const PhosphorIcon(PhosphorIconsLight.folderOpen),
                label: const Text('Datei öffnen'),
              ),
              TextButton.icon(
                onPressed: () => pasteDesign(context),
                icon: const PhosphorIcon(PhosphorIconsLight.clipboardText),
                label: const Text('Link einfügen'),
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
    final colors = ColorScheme.of(context);
    final dark = colors.brightness == Brightness.dark;
    // The colours before anything of the kit was put into them.
    final cubit = context.read<SettingsCubit>();
    final plain = getThemeData(cubit.state.design, dark).colorScheme;
    final app = kit.tints(dark);
    Color app0(Part part) => usualColor(plain, part);
    Color now(Part part) => Part.ofApp.contains(part)
        ? colorOf(part, app, app0)
        : colorOf(part, kit.bars, (part) => usualColor(colors, part));

    Kit put(Kit kit, Part part, Tint? tint) {
      Tints change(Tints tints) => {
        for (final MapEntry(:key, :value) in tints.entries)
          if (key != part) key: value,
        part: ?tint,
      };
      if (Part.ofBars.contains(part)) {
        return kit.copyWith(bars: change(kit.bars));
      }
      return dark
          ? kit.copyWith(dark: change(kit.dark))
          : kit.copyWith(light: change(kit.light));
    }

    Future<void> edit(Part part) async {
      final ofApp = Part.ofApp.contains(part);
      final answer = await editTint(
        context,
        part: part,
        tints: ofApp ? app : kit.bars,
        others: ofApp ? Part.ofApp : Part.values,
        usual: ofApp ? app0 : (part) => usualColor(colors, part),
      );
      if (answer != null && context.mounted) {
        await _kit(context, (kit) => put(kit, part, answer.$1));
      }
    }

    final bars = barScheme(colors, kit);
    final faint = [
      if (contrastOf(now(Part.ground), now(Part.ink)) < 4.5 ||
          contrastOf(now(Part.panel), now(Part.ink)) < 4.5)
        'Der Text wäre auf dem Hintergrund oder den Fenstern schlecht zu '
            'lesen. Inkaro gleicht das an.',
      if (contrastOf(bars.surfaceContainerLow, bars.onSurface) < 3)
        'Die Symbole sind auf der Leiste kaum zu sehen.',
    ];
    return Column(
      crossAxisAlignment: .start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Text(
            'Tippe im Bild auf das, was anders aussehen soll. Hintergrund, '
            'Fenster, Text, Akzent und Linien gelten für das '
            '${dark ? 'dunkle' : 'helle'} Aussehen, die Leisten immer.',
          ),
        ),
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: AppPicture(colors: colors, kit: kit, onPart: edit),
          ),
        ),
        for (final problem in faint)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Row(
              children: [
                PhosphorIcon(PhosphorIconsLight.warning, color: colors.error),
                const SizedBox(width: 12),
                Expanded(child: Text(problem)),
              ],
            ),
          ),
        const SizedBox(height: 8),
        for (final part in Part.values)
          Builder(
            builder: (context) {
              final tint = (Part.ofApp.contains(part) ? app : kit.bars)[part];
              return ListTile(
                leading: Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: now(part),
                    shape: BoxShape.circle,
                    border: Border.all(color: colors.outlineVariant),
                  ),
                ),
                title: Text(part.label),
                subtitle: Text(switch (tint) {
                  null => part.hint,
                  Tint(like: null) => '${part.hint}, eigene Farbe',
                  Tint(:final like, shift: 0) => 'Folgt ${like!.label}',
                  Tint(:final like, :final shift) =>
                    'Folgt ${like!.label}, ${shift.abs()} % '
                        '${shift < 0 ? 'dunkler' : 'heller'}',
                }),
                trailing: tint == null
                    ? null
                    : IconButton(
                        tooltip: 'Wieder wie das Design',
                        icon: const PhosphorIcon(
                          PhosphorIconsLight.clockCounterClockwise,
                        ),
                        onPressed: () =>
                            _kit(context, (kit) => put(kit, part, null)),
                      ),
                onTap: () => edit(part),
              );
            },
          ),
      ],
    );
  }
}

class _KitSymbols extends StatelessWidget {
  final Kit kit;
  const _KitSymbols(this.kit);

  @override
  Widget build(BuildContext context) {
    final colors = ColorScheme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Wrap(
        spacing: 12,
        runSpacing: 12,
        children: [
          for (final style in SymbolStyle.values)
            Semantics(
              button: true,
              selected: style == kit.symbols,
              label: 'Symbole ${style.label}',
              excludeSemantics: true,
              onTap: () => _kit(context, (kit) => kit.copyWith(symbols: style)),
              child: Press(
                child: Material(
                  color: style == kit.symbols
                      ? colors.primaryContainer
                      : colors.surfaceContainer,
                  clipBehavior: Clip.antiAlias,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                    side: BorderSide(color: colors.outlineVariant),
                  ),
                  child: InkWell(
                    onTap: () =>
                        _kit(context, (kit) => kit.copyWith(symbols: style)),
                    child: IconTheme.merge(
                      data: IconThemeData(
                        color: style == kit.symbols
                            ? colors.onPrimaryContainer
                            : colors.onSurface,
                        size: 28,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          spacing: 8,
                          children: [
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              spacing: 12,
                              children: [
                                for (final icon in const [
                                  PhosphorIconsLight.pencilSimple,
                                  PhosphorIconsLight.bookmarkSimple,
                                  PhosphorIconsLight.gear,
                                ])
                                  PhosphorIcon(icon, style: style),
                              ],
                            ),
                            Text(
                              style.label,
                              style: TextStyle(
                                color: style == kit.symbols
                                    ? colors.onPrimaryContainer
                                    : colors.onSurface,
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
        ],
      ),
    );
  }
}

class _KitButtons extends StatelessWidget {
  final Kit kit;
  const _KitButtons(this.kit);

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsCubit>().state;
    final shown = [...kit.buttons.where((e) => e.isOn(settings))];
    final all = [
      ...shown,
      for (final button in TitleButton.values)
        if (!shown.contains(button) && button.isOn(settings)) button,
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

/// What lies behind the paper and the start page, chosen from small pictures.
class _KitBackdrop extends StatelessWidget {
  final Kit kit;
  const _KitBackdrop(this.kit);

  Future<bool> _pick(BuildContext context) =>
      pickOwnPicture(context, OwnPicture.backdrop);

  @override
  Widget build(BuildContext context) {
    final colors = ColorScheme.of(context), texts = TextTheme.of(context);
    Future<void> choose(Backdrop backdrop) async {
      if (backdrop == Backdrop.picture &&
          OwnPicture.backdrop.value == null &&
          !await _pick(context)) {
        return;
      }
      if (!context.mounted) return;
      await _kit(context, (kit) => kit.copyWith(backdrop: backdrop));
    }

    return ValueListenableBuilder(
      valueListenable: OwnPicture.backdrop,
      builder: (context, picture, _) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Column(
          crossAxisAlignment: .start,
          children: [
            const LookTitle('Hinter dem Papier und auf der Startseite'),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                for (final backdrop in Backdrop.values)
                  if (!kIsWeb || backdrop != Backdrop.picture)
                    Semantics(
                      button: true,
                      selected: backdrop == kit.backdrop,
                      label: backdrop.label,
                      excludeSemantics: true,
                      onTap: () => choose(backdrop),
                      child: Press(
                        child: Material(
                          color: colors.surfaceContainer,
                          clipBehavior: Clip.antiAlias,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                            side: BorderSide(
                              color: backdrop == kit.backdrop
                                  ? colors.primary
                                  : colors.outlineVariant,
                              width: backdrop == kit.backdrop ? 2.5 : 1,
                            ),
                          ),
                          child: InkWell(
                            onTap: () => choose(backdrop),
                            child: SizedBox(
                              width: 132,
                              child: Column(
                                children: [
                                  CustomPaint(
                                    size: const Size(132, 76),
                                    painter: BackdropPainter(
                                      backdrop: backdrop,
                                      strength: kit.backdropStrength,
                                      ground: colors.surfaceDim,
                                      colors: colors,
                                      picture: picture,
                                      scale: .5,
                                    ),
                                    child:
                                        backdrop == Backdrop.picture &&
                                            picture == null
                                        ? const SizedBox(
                                            width: 132,
                                            height: 76,
                                            child: Center(
                                              child: PhosphorIcon(
                                                PhosphorIconsLight.imageSquare,
                                              ),
                                            ),
                                          )
                                        : null,
                                  ),
                                  Padding(
                                    padding: const EdgeInsets.all(8),
                                    child: Text(
                                      backdrop.label,
                                      style: texts.labelLarge,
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
            if (kit.backdrop == Backdrop.picture) ...[
              const SizedBox(height: 8),
              TextButton.icon(
                onPressed: () => _pick(context),
                icon: const PhosphorIcon(PhosphorIconsLight.imageSquare),
                label: const Text('Anderes Bild'),
              ),
            ],
            if (kit.backdrop != Backdrop.plain)
              ExactSlider(
                header: const Text('Wie deutlich'),
                leading: const PhosphorIcon(PhosphorIconsLight.drop),
                value: kit.backdropStrength * 100,
                defaultValue: 40,
                min: 0,
                max: 100,
                sliderStep: 5,
                fractionDigits: 0,
                headerWidth: 250,
                onChangeEnd: (value) => _kit(
                  context,
                  (kit) => kit.copyWith(backdropStrength: value / 100),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Puts a chosen picture in the place of an own one and tells if it worked.
Future<bool> pickOwnPicture(BuildContext context, OwnPicture place) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  try {
    final file = await SystemFileDialogs.pickFile(
      extensions: const ['png', 'jpg', 'jpeg', 'webp', 'bmp', 'gif'],
    );
    if (file == null) return false;
    await place.change(await file.readAsBytes());
    return true;
  } catch (error, stackTrace) {
    talker.warning('Eigenes Bild', error, stackTrace);
    messenger?.showSnackBar(
      const SnackBar(content: Text('Dieses Bild lässt sich nicht lesen.')),
    );
    return false;
  }
}

class _KitLogo extends StatelessWidget {
  const _KitLogo();

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: OwnPicture.logo,
    builder: (context, own, _) => ListTile(
      leading: const AppLogo(size: 40),
      title: const Text('Logo in der App'),
      subtitle: Text(
        own == null
            ? 'Trägt deine Akzentfarbe. Ein eigenes Bild geht auch.'
            : 'Dein Bild. Das Symbol auf dem Startbildschirm bleibt der '
                  'Kristall.',
      ),
      trailing: Wrap(
        children: [
          if (own != null)
            TextButton(
              onPressed: OwnPicture.logo.remove,
              child: const Text('Entfernen'),
            ),
          if (!kIsWeb)
            TextButton(
              onPressed: () => pickOwnPicture(context, OwnPicture.logo),
              child: const Text('Bild wählen'),
            ),
        ],
      ),
    ),
  );
}

class _KitQuick extends StatelessWidget {
  final List<QuickButton> quick;
  const _KitQuick(this.quick);

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: .start,
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
        child: Text(
          quick.isEmpty
              ? 'Eine kleine zweite Leiste in der Notiz. Merke dir dort Stifte '
                    'mit Farbe und Dicke, oder lege mehrere Schritte auf einen '
                    'Knopf: neue Seite, Datum darauf, blauer Stift. Sie '
                    'erscheint mit dem ersten Knopf.'
              : 'Ziehen ordnet sie. In der Notiz ändert langes Drücken einen '
                    'Knopf, am Griff verschiebst du die Leiste.',
        ),
      ),
      ReorderableListView(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        buildDefaultDragHandles: false,
        onReorderItem: (from, to) => _kit(context, (kit) {
          final order = [...kit.quick];
          order.insert(to, order.removeAt(from));
          return kit.copyWith(quick: order);
        }),
        children: [
          for (final (index, button) in quick.indexed)
            ListTile(
              key: ObjectKey(button),
              onTap: () => changeQuick(context, index),
              leading: ReorderableDragStartListener(
                index: index,
                child: const SizedBox.square(
                  dimension: 40,
                  child: Center(
                    child: PhosphorIcon(PhosphorIconsLight.dotsSixVertical),
                  ),
                ),
              ),
              title: Row(
                children: [
                  SizedBox(width: 28, child: QuickFace(button)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      quickName(context, button),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
              trailing: const PhosphorIcon(PhosphorIconsLight.pencilSimple),
            ),
        ],
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(8, 4, 8, 12),
        child: TextButton.icon(
          onPressed: quick.length >= QuickButton.maxCount
              ? null
              : () => addQuick(context),
          icon: const PhosphorIcon(PhosphorIconsLight.plus),
          label: const Text('Eigene Aktion bauen'),
        ),
      ),
    ],
  );
}

/// What somebody never uses can go, so that the menus stay short.
class _KitParts extends StatelessWidget {
  final ButterflySettings state;
  const _KitParts(this.state);

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: .start,
    children: [
      const Padding(
        padding: EdgeInsets.fromLTRB(16, 4, 16, 8),
        child: Text(
          'Was aus ist, verschwindet aus Menüs und Leisten. In deinen '
          'Notizbüchern bleibt alles, was du damit gemacht hast.',
        ),
      ),
      for (final part in AppPart.choices)
        SwitchListTile(
          secondary: PhosphorIcon(part.icon),
          title: Text(part.label),
          subtitle: Text(part.hint),
          value: part.isOn(state),
          onChanged: (value) {
            final cubit = context.read<SettingsCubit>();
            value ? cubit.removeFlag(part.flag) : cubit.addFlag(part.flag);
            if (part == AppPart.calculator && !value) {
              calculatorOpen.value = false;
            }
          },
        ),
    ],
  );
}
