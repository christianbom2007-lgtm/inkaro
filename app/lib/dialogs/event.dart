import 'package:butterfly/models/own_event.dart';
import 'package:butterfly/models/repeat.dart';
import 'package:butterfly/services/task_text.dart';
import 'package:butterfly/widgets/feel.dart';
import 'package:butterfly/widgets/motion.dart';
import 'package:butterfly/widgets/symbol.dart';
import 'package:material_ui/material_ui.dart';

/// The colours an event can have. Null stands for the colour of the app.
const eventColors = <int?>[
  null,
  0x33B679,
  0xF6BF26,
  0xF4511E,
  0xD5538A,
  0x8E63CE,
  0x039BE5,
];

/// What the choice for repeating offers. Everything else that a rule can say
/// stays as it is, under the name "Eigene Regel".
enum _Pattern {
  never('Nicht wiederholen'),
  day('Jeden Tag'),
  week('Jede Woche'),
  twoWeeks('Alle zwei Wochen'),
  month('Jeden Monat'),
  year('Jedes Jahr'),
  custom('Eigene Regel');

  final String label;
  const _Pattern(this.label);

  static _Pattern of(Repeat? repeat) {
    if (repeat == null) return never;
    final plain =
        repeat.monthDays.isEmpty &&
        repeat.months.isEmpty &&
        repeat.positions.isEmpty &&
        repeat.count == null;
    if (!plain) return custom;
    return switch ((repeat.every, repeat.interval)) {
      (RepeatEvery.day, 1) when repeat.days.isEmpty => day,
      (RepeatEvery.week, 1) when repeat.days.every((e) => e.$1 == 0) => week,
      (RepeatEvery.week, 2) when repeat.days.every((e) => e.$1 == 0) =>
        twoWeeks,
      (RepeatEvery.month, 1) when repeat.days.isEmpty => month,
      (RepeatEvery.year, 1) when repeat.days.isEmpty => year,
      _ => custom,
    };
  }
}

typedef EventEdit = ({OwnEvent? event, bool delete});

/// Asks for everything about an event. [isNew] ones cannot be deleted.
Future<EventEdit?> editEvent(
  BuildContext context,
  OwnEvent event, {
  bool isNew = false,
  bool oneDay = false,
}) => openDialog<EventEdit>(
  context: context,
  builder: (_) => _EventDialog(event, isNew: isNew, oneDay: oneDay),
);

class _EventDialog extends StatefulWidget {
  final OwnEvent event;

  /// Only one day of a repeated event is changed, so it does not repeat.
  final bool isNew, oneDay;
  const _EventDialog(this.event, {required this.isNew, required this.oneDay});

  @override
  State<_EventDialog> createState() => _EventDialogState();
}

class _EventDialogState extends State<_EventDialog> {
  late OwnEvent _event = widget.event;
  late final _title = TextEditingController(text: _event.title);
  late final _place = TextEditingController(text: _event.place);
  late final _notes = TextEditingController(text: _event.notes);
  int _shake = 0;

  /// The length it had before it was turned into whole days.
  late int _timed = _event.allDay ? 60 : _event.minutes;

  @override
  void dispose() {
    _title.dispose();
    _place.dispose();
    _notes.dispose();
    super.dispose();
  }

  void _save() {
    final title = _title.text.trim();
    if (title.isEmpty) return setState(() => _shake++);
    Navigator.pop<EventEdit>(context, (
      event: _event.copyWith(
        title: title,
        place: _place.text.trim(),
        notes: _notes.text.trim(),
      ),
      delete: false,
    ));
  }

  void _change(OwnEvent event) => setState(() => _event = event);

  DateTime get _end => _event.start.add(Duration(minutes: _event.minutes));

  /// The last day of something that takes whole days.
  DateTime get _lastDay => _end.subtract(const Duration(days: 1));

  Future<DateTime?> _askDay(DateTime day, {DateTime? first}) async {
    final from = first ?? DateTime(1970);
    final result = await showDatePicker(
      context: context,
      initialDate: atWall(day).isBefore(from) ? from : atWall(day),
      firstDate: from,
      lastDate: DateTime(2150),
    );
    return result == null
        ? null
        : DateTime.utc(result.year, result.month, result.day);
  }

  Future<TimeOfDay?> _askTime(DateTime time) => showTimePicker(
    context: context,
    initialTime: TimeOfDay(hour: time.hour, minute: time.minute),
  );

  Future<void> _pickStartDay() async {
    final day = await _askDay(_event.start);
    if (day == null || !mounted) return;
    final before = _event.start;
    _moveTo(
      DateTime.utc(day.year, day.month, day.day, before.hour, before.minute),
    );
  }

  void _moveTo(DateTime start) {
    var repeat = _event.repeat;
    // A weekly event follows to the new day of the week.
    if (repeat != null &&
        repeat.every == RepeatEvery.week &&
        repeat.days.length == 1) {
      repeat = _weekly(repeat, [start.weekday]);
    }
    _change(_event.copyWith(start: start, repeat: () => repeat));
  }

