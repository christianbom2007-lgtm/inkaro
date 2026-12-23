import 'dart:async';

import 'package:butterfly/services/drive_sync.dart';
import 'package:butterfly/services/google_auth.dart';
import 'package:butterfly/services/google_calendar.dart';
import 'package:butterfly/services/google_tasks.dart';
import 'package:butterfly/services/logger.dart';
import 'package:butterfly/widgets/google_hint.dart';
import 'package:butterfly/widgets/symbol.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:notiz_sync/notiz_sync.dart';
import 'package:url_launcher/url_launcher.dart';

/// Signs in for the calendar and shows how far that is.
class GoogleConnect extends StatefulWidget {
  final String label;

  /// Less eye-catching, where something else matters more.
  final bool quiet;
  const GoogleConnect({
    super.key,
    this.label = 'Mit Google verbinden',
    this.quiet = false,
  });

  @override
  State<GoogleConnect> createState() => _GoogleConnectState();
}

class _GoogleConnectState extends State<GoogleConnect> {
  /// Stops waiting for the page that is open in the browser.
  Completer<void>? _stop;

  void _stopWaiting() {
    if (_stop?.isCompleted == false) _stop?.complete();
  }

  @override
  void dispose() {
    _stopWaiting();
    super.dispose();
  }

  void _say(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _connect() async {
    final calendar = context.read<GoogleCalendar>();
    if (!context.read<DriveSync>().googleClient.isValid) {
      return _say('Diese Testversion kennt Google noch nicht.');
    }
    final stop = _stop = Completer();
    setState(() {});
    try {
      final missing = await connectGoogle(
        tasks: context.read<GoogleTasks>(),
        calendar: calendar,
        open: (url) => launchUrl(url, mode: LaunchMode.externalApplication),
        cancelled: stop.future,
      );
      if (missing != null) _say(missing);
    } on SignInCancelled catch (error) {
      _say('$error');
    } catch (error, stackTrace) {
      talker.warning('Google Kalender', error, stackTrace);
      _say(
        error is RemoteUnavailableException
            ? error.message
            : 'Die Anmeldung hat nicht geklappt.',
      );
    }
    _stop = null;
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    if (_stop == null) {
      const icon = PhosphorIcon(PhosphorIconsLight.plugsConnected);
      final label = Text(widget.label);
      return Align(
        alignment: AlignmentDirectional.centerStart,
        heightFactor: 1,
        child: widget.quiet
            ? TextButton.icon(onPressed: _connect, icon: icon, label: label)
            : FilledButton.icon(onPressed: _connect, icon: icon, label: label),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            const SizedBox.square(
              dimension: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            const SizedBox(width: 12),
            const Expanded(child: Text('Warte auf die Anmeldung im Browser')),
            TextButton(onPressed: _stopWaiting, child: const Text('Abbrechen')),
          ],
        ),
        const SizedBox(height: 8),
        const GoogleWarningHint(),
      ],
    );
  }
}
