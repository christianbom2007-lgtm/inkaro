part of '../home.dart';

final _personalizationSettingsPage = SettingsLeapPage<ButterflySettings>(
  displayName: (context) => AppLocalizations.of(context).personalization,
  icon: PhosphorIconsLight.monitor,
  onReset: (context, state) => _resetSettingsPage(
    context,
    (current, defaults) => current.copyWith(
      theme: defaults.theme,
      appFont: defaults.appFont,
      density: defaults.density,
      design: defaults.design,
      localeTag: defaults.localeTag,
      platformTheme: defaults.platformTheme,
      highContrast: defaults.highContrast,
      nativeTitleBar: defaults.nativeTitleBar,
      flags: [
        for (final flag in current.flags)
          if (flag != PageEffect.allOff &&
              !PageEffect.values.any((e) => e.flag == flag))
            flag,
      ],
    ),
  ),
  children: {'kit': _kitSettingsPage},
  sections: {
    'level': SettingsLeapSection(
      settings: [
        SettingsLeapEnumSetting(
          id: 'level',
          displayName: (context) => 'Umfang',
          hintBuilder: (context) =>
              context.read<SettingsCubit>().state.showsEverything
              ? 'Jeder Knopf und jede Einstellung ist zu sehen'
              : 'Nur das Wichtigste, der Rest steht in den Menüs',
          keywords: const ['Einfach', 'Alles', 'Stufe', 'Übersicht'],
          icon: PhosphorIconsLight.stairs,
          values: const [false, true],
          read: (state) => state.showsEverything,
          write: (context, value) => value
              ? context.read<SettingsCubit>().addFlag(everythingFlag)
              : context.read<SettingsCubit>().removeFlag(everythingFlag),
          valueLabel: (context, value) => value ? 'Alles' : 'Einfach',
          valueDescription: (context, value) => value
              ? 'Alle Knöpfe, alle Einstellungen'
              : 'Stift, Marker, Radierer, Lasso und Text',
        ),
        _further(
          'personalization.kit',
          'Baukasten',
          'Leisten, Farben, Symbole und eigene Designs',
          PhosphorIconsLight.layout,
        ),
      ],
    ),
    'content': SettingsLeapSection(
      settings: [
        SettingsLeapEnumSetting(
          displayName: (context) => AppLocalizations.of(context).theme,
          icon: PhosphorIconsLight.eye,
          values: ThemeMode.values,
          read: (state) => state.theme,
          write: (context, value) =>
              context.read<SettingsCubit>().changeTheme(value, context),
          valueLabel: (context, value) => switch (value) {
            .system => AppLocalizations.of(context).systemTheme,
            .light => AppLocalizations.of(context).lightTheme,
            .dark => AppLocalizations.of(context).darkTheme,
          },
          valueLeadingBuilder: (context, value) => PhosphorIcon(switch (value) {
            .system => PhosphorIconsLight.power,
            .light => PhosphorIconsLight.sun,
            .dark => PhosphorIconsLight.moon,
          }),
        ),
        SettingsLeapCustomSetting(
          id: 'darkHours',
          displayName: (context) => 'Hell und dunkel nach Uhrzeit',
          builder: (context, state) => _DarkHoursSetting(state.darkHours),
        ),
        SettingsLeapCustomSetting(
          displayName: (context) => 'Hauptfarbe und Glas',
          builder: (context, state) => _LookSetting(state),
        ),
        SettingsLeapEnumSetting(
          id: 'appFont',
          displayName: (context) => AppLocalizations.of(context).appFont,
          icon: PhosphorIconsLight.textAa,
          values: AppFont.values,
          read: (state) => state.appFont,
          write: (context, value) =>
              context.read<SettingsCubit>().changeAppFont(value),
          valueLabel: (context, value) => value.family,
        ),
        SettingsLeapListSetting<ButterflySettings, String>(
          id: 'locale',
          displayName: (context) => AppLocalizations.of(context).locale,
          icon: PhosphorIconsLight.translate,
          options: [
            SettingsLeapOption(
              id: 'system',
              value: '',
              displayName: (_) => _standardLocale,
            ),
            for (final locale in getLocales())
              SettingsLeapOption(
                id: locale.toLanguageTag(),
                value: locale.toLanguageTag(),
                displayName: (context) =>
                    _localeName(context, locale.toLanguageTag()),
              ),
          ],
          read: (state) => state.localeTag,
          write: (context, value) {
            final locale = value.isEmpty
                ? null
                : getLocales()
                      .where((e) => e.toLanguageTag() == value)
                      .firstOrNull;
            context.read<SettingsCubit>().changeLocale(locale);
          },
        ),
        SettingsLeapEnumSetting(
          displayName: (context) => AppLocalizations.of(context).platformTheme,
          hintBuilder: (context) =>
              AppLocalizations.of(context).platformThemeDescription,
          icon: PhosphorIconsLight.cursor,
          values: PlatformTheme.values,
          read: (state) => state.platformTheme,
          write: (context, value) =>
              context.read<SettingsCubit>().changePlatformTheme(value),
          valueLabel: (context, value) => switch (value) {
            .system => AppLocalizations.of(context).systemTheme,
            .desktop => AppLocalizations.of(context).desktop,
            .mobile => AppLocalizations.of(context).mobile,
          },
          valueLeadingBuilder: (context, value) => PhosphorIcon(switch (value) {
            .system => PhosphorIconsLight.power,
            .desktop => PhosphorIconsLight.desktop,
            .mobile => PhosphorIconsLight.phone,
          }),
        ),
        SettingsLeapEnumSetting(
          displayName: (context) => AppLocalizations.of(context).density,
          hintBuilder: (context) =>
              AppLocalizations.of(context).densityDescription,
          icon: PhosphorIconsLight.gridNine,
          values: ThemeDensity.values,
          read: (state) => state.density,
          write: (context, value) =>
              context.read<SettingsCubit>().changeDensity(value),
          valueLabel: (context, value) => switch (value) {
            .system => AppLocalizations.of(context).systemTheme,
            .maximize => AppLocalizations.of(context).densityMaximize,
            .desktop => AppLocalizations.of(context).desktop,
            .compact => AppLocalizations.of(context).compact,
            .standard => AppLocalizations.of(context).standard,
            .comfortable => AppLocalizations.of(context).comfortable,
          },
        ),
        SettingsLeapBoolSetting(
          displayName: (context) => AppLocalizations.of(context).highContrast,
          hintBuilder: (context) =>
              AppLocalizations.of(context).highContrastDescription,
          icon: PhosphorIconsLight.circleHalf,
          read: (state) => state.highContrast,
          write: (context, value) =>
              context.read<SettingsCubit>().changeHighContrast(value),
        ),
        SettingsLeapBoolSetting(
          displayName: (context) => AppLocalizations.of(context).nativeTitleBar,
          hintBuilder: (context) =>
              AppLocalizations.of(context).nativeTitleBarDescription,
          icon: PhosphorIconsLight.appWindow,
          enabled: (context, state) => !kIsWeb && isWindow,
          read: (state) => state.nativeTitleBar,
          write: (context, value) =>
              context.read<SettingsCubit>().changeNativeTitleBar(value),
        ),
      ],
    ),
    'effects': SettingsLeapSection(
      displayName: (context) => 'Effekte',
      settings: [
        SettingsLeapBoolSetting(
          id: PageEffect.allOff,
          displayName: (context) => 'Alle Effekte',
          hintBuilder: (context) =>
              'Schaltet alles darunter auf einmal ab und wieder an',
          icon: PhosphorIconsLight.sparkle,
          read: PageEffect.areOn,
          write: (context, value) => setEffects(context, value),
        ),
        for (final effect in PageEffect.values)
          SettingsLeapBoolSetting(
            id: effect.flag,
            displayName: (context) => effect.label,
            hintBuilder: (context) => effect.description,
            icon: switch (effect) {
              .turn => PhosphorIconsLight.bookOpen,
              .crumple => PhosphorIconsLight.trash,
              .crumbs => PhosphorIconsLight.eraser,
              .ink => PhosphorIconsLight.drop,
              .glow => PhosphorIconsLight.highlighter,
              .depth => PhosphorIconsLight.cube,
              .sky => PhosphorIconsLight.cloudSun,
              .shelf => PhosphorIconsLight.books,
              .fan => PhosphorIconsLight.cards,
              .wear => PhosphorIconsLight.coffee,
              .secret => PhosphorIconsLight.detective,
            },
            enabled: (context, state) => PageEffect.areOn(state),
            read: effect.isChosen,
            write: (context, value) {
              final cubit = context.read<SettingsCubit>();
              value == effect.atStart
                  ? cubit.removeFlag(effect.flag)
                  : cubit.addFlag(effect.flag);
            },
          ),
      ],
    ),
  },
);

