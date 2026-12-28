import 'dart:async';

import 'package:butterfly/dialogs/flashcards.dart';
import 'package:butterfly/models/flashcards.dart';
import 'package:butterfly/services/logger.dart';
import 'package:butterfly/widgets/feel.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:collection/collection.dart';
import 'package:lw_file_system/lw_file_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:synchronized/synchronized.dart';

/// Puts [changes] on top of what the notebook knows about its cards.
NoteData withLearned(
  NoteData note,
  Map<String, Map<String, dynamic>> found,
  Map<String, Map<String, dynamic>> changes,
) {
  final info = note.getInfo() ?? const DocumentInfo();
  final all = storedCards(info.extra);
  return note.setInfo(
    info.copyWith(
      extra: {
        ...info.extra,
        flashcardsKey: {
          ...found,
          ...all,
          for (final MapEntry(:key, :value) in changes.entries)
            key: {...?found[key], ...?all[key], ...value},
        },
      },
    ),
  );
}

/// Goes through the cards of one notebook after the other without opening
/// them, which takes long for thick ones on a phone.
Future<void> learnNotes(
  BuildContext context,
  TypedDirectoryFileSystem<NoteFile> system,
  List<({String path, String name})> notes,
) async {
  for (final (index, note) in notes.indexed) {
    if (!context.mounted) return;
    final goOn = await _learn(
      context,
      system,
      note.path,
      notes.elementAtOrNull(index + 1)?.name,
    );
    if (!goOn) return;
  }
}

Future<NoteData> _read(
  TypedDirectoryFileSystem<NoteFile> system,
  String path,
) async {
  final asset = await system.getAsset(path);
  final file = asset is FileSystemFile<NoteFile> ? asset.data : null;
  final note = file == null || file.isEncrypted() ? null : file.load();
  return note ?? (throw StateError('$path ist nicht lesbar'));
}

Future<bool> _learn(
  BuildContext context,
  TypedDirectoryFileSystem<NoteFile> system,
  String path,
  String? next,
) async {
  final note = await _read(system, path);
  final extra = note.getInfo()?.extra ?? const <String, dynamic>{};
  final today = dayNumber(DateTime.now());
  final (cards, found) = await findCards(note, extra, today);
  var changes = <String, Map<String, dynamic>>{};
  // From the first look on the day page counts them as well.
  var first =
      cards.isNotEmpty &&
      !const DeepCollectionEquality().equals(found, storedCards(extra));
  final lock = Lock();

  Future<void> save() => lock.synchronized(() async {
    if (changes.isEmpty && !first) return;
    final taken = changes, isFirst = first;
    changes = {};
    first = false;
    try {
      // It may have been synchronised meanwhile.
      final now = await _read(system, path);
      await system.updateFile(path, withLearned(now, found, taken).toFile());
    } catch (_) {
      changes = {
        ...taken,
        for (final MapEntry(:key, :value) in changes.entries)
          key: {...?taken[key], ...value},
      };
      first = isFirst;
      rethrow;
    }
  });

  if (!context.mounted) return false;
  // Whoever leaves the app may not come back to this dialog.
  final life = AppLifecycleListener(
    onHide: () => unawaited(
      save().catchError(
        (Object error, StackTrace stackTrace) =>
            talker.error('Lernstand', error, stackTrace),
      ),
    ),
  );
  try {
    final goOn = await openDialog<bool>(
      context: context,
      builder: (_) => FlashcardsDialog(
        note: note,
        cards: cards,
        today: today,
        next: next,
        onChanged: (id, change) => changes[id] = {...?changes[id], ...change},
      ),
    );
    await save();
    return goOn ?? false;
  } finally {
    life.dispose();
  }
}