  Future<void> _pickStartTime() async {
    final time = await _askTime(_event.start);
    if (time == null || !mounted) return;
    final day = _event.start;
    _moveTo(DateTime.utc(day.year, day.month, day.day, time.hour, time.minute));
  }

  Future<void> _pickEndTime() async {
    final time = await _askTime(_end);
    if (time == null || !mounted) return;
    final start = _event.start;
    var end = DateTime.utc(
      start.year,
      start.month,
      start.day,
      time.hour,
      time.minute,
    );
    // Until one o'clock at night means the next day.
    if (!end.isAfter(start)) end = end.add(const Duration(days: 1));
    _change(_event.copyWith(minutes: end.difference(start).inMinutes));
  }

  Future<void> _pickLastDay() async {
    final day = await _askDay(_lastDay, first: atWall(_event.start));
    if (day == null || !mounted) return;
    final minutes = (day.difference(_event.start).inDays + 1) * 24 * 60;
    _change(
      _event.copyWith(minutes: minutes.clamp(24 * 60, OwnEvent.maxMinutes)),
    );
  }

  void _setAllDay(bool allDay) {
    final start = _event.start;
    if (allDay) {
      _timed = _event.minutes;
      _change(
        _event.copyWith(
          allDay: true,
          start: DateTime.utc(start.year, start.month, start.day),
          minutes: 24 * 60,
        ),
      );
    } else {
      _change(
        _event.copyWith(
          allDay: false,
          start: DateTime.utc(start.year, start.month, start.day, 9),
          minutes: _timed,
        ),
      );
    }
  }

  void _setKind(EventKind kind) {
    var event = _event.copyWith(kind: kind);
    // A lesson takes place every week, unless somebody says otherwise.
    if (kind == EventKind.lesson && event.repeat == null && !widget.oneDay) {
      event = event.copyWith(
        repeat: () =>
            Repeat(RepeatEvery.week, days: [(0, event.start.weekday)]),
      );
    }
    _change(event);
  }

  Repeat _weekly(Repeat old, List<int> days) => Repeat(
    RepeatEvery.week,
    interval: old.interval,
    days: [for (final day in days..sort()) (0, day)],
    until: old.until,
  );

  void _setPattern(_Pattern pattern) {
    final until = _event.repeat?.until;
    final days = [(0, _event.start.weekday)];
    _change(
      _event.copyWith(
        repeat: () => switch (pattern) {
          _Pattern.never => null,
          _Pattern.day => Repeat(RepeatEvery.day, until: until),
          _Pattern.week => Repeat(RepeatEvery.week, days: days, until: until),
          _Pattern.twoWeeks => Repeat(
            RepeatEvery.week,
            interval: 2,
            days: days,
            until: until,
          ),
          _Pattern.month => Repeat(RepeatEvery.month, until: until),
          _Pattern.year => Repeat(RepeatEvery.year, until: until),
          _Pattern.custom => _event.repeat,
        },
      ),
    );
  }

  Future<void> _pickUntil() async {
    final repeat = _event.repeat!;
    final day = await _askDay(
      wallOf(
        repeat.until ?? DateTime(_event.start.year, _event.start.month + 4, 1),
      ),
      first: atWall(_event.start),
    );
    if (day == null || !mounted) return;
    _change(
      _event.copyWith(
        repeat: () => repeat.copyWith(
          until: DateTime(day.year, day.month, day.day, 23, 59, 59),
        ),
      ),
    );
  }

  Widget _button(IconData icon, String label, VoidCallback onPressed) =>
      OutlinedButton.icon(
        onPressed: onPressed,
        icon: PhosphorIcon(icon, size: 18),
        label: Text(label),
      );

  String _time(DateTime time) =>
      '${'${time.hour}'.padLeft(2, '0')}:${'${time.minute}'.padLeft(2, '0')}';

  String _day(DateTime day) => '${longDay(atWall(day))} ${day.year}';

