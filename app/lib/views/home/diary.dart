import 'dart:async';

import 'package:butterfly/services/day_log.dart';
import 'package:butterfly/services/logger.dart';
import 'package:butterfly/services/task_text.dart';
import 'package:butterfly/views/home/day.dart';
import 'package:butterfly/widgets/feel.dart';
import 'package:butterfly/widgets/motion.dart';
import 'package:butterfly/widgets/symbol.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

const _faces = {
  Mood.bad: PhosphorIconsLight.smileyAngry,
  Mood.low: PhosphorIconsLight.smileySad,
  Mood.okay: PhosphorIconsLight.smileyMeh,
  Mood.good: PhosphorIconsLight.smiley,
  Mood.great: PhosphorIconsLight.smileyWink,
};

/// Says so when something could not be stored.
Future<void> _keep(BuildContext context, Future<void> change) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  try {
    await change;
  } catch (error, stackTrace) {
    talker.error('Tagebuch', error, stackTrace);
    messenger?.showSnackBar(
      const SnackBar(content: Text('Das ließ sich nicht speichern.')),
    );
  }
}

/// Boxes to tick off, with the last week beside them.
class HabitsPanel extends StatefulWidget {
  /// Today or an earlier day.
  final DateTime day;
  const HabitsPanel({super.key, required this.day});

  @override
  State<HabitsPanel> createState() => _HabitsPanelState();
}

class _HabitsPanelState extends State<HabitsPanel> {
  static const _most = 12;
  final _name = TextEditingController();
  final _focus = FocusNode();
  bool _adding = false;

  @override
  void dispose() {
    _name.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _add(DayLog log) {
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _adding = false);
      return;
    }
    _name.clear();
    // The next one can be typed right away.
    _focus.requestFocus();
    unawaited(_keep(context, log.addHabit(name)));
  }

  Future<void> _change(DayLog log, Habit habit) async {
    final name = await openDialog<String>(
      context: context,
      builder: (_) => _HabitDialog(habit: habit),
    );
    if (name == null || !mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    await _keep(context, log.nameHabit(habit.id, name.isEmpty ? null : name));
    if (name.isNotEmpty) return;
    messenger?.showSnackBar(
      SnackBar(
        persist: false,
        content: Text('„${habit.name}“ entfernt'),
        action: SnackBarAction(
          label: 'Zurückholen',
          onPressed: () => unawaited(log.nameHabit(habit.id, habit.name)),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final texts = TextTheme.of(context);
    final colors = ColorScheme.of(context);
    final log = context.watch<DayLog>();
    final habits = log.state.habits;
    final day = widget.day;
    final open = [
      for (final habit in habits)
        if (!log.state.isDone(habit.id, day)) habit,
    ].length;
    return DayPanel(
      padding: const EdgeInsets.fromLTRB(20, 16, 12, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text('Gewohnheiten', style: texts.titleMedium)),
              if (habits.isNotEmpty)
                Text(
                  open == 0
                      ? 'Alles geschafft'
                      : '${habits.length - open} von ${habits.length}',
                  style: texts.bodySmall?.copyWith(
                    color: open == 0 ? colors.primary : colors.onSurfaceVariant,
                    fontFeatures: const [
                      FontFeature.tabularFigures(),
                      FontFeature.slashedZero(),
                    ],
                  ),
                ),
              IconButton(
                tooltip: habits.length >= _most
                    ? 'Mehr als $_most werden unübersichtlich'
                    : 'Gewohnheit hinzufügen',
                onPressed: habits.length >= _most
                    ? null
                    : () => setState(() => _adding = !_adding),
                icon: AnimatedRotation(
                  turns: _adding ? .125 : 0,
                  duration: motion(context, 180),
                  curve: Curves.easeOut,
                  child: const PhosphorIcon(PhosphorIconsLight.plus),
                ),
              ),
            ],
          ),
          if (habits.isEmpty && !_adding && log.state.loaded)
            Padding(
              padding: const EdgeInsets.only(bottom: 8, right: 8),
              child: Text(
                'Was möchtest du jeden Tag tun? Lege es mit dem Plus an und '
                'hake es hier ab.',
                style: TextStyle(color: colors.onSurfaceVariant),
              ),
            ),
          for (final habit in habits)
            _HabitRow(
              key: ValueKey(habit.id),
              habit: habit,
              day: day,
              state: log.state,
              onDone: (done) {
                unawaited(HapticFeedback.selectionClick());
                unawaited(_keep(context, log.setDone(habit.id, day, done)));
                if (done && open == 1) celebrate(context, 'Alles geschafft');
              },
              onChange: () => unawaited(_change(log, habit)),
            ),
          AnimatedSize(
            duration: motion(context, 200),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: _adding && habits.length < _most
                ? Padding(
                    padding: const EdgeInsets.fromLTRB(0, 8, 8, 8),
                    child: TextField(
                      controller: _name,
                      focusNode: _focus,
                      autofocus: true,
                      maxLength: 60,
                      textInputAction: TextInputAction.done,
                      onEditingComplete: () => _add(log),
                      decoration: InputDecoration(
                        hintText: 'Zum Beispiel Vokabeln',
                        counterText: '',
                        suffixIcon: IconButton(
                          tooltip: 'Hinzufügen',
                          onPressed: () => _add(log),
                          icon: const PhosphorIcon(PhosphorIconsLight.check),
                        ),
                      ),
                    ),
                  )
                : const SizedBox(width: double.infinity),
          ),
        ],
      ),
    );
  }
}

