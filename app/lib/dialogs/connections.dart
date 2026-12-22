import 'package:butterfly/api/open.dart';
import 'package:butterfly/services/drive_sync.dart';
import 'package:butterfly/services/google_auth.dart';
import 'package:butterfly/services/logger.dart';
import 'package:butterfly/services/obsidian_sync.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:lw_sysapi/lw_sysapi.dart' show SystemFileDialogs;
import 'package:material_ui/material_ui.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

String agoOf(DateTime? time) {
  if (time == null) return 'noch nie';
  final past = DateTime.now().difference(time);
  if (past.inSeconds < 60) return 'gerade eben';
  if (past.inMinutes < 60) return 'vor ${past.inMinutes} Min.';
  if (past.inHours < 24) return 'vor ${past.inHours} Std.';
  return 'vor ${past.inDays} Tagen';
}

String driveLabel(DriveState state) => switch (state.status) {
  DriveStatus.signedOut => 'Nur auf diesem Gerät',
  DriveStatus.idle => 'In Google Drive gesichert',
  DriveStatus.syncing => 'Wird abgeglichen …',
  DriveStatus.offline => 'Offline, folgt automatisch',
  DriveStatus.signInAgain => 'Bitte neu anmelden',
  DriveStatus.problem => 'Bitte ansehen',
};

IconData driveIcon(DriveState state) => switch (state.status) {
  DriveStatus.signedOut => PhosphorIconsLight.cloudSlash,
  DriveStatus.idle => PhosphorIconsLight.cloudCheck,
  DriveStatus.syncing => PhosphorIconsLight.arrowsClockwise,
  DriveStatus.offline => PhosphorIconsLight.wifiSlash,
  DriveStatus.signInAgain ||
  DriveStatus.problem => PhosphorIconsLight.cloudWarning,
};

/// Google Drive and Obsidian in one place.
class ConnectionsDialog extends StatefulWidget {
  const ConnectionsDialog({super.key});

  @override
  State<ConnectionsDialog> createState() => _ConnectionsDialogState();
}

class _ConnectionsDialogState extends State<ConnectionsDialog> {
  late final DriveSync _drive = context.read();
  late final _id = TextEditingController(text: _drive.googleClient.id);
  late final _secret = TextEditingController(text: _drive.googleClient.secret);
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _id.dispose();
    _secret.dispose();
    super.dispose();
  }

  Future<void> _signIn() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final client = GoogleClient(_id.text.trim(), _secret.text.trim());
      if (!client.isValid) {
        throw const SignInCancelled(
          'Die Client-ID endet auf .apps.googleusercontent.com',
        );
      }
      await _drive.setClient(client);
      await _drive.signIn(
        (url) => launchUrl(url, mode: LaunchMode.externalApplication),
      );
    } catch (error, stackTrace) {
      talker.warning('Google-Anmeldung', error, stackTrace);
      if (mounted) setState(() => _error = '$error');
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _confirmDeletion() async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Löschungen übernehmen?'),
        content: const Text(
          'Die fehlenden Notizen kommen dann auch auf der anderen Seite in den '
          'Papierkorb. Von dort kannst du sie zurückholen.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Nein'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('In den Papierkorb'),
          ),
        ],
      ),
    );
    if (sure == true) await _drive.syncNow(allowMassDeletion: true);
  }

  Widget _driveSection(DriveState state) {
    final signedIn =
        state.status != DriveStatus.signedOut &&
        state.status != DriveStatus.signInAgain;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(driveIcon(state)),
          title: Text(state.email ?? 'Google Drive'),
          subtitle: Text(
            signedIn
                ? '${driveLabel(state)}, zuletzt ${agoOf(state.lastSync)}'
                : driveLabel(state),
          ),
        ),
        if (state.message != null) Text(state.message!),
        const SizedBox(height: 8),
        if (signedIn)
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton(
                onPressed: state.status == DriveStatus.syncing
                    ? null
                    : _drive.syncNow,
                child: const Text('Jetzt abgleichen'),
              ),
              if (state.needsConfirmation)
                OutlinedButton(
                  onPressed: _confirmDeletion,
                  child: const Text('Löschungen übernehmen'),
                ),
              TextButton(
                onPressed: _drive.signOut,
                child: const Text('Abmelden'),
              ),
            ],
          )
        else ...[
          if (!GoogleClient.builtIn.isValid) ...[
            TextField(
              controller: _id,
              decoration: const InputDecoration(
                labelText: 'Google-Client-ID',
                helperText:
                    'Nur in Testversionen nötig, fertige Versionen bringen '
                    'sie mit',
              ),
            ),
            TextField(
              controller: _secret,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Clientschlüssel'),
            ),
            const SizedBox(height: 12),
          ],
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                _error!,
                style: TextStyle(color: ColorScheme.of(context).error),
              ),
            ),
          FilledButton.icon(
            onPressed: _busy ? null : _signIn,
            icon: const Icon(PhosphorIconsLight.googleLogo),
            label: Text(_busy ? 'Weiter im Browser …' : 'Mit Google anmelden'),
          ),
          const SizedBox(height: 8),
          Text(
            'Deine Notizbücher gehen direkt an dein eigenes Google Drive. '
            'Inkaro sieht dort nur Dateien, die es selbst angelegt hat oder '
            'die du damit öffnest.',
            style: TextTheme.of(context).bodySmall,
          ),
          const TextButton(
            onPressed: openPrivacyPolicy,
            child: Text('Datenschutz'),
          ),
        ],
      ],
    );
  }

  Widget _obsidianSection(ObsidianState state) {
    final obsidian = context.read<ObsidianSync>();
    Future<void> choose() async {
      final path = await SystemFileDialogs.getDirectoryPath();
      if (path != null) await obsidian.choose(path);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(PhosphorIconsLight.vault),
          title: Text(state.path ?? 'Obsidian'),
          subtitle: Text(
            state.path == null
                ? 'Deine Notizbücher erscheinen als PDF und Notiz im Ordner '
                      '„Inkaro“ deines Vaults.'
                : state.running
                ? 'Wird erneuert …'
                : state.message ?? 'Erneuert ${agoOf(state.lastUpdate)}',
          ),
        ),
        Wrap(
          spacing: 8,
          children: [
            if (state.path == null)
              FilledButton(
                onPressed: choose,
                child: const Text('Vault auswählen'),
              )
            else ...[
              FilledButton(
                onPressed: state.running ? null : obsidian.updateNow,
                child: const Text('Jetzt erneuern'),
              ),
              TextButton(onPressed: choose, child: const Text('Anderer Vault')),
              TextButton(
                onPressed: () => obsidian.choose(null),
                child: const Text('Trennen'),
              ),
            ],
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Abgleich und Verbindungen'),
    scrollable: true,
    content: SizedBox(
      width: 560,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          BlocBuilder<DriveSync, DriveState>(
            builder: (_, state) => _driveSection(state),
          ),
          if (ObsidianSync.isAvailable) ...[
            const Divider(height: 40),
            BlocBuilder<ObsidianSync, ObsidianState>(
              builder: (_, state) => _obsidianSection(state),
            ),
          ],
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Schließen'),
      ),
    ],
  );
}
