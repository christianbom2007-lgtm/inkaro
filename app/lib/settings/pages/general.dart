part of '../home.dart';

final _generalSettingsPage = SettingsLeapPage<ButterflySettings>(
  displayName: (context) => AppLocalizations.of(context).general,
  icon: PhosphorIconsLight.gear,
  children: {'logs': _logsSettingsPage},
  sections: {
    'update': SettingsLeapSection(
      displayName: (context) => AppLocalizations.of(context).update,
      settings: [
        SettingsLeapCustomSetting(
          displayName: (context) => AppLocalizations.of(context).currentVersion,
          builder: _currentVersionSetting,
        ),
        SettingsLeapCustomSetting(
          displayName: (context) =>
              AppLocalizations.of(context).checkForUpdates,
          enabled: (context, state) => !kIsWeb,
          builder: (context, state) => const _UpdateCheckSetting(),
        ),
      ],
    ),
    'support': SettingsLeapSection(
      settings: [
        SettingsLeapActionSetting(
          displayName: (context) => AppLocalizations.of(context).copySystemInfo,
          icon: PhosphorIconsLight.copy,
          onTap: (context) async {
            final info = await SystemInformation.read();
            if (!context.mounted) return;
            saveToClipboard(context, info.text, width: null);
          },
        ),
        SettingsLeapActionSetting(
          displayName: (context) => AppLocalizations.of(context).reportBug,
          icon: PhosphorIconsLight.bug,
          onTap: showBugReportDialog,
        ),
        _further(
          'general.logs',
          'Protokolle',
          'Was die App zuletzt getan hat',
          PhosphorIconsLight.listMagnifyingGlass,
        ),
      ],
    ),
    'community': SettingsLeapSection(
      settings: [
        SettingsLeapActionSetting(
          displayName: (context) => AppLocalizations.of(context).documentation,
          icon: PhosphorIconsLight.article,
          onTap: (context) => _openUrl(Uri.parse('$projectUrl#readme')),
        ),
        SettingsLeapActionSetting(
          displayName: (context) => AppLocalizations.of(context).releaseNotes,
          icon: PhosphorIconsLight.flag,
          onTap: (context) => openReleaseNotes(),
        ),
        SettingsLeapActionSetting(
          displayName: (context) => AppLocalizations.of(context).sourceCode,
          icon: PhosphorIconsLight.code,
          onTap: (context) => _openUrl(Uri.parse(projectUrl)),
        ),
        if (Edition.name != originName)
          SettingsLeapActionSetting(
            displayName: (context) => '$originName, die Vorlage dieser App',
            icon: PhosphorIconsLight.gitFork,
            onTap: (context) => _openUrl(Uri.parse(originUrl)),
          ),
        SettingsLeapActionSetting(
          displayName: (context) => 'Butterfly, die Grundlage von Inkaro',
          icon: PhosphorIconsLight.gitFork,
          onTap: (context) =>
              _openUrl(Uri.https('github.com', 'LinwoodDev/Butterfly')),
        ),
      ],
    ),
    'legal': SettingsLeapSection(
      settings: [
        SettingsLeapActionSetting(
          displayName: (context) => 'Datenschutz',
          icon: PhosphorIconsLight.shieldCheck,
          onTap: (context) => openPrivacyPolicy(),
        ),
        SettingsLeapActionSetting(
          displayName: (context) => 'Rechtliche Hinweise',
          icon: PhosphorIconsLight.scales,
          onTap: (context) =>
              _openUrl(Uri.parse('$projectUrl/blob/main/RECHTLICHES.md')),
        ),
        SettingsLeapActionSetting(
          displayName: (context) => AppLocalizations.of(context).license,
          icon: PhosphorIconsLight.stack,
          onTap: (context) =>
              _openUrl(Uri.parse('$projectUrl/blob/main/LICENSE')),
        ),
        SettingsLeapActionSetting(
          displayName: (context) =>
              AppLocalizations.of(context).thirdPartyLicenses,
          icon: PhosphorIconsLight.file,
          onTap: (context) => showLicensePage(context: context),
        ),
      ],
    ),
  },
);

Widget _currentVersionSetting(BuildContext context, ButterflySettings state) {
  return FutureBuilder<String>(
    future: getCurrentVersion(),
    builder: (context, snapshot) {
      final currentVersion = snapshot.data ?? '?';
      final currentVersionName = 'Inkaro $currentVersion';
      return ListTile(
        title: Text(AppLocalizations.of(context).currentVersion),
        subtitle: Text(currentVersionName),
        onTap: () => saveToClipboard(context, currentVersion),
      );
    },
  );
}

class _UpdateCheckSetting extends StatefulWidget {
  const _UpdateCheckSetting();

  @override
  State<_UpdateCheckSetting> createState() => _UpdateCheckSettingState();
}

class _UpdateCheckSettingState extends State<_UpdateCheckSetting> {
  Future<bool>? _newer;

  @override
  Widget build(BuildContext context) => FutureBuilder<bool>(
    future: _newer,
    builder: (context, snapshot) {
      final loc = AppLocalizations.of(context);
      if (snapshot.connectionState == ConnectionState.waiting) {
        return const Loading();
      }
      final newer = snapshot.data;
      if (newer == true) {
        return ListTile(
          leading: const PhosphorIcon(PhosphorIconsLight.arrowRight),
          title: Text(loc.updateAvailable),
          subtitle: Text(loc.updateNow),
          onTap: openReleaseNotes,
        );
      }
      return ListTile(
        title: Text(loc.checkForUpdates),
        subtitle: Text(
          snapshot.hasError
              ? 'Gerade nicht möglich. Tippen, um es noch einmal zu versuchen.'
              : newer == false
              ? loc.usingLatestStable
              : loc.checkForUpdatesWarning,
        ),
        onTap: () => setState(() => _newer = isUpdateAvailable()),
      );
    },
  );
}

/// Compares the number of this build with the newest one on GitHub.
Future<bool> isUpdateAvailable() async {
  final response = await http
      .get(
        Uri.https(
          'api.github.com',
          'repos/christianbom2007-lgtm/inkaro/releases/tags/aktuell',
        ),
      )
      .timeout(const Duration(seconds: 15));
  if (response.statusCode != 200) {
    throw StateError('GitHub meldet ${response.statusCode}');
  }
  final newest = parseBuildNumber(
    (json.decode(response.body) as Map)['name'] as String? ?? '',
  );
  final own = int.tryParse((await PackageInfo.fromPlatform()).buildNumber);
  if (newest == null || own == null) throw StateError('Fassung unbekannt');
  return newest > own;
}

/// Reads the number out of a title like "Inkaro, Bau 12".
int? parseBuildNumber(String title) =>
    int.tryParse(RegExp(r'Bau (\d+)').firstMatch(title)?.group(1) ?? '');

Future<void> _openUrl(Uri uri) => launchUrl(uri, mode: .externalApplication);
