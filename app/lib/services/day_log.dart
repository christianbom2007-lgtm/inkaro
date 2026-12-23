import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:butterfly/services/logger.dart';
import 'package:butterfly/services/trash.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

class const Habit(final String id, final String name);

enum Mood {
  bad('Schlecht'),
  low('Mäßig'),
  okay('Geht so'),
  good('Gut'),
  great('Sehr gut');

  final String label;
  const Mood(this.label);
}

/// What somebody noted about a day.
class const DayEntry({
  final Mood? mood,
  final String text = '',

  /// The names of the habits that were done.
  final List<String> habits = const [],
}) {
  bool get isEmpty => mood == null && text.isEmpty && habits.isEmpty;
}

String _dayKey(DateTime day) => day.toIso8601String().substring(0, 10);

/// The same day a year ago. The 29 February falls on the 28 then.
DateTime yearBefore(DateTime day, [int years = 1]) {
  final last = DateTime(day.year - years, day.month + 1, 0).day;
  return DateTime(day.year - years, day.month, min(day.day, last));
}

/// Values that were set, each with the time of its last change.
typedef LogValues = Map<String, ({Object? value, int changed})>;

class DayLogState {
  final LogValues values;
  final bool loaded;
  const DayLogState([this.values = const {}, this.loaded = false]);

  List<Habit> get habits {
    final found = [
      for (final MapEntry(:key, :value) in values.entries)
        if (key.startsWith('g:') && value.value is String)
          Habit(key.substring(2), value.value as String),
    ];
    // The ids start with the time at which a habit was added.
    return found..sort((a, b) => a.id.compareTo(b.id));
  }

  bool isDone(String habit, DateTime day) =>
      values['t:${_dayKey(day)}:$habit']?.value == true;

  Mood? moodOf(DateTime day) => switch (values['s:${_dayKey(day)}']?.value) {
    final int index when index >= 0 && index < Mood.values.length =>
      Mood.values[index],
    _ => null,
  };

  String textOf(DateTime day) => switch (values['w:${_dayKey(day)}']?.value) {
    final String text => text,
    _ => '',
  };

  DayEntry entryOf(DateTime day) => DayEntry(
    mood: moodOf(day),
    text: textOf(day),
    habits: [
      for (final habit in habits)
        if (isDone(habit.id, day)) habit.name,
    ],
  );

  /// How many days in a row. The day itself may still be open.
  int streak(String habit, DateTime day) {
    DateTime before(DateTime day) => DateTime(day.year, day.month, day.day - 1);
    var at = isDone(habit, day) ? day : before(day);
    var count = 0;
    while (isDone(habit, at)) {
      count++;
      at = before(at);
    }
    return count;
  }
}

/// Habits and the diary. Like the events of this app they lie in the folder
/// of the notes and travel with them. Every device only writes a file of its
/// own and reads all of them, the newest value counts.
class DayLog extends Cubit<DayLogState> {
  static const _device = 'geraet_kennung', _maxBytes = 8 * 1024 * 1024;
  static const _start = 'Inkaro Tagebuch ';
  static final _name = RegExp('^$_start[0-9a-f]{8}\\b.*\\.json\$');

  static String _file(String path) => path.split(RegExp(r'[/\\]')).last;

  /// Not a note, although it lies between them.
  static bool isOurFile(String path) =>
      _file(path).startsWith(_start) && !path.toLowerCase().endsWith('.bfly');

  final Future<Directory> Function() folder;
  final DateTime Function() now;
  StreamSubscription<void>? _changes;
  Future<void> _last = Future.value();

  DayLog({Future<Directory> Function()? folder, this.now = DateTime.now})
    : folder = folder ?? (() async => (await openNoteStore()).root),
      super(const DayLogState());

  /// Reads it now and whenever [changes] says that files arrived.
  Future<void> start([Stream<void>? changes]) {
    _changes = changes?.listen((_) => unawaited(_next(const {})));
    return _next(const {});
  }

  @override
  Future<void> close() async {
    await _changes?.cancel();
    return super.close();
  }