class _HabitRow extends StatelessWidget {
  final Habit habit;
  final DateTime day;
  final DayLogState state;
  final ValueChanged<bool> onDone;
  final VoidCallback onChange;
  const _HabitRow({
    super.key,
    required this.habit,
    required this.day,
    required this.state,
    required this.onDone,
    required this.onChange,
  });

  @override
  Widget build(BuildContext context) {
    final texts = TextTheme.of(context);
    final colors = ColorScheme.of(context);
    final done = state.isDone(habit.id, day);
    final streak = state.streak(habit.id, day);
    return Press(
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => onDone(!done),
        onLongPress: onChange,
        onSecondaryTap: onChange,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 52),
          child: Row(
            children: [
              Checkbox(
                value: done,
                onChanged: (value) => onDone(value ?? false),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      habit.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: texts.bodyLarge,
                    ),
                    if (streak > 1)
                      Text(
                        '$streak Tage in Folge',
                        style: texts.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              ExcludeSemantics(
                child: Row(
                  spacing: 4,
                  children: [
                    for (var ago = 6; ago >= 0; ago--)
                      _dot(
                        context,
                        state.isDone(
                          habit.id,
                          DateTime(day.year, day.month, day.day - ago),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
            ],
          ),
        ),
      ),
    );
  }

  Widget _dot(BuildContext context, bool done) {
    final colors = ColorScheme.of(context);
    return AnimatedContainer(
      duration: motion(context, 220),
      curve: Curves.easeOut,
      width: 8,
      height: 8,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: done ? colors.primary : colors.onSurface.withValues(alpha: .14),
      ),
    );
  }
}

class _HabitDialog extends StatefulWidget {
  final Habit habit;
  const _HabitDialog({required this.habit});

  @override
  State<_HabitDialog> createState() => _HabitDialogState();
}

class _HabitDialogState extends State<_HabitDialog> {
  late final _name = TextEditingController(text: widget.habit.name);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _save() {
    if (_name.text.trim().isNotEmpty) Navigator.pop(context, _name.text.trim());
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Gewohnheit ändern'),
    content: SizedBox(
      width: 400,
      child: TextField(
        controller: _name,
        autofocus: true,
        maxLength: 60,
        onChanged: (_) => setState(() {}),
        onSubmitted: (_) => _save(),
        decoration: const InputDecoration(labelText: 'Name'),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context, ''),
        child: const Text('Entfernen'),
      ),
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Abbrechen'),
      ),
      SaysWhy(
        reason: _name.text.trim().isEmpty ? 'Der Name fehlt.' : null,
        child: FilledButton(
          onPressed: _name.text.trim().isEmpty ? null : _save,
          child: const Text('Speichern'),
        ),
      ),
    ],
  );
}

/// How the day was, and what was on the same day a year ago.
class DiaryPanel extends StatefulWidget {
  /// Today or an earlier day.
  final DateTime day;

  /// The names of the day pages there are, and how to open one.
  final Set<String> sheets;
  final ValueChanged<DateTime>? onSheet;
  const DiaryPanel({
    super.key,
    required this.day,
    this.sheets = const {},
    this.onSheet,
  });

  @override
  State<DiaryPanel> createState() => _DiaryPanelState();
}

