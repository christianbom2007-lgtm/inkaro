part of '../home.dart';

final _dataSettingsPage = SettingsLeapPage<ButterflySettings>(
  displayName: (context) => AppLocalizations.of(context).data,
  icon: PhosphorIconsLight.database,
  onReset: (context, state) => _resetSettingsPage(
    context,
    (current, defaults) => current.copyWith(
      automaticBackup: defaults.automaticBackup,
      backupRemote: defaults.backupRemote,
      backupIntervalMinutes: defaults.backupIntervalMinutes,
      lastBackup: defaults.lastBackup,
      documentPath: defaults.documentPath,
      defaultFileName: defaults.defaultFileName,
    ),
  ),
  children: {'connections': _connectionsSettingsPage},
  sections: {
    'storage': SettingsLeapSection(
      settings: [
        SettingsLeapActionSetting(
          displayName: (context) => 'Abgleich und Obsidian',
          hintBuilder: (context) => 'Notizbücher auf allen Geräten gleich halten und in Obsidian lesen',
          icon: PhosphorIconsLight.arrowsClockwise,
          enabled: (context, state) => !kIsWeb,
          onTap: (context) => showDialog(
            context: context,
            builder: (_) => const ConnectionsDialog(),
          ),
        ),
        SettingsLeapActionSetting(
          displayName: (context) => 'Orte für Sicherungen',
          hintBuilder: (context) =>
              'Ordner oder Server, auf die zusätzlich gesichert wird',
          icon: PhosphorIconsLight.cloud,
          enabled: (context, state) => !kIsWeb,
          onTap: (context) => openSettingsPage(context, 'data.connections'),
        ),
        SettingsLeapCustomSetting(
          displayName: (context) => AppLocalizations.of(context).backup,
          enabled: (context, state) => !kIsWeb,
          builder: buildBackupSetting,
        ),
        SettingsLeapCustomSetting(
          displayName: (context) => AppLocalizations.of(context).dataDirectory,
          enabled: (context, state) => !kIsWeb,
          builder: buildDataDirectorySetting,
        ),
        SettingsLeapCustomSetting(
          displayName: (context) =>
              AppLocalizations.of(context).defaultFileName,
          builder: buildDefaultFileNameSetting,
        ),
        SettingsLeapActionSetting(
          displayName: (context) => AppLocalizations.of(context).templates,
          icon: PhosphorIconsLight.file,
          onTap: openTemplatesDialog,
        ),
        SettingsLeapActionSetting(
          displayName: (context) => AppLocalizations.of(context).packs,
          icon: PhosphorIconsLight.package,
          onTap: openPacksDialog,
        ),
        SettingsLeapActionSetting(
          displayName: (context) => AppLocalizations.of(context).exportAllFiles,
          icon: PhosphorIconsLight.export,
          onTap: exportData,
        ),
      ],
    ),
    'settings': SettingsLeapSection(
      settings: [
        SettingsLeapActionSetting(
          displayName: (context) =>
              AppLocalizations.of(context).restoreSettingsFromFile,
          icon: PhosphorIconsLight.arrowSquareIn,
          onTap: importSettings,
        ),
        SettingsLeapActionSetting(
          displayName: (context) =>
              AppLocalizations.of(context).exportSettingsToFile,
          icon: PhosphorIconsLight.arrowSquareOut,
          onTap: exportSettings,
        ),
        SettingsLeapActionSetting(
          displayName: (context) =>
              AppLocalizations.of(context).resetAllSettings,
          icon: PhosphorIconsLight.clockCounterClockwise,
          onTap: _resetAllSettings,
        ),
      ],
    ),
  },
);

Future<void> _resetAllSettings(BuildContext context) async {
  final localizations = AppLocalizations.of(context);
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(localizations.resetAllSettings),
      content: Text(localizations.reallyReset),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(LeapLocalizations.of(context).reset),
        ),
      ],
    ),
  );
  if (confirmed == true && context.mounted) {
    await Future.wait([
      context.read<SettingsCubit>().resetAllSettings(),
      keybinder.resetToDefaults(),
    ]);
  }
}
