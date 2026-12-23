import 'dart:async';
import 'dart:convert';

import 'package:butterfly/dialogs/event.dart';
import 'package:butterfly/services/drive_sync.dart';
import 'package:butterfly/services/google_calendar.dart';
import 'package:butterfly/services/google_auth.dart';
import 'package:butterfly/services/google_mirror.dart';
import 'package:butterfly/services/ics.dart';
import 'package:butterfly/services/logger.dart';
import 'package:butterfly/services/other_calendars.dart';
import 'package:butterfly/services/own_events.dart';
import 'package:butterfly/widgets/feel.dart';
import 'package:butterfly/widgets/google_connect.dart';
import 'package:butterfly/widgets/google_hint.dart';
import 'package:butterfly/widgets/motion.dart';
import 'package:butterfly/widgets/symbol.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:lw_sysapi/lw_sysapi.dart' show SystemFileDialogs, exportFile;
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

/// Which calendars are shown, and where others come from.
Future<void> manageCalendars(BuildContext context) =>
    openDialog<void>(context: context, builder: (_) => const _Calendars());

class _Calendars extends StatefulWidget {
  const _Calendars();

  @override
  State<_Calendars> createState() => _CalendarsState();
}

class _CalendarsState extends State<_Calendars> {
  final _link = TextEditingController();
  bool _busy = false, _asksLink = false;
  String? _message;

  /// Stops waiting for the page that is open in the browser.
  Completer<void>? _stop;

  @override
  void dispose() {
    if (_stop?.isCompleted == false) _stop?.complete();
    _link.dispose();
    super.dispose();
  }

