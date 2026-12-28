import 'dart:async';

import 'package:butterfly/api/file_system.dart';
import 'package:butterfly/api/system_information.dart';
import 'package:butterfly/cubits/settings.dart';
import 'package:butterfly/services/drive_sync.dart';
import 'package:butterfly/services/logger.dart';
import 'package:butterfly/services/problem_report.dart';
import 'package:butterfly/src/generated/i18n/app_localizations.dart';
import 'package:butterfly/views/note_links.dart';
import 'package:butterfly/widgets/feel.dart';
import 'package:butterfly/widgets/symbol.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

class ReportBugButton extends StatelessWidget {
  final String? message;
  final StackTrace? stackTrace;

  const ReportBugButton({super.key, this.message, this.stackTrace});

  @override
  Widget build(BuildContext context) => OutlinedButton(
    onPressed: () =>
        showBugReportDialog(context, message: message, stackTrace: stackTrace),
    child: Text(AppLocalizations.of(context).report),
  );
}

/// Errors can happen before all parts of the app are there.
T? _maybeRead<T>(BuildContext context) {
  try {
    return context.read<T>();
  } catch (_) {
    return null;
  }
}

/// How the app is set up, without anything that belongs to a person.
List<String> _describeState(BuildContext context, int? notes) {
  final media = MediaQuery.of(context);
  final settings = _maybeRead<SettingsCubit>(context)?.state;
  final sync = _maybeRead<DriveSync>(context)?.state;
  return [
    'Fenster: ${media.size.width.round()} × ${media.size.height.round()}, '
        'Pixeldichte ${media.devicePixelRatio.toStringAsFixed(2)}, '
        'Schriftgröße ${media.textScaler.scale(100).round()} %',
    'Sprache: ${Localizations.localeOf(context).toLanguageTag()}, '
        '${Theme.of(context).brightness == Brightness.dark ? 'dunkel' : 'hell'}',
    if (settings != null) ...[
      'Stufe: ${settings.showsEverything ? 'Alles' : 'Einfach'}',
      'Schalter: ${settings.flags.isEmpty ? 'keine' : (settings.flags.toList()..sort()).join(', ')}',
    ],
    if (sync != null)
      'Abgleich: ${sync.status == DriveStatus.signedOut ? 'aus' : '${sync.service.label}, ${switch (sync.status) {
              DriveStatus.signedOut => 'aus',
              DriveStatus.idle => 'in Ordnung',
              DriveStatus.syncing => 'läuft',
              DriveStatus.offline => 'offline',
              DriveStatus.signInAgain => 'Anmeldung abgelaufen',
              DriveStatus.problem => 'Problem',
            }}'}',
    if (notes != null) 'Notizbücher: $notes',
  ];
}

/// Puts everything together that helps to find a mistake. Nothing is sent
/// unless somebody does it.
Future<void> showBugReportDialog(
  BuildContext context, {
  String? message,
  StackTrace? stackTrace,
}) async {
  final system = _maybeRead<ButterflyFileSystem>(context);
  final info = await SystemInformation.read();
  List<String>? notes;
  try {
    notes = system == null
        ? null
        : await noteFiles(system.buildDocumentSystem());
  } catch (_) {
    // The report is needed most when something does not work.
  }
  // Without their names nothing could take them out of the messages.
  final cleaner = ReportCleaner(notes ?? const []);
  final logs = describeLogs(await recentLogs(), cleaner);
  if (!context.mounted) return;
  final report = buildReport(
    time: DateTime.now(),
    system: info.text,
    state: _describeState(context, notes?.length),
    message: message,
    stackTrace: stackTrace,
    logs: logs,
    cleaner: cleaner,
  );
  await openDialog<void>(
    context: context,
    builder: (_) => ProblemReportDialog(report: report),
  );
}

class ProblemReportDialog extends StatefulWidget {
  final String report;
  const ProblemReportDialog({super.key, required this.report});

  @override
  State<ProblemReportDialog> createState() => _ProblemReportDialogState();
}

class _ProblemReportDialogState extends State<ProblemReportDialog> {
  final _comment = TextEditingController();
  bool _copied = false;
  Timer? _timer;

  @override
  void dispose() {
    _timer?.cancel();
    _comment.dispose();
    super.dispose();
  }

  Future<void> _copy() async {
    final comment = _comment.text.trim();
    await Clipboard.setData(
      ClipboardData(
        text: [if (comment.isNotEmpty) comment, widget.report].join('\n\n'),
      ),
    );
    if (!mounted) return;
    setState(() => _copied = true);
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 1600), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  Future<void> _openGitHub() async {
    try {
      await launchUrl(
        bugReportUri(widget.report, comment: _comment.text),
        mode: .externalApplication,
      );
    } catch (error, stackTrace) {
      talker.error('GitHub öffnen', error, stackTrace);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = ColorScheme.of(context);
    return AlertDialog(
      scrollable: true,
      title: const Text('Problembericht'),
      content: SizedBox(
        width: 560,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 16,
          children: [
            const Text(
              'Der Bericht ist fertig. Inhalte und Namen deiner Notizen, dein '
              'Konto und Adressen sind herausgenommen. Er bleibt auf diesem '
              'Gerät, bis du ihn weitergibst.',
            ),
            TextField(
              controller: _comment,
              minLines: 2,
              maxLines: 5,
              decoration: const InputDecoration(
                labelText: 'Was ist passiert? (freiwillig)',
                border: OutlineInputBorder(),
              ),
            ),
            Container(
              height: 240,
              decoration: BoxDecoration(
                color: colors.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(12),
              ),
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(12),
                child: SelectableText(
                  widget.report,
                  style: TextTheme.of(context).bodySmall,
                ),
              ),
            ),
            Text(
              'Auf GitHub ist alles öffentlich. Lies den Bericht vorher durch.',
              style: TextTheme.of(context).bodySmall,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Schließen'),
        ),
        TextButton(
          onPressed: _openGitHub,
          child: const Text('Auf GitHub melden'),
        ),
        FilledButton.icon(
          onPressed: _copy,
          icon: PhosphorIcon(
            _copied ? PhosphorIconsLight.check : PhosphorIconsLight.copy,
          ),
          label: Text(_copied ? 'Kopiert' : 'Bericht kopieren'),
        ),
      ],
    );
  }
}
