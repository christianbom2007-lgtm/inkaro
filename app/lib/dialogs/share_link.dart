import 'dart:async';
import 'dart:io';

import 'package:butterfly/bloc/document_bloc.dart';
import 'package:butterfly/dialogs/connections.dart';
import 'package:butterfly/services/drive_sync.dart';
import 'package:butterfly/services/logger.dart';
import 'package:butterfly/services/note_shares.dart';
import 'package:butterfly/widgets/feel.dart';
import 'package:butterfly/widgets/qr_picture.dart';
import 'package:butterfly/widgets/symbol.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:notiz_sync/notiz_sync.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

/// Shares the notebook at [path] with a link. Without one it lists everything
/// that is shared.
Future<void> showShareLinkDialog(BuildContext context, [String? path]) =>
    openDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => ShareLinkDialog(path: path),
    );

/// The same for the open notebook, with everything written so far.
Future<void> shareOpenNote(BuildContext context) async {
  final bloc = context.read<DocumentBloc>();
  final messenger = ScaffoldMessenger.of(context);
  await bloc.save();
  final location = bloc.editorController.saveCubit.state.location;
  if (location.isRemote || location.absolute || location.path.isEmpty) {
    messenger.showSnackBar(
      const SnackBar(
        content: Text('Teilen geht mit Notizbüchern, die in Inkaro liegen.'),
      ),
    );
    return;
  }
  if (context.mounted) await showShareLinkDialog(context, location.path);
}

class ShareLinkDialog extends StatefulWidget {
  final String? path;
  const ShareLinkDialog({super.key, this.path});

  @override
  State<ShareLinkDialog> createState() => _ShareLinkDialogState();
}

class _ShareLinkDialogState extends State<ShareLinkDialog> {
  late final NoteShares _shares = context.read();
  late final StreamSubscription<DriveState> _drive;
  late final String? _path = switch (widget.path) {
    final path? => NoteShares.clean(path),
    null => null,
  };

  /// Null until Drive has answered.
  List<SharedNote>? _all;
  String? _message;

  /// What is being done, and how far it is. Nothing can be tapped meanwhile.
  String? _busy;
  double? _progress;
  bool _canCancel = false, _cancelled = false;

  bool get _connected {
    final state = context.read<DriveSync>().state;
    return state.service == SyncTarget.google &&
        state.status != DriveStatus.signedOut &&
        state.status != DriveStatus.signInAgain;
  }

  @override
  void initState() {
    super.initState();
    var connected = _connected;
    _drive = context.read<DriveSync>().stream.listen((_) {
      if (!mounted || connected == _connected) return;
      connected = _connected;
      setState(() => _all = null);
      if (connected) unawaited(_load());
    });
    if (connected) unawaited(_load());
  }

  @override
  void dispose() {
    _drive.cancel();
    super.dispose();
  }

  static String _wordsFor(Object error) => switch (error) {
    ShareProblem(:final message) => message,
    RemoteUnavailableException() =>
      'Google Drive ist gerade nicht erreichbar. Prüfe die '
          'Internetverbindung.',
    RemoteAuthException() => 'Bitte melde dich neu bei Google an.',
    HttpException(:final message) => message,
    _ => 'Das hat nicht geklappt. Einzelheiten stehen im Fehlerprotokoll.',
  };

  Future<void> _load() async {
    try {
      final all = await _shares.load();
      if (mounted) setState(() => _all = all);
    } catch (error, stackTrace) {
      talker.warning('Geteilte Notizbücher', error, stackTrace);
      if (mounted) setState(() => _message ??= _wordsFor(error));
    }
  }

  Future<void> _do(
    String what,
    Future<void> Function() action, {
    bool canCancel = false,
  }) async {
    setState(() {
      _busy = what;
      _progress = null;
      _message = null;
      _canCancel = canCancel;
      _cancelled = false;
    });
    try {
      await action();
    } on ShareCancelled {
      // As wished.
    } catch (error, stackTrace) {
      talker.warning('Teilen', error, stackTrace);
      _message = _wordsFor(error);
    }
    // What Drive says counts, whatever happened.
    if (mounted) await _load();
    if (mounted) setState(() => _busy = null);
  }

  void _drawn(double done) {
    if (mounted) setState(() => _progress = done >= 1 ? null : done);
  }

