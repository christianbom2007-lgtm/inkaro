import 'package:butterfly/cubits/settings.dart';
import 'package:butterfly/services/folder_looks.dart';
import 'package:butterfly/theme.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The worlds of colours somebody likes, and the place that brings its own.
class Worlds {
  static const _key = 'inkaro_welten', maxLiked = 60;
  static const seasonFlag = 'jahreszeiten';

  /// Designs, so that own ones can be liked too.
  static final liked = ValueNotifier<List<String>>(const []);

  /// The folder that is shown and the notebook that is open.
  static final folder = ValueNotifier<String?>(null),
      note = ValueNotifier<String?>(null);

  static final changes = Listenable.merge([folder, note, FolderLooks.all]);

  static void load(SharedPreferences prefs) => liked.value = [
    for (final design in prefs.getStringList(_key) ?? const <String>[])
      if (Trio.of(design) != null) design,
  ];

  static Future<void> like(String design, bool like) async {
    liked.value = [
      if (like) design,
      for (final other in liked.value.take(maxLiked))
        if (other != design) other,
    ];
    await (await SharedPreferences.getInstance()).setStringList(
      _key,
      liked.value,
    );
  }

  /// What the app wears now: the world of the folder, else the one of the time
  /// of the year, else the one that was chosen.
  static String designOf(ButterflySettings settings, {DateTime? now}) =>
      FolderLooks.worldAt(note.value ?? folder.value) ??
      usualDesign(settings, now: now);

  static String usualDesign(ButterflySettings settings, {DateTime? now}) =>
      settings.hasFlag(seasonFlag)
      ? ColorWorld.ofSeason(now ?? DateTime.now()).design
      : settings.design;
}