String _localeName(BuildContext context, String locale) => locale.isNotEmpty
    ? LocaleNames.of(context)?.nameOf(locale.replaceAll('-', '_')) ?? locale
    : _standardLocale;

/// Many texts of the app only exist in German so far.
const _standardLocale = 'Deutsch (Standard)';

class _LookSetting extends StatelessWidget {
  final ButterflySettings state;
  const _LookSetting(this.state);

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 12),
    child: SettingsLookPicker(state: state),
  );
}

class _DarkHoursSetting extends StatelessWidget {
  final DarkHours? hours;
  const _DarkHoursSetting(this.hours);

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<SettingsCubit>();
    final hours = this.hours;
    Widget time(String label, int minutes, DarkHours Function(int) change) =>
        TextButton(
          onPressed: () async {
            final picked = await showTimePicker(
              context: context,
              initialTime: TimeOfDay(hour: minutes ~/ 60, minute: minutes % 60),
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(alwaysUse24HourFormat: true),
                child: child!,
              ),
            );
            if (picked == null) return;
            final next = change(picked.hour * 60 + picked.minute);
            // The same time twice would mean always or never.
            if (next.from != next.to) await cubit.changeDarkHours(next);
          },
          child: Text(
            '$label ${'${minutes ~/ 60}'.padLeft(2, '0')}:'
            '${'${minutes % 60}'.padLeft(2, '0')}',
          ),
        );
    return Column(
      crossAxisAlignment: .start,
      children: [
        SwitchListTile(
          secondary: const PhosphorIcon(PhosphorIconsLight.clock),
          title: const Text('Hell und dunkel nach Uhrzeit'),
          subtitle: const Text(
            'Wer von Hand umschaltet, behält das bis zum nächsten Wechsel',
          ),
          value: hours != null,
          onChanged: (value) =>
              cubit.changeDarkHours(value ? DarkHours.usual : null),
        ),
        if (hours != null)
          Padding(
            padding: const EdgeInsets.only(left: 48),
            child: Wrap(
              children: [
                time('Dunkel ab', hours.from, (e) => DarkHours(e, hours.to)),
                time('Hell ab', hours.to, (e) => DarkHours(hours.from, e)),
              ],
            ),
          ),
      ],
    );
  }
}
