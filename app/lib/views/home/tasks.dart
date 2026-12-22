import 'dart:async';

import 'package:butterfly/services/drive_sync.dart';
import 'package:butterfly/services/google_auth.dart';
import 'package:butterfly/services/google_tasks.dart';
import 'package:butterfly/services/logger.dart';
import 'package:butterfly/services/obsidian_sync.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:notiz_sync/notiz_sync.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

/// Open tasks from Google Tasks and from the Obsidian vault in one list.
class TasksView extends StatefulWidget {
  const TasksView({super.key});

  @override
  State<TasksView> createState() => _TasksViewState();
}

class _TasksViewState extends State<TasksView> {
  final _controller = TextEditingController();
  DateTime? _due;
  String? _list;
  bool _busy = false;

  /// Stops waiting for the page that is open in the browser.
  Completer<void>? _stop;

  @override
  void dispose() {
    _controller.dispose();
    _stopWaiting();
    super.dispose();
  }

  void _say(String text, [SnackBarAction? action]) =>
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(text), action: action));

  Future<void> _add() async {
    final title = _controller.text.trim();
    if (title.isEmpty || _busy) return;
    setState(() => _busy = true);
    final done = await context.read<GoogleTasks>().add(
      title,
      listId: _list,
      due: _due,
    );
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (done) {
        _controller.clear();
        _due = null;
      }
    });
    if (!done) _say('Nicht gespeichert. Google Tasks ist nicht erreichbar.');
  }

  void _stopWaiting() {
    if (_stop?.isCompleted == false) _stop?.complete();
  }

  Future<void> _connect() async {
    if (!context.read<DriveSync>().googleClient.isValid) {
      _say('Diese Testversion kennt Google noch nicht.');
      return;
    }
    setState(() => _busy = true);
    try {
      await context.read<GoogleTasks>().signIn(
        (url) => launchUrl(url, mode: LaunchMode.externalApplication),
        cancelled: (_stop = Completer()).future,
      );
    } on SignInCancelled catch (error) {
      if (mounted) _say('$error');
    } catch (error, stackTrace) {
      talker.warning('Google Tasks', error, stackTrace);
      if (mounted) {
        _say(
          error is RemoteUnavailableException
              ? error.message
              : 'Die Anmeldung hat nicht geklappt.',
        );
      }
    }
    _stop = null;
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final google = context.watch<GoogleTasks>().state;
    final obsidian = context.watch<ObsidianSync>().state;
    final style = TextTheme.of(context).titleMedium;
    Widget heading(String text, [Widget? trailing]) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
      child: Row(
        children: [
          Text(text, style: style),
          const Spacer(),
          ?trailing,
        ],
      ),
    );
    return ListView(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      children: [
        heading(
          'Google Tasks',
          google.connected
              ? Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: 'Jetzt abgleichen',
                      onPressed: google.loading
                          ? null
                          : context.read<GoogleTasks>().reload,
                      icon: const PhosphorIcon(
                        PhosphorIconsLight.arrowsClockwise,
                      ),
                    ),
                    TextButton(
                      onPressed: context.read<GoogleTasks>().signOut,
                      child: const Text('Trennen'),
                    ),
                  ],
                )
              : FilledButton.tonal(
                  onPressed: _stop != null
                      ? _stopWaiting
                      : _busy
                      ? null
                      : _connect,
                  child: Text(_stop != null ? 'Abbrechen' : 'Verbinden'),
                ),
        ),
        if (google.message != null)
          ListTile(
            leading: const PhosphorIcon(PhosphorIconsLight.warning),
            title: Text(google.message!),
          ),
        if (google.connected) ...[
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: TextField(
              controller: _controller,
              enabled: !_busy,
              onSubmitted: (_) => _add(),
              decoration: InputDecoration(
                hintText: _due == null
                    ? 'Neue Aufgabe'
                    : 'Neue Aufgabe bis ${DateFormat('d.M.').format(_due!)}',
                suffixIcon: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (google.lists.length > 1)
                      PopupMenuButton<String>(
                        tooltip: 'Liste',
                        icon: const PhosphorIcon(PhosphorIconsLight.listChecks),
                        initialValue: _list ?? google.lists.first.id,
                        onSelected: (value) => setState(() => _list = value),
                        itemBuilder: (context) => [
                          for (final list in google.lists)
                            PopupMenuItem(
                              value: list.id,
                              child: Text(list.title),
                            ),
                        ],
                      ),
                    IconButton(
                      tooltip: 'Fällig am',
                      icon: const PhosphorIcon(PhosphorIconsLight.calendar),
                      onPressed: () async {
                        final now = DateTime.now();
                        final date = await showDatePicker(
                          context: context,
                          initialDate: _due ?? now,
                          firstDate: now.subtract(const Duration(days: 1)),
                          lastDate: DateTime(now.year + 5),
                        );
                        if (date != null && mounted) {
                          setState(() => _due = date);
                        }
                      },
                    ),
                    IconButton(
                      tooltip: 'Hinzufügen',
                      icon: const PhosphorIcon(PhosphorIconsLight.plus),
                      onPressed: _add,
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (google.tasks.isEmpty && !google.loading)
            const ListTile(title: Text('Keine offenen Aufgaben.')),
          for (final task in google.tasks)
            CheckboxListTile(
              key: ValueKey(task.id),
              controlAffinity: ListTileControlAffinity.leading,
              value: false,
              title: Text(task.title),
              subtitle: Text(
                [
                  if (task.due != null)
                    'bis ${DateFormat('d.M.y').format(task.due!)}',
                  task.list,
                  if (task.notes.isNotEmpty) task.notes,
                ].join(', '),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              onChanged: (_) async {
                final tasks = context.read<GoogleTasks>();
                final done = await tasks.complete(task);
                if (!context.mounted) return;
                _say(
                  done
                      ? '„${task.title}“ erledigt.'
                      : 'Nicht abgehakt. Google Tasks ist nicht erreichbar.',
                  done
                      ? SnackBarAction(
                          label: 'Rückgängig',
                          onPressed: () => tasks.complete(task, done: false),
                        )
                      : null,
                );
              },
            ),
        ] else
          const ListTile(
            title: Text(
              'Zeigt deine Aufgaben von Google hier an. Abhaken und Anlegen '
              'geht in beide Richtungen.',
            ),
          ),
        if (ObsidianSync.isAvailable) ...[
          heading('Obsidian'),
          if (obsidian.path == null)
            const ListTile(
              title: Text(
                'Noch kein Vault gewählt. Das geht unten links bei der '
                'Abgleich-Anzeige.',
              ),
            )
          else if (obsidian.tasks.isEmpty)
            const ListTile(title: Text('Keine offenen Aufgaben.')),
          for (final task in obsidian.tasks)
            CheckboxListTile(
              controlAffinity: ListTileControlAffinity.leading,
              value: false,
              title: Text(task.text),
              subtitle: Text(task.file.replaceFirst(RegExp(r'\.md$'), '')),
              onChanged: (_) async {
                final sync = context.read<ObsidianSync>();
                if (await sync.complete(task) || !mounted) return;
                _say('Die Aufgabe hat sich in Obsidian geändert.');
              },
            ),
        ],
      ],
    );
  }
}
