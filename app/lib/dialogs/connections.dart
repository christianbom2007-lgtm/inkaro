import 'package:butterfly/widgets/feel.dart';
import 'package:butterfly/widgets/motion.dart';

import 'dart:async';
import 'dart:io';

import 'package:butterfly/api/open.dart';
import 'package:butterfly/dialogs/share_link.dart';
import 'package:butterfly/services/drive_sync.dart';
import 'package:butterfly/services/google_auth.dart';
import 'package:butterfly/services/logger.dart';
import 'package:butterfly/services/obsidian_sync.dart';
import 'package:butterfly/services/note_shares.dart';
import 'package:butterfly/services/pdf_copies.dart';
import 'package:butterfly/services/vault_files.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:http/http.dart' show ClientException;
import 'package:lw_sysapi/lw_sysapi.dart' show SystemFileDialogs;
import 'package:material_ui/material_ui.dart';
import 'package:butterfly/widgets/symbol.dart';
import 'package:url_launcher/url_launcher.dart';

String agoOf(DateTime? time) {
  if (time == null) return 'noch nie';
  final past = DateTime.now().difference(time);
  if (past.inSeconds < 60) return 'gerade eben';
  if (past.inMinutes < 60) return 'vor ${past.inMinutes} Min.';
  if (past.inHours < 24) return 'vor ${past.inHours} Std.';
  return 'vor ${past.inDays} Tagen';
}

/// "Heute um 14:32" says more than how long ago it was, and stays right while
/// nobody looks.
String savedAt(DateTime? time, {DateTime? now}) {
  if (time == null) return 'noch nie';
  now ??= DateTime.now();
  String two(int value) => value.toString().padLeft(2, '0');
  final clock = '${two(time.hour)}:${two(time.minute)} Uhr';
  final days = DateUtils.dateOnly(now)
      .difference(DateUtils.dateOnly(time))
      .inHours;
  return switch ((days / 24).round()) {
    0 => 'heute, $clock',
    1 => 'gestern, $clock',
    _ => '${two(time.day)}.${two(time.month)}., $clock',
  };
}

