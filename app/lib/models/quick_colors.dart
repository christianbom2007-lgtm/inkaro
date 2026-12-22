import 'package:material_leap/material_leap.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The few colours that are always at hand, chosen by the person.
abstract final class QuickColors {
  static const _key = 'schnellfarben';
  static const defaults = [
    SRGBColor(0xFF2F6BFF),
    SRGBColor(0xFFFFFFFF),
    SRGBColor(0xFFE5383B),
    SRGBColor(0xFF2FA84F),
    SRGBColor(0xFF000000),
  ];

  static List<SRGBColor> read(SharedPreferences prefs) {
    final saved = prefs
        .getStringList(_key)
        ?.map(int.tryParse)
        .nonNulls
        .map(SRGBColor.new)
        .toList();
    return saved == null || saved.isEmpty ? defaults : saved;
  }

  static Future<void> write(SharedPreferences prefs, List<SRGBColor> colors) =>
      prefs.setStringList(_key, [for (final e in colors) '${e.value}']);

  static Future<void> reset(SharedPreferences prefs) => prefs.remove(_key);
}