  Widget _repeating() {
    final repeat = _event.repeat;
    final pattern = _Pattern.of(repeat);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            DropdownMenu<_Pattern>(
              key: ValueKey(pattern),
              initialSelection: pattern,
              width: MediaQuery.textScalerOf(context).scale(280),
              requestFocusOnTap: false,
              leadingIcon: const PhosphorIcon(PhosphorIconsLight.repeat),
              dropdownMenuEntries: [
                for (final e in _Pattern.values)
                  if (e != _Pattern.custom || pattern == e)
                    DropdownMenuEntry(value: e, label: e.label),
              ],
              onSelected: (e) => e == null ? null : _setPattern(e),
            ),
            if (repeat != null) ...[
              TextButton(
                onPressed: _pickUntil,
                child: Text(
                  repeat.until == null
                      ? 'Ende wählen'
                      : 'bis ${_day(wallOf(repeat.until!))}',
                ),
              ),
              if (repeat.until != null)
                IconButton(
                  tooltip: 'Ohne Ende',
                  icon: const PhosphorIcon(PhosphorIconsLight.x, size: 16),
                  onPressed: () => _change(
                    _event.copyWith(
                      repeat: () => Repeat(
                        repeat.every,
                        interval: repeat.interval,
                        days: repeat.days,
                        monthDays: repeat.monthDays,
                        months: repeat.months,
                        positions: repeat.positions,
                        weekStart: repeat.weekStart,
                      ),
                    ),
                  ),
                ),
            ],
          ],
        ),
        if (repeat != null &&
            (pattern == _Pattern.week || pattern == _Pattern.twoWeeks))
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final (i, name) in const [
                  'Mo', 'Di', 'Mi', 'Do', 'Fr', 'Sa', 'So', //
                ].indexed)
                  _weekday(repeat, i + 1, name),
              ],
            ),
          ),
      ],
    );
  }

  Widget _weekday(Repeat repeat, int day, String name) {
    final chosen = {
      for (final e in repeat.days) e.$2,
      if (repeat.days.isEmpty) _event.start.weekday,
    };
    return FilterChip(
      label: Text(name),
      showCheckmark: false,
      selected: chosen.contains(day),
      onSelected: (on) {
        final days = {...chosen};
        on ? days.add(day) : days.remove(day);
        // One day has to be left.
        if (days.isEmpty) return;
        var start = _event.start;
        // It begins on a day that is one of them.
        while (!days.contains(start.weekday)) {
          start = start.add(const Duration(days: 1));
        }
        _change(
          _event.copyWith(
            start: start,
            repeat: () => _weekly(repeat, days.toList()),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = ColorScheme.of(context);
    final small = TextTheme.of(context).labelLarge
        ?.copyWith(color: colors.onSurfaceVariant);
    Widget heading(String text) => Padding(
      padding: const EdgeInsets.only(top: 20, bottom: 8),
      child: Text(text, style: small),
    );
    return AlertDialog(
      title: Text(widget.isNew ? 'Neuer Termin' : 'Termin bearbeiten'),
      scrollable: true,
      content: SizedBox(
        width: 480,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Shake(
              trigger: _shake,
              child: TextField(
                controller: _title,
                autofocus: widget.isNew,
                textInputAction: TextInputAction.done,
                textCapitalization: TextCapitalization.sentences,
                onSubmitted: (_) => _save(),
                decoration: const InputDecoration(labelText: 'Titel'),
              ),
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final kind in EventKind.values)
                  ChoiceChip(
                    label: Text(kind.label),
                    showCheckmark: false,
                    selected: _event.kind == kind,
                    onSelected: (_) => _setKind(kind),
                  ),
              ],
            ),
            heading('Wann'),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                _button(
                  PhosphorIconsLight.calendarBlank,
                  _day(_event.start),
                  _pickStartDay,
                ),
                if (_event.allDay)
                  _button(
                    PhosphorIconsLight.arrowRight,
                    'bis ${_day(_lastDay)}',
                    _pickLastDay,
                  )
                else ...[
                  _button(
                    PhosphorIconsLight.clock,
                    _time(_event.start),
                    _pickStartTime,
                  ),
                  _button(
                    PhosphorIconsLight.arrowRight,
                    'bis ${_time(_end)}',
                    _pickEndTime,
                  ),
                ],
              ],
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Ganzer Tag'),
              value: _event.allDay,
              onChanged: _setAllDay,
            ),
            if (!widget.oneDay) _repeating(),
            const SizedBox(height: 16),
            TextField(
              controller: _place,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(labelText: 'Ort'),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _notes,
              minLines: 1,
              maxLines: 5,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(labelText: 'Bemerkung'),
            ),
            heading('Farbe'),
            Wrap(
              spacing: 4,
              children: [
                for (final (i, color) in eventColors.indexed)
                  Semantics(
                    button: true,
                    selected: _event.color == color,
                    label: i == 0 ? 'Farbe der App' : 'Farbe $i',
                    child: Press(
                      child: InkResponse(
                        radius: 24,
                        onTap: () =>
                            _change(_event.copyWith(color: () => color)),
                        child: Padding(
                          padding: const EdgeInsets.all(6),
                          child: AnimatedContainer(
                            duration: motion(context, 160),
                            width: 32,
                            height: 32,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: color == null
                                  ? colors.primary
                                  : Color(0xFF000000 | color),
                              border: Border.all(
                                width: 3,
                                color: _event.color == color
                                    ? colors.onSurface
                                    : Colors.transparent,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
      actions: [
        if (!widget.isNew)
          TextButton(
            onPressed: () =>
                Navigator.pop<EventEdit>(context, (event: null, delete: true)),
            child: Text('Löschen', style: TextStyle(color: colors.error)),
          ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Abbrechen'),
        ),
        FilledButton(onPressed: _save, child: const Text('Speichern')),
      ],
    );
  }
}
