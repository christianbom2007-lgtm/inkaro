import 'package:butterfly/widgets/feel.dart';
import 'package:butterfly/widgets/google_hint.dart';

import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:butterfly/services/drive_sync.dart';
import 'package:butterfly/services/google_auth.dart';
import 'package:butterfly/services/google_tasks.dart';
import 'package:butterfly/services/logger.dart';
import 'package:butterfly/services/obsidian.dart';
import 'package:butterfly/services/obsidian_sync.dart';
import 'package:butterfly/services/own_tasks.dart';
import 'package:butterfly/services/task_text.dart';
import 'package:butterfly/services/task_widget.dart';
import 'package:butterfly/widgets/look.dart';
import 'package:butterfly/widgets/motion.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:notiz_sync/notiz_sync.dart';
import 'package:butterfly/widgets/symbol.dart';
import 'package:url_launcher/url_launcher.dart';

/// One open task, wherever it is kept.
class _Item {
  final String key, title, notes, place;
  final DateTime? due;
  final OwnTask? own;
  final GoogleTask? google;
  final ObsidianTask? obsidian;

  _Item.own(OwnTask task)
    : key = 'own:${task.id}',
      title = task.title,
      notes = task.notes,
      due = task.due,
      place = _device,
      own = task,
      google = null,
      obsidian = null;

  _Item.google(GoogleTask task)
    : key = task.id.isEmpty ? 'neu:${task.title}' : googleKey(task),
      title = task.title,
      notes = task.notes,
      due = task.due,
      place = task.list,
      own = null,
      google = task,
      obsidian = null;

  _Item.obsidian(ObsidianTask task)
    : key = 'obsidian:${task.file}:${task.number}:${task.text}',
      title = task.text,
      notes = '',
      due = null,
      place = 'Obsidian',
      own = null,
      google = null,
      obsidian = task;

  static const _device = 'Dieses Gerät';

  /// Google has not given it a number yet.
  bool get waits => google?.id.isEmpty ?? false;
  bool get canEdit => obsidian == null && !waits;
}

/// Open tasks of this device, from Google Tasks and from the Obsidian vault in
/// one list, by day.
class TasksView extends StatefulWidget {
  const TasksView({super.key}) : onAll = null;

  /// Only what is due soon, as a part of another page.
  const TasksView.brief({super.key, required VoidCallback this.onAll});

  /// Leads to the whole list.
  final VoidCallback? onAll;

  @override
  State<TasksView> createState() => _TasksViewState();
}

class _TasksViewState extends State<TasksView> {
  final _controller = TextEditingController();
  final _focus = FocusNode();

  /// Chosen by hand. Without it the date in the text counts.
  DateTime? _due;
  bool _ignoreText = false;
  String? _list;
  bool _busy = false, _showDone = false;
  int _shake = 0;

  /// Shows only one place, or everything.
  String? _place;

  /// Were ticked off just now and still slide away.
  final _leaving = <String, _Item>{};

  /// From then on new entries unfold instead of all coming in together.
  bool _settled = false;

  /// Stands for this device in the choice of lists.
  static const _own = '';