class _DiaryPanelState extends State<DiaryPanel> with WidgetsBindingObserver {
  final _text = TextEditingController();
  final _focus = FocusNode();
  late final DayLog _log = context.read<DayLog>();
  Timer? _saving;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _text.text = _log.state.textOf(widget.day);
    _focus.addListener(() {
      if (!_focus.hasFocus) _save();
    });
  }

  @override
  void didUpdateWidget(DiaryPanel old) {
    super.didUpdateWidget(old);
    if (old.day == widget.day) return;
    _save(old.day);
    _text.text = _log.state.textOf(widget.day);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) _save();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (_saving != null) {
      _saving!.cancel();
      // Nobody is here any more to be told. The log says it if it fails.
      _log.setText(widget.day, _text.text).ignore();
    }
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _save([DateTime? day]) {
    if (_saving == null) return;
    _saving!.cancel();
    _saving = null;
    unawaited(_keep(context, _log.setText(day ?? widget.day, _text.text)));
  }

  Widget _face(Mood mood, Mood? chosen) {
    final colors = ColorScheme.of(context);
    final on = mood == chosen;
    return Expanded(
      child: Press(
        child: IconButton(
          tooltip: mood.label,
          isSelected: on,
          constraints: const BoxConstraints(minHeight: 48),
          onPressed: () {
            unawaited(HapticFeedback.selectionClick());
            unawaited(
              _keep(context, _log.setMood(widget.day, on ? null : mood)),
            );
          },
          icon: AnimatedScale(
            // The others step back a little.
            scale: on ? 1.25 : 1,
            duration: motion(context, 260),
            curve: Curves.easeOutBack,
            child: PhosphorIcon(
              _faces[mood]!,
              size: 28,
              color: on
                  ? colors.primary
                  : colors.onSurface.withValues(
                      alpha: chosen == null ? .8 : .4,
                    ),
            ),
          ),
        ),
      ),
    );
  }

  /// The last anniversary there is something about.
  (int, DateTime, DayEntry)? _past(DayLogState state) {
    for (var years = 1; years <= 5; years++) {
      final day = yearBefore(widget.day, years);
      final entry = state.entryOf(day);
      if (!entry.isEmpty || widget.sheets.contains(_sheetName(day))) {
        return (years, day, entry);
      }
    }
    return null;
  }

  static String _sheetName(DateTime day) =>
      DateFormat('dd.MM.yyyy').format(day);

  @override
  Widget build(BuildContext context) => BlocConsumer<DayLog, DayLogState>(
    // Written on another device meanwhile.
    listener: (context, state) {
      final text = state.textOf(widget.day);
      if (_saving == null && !_focus.hasFocus && text != _text.text) {
        _text.text = text;
      }
    },
    builder: (context, state) {
      final texts = TextTheme.of(context);
      final colors = ColorScheme.of(context);
      final mood = state.moodOf(widget.day);
      final past = _past(state);
      return DayPanel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Tagebuch', style: texts.titleMedium),
            const SizedBox(height: 8),
            Row(children: [for (final e in Mood.values) _face(e, mood)]),
            const SizedBox(height: 8),
            TextField(
              controller: _text,
              focusNode: _focus,
              maxLength: 1000,
              minLines: 1,
              maxLines: 5,
              onChanged: (_) {
                _saving?.cancel();
                _saving = Timer(const Duration(seconds: 1), _save);
              },
              decoration: const InputDecoration(
                hintText: 'Ein Satz zum Tag',
                counterText: '',
              ),
            ),
            if (past case (final years, final day, final entry)) ...[
              const SizedBox(height: 16),
              Text(
                years == 1 ? 'Heute vor einem Jahr' : 'Heute vor $years Jahren',
                style: texts.labelLarge,
              ),
              const SizedBox(height: 4),
              if (entry.mood case final mood?)
                Row(
                  children: [
                    PhosphorIcon(_faces[mood]!, color: colors.primary),
                    const SizedBox(width: 8),
                    Text(mood.label),
                  ],
                ),
              if (entry.text.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(entry.text, style: texts.bodyLarge),
                ),
              if (entry.habits.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    'Geschafft: ${entry.habits.join(', ')}',
                    style: texts.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ),
              if (widget.sheets.contains(_sheetName(day)) &&
                  widget.onSheet != null)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () => widget.onSheet!(day),
                    icon: const PhosphorIcon(PhosphorIconsLight.notebook),
                    label: Text('Seite vom ${shortDay(day, widget.day)}'),
                  ),
                ),
            ],
          ],
        ),
      );
    },
  );
}