  static LogValues parse(String text) {
    final json = jsonDecode(text);
    if (json is! Map || json['werte'] is! Map) {
      throw const FormatException('Kein Tagebuch');
    }
    return {
      for (final MapEntry(:key, :value) in (json['werte'] as Map).entries)
        if (value case [final Object? content, final int changed]
            when content is String? || content is int || content is bool)
          '$key': (value: content, changed: changed),
    };
  }

  static String write(LogValues values) => jsonEncode({
    'version': 1,
    'werte': {
      for (final MapEntry(:key, :value) in values.entries)
        key: [value.value, value.changed],
    },
  });

  Future<(File, LogValues mine, LogValues all)> _read() async {
    final root = await folder();
    final prefs = await SharedPreferences.getInstance();
    var device = prefs.getString(_device);
    if (device == null) {
      final random = Random.secure();
      device = [
        for (var i = 0; i < 4; i++)
          random.nextInt(256).toRadixString(16).padLeft(2, '0'),
      ].join();
      await prefs.setString(_device, device);
    }
    final own = File(p.join(root.path, '$_start$device.json'));
    var mine = <String, ({Object? value, int changed})>{};
    final all = <String, ({Object? value, int changed})>{};
    if (!await root.exists()) return (own, mine, all);
    await for (final file in root.list(followLinks: false)) {
      if (file is! File || !_name.hasMatch(_file(file.path))) continue;
      final isOwn = p.equals(file.path, own.path);
      final LogValues found;
      try {
        if (await file.length() > _maxBytes) continue;
        found = parse(await file.readAsString());
      } on FormatException catch (error, stackTrace) {
        talker.warning('Tagebuch nicht lesbar', error, stackTrace);
        // Nothing may be written over what could still be rescued.
        if (isOwn) await file.rename('${file.path}.defekt');
        continue;
      }
      if (isOwn) mine = found;
      for (final MapEntry(:key, :value) in found.entries) {
        final known = all[key];
        if (known == null || value.changed > known.changed) all[key] = value;
      }
    }
    return (own, mine, all);
  }

  /// One change after the other, always on top of what the files hold.
  Future<void> _next(Map<String, Object?> change) {
    if (kIsWeb) return Future.value();
    final result = _last.then((_) async {
      final (file, mine, all) = await _read();
      final time = now().millisecondsSinceEpoch;
      final fresh = <String, ({Object? value, int changed})>{
        for (final MapEntry(:key, :value) in change.entries)
          // The clock of another device may be ahead. This still counts.
          key: (value: value, changed: max(time, (all[key]?.changed ?? 0) + 1)),
      };
      if (fresh.isNotEmpty) {
        await file.parent.create(recursive: true);
        final temp = File('${file.path}.tmp');
        await temp.writeAsString(write({...mine, ...fresh}), flush: true);
        await temp.rename(file.path);
      }
      if (!isClosed) emit(DayLogState({...all, ...fresh}, true));
    });
    _last = result.catchError((Object error, StackTrace stackTrace) {
      talker.warning('Tagebuch', error, stackTrace);
    });
    return result;
  }

  static final _random = Random.secure();

  Future<void> addHabit(String name) => _next({
    'g:${now().millisecondsSinceEpoch.toRadixString(32).padLeft(10, '0')}'
        '${_random.nextInt(1 << 20).toRadixString(32).padLeft(4, '0')}': name
        .trim(),
  });

  /// Without a name the habit goes. Its days stay, so it can come back.
  Future<void> nameHabit(String id, String? name) =>
      _next({'g:$id': name?.trim()});

  Future<void> setDone(String habit, DateTime day, bool done) =>
      _next({'t:${_dayKey(day)}:$habit': done});

  Future<void> setMood(DateTime day, Mood? mood) =>
      _next({'s:${_dayKey(day)}': mood?.index});

  Future<void> setText(DateTime day, String text) =>
      _next({'w:${_dayKey(day)}': text.trim().isEmpty ? null : text.trim()});
}