String driveLabel(DriveState state) => switch (state.status) {
  DriveStatus.signedOut => 'Nur auf diesem Gerät',
  // Before the first look nobody knows.
  DriveStatus.idle =>
    state.lastSync == null ? 'Wird gleich abgeglichen' : 'Alles gesichert',
  DriveStatus.syncing => 'Wird abgeglichen …',
  DriveStatus.offline =>
    state.service == SyncTarget.folder
        ? 'Ordner nicht da, folgt automatisch'
        : 'Offline, folgt automatisch',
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

IconData serviceIcon(SyncTarget service) => switch (service) {
  SyncTarget.google => PhosphorIconsLight.googleLogo,
  SyncTarget.nextcloud => PhosphorIconsLight.cloud,
  SyncTarget.webdav => PhosphorIconsLight.hardDrives,
  SyncTarget.folder => PhosphorIconsLight.folder,
};

/// The address of the notes folder as people type it.
@visibleForTesting
Uri? serverAddress(String text, {bool notesFolder = false}) {
  text = text.trim();
  if (!text.contains('://')) text = 'https://$text';
  final url = Uri.tryParse(text);
  if (url == null || url.host.isEmpty) return null;
  final path = url.pathSegments.where((e) => e.isNotEmpty).toList();
  // The notes get a folder of their own on the server.
  if (notesFolder && path.lastOrNull != 'Inkaro') path.add('Inkaro');
  return Uri(
    scheme: url.scheme,
    host: url.host,
    port: url.hasPort ? url.port : null,
    pathSegments: path,
  );
}

/// The sync of the notes and Obsidian in one place.
class ConnectionsDialog extends StatefulWidget {
  const ConnectionsDialog({super.key});

  @override
  State<ConnectionsDialog> createState() => _ConnectionsDialogState();
}

class _ConnectionsDialogState extends State<ConnectionsDialog> {
  late final DriveSync _drive = context.read();
  late final _id = TextEditingController(text: _drive.googleClient.id);
  late final _secret = TextEditingController(text: _drive.googleClient.secret);
  late SyncTarget _service = _drive.state.service;
  final _server = TextEditingController(),
      _user = TextEditingController(),
      _password = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _cancel();
    _id.dispose();
    _secret.dispose();
    _server.dispose();
    _user.dispose();
    _password.dispose();
    super.dispose();
  }

  /// Runs one way of connecting and shows in words what went wrong.
  Future<void> _connect(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
      _password.clear();
    } catch (error, stackTrace) {
      talker.warning('Verbinden mit ${_service.label}', error, stackTrace);
      if (mounted) {
        setState(
          () => _error = switch (error) {
            HttpException e => e.message,
            FileSystemException e => e.message,
            SocketException() || TimeoutException() || ClientException() =>
              'Der Server ist nicht erreichbar. Stimmt die Adresse?',
            HandshakeException() =>
              'Der Server hat kein gültiges Sicherheitszertifikat.',
            _ => '$error',
          },
        );
      }
    }
    _stop = null;
    _page = null;
    if (mounted) setState(() => _busy = false);
  }

  /// The page that is open in the browser, and the way to stop waiting for it.
  Uri? _page;
  Completer<void>? _stop;

  Future<bool> _open(Uri url) {
    if (mounted) setState(() => _page = url);
    return launchUrl(url, mode: LaunchMode.externalApplication);
  }

  void _cancel() {
    if (_stop?.isCompleted == false) _stop?.complete();
  }

  Uri _address({bool notesFolder = false}) =>
      serverAddress(_server.text, notesFolder: notesFolder) ??
      (throw const HttpException('Bitte die Adresse des Servers eintragen.'));

  Future<void> _signIn() => _connect(() async {
    final client = GoogleClient(_id.text.trim(), _secret.text.trim());
    if (!client.isValid) {
      throw const SignInCancelled(
        'Die Client-ID endet auf .apps.googleusercontent.com',
      );
    }
    await _drive.setClient(client);
    await _drive.signIn(_open, cancelled: (_stop = Completer()).future);
  });

  Future<void> _signInNextcloud() => _connect(() {
    final stop = _stop = Completer();
    return _drive.signInNextcloud(
      _address(),
      _open,
      cancelled: () => !mounted || stop.isCompleted,
    );
  });

  Future<void> _connectServer() => _connect(
    () => _drive.connectServer(
      _address(notesFolder: true),
      _user.text.trim(),
      _password.text,
    ),
  );

  Future<void> _chooseFolder() async {
    final path = await SystemFileDialogs.getDirectoryPath();
    if (path != null) {
      await _connect(() => _drive.connectFolder(Directory(path)));
    }
  }

  Future<void> _confirmDeletion() async {
    final sure = await openDialog<bool>(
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

  bool _checking = false;
  BackupCheck? _check;
  String? _checkProblem;

  Future<void> _checkBackup() async {
    setState(() {
      _checking = true;
      _check = _checkProblem = null;
    });
    BackupCheck? check;
    String? problem;
    try {
      check = await _drive.checkBackup();
      if (check == null) problem = 'Der Abgleich läuft gerade noch.';
    } catch (error, stackTrace) {
      talker.warning('Sicherung testen', error, stackTrace);
      problem = 'Die Sicherung ist gerade nicht erreichbar.';
    }
    if (!mounted) return;
    setState(() {
      _checking = false;
      _check = check;
      _checkProblem = problem;
    });
  }

  Widget _checkResult(DriveState state) {
    final check = _check, problem = _checkProblem;
    final colors = ColorScheme.of(context);
    final good = check?.isGood ?? false;
    return AnimatedSize(
      duration: motion(context, 200),
      curve: Curves.easeOutCubic,
      alignment: Alignment.topLeft,
      child: check == null && problem == null
          ? const SizedBox(width: double.infinity)
          : ListTile(
              contentPadding: const EdgeInsets.only(top: 8),
              leading: PhosphorIcon(
                good
                    ? PhosphorIconsLight.checkCircle
                    : PhosphorIconsLight.warningCircle,
                color: good ? colors.primary : colors.error,
              ),
              title: Text(
                check == null
                    ? problem!
                    : check.missing.isNotEmpty
                    ? '${check.safe} von ${check.notes} Dateien sind gesichert'
                    : check.broken.isNotEmpty
                    ? 'Nicht jede Sicherung lässt sich öffnen'
                    : 'Alle ${check.notes} Dateien sind gesichert',
              ),
              subtitle: Text(
                [
                  if (check == null)
                    'Deine Notizen auf diesem Gerät sind davon nicht berührt.',
                  if (check case BackupCheck(:final tried)
                      when tried.isNotEmpty && good)
                    'Zur Probe heruntergeladen und geöffnet: '
                        '${tried.map((e) => e.split('/').last).join(', ')}.',
                  if (check != null && check.missing.isNotEmpty)
                    'Es fehlen noch: ${check.missing.take(8).join(', ')}'
                        '${check.missing.length > 8 ? ' und weitere' : ''}.',
                  if (check != null && check.broken.isNotEmpty)
                    'Betroffen: ${check.broken.join(', ')}. Auf diesem Gerät '
                        'sind sie noch da.',
                ].join('\n'),
              ),
            ),
    );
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
          leading: PhosphorIcon(driveIcon(state)),
          title: Text(state.email ?? 'Abgleich'),
          subtitle: Text(
            signedIn
                ? '${driveLabel(state)} (${state.service.label}, '
                      '${savedAt(state.lastSync)})'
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
              OutlinedButton.icon(
                onPressed: _checking || state.status == DriveStatus.syncing
                    ? null
                    : _checkBackup,
                icon: _checking
                    ? const SizedBox.square(
                        dimension: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const PhosphorIcon(PhosphorIconsLight.shieldCheck),
                label: const Text('Sicherung testen'),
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
          ),
        if (signedIn) _checkResult(state),
        if (signedIn && state.service == SyncTarget.google)
          BlocBuilder<PdfCopies, PdfCopiesState>(
            builder: (context, pdfs) => SwitchListTile(
              contentPadding: const EdgeInsets.only(top: 12),
              title: const Text('Lesbar in Drive ablegen (PDF und Text)'),
              subtitle: Text(
                !pdfs.on
                    ? 'Zum Lesen auf jedem Gerät und für KI-Programme, auch '
                          'ohne Inkaro. Liegt im Ordner „Inkaro PDF“ und '
                          'gehört nur dir.'
                    : pdfs.running
                    ? 'Wird erneuert …'
                    : pdfs.message ??
                          (pdfs.lastUpdate == null
                              ? 'Startet nach dem nächsten Abgleich.'
                              : 'Erneuert ${agoOf(pdfs.lastUpdate)}. Änderungen '
                                    'dort kommen nicht zurück ins Notizbuch.'),
              ),
              value: pdfs.on,
              onChanged: context.read<PdfCopies>().turn,
            ),
          ),
        if (signedIn && state.service == SyncTarget.google)
          BlocBuilder<NoteShares, Map<String, SharedPlace>>(
            builder: (context, shared) => ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Geteilte Notizbücher'),
              subtitle: Text(
                shared.isEmpty
                    ? 'Zeigt, was andere über einen Link öffnen können.'
                    : '${shared.length == 1 ? 'Ein Link ist' : '${shared.length} Links sind'} '
                          'offen, auch nach dem Abmelden. Hier beendest du '
                          'das Teilen.',
              ),
              trailing: const PhosphorIcon(PhosphorIconsLight.caretRight),
              onTap: () => showShareLinkDialog(context),
            ),
          ),
        if (!signedIn) ...[
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final service in SyncTarget.values)
                // Android gives apps no lasting way into any folder.
                if (service != SyncTarget.folder || ObsidianSync.isComputer)
                  ChoiceChip(
                    avatar: PhosphorIcon(serviceIcon(service)),
                    showCheckmark: false,
                    label: Text(service.label),
                    selected: service == _service,
                    onSelected: _busy
                        ? null
                        : (_) => setState(() {
                            _service = service;
                            _error = null;
                          }),
                  ),
            ],
          ),
          const SizedBox(height: 16),
          ..._form(),
          const TextButton(
            onPressed: openPrivacyPolicy,
            child: Text('Datenschutz'),
          ),
        ],
      ],
    );
  }

  List<Widget> _form() {
    final (fields, action, icon, label, hint) = switch (_service) {
      SyncTarget.google => (
        [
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
        ],
        _signIn,
        PhosphorIconsLight.googleLogo,
        _busy ? 'Weiter im Browser …' : 'Mit Google anmelden',
        'Deine Notizbücher gehen direkt an dein eigenes Google Drive. '
            'Inkaro sieht dort nur Dateien, die es selbst angelegt hat oder '
            'die du damit öffnest.\n\n'
            'Wichtig: Google fragt mit einem leeren Kästchen nach dem Zugriff '
            'auf Drive. Setze dort das Häkchen und geh danach zurück zu '
            'Inkaro. Warnt Google, dass die App nicht überprüft ist: '
            '„Erweitert“, dann „Weiter zu Inkaro“.',
      ),
      SyncTarget.nextcloud => (
        [_field(_server, 'Adresse', hint: 'cloud.beispiel.de')],
        _signInNextcloud,
        PhosphorIconsLight.cloud,
        _busy ? 'Weiter im Browser …' : 'Im Browser anmelden',
        'Du meldest dich bei deiner Nextcloud an und erlaubst Inkaro den '
            'Zugriff. Die Notizbücher liegen dort im Ordner „Inkaro“.',
      ),
      SyncTarget.webdav => (
        [
          _field(
            _server,
            'Adresse des Ordners',
            hint: 'https://server.beispiel.de/dav/Notizen',
          ),
          _field(_user, 'Benutzername'),
          _field(_password, 'Passwort', secret: true),
        ],
        _connectServer,
        PhosphorIconsLight.plugsConnected,
        _busy ? 'Wird geprüft …' : 'Verbinden',
        'Für ownCloud, viele NAS-Geräte und andere Speicher. Inkaro legt dort '
            'den Ordner „Inkaro“ an und prüft zuerst, ob der Server '
            'gleichzeitige Änderungen auseinanderhält.',
      ),
      SyncTarget.folder => (
        const <Widget>[],
        _chooseFolder,
        PhosphorIconsLight.folderOpen,
        _busy ? 'Wird geprüft …' : 'Ordner auswählen',
        'Ein USB-Stick, ein Laufwerk im Heimnetz oder der Ordner von OneDrive '
            'oder Dropbox. Inkaro legt darin den Ordner „Inkaro“ an. Ist der '
            'Stick abgezogen, wartet der Abgleich.',
      ),
    };
    return [
      ...fields,
      if (_error != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(
            _error!,
            style: TextStyle(color: ColorScheme.of(context).error),
          ),
        ),
      FilledButton.icon(
        onPressed: _busy ? null : action,
        icon: PhosphorIcon(icon),
        label: Text(label),
      ),
      if (_busy && defaultTargetPlatform == TargetPlatform.android)
        const Padding(
          padding: EdgeInsets.only(top: 8),
          child: Text(
            'Fertig im Browser, aber die Seite lädt weiter? Geh einfach '
            'zurück zu Inkaro, dann läuft die Anmeldung zu Ende.',
          ),
        ),
      if (_page case final page? when _busy)
        Wrap(
          alignment: WrapAlignment.center,
          children: [
            TextButton(
              onPressed: () => _open(page),
              child: const Text('Seite noch einmal öffnen'),
            ),
            TextButton(onPressed: _cancel, child: const Text('Abbrechen')),
          ],
        ),
      const SizedBox(height: 8),
      Text(hint, style: TextTheme.of(context).bodySmall),
    ];
  }

  Widget _field(
    TextEditingController controller,
    String label, {
    String? hint,
    bool secret = false,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextField(
      controller: controller,
      obscureText: secret,
      autocorrect: false,
      enableSuggestions: false,
      decoration: InputDecoration(labelText: label, hintText: hint),
    ),
  );

  Widget _obsidianSection(ObsidianState state) {
    final obsidian = context.read<ObsidianSync>();
    Future<void> choose() async {
      final path = await ObsidianSync.pick();
      if (path != null) await obsidian.choose(path);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const PhosphorIcon(PhosphorIconsLight.vault),
          title: Text(state.path == null ? 'Obsidian' : vaultName(state.path!)),
          subtitle: Text(
            state.path == null
                ? 'Deine Notizbücher erscheinen als PDF und Notiz im Ordner '
                      '„Inkaro“ deines Vaults, dazu die Landkarte als '
                      'Canvas, deine Karteikarten und Begriffe.'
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