  Future<void> _run(Future<String?> Function() action) async {
    setState(() {
      _busy = true;
      _message = null;
    });
    String? message;
    try {
      message = await action();
    } catch (error, stackTrace) {
      talker.warning('Kalender', error, stackTrace);
      message = 'Das hat nicht geklappt.';
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _message = message;
    });
  }

  Future<void> _addLink() => _run(() async {
    final problem = await context.read<OtherCalendars>().addLink(_link.text);
    if (problem == null && mounted) {
      _link.clear();
      _asksLink = false;
    }
    return problem;
  });

  Future<void> _addFile() => _run(() async {
    final others = context.read<OtherCalendars>();
    final file = await SystemFileDialogs.pickFile(extensions: ['ics']);
    if (file == null) return null;
    return others.addFile(
      await file.readAsBytes(),
      file.name.replaceAll(RegExp(r'\.ics$', caseSensitive: false), ''),
    );
  });

  Future<void> _export() => _run(() async {
    final text = writeIcs(
      context.read<OwnEvents>().state.events,
      DateTime.now(),
    );
    await exportFile(
      context: context,
      bytes: utf8.encode(text),
      fileName: 'Inkaro Termine',
      fileExtension: 'ics',
      mimeType: 'text/calendar',
      uniformTypeIdentifier: 'com.apple.ical.ics',
      share: false,
      label: 'Termine speichern',
    );
    return null;
  });

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (mounted) _link.text = data?.text?.trim() ?? '';
  }

  Future<void> _turnMirror(bool on) async {
    final mirror = context.read<GoogleMirror>();
    if (!on) {
      if (_stop?.isCompleted == false) _stop?.complete();
      return mirror.turnOff();
    }
    if (!context.read<DriveSync>().googleClient.isValid) {
      return setState(
        () => _message = 'Diese Testversion kennt Google noch nicht.',
      );
    }
    final stop = _stop = Completer<void>();
    await _run(() async {
      try {
        await mirror.signIn(
          (url) => launchUrl(url, mode: LaunchMode.externalApplication),
          cancelled: stop.future,
        );
        return null;
      } on SignInCancelled catch (error) {
        return '$error';
      }
    });
    _stop = null;
    if (mounted) setState(() {});
  }

  Widget _mirror() {
    final state = context.watch<GoogleMirror>().state;
    final waits = _stop != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Auch in Google Kalender zeigen'),
          subtitle: Text(
            waits
                ? 'Warte auf die Anmeldung im Browser'
                : state.message ??
                      'Legt dort den Kalender „Inkaro“ an und schreibt nur in '
                          'diesen. Geändert wird hier.',
          ),
          value: state.on || waits,
          onChanged: _busy && !waits ? null : _turnMirror,
        ),
        if (waits) const GoogleWarningHint(),
      ],
    );
  }

  Widget _other(OtherCalendar calendar) {
    final others = context.read<OtherCalendars>();
    final colors = ColorScheme.of(context);
    final unclear = calendar.content?.unclear ?? 0;
    final note =
        calendar.message ??
        (calendar.content == null
            ? 'Nicht lesbar'
            : unclear > 0
            ? 'Bei $unclear Terminen ist die Wiederholung unklar, sie stehen '
                  'nur an ihrem ersten Tag.'
            : '${calendar.content!.events.length} Einträge, '
                  '${calendar.linked ? 'aus einem Link' : 'aus einer Datei'}');
    return Row(
      children: [
        Semantics(
          button: true,
          label: 'Farbe von ${calendar.name} ändern',
          child: InkResponse(
            radius: 24,
            // The next colour with every tap.
            onTap: () {
              final all = eventColors.nonNulls.toList();
              final at = all.indexOf(calendar.color);
              unawaited(
                others.change(
                  calendar.copyWith(color: all[(at + 1) % all.length]),
                ),
              );
            },
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: AnimatedContainer(
                duration: motion(context, 160),
                width: 20,
                height: 20,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Color(0xFF000000 | calendar.color),
                ),
              ),
            ),
          ),
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(calendar.name),
              Text(
                note,
                style: TextTheme.of(context).bodySmall?.copyWith(
                  color: calendar.message == null
                      ? colors.onSurfaceVariant
                      : colors.error,
                ),
              ),
            ],
          ),
        ),
        Switch(
          value: calendar.shown,
          onChanged: (value) =>
              unawaited(others.change(calendar.copyWith(shown: value))),
        ),
        IconButton(
          tooltip: '${calendar.name} entfernen',
          icon: const PhosphorIcon(PhosphorIconsLight.trash),
          onPressed: () => unawaited(_remove(calendar)),
        ),
      ],
    );
  }

  Future<void> _remove(OtherCalendar calendar) async {
    final sure = await openDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('„${calendar.name}“ entfernen?'),
        content: const Text(
          'Die Termine verschwinden nur hier. Der Kalender selbst bleibt, wie '
          'er ist.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Abbrechen'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Entfernen'),
          ),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    await _run(() async {
      await context.read<OtherCalendars>().remove(calendar.id);
      return null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = ColorScheme.of(context);
    final texts = TextTheme.of(context);
    final quiet = texts.bodyMedium?.copyWith(color: colors.onSurfaceVariant);
    final google = context.watch<GoogleCalendar>();
    final others = context.watch<OtherCalendars>().state;
    final own = context.watch<OwnEvents>().state.events.length;
    Widget heading(String text) => Padding(
      padding: const EdgeInsets.only(top: 24, bottom: 6),
      child: Text(text, style: texts.titleMedium),
    );
    return AlertDialog(
      title: const Text('Kalender'),
      scrollable: true,
      content: SizedBox(
        width: 520,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Eigene Termine', style: texts.titleMedium),
            const SizedBox(height: 6),
            Text(
              'Sie liegen bei deinen Notizen und werden mit ihnen abgeglichen.',
              style: quiet,
            ),
            if (own > 0)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton.icon(
                  onPressed: _busy ? null : _export,
                  icon: const PhosphorIcon(PhosphorIconsLight.export),
                  label: const Text('Als Kalenderdatei speichern'),
                ),
              ),
            _mirror(),
            heading('Google Kalender'),
            if (google.state.connected)
              Row(
                children: [
                  Expanded(
                    child: Text(
                      google.state.message ??
                          'Verbunden. Inkaro liest ihn nur.',
                      style: quiet,
                    ),
                  ),
                  TextButton(
                    onPressed: () => unawaited(google.signOut()),
                    child: const Text('Trennen'),
                  ),
                ],
              )
            else ...[
              Text('Inkaro liest ihn nur und ändert nichts.', style: quiet),
              const SizedBox(height: 8),
              const GoogleConnect(),
            ],
            heading('Andere Kalender'),
            if (others.isEmpty)
              Text(
                'Zum Beispiel der Stundenplan deiner Hochschule, Ferien oder '
                'ein Team. Fast jeder Kalender gibt sich als Datei oder Link '
                'mit der Endung „.ics“ aus.',
                style: quiet,
              ),
            for (final calendar in others) _other(calendar),
            const SizedBox(height: 10),
            if (_asksLink) ...[
              TextField(
                controller: _link,
                autofocus: true,
                keyboardType: TextInputType.url,
                autocorrect: false,
                onSubmitted: (_) => unawaited(_addLink()),
                decoration: InputDecoration(
                  labelText: 'Link zum Kalender',
                  hintText: 'https://…',
                  suffixIcon: IconButton(
                    tooltip: 'Einfügen',
                    icon: const PhosphorIcon(PhosphorIconsLight.clipboardText),
                    onPressed: _paste,
                  ),
                ),
              ),
              const SizedBox(height: 10),
            ],
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (_asksLink)
                  FilledButton(
                    onPressed: _busy ? null : _addLink,
                    child: const Text('Hinzufügen'),
                  )
                else ...[
                  OutlinedButton.icon(
                    onPressed: _busy
                        ? null
                        : () => setState(() => _asksLink = true),
                    icon: const PhosphorIcon(PhosphorIconsLight.link),
                    label: const Text('Aus Link'),
                  ),
                  OutlinedButton.icon(
                    onPressed: _busy ? null : _addFile,
                    icon: const PhosphorIcon(PhosphorIconsLight.file),
                    label: const Text('Aus Datei'),
                  ),
                  if (others.any((e) => e.linked))
                    TextButton(
                      onPressed: _busy
                          ? null
                          : () => _run(() async {
                              await context.read<OtherCalendars>().refresh();
                              return null;
                            }),
                      child: const Text('Neu laden'),
                    ),
                ],
                if (_busy)
                  const SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
              ],
            ),
            if (_message != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(_message!, style: TextStyle(color: colors.error)),
              ),
          ],
        ),
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Fertig'),
        ),
      ],
    );
  }
}
