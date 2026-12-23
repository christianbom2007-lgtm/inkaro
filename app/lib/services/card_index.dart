import 'dart:convert';
import 'dart:typed_data';

import 'package:butterfly/models/flashcards.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A notebook somebody learns from.
class LearnedNote {
  final String path;

  /// The day of each card.
  final List<int> days;
  const LearnedNote(this.path, this.days);

  String get name => path.split('/').last.replaceFirst(RegExp(r'\.bfly$'), '');
  int dueOn(int today) => days.where((e) => e <= today).length;
}

/// Reads only what is known about the notebook as a whole, not its pages.
List<int> readDueDays((Uint8List, String?) input) {
  final (bytes, password) = input;
  final info = NoteFile(bytes).load(password: password)?.getInfo();
  return info == null ? const [] : dueDays(info.extra);
}

/// Which notebooks have cards. A notebook is only read again once it changed,
/// so that a full shelf does not slow the start page down.
class CardIndex {
  static const _key = 'karten_verzeichnis';
  Map<String, List<int>>? _known;

  Future<List<LearnedNote>> read(
    Iterable<({String path, String version})> files,
    Future<List<int>> Function(String path) readDays,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final known = _known ??= _parse(prefs.getString(_key));
    final now = <String, List<int>>{}, result = <LearnedNote>[];
    for (final (:path, :version) in files) {
      final days = now[version] = known[version] ?? await readDays(path);
      if (days.isNotEmpty) result.add(LearnedNote(path, days));
    }
    if (now.length != known.length || !now.keys.every(known.containsKey)) {
      _known = now;
      await prefs.setString(_key, jsonEncode(now));
    }
    return result;
  }

  static Map<String, List<int>> _parse(String? text) {
    try {
      return {
        for (final MapEntry(:key, :value)
            in (jsonDecode(text ?? '{}') as Map).entries)
          key as String: (value as List).cast<int>().toList(),
      };
    } catch (_) {
      return {};
    }
  }
}