  /// Stops waiting for the page that is open in the browser.
  Completer<void>? _stop;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_changed);
    _focus.addListener(_changed);
    Timer(const Duration(milliseconds: 700), () => _settled = true);
  }

  void _changed() {
    if (_controller.text.isEmpty) _ignoreText = false;
    setState(() {});
  }

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    _stopWaiting();
    super.dispose();
  }

  void _say(String text, [SnackBarAction? action]) =>
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text(text), action: action, persist: false),
        );

  ({String title, DateTime? due}) get _typed {
    final text = _controller.text.trim();
    if (_due != null || _ignoreText) return (title: text, due: _due);
    final found = parseTaskText(text, DateTime.now());
    return (title: found?.title ?? text, due: found?.due);
  }

  void _add() {
    final (:title, :due) = _typed;
    if (title.isEmpty) {
      setState(() => _shake++);
      _focus.requestFocus();
      return;
    }
    final google = context.read<GoogleTasks>();
    final own = context.read<OwnTasks>();
    if (google.state.connected && _list != _own) {
      // It is in the list at once. Without a network it stays on this device.
      unawaited(
        google.add(title, listId: _list, due: due).then((done) async {
          if (done) return;
          await own.add(title, due: due);
          if (!mounted) return;
          _say(
            'Google Tasks ist nicht erreichbar. „$title“ liegt jetzt auf '
            'diesem Gerät.',
          );
        }),
      );
    } else {
      unawaited(own.add(title, due: due));
    }
    _controller.clear();
    setState(() => _due = null);
    // The next one can be typed right away.
    _focus.requestFocus();
  }

  Future<void> _complete(_Item item) async {
    if (_leaving.containsKey(item.key) || item.waits) return;
    unawaited(HapticFeedback.lightImpact());
    setState(() => _leaving[item.key] = item);
    unawaited(
      Future.delayed(motion(context, _Row.leaving), () {
        if (mounted) setState(() => _leaving.remove(item.key));
      }),
    );
    final own = context.read<OwnTasks>(), google = context.read<GoogleTasks>();
    var done = true;
    var why = 'Nicht abgehakt. Google Tasks ist nicht erreichbar.';
    VoidCallback? undo;
    if (item.own case final task?) {
      await own.complete(task.id);
      undo = () => own.put(task);
    } else if (item.google case final task?) {
      undo = () {
        google.complete(task, done: false);
        own.forget(item.key);
      };
      unawaited(own.remember(item.key, item.title));
      done = await google.complete(task);
      if (!done) await own.forget(item.key);
    } else {
      done = await context.read<ObsidianSync>().complete(item.obsidian!);
      why = 'Die Aufgabe hat sich in Obsidian geändert.';
      if (done) await own.remember(item.key, item.title);
    }
    if (!mounted) return;
    if (!done) {
      setState(() => _leaving.remove(item.key));
      return _say(why);
    }
    _say(
      '„${item.title}“ erledigt.',
      undo == null
          ? null
          : SnackBarAction(label: 'Rückgängig', onPressed: undo),
    );
  }

  /// Brings something back that was done today. Not possible for Obsidian.
  VoidCallback? _undo(DoneTask task) {
    final own = context.read<OwnTasks>(), google = context.read<GoogleTasks>();
    if (task.own case final mine?) return () => own.put(mine);
    if (!task.key.startsWith('google:') || !google.state.connected) return null;
    return () async {
      final [listId as String, id as String] =
          jsonDecode(task.key.substring(7)) as List;
      final done = await google.complete(
        GoogleTask(
          id: id,
          listId: listId,
          list:
              google.state.lists
                  .where((e) => e.id == listId)
                  .firstOrNull
                  ?.title ??
              'Google',
          title: task.title,
        ),
        done: false,
      );
      if (done) return own.forget(task.key);
      if (mounted) {
        _say('Nicht zurückgeholt. Google Tasks ist nicht erreichbar.');
      }
    };
  }

  Future<void> _edit(_Item item) async {
    final own = context.read<OwnTasks>(), google = context.read<GoogleTasks>();
    final result = await openDialog<_Edited>(
      context: context,
      builder: (_) => _EditDialog(item),
    );
    if (result == null || !mounted) return;
    if (result.delete) {
      if (item.own case final task?) {
        await own.remove(task.id);
        if (!mounted) return;
        return _say(
          '„${task.title}“ gelöscht.',
          SnackBarAction(label: 'Rückgängig', onPressed: () => own.put(task)),
        );
      }
      final gone = await google.delete(item.google!);
      if (mounted && !gone) {
        _say('Nicht gelöscht. Google Tasks ist nicht erreichbar.');
      }
      return;
    }
    if (item.own case final task?) {
      return own.put(
        OwnTask(task.id, result.title, due: result.due, notes: result.notes),
      );
    }
    final task = item.google!;
    final saved = await google.update(
      GoogleTask(
        id: task.id,
        listId: task.listId,
        list: task.list,
        title: result.title,
        notes: result.notes,
        due: result.due,
      ),
    );
    if (mounted && !saved) {
      _say('Nicht gespeichert. Google Tasks ist nicht erreichbar.');
    }
  }

  Future<void> _moveToGoogle(List<OwnTask> tasks) async {
    final own = context.read<OwnTasks>(), google = context.read<GoogleTasks>();
    setState(() => _busy = true);
    var moved = 0;
    for (final task in tasks) {
      if (!await google.add(task.title, due: task.due, notes: task.notes)) {
        break;
      }
      await own.remove(task.id);
      moved++;
    }
    if (!mounted) return;
    setState(() => _busy = false);
    _say(
      moved == tasks.length
          ? 'Verschoben.'
          : 'Google Tasks ist nicht erreichbar. Der Rest bleibt hier.',
    );
  }

  Future<void> _pin() async {
    var asked = false;
    try {
      asked = await TaskWidget.pin();
    } catch (error, stackTrace) {
      talker.warning('Aufgaben-Widget', error, stackTrace);
    }
    if (mounted && !asked) {
      _say(
        'Halte eine freie Stelle auf dem Startbildschirm gedrückt und wähle '
        'dort unter Widgets Inkaro.',
      );
    }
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

  Widget _input(BuildContext context, GoogleTasksState google) {
    final colors = ColorScheme.of(context);
    final typed = _typed;
    final open = _focus.hasFocus || _controller.text.isNotEmpty || _due != null;
    final today = dayOf(DateTime.now());
    final list = _list == _own
        ? 'Dieses Gerät'
        : google.lists.where((e) => e.id == _list).firstOrNull?.title ??
              google.lists.firstOrNull?.title ??
              'Google';
    return TextFieldTapRegion(
      child: Shake(
        trigger: _shake,
        child: GlassCard(
          inBars: false,
          margin: EdgeInsets.zero,
          child: AnimatedSize(
            duration: motion(context, 220),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _controller,
                          focusNode: _focus,
                          textCapitalization: TextCapitalization.sentences,
                          textInputAction: TextInputAction.done,
                          onEditingComplete: _add,
                          style: const TextStyle(fontSize: 16),
                          decoration: const InputDecoration(
                            hintText: 'Neue Aufgabe',
                            border: InputBorder.none,
                            filled: false,
                            contentPadding: EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 14,
                            ),
                          ),
                        ),
                      ),
                      Press(
                        child: IconButton.filled(
                          tooltip: 'Hinzufügen',
                          style: IconButton.styleFrom(
                            minimumSize: const Size.square(48),
                            backgroundColor: typed.title.isEmpty
                                ? colors.surfaceContainerHighest
                                : null,
                            foregroundColor: typed.title.isEmpty
                                ? colors.onSurfaceVariant
                                : null,
                          ),
                          onPressed: _add,
                          icon: const PhosphorIcon(
                            PhosphorIconsBold.arrowUp,
                            size: 20,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (open)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          _DayChoice(
                            due: typed.due,
                            today: today,
                            onChanged: (due) => setState(() {
                              _due = due;
                              // Taken away on purpose, although it is typed.
                              _ignoreText = due == null;
                            }),
                          ),
                          if (google.connected)
                            _ListChoice(
                              label: list,
                              lists: google.lists,
                              onSelected: (id) => setState(() => _list = id),
                            ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final google = context.watch<GoogleTasks>().state;
    final own = context.watch<OwnTasks>().state;
    final obsidian = context.watch<ObsidianSync>().state;
    final colors = ColorScheme.of(context);
    final texts = TextTheme.of(context);
    final today = dayOf(DateTime.now());

    final all = <String, _Item>{
      for (final e in own.open) 'own:${e.id}': _Item.own(e),
      for (final e in google.tasks.map(_Item.google)) e.key: e,
      for (final e in obsidian.tasks.map(_Item.obsidian)) e.key: e,
      ..._leaving,
    };
    final places = {for (final e in all.values) e.place}.toList();
    final place = places.contains(_place) ? _place : null;
    final groups = <TaskGroup, List<_Item>>{};
    for (final item in all.values) {
      if (place != null && item.place != place) continue;
      (groups[TaskGroup.of(item.due, today)] ??= []).add(item);
    }
    final far = DateTime(9999);
    for (final group in groups.values) {
      final order = {for (final (i, e) in group.indexed) e.key: i};
      group.sort((a, b) {
        final byDay = dayOf(a.due ?? far).compareTo(dayOf(b.due ?? far));
        return byDay != 0 ? byDay : order[a.key]!.compareTo(order[b.key]!);
      });
    }
    final waiting = all.values
        .where((e) => !_leaving.containsKey(e.key))
        .where((e) => e.due != null && daysUntil(e.due!, today) <= 0)
        .length;
    final done = own.done.length;
    final brief = widget.onAll != null;
    var hidden = 0;
    if (brief) {
      // A day must fit onto one page. The rest is one tap away.
      var room = 7;
      for (final group in TaskGroup.values) {
        final items = groups[group];
        if (items == null) continue;
        final soon = group.index <= TaskGroup.tomorrow.index;
        final shown = soon ? min(room, items.length) : 0;
        room -= shown;
        hidden += items.length - shown;
        shown == 0
            ? groups.remove(group)
            : groups[group] = items.sublist(0, shown);
      }
    }

    var index = 0;
    final entries = <Widget>[
      Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  brief ? 'Aufgaben' : longDay(today),
                  style: brief ? texts.titleMedium : texts.titleLarge,
                ),
                const SizedBox(height: 2),
                Text(
                  switch ((waiting, done)) {
                    (0, 0) => 'Für heute steht nichts an.',
                    (0, _) => 'Für heute alles geschafft.',
                    (1, _) => 'Noch eine Aufgabe für heute.',
                    _ => 'Noch $waiting Aufgaben für heute.',
                  },
                  style: texts.bodyMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          if (done + waiting > 0) _DayRing(done: done, total: done + waiting),
          const SizedBox(width: 4),
          OriginMenu(
            icon: PhosphorIconsLight.dotsThree,
            tooltip: 'Mehr',
            entries: [
              if (google.connected) ...[
                (
                  'Jetzt abgleichen',
                  PhosphorIconsLight.arrowsClockwise,
                  () => unawaited(context.read<GoogleTasks>().reload()),
                ),
                if (own.open.isNotEmpty)
                  (
                    'Alle nach Google verschieben',
                    PhosphorIconsLight.cloudArrowUp,
                    () => unawaited(_moveToGoogle(own.open)),
                  ),
              ],
              if (TaskWidget.isAvailable) ...[
                (
                  'Widget auf den Startbildschirm',
                  PhosphorIconsLight.squaresFour,
                  () => unawaited(_pin()),
                ),
                (
                  'Aussehen des Widgets',
                  PhosphorIconsLight.dropHalf,
                  () => unawaited(TaskWidget.settings()),
                ),
              ],
              google.connected
                  ? (
                      'Google Tasks trennen',
                      PhosphorIconsLight.plugs,
                      () => unawaited(context.read<GoogleTasks>().signOut()),
                    )
                  : (
                      'Mit Google Tasks verbinden',
                      PhosphorIconsLight.plugsConnected,
                      () => unawaited(_connect()),
                    ),
            ],
          ),
        ],
      ),
      const SizedBox(height: 16),
      _input(context, google),
      if (_stop != null)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Row(
            children: [
              const SizedBox.square(
                dimension: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              const SizedBox(width: 12),
              const Expanded(child: Text('Warte auf die Anmeldung im Browser')),
              TextButton(
                onPressed: _stopWaiting,
                child: const Text('Abbrechen'),
              ),
            ],
          ),
        ),
      if (_stop != null)
        const Padding(
          padding: EdgeInsets.only(top: 8),
          child: GoogleWarningHint(),
        ),
      if (google.message != null)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Row(
            children: [
              PhosphorIcon(PhosphorIconsLight.cloudSlash, color: colors.error),
              const SizedBox(width: 12),
              Expanded(child: Text(google.message!)),
              if (google.message!.contains('neu an'))
                TextButton(
                  onPressed: _busy ? null : _connect,
                  child: const Text('Anmelden'),
                ),
            ],
          ),
        ),
      if (places.length > 1 && !brief)
        Padding(
          padding: const EdgeInsets.only(top: 16),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final name in <String?>[null, ...places])
                ChoiceChip(
                  label: Text(name ?? 'Alle'),
                  showCheckmark: false,
                  selected: place == name,
                  onSelected: (_) => setState(() => _place = name),
                ),
            ],
          ),
        ),
      if (groups.isEmpty && brief)
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 20, 12, 8),
          child: Text(
            'Heute und morgen ist nichts fällig.',
            style: TextStyle(color: colors.onSurfaceVariant),
          ),
        )
      else if (groups.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 48),
          child: Column(
            children: [
              PhosphorIcon(
                done > 0
                    ? PhosphorIconsLight.confetti
                    : PhosphorIconsLight.checkCircle,
                size: 48,
                color: colors.primary,
              ),
              const SizedBox(height: 12),
              Text(
                done > 0 ? 'Alles erledigt.' : 'Keine offenen Aufgaben',
                style: texts.titleMedium,
              ),
              const SizedBox(height: 4),
              Text(
                'Schreib oben zum Beispiel „Übungsblatt abgeben bis Freitag“.',
                textAlign: TextAlign.center,
                style: texts.bodyMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      for (final group in TaskGroup.values)
        if (groups[group] case final items?) ...[
          Padding(
            key: ValueKey(group),
            padding: const EdgeInsets.fromLTRB(12, 24, 12, 6),
            child: Row(
              children: [
                Text(
                  group.label,
                  style: texts.titleSmall?.copyWith(
                    color: group == TaskGroup.overdue ? colors.error : null,
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '${items.where((e) => !_leaving.containsKey(e.key)).length}',
                  style: texts.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          for (final item in items)
            _Row(
              key: ValueKey(item.key),
              item: item,
              index: index++,
              today: today,
              unfold: _settled,
              leaving: _leaving.containsKey(item.key),
              showPlace: place == null && places.length > 1,
              onDone: () => unawaited(_complete(item)),
              onTap: item.canEdit ? () => unawaited(_edit(item)) : null,
            ),
        ],
      if (brief)
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            onPressed: widget.onAll,
            icon: const PhosphorIcon(PhosphorIconsLight.arrowRight, size: 16),
            label: Text(
              hidden > 0 ? 'Alle ansehen, $hidden mehr' : 'Alle ansehen',
            ),
          ),
        ),
      if (own.done.isNotEmpty && !brief) ...[
        const SizedBox(height: 16),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            onPressed: () => setState(() => _showDone = !_showDone),
            icon: AnimatedRotation(
              turns: _showDone ? .25 : 0,
              duration: motion(context, 200),
              child: const PhosphorIcon(
                PhosphorIconsLight.caretRight,
                size: 16,
              ),
            ),
            label: Text('Heute erledigt: $done'),
          ),
        ),
        AnimatedSize(
          duration: motion(context, 220),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: !_showDone
              ? const SizedBox(width: double.infinity)
              : Column(
                  children: [
                    for (final task in own.done.reversed)
                      ListTile(
                        leading: PhosphorIcon(
                          PhosphorIconsFill.checkCircle,
                          color: colors.primary.withValues(alpha: .6),
                        ),
                        title: Text(
                          task.title,
                          style: TextStyle(
                            color: colors.onSurfaceVariant,
                            decoration: TextDecoration.lineThrough,
                          ),
                        ),
                        trailing: _undo(task) == null
                            ? null
                            : IconButton(
                                tooltip: 'Zurückholen',
                                icon: const PhosphorIcon(
                                  PhosphorIconsLight.arrowCounterClockwise,
                                ),
                                onPressed: _undo(task),
                              ),
                      ),
                  ],
                ),
        ),
      ],
      if (!brief) const SizedBox(height: 48),
    ];
    if (brief) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: entries,
      );
    }
    // On a wide window lines would get too long to read.
    return LayoutBuilder(
      builder: (context, size) => ListView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: EdgeInsets.symmetric(
          horizontal: max(16, (size.maxWidth - 760) / 2),
          vertical: 16,
        ),
        children: entries,
      ),
    );
  }
}

