import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:butterfly/models/own_event.dart';
import 'package:butterfly/services/logger.dart';
import 'package:butterfly/services/trash.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

/// The notebook that belongs to an event. Without a path it was taken away.
typedef EventNote = ({String? path, int changed});

class OwnEventsState {
  /// Also what was deleted, because other devices have to hear of it.
  final Map<String, OwnEvent> all;
  final Map<String, EventNote> notes;
  final bool loaded;
  const OwnEventsState([
    this.all = const {},
    this.notes = const {},
    this.loaded = false,
  ]);

  Iterable<OwnEvent> get events => all.values.where((e) => !e.deleted);
}

/// The events of this app. They lie in the folder of the notes and travel with
/// them, whatever they are synchronised with.
///
/// Every device only writes into a file of its own and reads all of them. The
/// newest entry counts. So two devices never change the same file, and nothing
/// gets lost when both were offline.
class OwnEvents extends Cubit<OwnEventsState> {
  static const _device = 'geraet_kennung', _maxBytes = 8 * 1024 * 1024;
  static final _name = RegExp(r'^Inkaro Termine [0-9a-f]{8}\b.*\.json$');

  /// Not a note, although it lies between them.
  static bool isOurFile(String path) =>
      _file(path).startsWith('Inkaro Termine ') &&
      !path.toLowerCase().endsWith('.bfly');

  static String _file(String path) => path.split(RegExp(r'[/\\]')).last;

  final Future<Directory> Function() folder;
  final DateTime Function() now;
  final _listening = <StreamSubscription<void>>[];
  Future<void> _last = Future.value();

  OwnEvents({Future<Directory> Function()? folder, this.now = DateTime.now})
    : folder = folder ?? (() async => (await openNoteStore()).root),
      super(const OwnEventsState());

  /// Reads them now and whenever [changes] says that files arrived.
  Future<void> start([Stream<void>? changes]) {
    if (changes != null) {
      _listening.add(changes.listen((_) => unawaited(load())));
    }
    _listening.add(
      movedNotes.listen((e) => unawaited(noteMoved(e.from, e.to))),
    );
    return load();
  }

  @override
  Future<void> close() async {
    for (final e in _listening) {
      await e.cancel();
    }
    return super.close();
  }

  Future<void> load() => _next((_) {});

  /// The file of this device and what all files hold together.
  Future<(File, OwnEventsState mine, OwnEventsState all)> _read() async {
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
    final own = File(p.join(root.path, 'Inkaro Termine $device.json'));
    final files = <File>[
      if (await root.exists())
        await for (final entity in root.list(followLinks: false))
          if (entity is File && _name.hasMatch(_file(entity.path))) entity,
    ];
    var mine = const OwnEventsState();
    final events = <String, OwnEvent>{}, notes = <String, EventNote>{};
    for (final file in files) {
      final OwnEventsState found;
      try {
        if (await file.length() > _maxBytes) continue;
        found = parse(await file.readAsString());
      } on FormatException catch (error, stackTrace) {
        // One broken file must not hide the events of the others.
        talker.warning('Termine nicht lesbar', error, stackTrace);
        // Nothing may be written over what could still be rescued.
        if (p.equals(file.path, own.path)) {
          await file.rename('${file.path}.defekt');
        }
        continue;
      }
      if (p.equals(file.path, own.path)) mine = found;
      for (final MapEntry(:key, :value) in found.all.entries) {
        final known = events[key];
        if (known == null || value.changed > known.changed) events[key] = value;
      }
      for (final MapEntry(:key, :value) in found.notes.entries) {
        final known = notes[key];
        if (known == null || value.changed > known.changed) notes[key] = value;
      }
    }
    return (own, mine, OwnEventsState(events, notes, true));
  }

  static OwnEventsState parse(String text) {
    final json = jsonDecode(text);
    if (json is! Map) throw const FormatException('Keine Termine');
    final events = <String, OwnEvent>{}, notes = <String, EventNote>{};
    for (final entry in json['events'] is List ? json['events'] : const []) {
      final event = OwnEvent.read(entry);
      if (event != null) events[event.id] = event;
    }
    final links = json['notes'];
    for (final MapEntry(:key, :value)
        in (links is Map ? links : const {}).entries) {
      if (key is! String || value is! Map) continue;
      final path = value['path'], changed = value['changed'];
      if (changed is! int || path is! String?) continue;
      notes[key] = (path: path, changed: changed);
    }
    return OwnEventsState(events, notes, true);
  }

  static String write(OwnEventsState state) => jsonEncode({
    'version': 1,
    'events': [for (final event in state.all.values) event.toJson()],
    'notes': {
      for (final MapEntry(:key, :value) in state.notes.entries)
        key: {'path': ?value.path, 'changed': value.changed},
    },
  });

  /// One change after the other, always on top of what the files hold.
  Future<void> _next(void Function(_Draft draft) change) {
    if (kIsWeb) return Future.value();
    final result = _last.then((_) async {
      final (file, mine, all) = await _read();
      final draft = _Draft(all, now().millisecondsSinceEpoch);
      change(draft);
      if (draft.events.isNotEmpty || draft.notes.isNotEmpty) {
        await file.parent.create(recursive: true);
        final temp = File('${file.path}.tmp');
        await temp.writeAsString(
          write(
            OwnEventsState(
              {...mine.all, ...draft.events},
              {...mine.notes, ...draft.notes},
            ),
          ),
          flush: true,
        );
        await temp.rename(file.path);
      }
      if (!isClosed) {
        emit(
          OwnEventsState(
            {...all.all, ...draft.events},
            {...all.notes, ...draft.notes},
            true,
          ),
        );
      }
    });
    _last = result.catchError((Object error, StackTrace stackTrace) {
      talker.warning('Eigene Termine', error, stackTrace);
    });
    return result;
  }

  static final _random = Random.secure();
  String newId() =>
      '${now().millisecondsSinceEpoch.toRadixString(32)}'
      '${_random.nextInt(1 << 30).toRadixString(32).padLeft(6, '0')}';

  /// Adds events or changes them. Throws if they could not be written.
  Future<void> put(List<OwnEvent> events) => _next((draft) {
    for (final event in events) {
      draft.events[event.id] = event.copyWith(changed: draft.after(event.id));
    }
  });

  Future<void> remove(String id) => _next((draft) {
    draft.events[id] = OwnEvent.gone(id, draft.after(id));
  });

  Future<void> link(String key, String? path) => _next((draft) {
    final known = draft.before.notes[key]?.changed ?? 0;
    draft.notes[key] = (path: path, changed: max(draft.time, known + 1));
  });

  /// A notebook was renamed or moved, and the events go with it.
  Future<void> noteMoved(String from, String to) => _next((draft) {
    for (final MapEntry(:key, :value) in draft.before.notes.entries) {
      final path = value.path;
      if (path == null || path != from && !path.startsWith('$from/')) continue;
      draft.notes[key] = (
        path: to + path.substring(from.length),
        changed: max(draft.time, value.changed + 1),
      );
    }
  });
}

class _Draft {
  final OwnEventsState before;
  final int time;
  final events = <String, OwnEvent>{};
  final notes = <String, EventNote>{};
  _Draft(this.before, this.time);

  /// The clock of another device may be ahead. The change still has to count.
  int after(String id) => max(time, (before.all[id]?.changed ?? 0) + 1);
}