  Future<void> _share() => _do(
    'Der Link wird vorbereitet …',
    () => _shares.share(
      _path!,
      onProgress: _drawn,
      cancelled: () => _cancelled || !mounted,
    ),
    canCancel: true,
  );

  Future<void> _update(SharedNote note) => _do(
    'Der neue Stand wird hochgeladen …',
    () => _shares.update(
      note,
      onProgress: _drawn,
      cancelled: () => _cancelled || !mounted,
    ),
    canCancel: true,
  );

  Future<void> _stop(SharedNote note) async {
    final sure = await openDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Teilen beenden?'),
        content: Text(
          'Der Link zu „${note.title}“ geht danach für niemanden mehr, auch '
          'später nicht. Dein Notizbuch bleibt, wie es ist. Wer das PDF schon '
          'heruntergeladen hat, behält es.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Abbrechen'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Beenden'),
          ),
        ],
      ),
    );
    if (sure == true && mounted) {
      await _do('Das Teilen wird beendet …', () => _shares.stop(note.link));
    }
  }

  void _showCode(SharedNote note) {
    final bars = qrBarsOf('${note.link.link}');
    if (bars == null) return;
    openDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(note.title),
        content: SizedBox(
          width: 320,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: 16,
            children: [
              QrPicture(bars, label: 'QR-Code des Links', size: 280),
              const Text(
                'Mit der Kamera eines Handys lesen. Das Notizbuch öffnet sich '
                'im Browser.',
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Schließen'),
          ),
        ],
      ),
    );
  }

  Widget _line(IconData icon, String text) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 12,
      children: [
        PhosphorIcon(icon, size: 20),
        Expanded(child: Text(text)),
      ],
    ),
  );

  Widget _signIn() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      const Text(
        'Zum Teilen legt Inkaro das Notizbuch als PDF in dein eigenes Google '
        'Drive. Dafür muss der Abgleich mit Google Drive verbunden sein.',
      ),
      const SizedBox(height: 16),
      FilledButton.icon(
        onPressed: () => openDialog<void>(
          context: context,
          builder: (_) => const ConnectionsDialog(),
        ),
        icon: const PhosphorIcon(PhosphorIconsLight.googleLogo),
        label: const Text('Google Drive verbinden'),
      ),
    ],
  );

  Widget _offer() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      _line(
        PhosphorIconsLight.globe,
        'Jeder, der den Link hat, kann das ganze Notizbuch ansehen und '
        'herunterladen. Auch ohne Inkaro und ohne Google-Konto. Wer den Link '
        'bekommt, kann ihn weitergeben.',
      ),
      _line(
        PhosphorIconsLight.lock,
        'Ändern kann es niemand. Deine anderen Notizbücher bleiben privat.',
      ),
      _line(
        PhosphorIconsLight.camera,
        'Geteilt wird der Stand von jetzt. Was du später schreibst, sehen die '
        'anderen erst, wenn du hier auf „Aktualisieren“ tippst.',
      ),
      const SizedBox(height: 4),
      FilledButton.icon(
        onPressed: _busy == null ? _share : null,
        icon: const PhosphorIcon(PhosphorIconsLight.link),
        label: const Text('Link erstellen'),
      ),
    ],
  );

  Widget _shared(SharedNote note) {
    final colors = ColorScheme.of(context);
    final link = '${note.link.link}';
    final free = _busy == null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(16, 4, 4, 4),
          decoration: BoxDecoration(
            color: colors.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(link, maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
              IconButton(
                tooltip: 'Im Browser ansehen',
                onPressed: () => launchUrl(
                  note.link.link,
                  mode: LaunchMode.externalApplication,
                ),
                icon: const PhosphorIcon(PhosphorIconsLight.arrowSquareOut),
              ),
              IconButton(
                tooltip: 'QR-Code zeigen',
                onPressed: () => _showCode(note),
                icon: const PhosphorIcon(PhosphorIconsLight.qrCode),
              ),
              CopyButton(
                tooltip: 'Link kopieren',
                onCopy: () => Clipboard.setData(ClipboardData(text: link)),
                icon: const PhosphorIcon(PhosphorIconsLight.copy),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        _line(
          PhosphorIconsLight.globe,
          'Jeder mit diesem Link kann das Notizbuch ansehen und '
          'herunterladen, aber nicht ändern.',
        ),
        _line(
          note.newer
              ? PhosphorIconsLight.clockClockwise
              : PhosphorIconsLight.checkCircle,
          'Die anderen sehen den Stand von ${savedAt(note.link.updated?.toLocal())}.'
          '${note.newer ? ' Dein Notizbuch wurde seitdem geändert.' : ''}',
        ),
        const SizedBox(height: 4),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (defaultTargetPlatform == TargetPlatform.android)
              FilledButton.icon(
                onPressed: () => SharePlus.instance.share(
                  ShareParams(text: link, subject: note.title),
                ),
                icon: const PhosphorIcon(PhosphorIconsLight.shareNetwork),
                label: const Text('Link senden'),
              ),
            if (note.newer)
              FilledButton.tonalIcon(
                onPressed: free ? () => _update(note) : null,
                icon: const PhosphorIcon(PhosphorIconsLight.arrowsClockwise),
                label: const Text('Aktualisieren'),
              ),
            OutlinedButton.icon(
              onPressed: free ? () => _stop(note) : null,
              icon: const PhosphorIcon(PhosphorIconsLight.linkBreak),
              label: const Text('Teilen beenden'),
            ),
          ],
        ),
      ],
    );
  }

  /// The others in short.
  Widget _row(SharedNote note) => ListTile(
    contentPadding: EdgeInsets.zero,
    leading: PhosphorIcon(
      note.link.open ? PhosphorIconsLight.globe : PhosphorIconsLight.lock,
    ),
    title: Text(note.title),
    subtitle: Text(
      [
        note.link.open
            ? 'Offen für jeden mit dem Link'
            : 'Der Link ist in Google Drive gesperrt',
        if (note.path == null) 'Notizbuch nicht mehr auf diesem Gerät',
        'Stand von ${savedAt(note.link.updated?.toLocal())}',
      ].join('\n'),
    ),
    trailing: IconButton(
      tooltip: 'Teilen beenden',
      onPressed: _busy == null ? () => _stop(note) : null,
      icon: const PhosphorIcon(PhosphorIconsLight.linkBreak),
    ),
  );

  Widget _content() {
    final all = _all;
    if (all == null) {
      return _message == null
          ? const SizedBox(height: 120, child: Loading())
          : const SizedBox.shrink();
    }
    final own = _path == null
        ? null
        : all.where((e) => e.path == _path && e.link.open).firstOrNull;
    final others = [
      for (final note in all)
        if (note != own) note,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (_path != null) own == null ? _offer() : _shared(own),
        if (_path == null && others.isEmpty)
          const Text(
            'Zurzeit ist nichts geteilt. Im Menü eines Notizbuchs geht das '
            'mit „Als Link teilen“.',
          ),
        if (others.isNotEmpty) ...[
          if (_path != null) ...[
            const Divider(height: 40),
            Text('Außerdem geteilt', style: TextTheme.of(context).titleMedium),
          ],
          for (final note in others) _row(note),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final busy = _busy, path = _path;
    return PopScope(
      canPop: busy == null,
      child: AlertDialog(
        title: Text(
          path == null
              ? 'Geteilte Notizbücher'
              : '„${NoteShares.titleOf(path)}“ teilen',
        ),
        scrollable: true,
        content: SizedBox(
          width: 520,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              _connected ? _content() : _signIn(),
              if (busy != null) ...[
                const SizedBox(height: 20),
                Text(busy),
                const SizedBox(height: 8),
                LinearProgressIndicator(value: _progress),
              ],
              if (_message case final message?) ...[
                const SizedBox(height: 16),
                Text(
                  message,
                  style: TextStyle(color: ColorScheme.of(context).error),
                ),
              ],
            ],
          ),
        ),
        actions: [
          if (busy != null && _canCancel)
            TextButton(
              onPressed: _cancelled
                  ? null
                  : () => setState(() => _cancelled = true),
              child: const Text('Abbrechen'),
            )
          else ...[
            if (_connected && _all == null && _message != null)
              TextButton(
                onPressed: () {
                  setState(() => _message = null);
                  unawaited(_load());
                },
                child: const Text('Noch einmal versuchen'),
              ),
            TextButton(
              onPressed: busy == null ? () => Navigator.pop(context) : null,
              child: const Text('Schließen'),
            ),
          ],
        ],
      ),
    );
  }
}