/// How much of today is done. Fills up a little further with every tick.
class _DayRing extends StatelessWidget {
  final int done, total;
  const _DayRing({required this.done, required this.total});

  @override
  Widget build(BuildContext context) {
    final colors = ColorScheme.of(context);
    final finished = done == total;
    return Semantics(
      label: '$done von $total für heute erledigt',
      excludeSemantics: true,
      child: SizedBox.square(
        dimension: 52,
        child: Stack(
          fit: StackFit.expand,
          children: [
            TweenAnimationBuilder<double>(
              tween: Tween(end: done / total),
              duration: motion(context, 600),
              curve: Curves.easeOutCubic,
              builder: (context, value, _) => CircularProgressIndicator(
                value: value,
                strokeWidth: 5,
                strokeCap: StrokeCap.round,
                backgroundColor: colors.surfaceContainerHighest,
              ),
            ),
            Center(
              child: AnimatedSwitcher(
                duration: motion(context, 420),
                switchInCurve: Curves.easeOutBack,
                transitionBuilder: (child, animation) =>
                    ScaleTransition(scale: animation, child: child),
                child: finished
                    ? PhosphorIcon(
                        PhosphorIconsBold.check,
                        color: colors.primary,
                      )
                    : Text('$done/$total', key: ValueKey(done)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The days that are needed most, and the calendar for all others.
class _DayChoice extends StatelessWidget {
  final DateTime? due;
  final DateTime today;
  final ValueChanged<DateTime?> onChanged;
  const _DayChoice({
    required this.due,
    required this.today,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final due = this.due;
    final days = {
      'Heute': today,
      'Morgen': DateTime(today.year, today.month, today.day + 1),
      'Nächste Woche': nextWeek(today),
    };
    final other = due != null && !days.values.any((e) => e == dayOf(due));
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final MapEntry(key: label, value: day) in days.entries)
          ChoiceChip(
            label: Text(label),
            selected: due != null && dayOf(due) == day,
            onSelected: (chosen) => onChanged(chosen ? day : null),
          ),
        InputChip(
          avatar: other
              ? null
              : const PhosphorIcon(PhosphorIconsLight.calendarBlank, size: 18),
          label: Text(other ? shortDay(due, today) : 'Datum'),
          selected: other,
          tooltip: 'Tag aussuchen',
          deleteButtonTooltipMessage: 'Datum entfernen',
          onDeleted: other ? () => onChanged(null) : null,
          onPressed: () async {
            final date = await showDatePicker(
              context: context,
              initialDate: due ?? today,
              firstDate: due != null && due.isBefore(today) ? due : today,
              lastDate: DateTime(today.year + 5),
            );
            if (date != null) onChanged(date);
          },
        ),
      ],
    );
  }
}

class _ListChoice extends StatelessWidget {
  final String label;
  final List<TaskListInfo> lists;
  final ValueChanged<String> onSelected;
  const _ListChoice({
    required this.label,
    required this.lists,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) => MenuAnchor(
    menuChildren: [
      for (final list in lists)
        MenuItemButton(
          onPressed: () => onSelected(list.id),
          child: Text(list.title),
        ),
      MenuItemButton(
        onPressed: () => onSelected(''),
        child: const Text('Nur auf diesem Gerät'),
      ),
    ],
    builder: (context, menu, _) => ActionChip(
      avatar: const PhosphorIcon(PhosphorIconsLight.listChecks, size: 18),
      label: Text(label),
      tooltip: 'Liste',
      onPressed: () => menu.isOpen ? menu.close() : menu.open(),
    ),
  );
}

class _Row extends StatefulWidget {
  /// Tick, strike through, then fold.
  static const leaving = 620;

  final _Item item;
  final int index;
  final DateTime today;
  final bool unfold, isLeaving, showPlace;
  final VoidCallback onDone;
  final VoidCallback? onTap;
  const _Row({
    super.key,
    required this.item,
    required this.index,
    required this.today,
    required this.unfold,
    required bool leaving,
    required this.showPlace,
    required this.onDone,
    this.onTap,
  }) : isLeaving = leaving;

  @override
  State<_Row> createState() => _RowState();
}

class _RowState extends State<_Row> with TickerProviderStateMixin {
  late final _tick = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: _Row.leaving),
  );
  late final _open = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 260),
    value: widget.unfold ? 0 : 1,
  );

  @override
  void initState() {
    super.initState();
    if (widget.unfold) _open.forward();
  }

  @override
  void didUpdateWidget(_Row old) {
    super.didUpdateWidget(old);
    if (old.isLeaving == widget.isLeaving) return;
    // Can be taken back in the middle of the way.
    widget.isLeaving ? _tick.forward() : _tick.reverse();
  }

  @override
  void dispose() {
    _tick.dispose();
    _open.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final colors = ColorScheme.of(context);
    final late = item.due != null && daysUntil(item.due!, widget.today) < 0;
    final info = [
      // The heading already says it for today and tomorrow.
      if (item.due != null &&
          ![0, 1].contains(daysUntil(item.due!, widget.today)))
        TextSpan(
          text: shortDay(item.due!, widget.today),
          style: late ? TextStyle(color: colors.error) : null,
        ),
      if (widget.showPlace) TextSpan(text: item.place),
      if (item.obsidian != null)
        TextSpan(
          text: item.obsidian!.file
              .split('/')
              .last
              .replaceFirst(RegExp(r'\.md$'), ''),
        ),
      if (item.notes.isNotEmpty)
        TextSpan(text: item.notes.replaceAll(RegExp(r'\s+'), ' ')),
    ];
    final strike = CurvedAnimation(
      parent: _tick,
      curve: const Interval(.15, .55, curve: Curves.easeOutCubic),
    );
    final row = AnimatedBuilder(
      animation: _tick,
      builder: (context, title) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            label: '„${item.title}“ abhaken',
            button: true,
            child: InkResponse(
              radius: 24,
              onTap: item.waits ? null : widget.onDone,
              child: SizedBox.square(
                dimension: 48,
                child: CustomPaint(
                  painter: _TickPainter(
                    _tick.value,
                    colors.primary,
                    late ? colors.error : colors.outline,
                    colors.onPrimary,
                  ),
                ),
              ),
            ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(4, 12, 12, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  CustomPaint(
                    foregroundPainter: _StrikePainter(
                      strike.value,
                      colors.onSurfaceVariant,
                    ),
                    child: Opacity(
                      opacity: 1 - .5 * strike.value,
                      child: title,
                    ),
                  ),
                  if (info.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text.rich(
                        TextSpan(
                          children: [
                            for (final (i, span) in info.indexed) ...[
                              if (i > 0) const TextSpan(text: ' · '),
                              span,
                            ],
                          ],
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextTheme.of(context).bodySmall
                            ?.copyWith(color: colors.onSurfaceVariant),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
      child: Text(
        item.title,
        style: const TextStyle(fontSize: 16, height: 1.4),
      ),
    );
    return Appear(
      index: widget.index,
      child: SizeTransition(
        alignment: Alignment.topCenter,
        sizeFactor: CurvedAnimation(parent: _open, curve: Curves.easeOutCubic),
        child: SizeTransition(
          alignment: Alignment.topCenter,
          sizeFactor: ReverseAnimation(
            CurvedAnimation(
              parent: _tick,
              curve: const Interval(.65, 1, curve: Curves.easeInOutCubic),
            ),
          ),
          child: Material(
            type: MaterialType.transparency,
            borderRadius: BorderRadius.circular(12),
            clipBehavior: Clip.antiAlias,
            child: InkWell(onTap: widget.onTap, child: row),
          ),
        ),
      ),
    );
  }
}

/// A ring that fills with a small swing and then gets its tick.
class _TickPainter extends CustomPainter {
  final double progress;
  final Color fill, ring, tick;
  _TickPainter(this.progress, this.fill, this.ring, this.tick);

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final grow = Curves.easeOutBack.transform((progress / .4).clamp(0, 1));
    canvas.drawCircle(
      center,
      11,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.8
        ..color = Color.lerp(ring, fill, (progress / .3).clamp(0, 1))!,
    );
    if (progress == 0) return;
    canvas.drawCircle(center, 11 * grow, Paint()..color = fill);
    final path = Path()
      ..moveTo(center.dx - 5, center.dy + .2)
      ..lineTo(center.dx - 1.4, center.dy + 3.8)
      ..lineTo(center.dx + 5.2, center.dy - 3.6);
    final part = Curves.easeOutCubic.transform(
      ((progress - .15) / .3).clamp(0, 1),
    );
    for (final metric in path.computeMetrics()) {
      canvas.drawPath(
        metric.extractPath(0, metric.length * part),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.2
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..color = tick,
      );
    }
  }

  @override
  bool shouldRepaint(_TickPainter old) =>
      old.progress != progress || old.fill != fill || old.ring != ring;
}

class _StrikePainter extends CustomPainter {
  final double progress;
  final Color color;
  _StrikePainter(this.progress, this.color);

  @override
  void paint(Canvas canvas, Size size) {
    if (progress == 0) return;
    // Titles of several lines are only faded.
    if (size.height > 34) return;
    canvas.drawLine(
      Offset(0, size.height / 2),
      Offset(size.width * progress, size.height / 2),
      Paint()
        ..color = color
        ..strokeWidth = 1.5,
    );
  }

  @override
  bool shouldRepaint(_StrikePainter old) => old.progress != progress;
}

typedef _Edited = ({String title, String notes, DateTime? due, bool delete});

class _EditDialog extends StatefulWidget {
  final _Item item;
  const _EditDialog(this.item);

  @override
  State<_EditDialog> createState() => _EditDialogState();
}

class _EditDialogState extends State<_EditDialog> {
  late final _title = TextEditingController(text: widget.item.title);
  late final _notes = TextEditingController(text: widget.item.notes);
  late DateTime? _due = widget.item.due;
  int _shake = 0;

  @override
  void dispose() {
    _title.dispose();
    _notes.dispose();
    super.dispose();
  }

  void _close({bool delete = false}) {
    final title = _title.text.trim();
    if (title.isEmpty && !delete) {
      setState(() => _shake++);
      return;
    }
    Navigator.pop(context, (
      title: title,
      notes: _notes.text.trim(),
      due: _due,
      delete: delete,
    ));
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Aufgabe bearbeiten'),
    scrollable: true,
    content: SizedBox(
      width: 460,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Shake(
            trigger: _shake,
            child: TextField(
              controller: _title,
              minLines: 1,
              maxLines: 4,
              textInputAction: TextInputAction.done,
              textCapitalization: TextCapitalization.sentences,
              onSubmitted: (_) => _close(),
              decoration: const InputDecoration(labelText: 'Aufgabe'),
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _notes,
            minLines: 2,
            maxLines: 6,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(labelText: 'Notiz'),
          ),
          const SizedBox(height: 16),
          _DayChoice(
            due: _due,
            today: dayOf(DateTime.now()),
            onChanged: (due) => setState(() => _due = due),
          ),
        ],
      ),
    ),
    actions: [
      // On this device it can be taken back, at Google it cannot.
      if (widget.item.own != null)
        TextButton(
          onPressed: () => _close(delete: true),
          child: Text(
            'Löschen',
            style: TextStyle(color: ColorScheme.of(context).error),
          ),
        )
      else
        HoldToConfirm(
          label: 'Löschen',
          icon: PhosphorIconsLight.trash,
          onConfirmed: () => _close(delete: true),
        ),
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Abbrechen'),
      ),
      FilledButton(onPressed: _close, child: const Text('Speichern')),
    ],
  );
}
