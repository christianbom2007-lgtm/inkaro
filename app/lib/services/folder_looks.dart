import 'dart:convert';

import 'package:butterfly/theme.dart';
import 'package:butterfly/widgets/symbol.dart';
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The colours a folder can have. All of them can be read on the bright and on
/// the dark ground of the sidebar.
enum FolderColor {
  blue('Blau', Color(0xFF5B8DEF)),
  teal('Türkis', Color(0xFF2FA69A)),
  green('Grün', Color(0xFF4CA464)),
  yellow('Gelb', Color(0xFFC9992B)),
  orange('Orange', Color(0xFFE07B39)),
  red('Rot', Color(0xFFE0605E)),
  pink('Pink', Color(0xFFD565A4)),
  violet('Violett', Color(0xFF9676E8));

  final String label;
  final Color color;
  const FolderColor(this.label, this.color);
}

enum FolderSymbol {
  folder('Ordner', PhosphorIconsLight.folder),
  book('Buch', PhosphorIconsLight.bookOpen),
  school('Schule', PhosphorIconsLight.graduationCap),
  maths('Rechnen', PhosphorIconsLight.mathOperations),
  code('Code', PhosphorIconsLight.code),
  data('Daten', PhosphorIconsLight.database),
  chart('Wirtschaft', PhosphorIconsLight.chartLineUp),
  law('Recht', PhosphorIconsLight.scales),
  science('Labor', PhosphorIconsLight.flask),
  health('Medizin', PhosphorIconsLight.heartbeat),
  nature('Natur', PhosphorIconsLight.leaf),
  world('Welt', PhosphorIconsLight.globe),
  speech('Sprachen', PhosphorIconsLight.chatText),
  music('Musik', PhosphorIconsLight.musicNotes),
  art('Kunst', PhosphorIconsLight.palette),
  work('Arbeit', PhosphorIconsLight.briefcase),
  home('Zuhause', PhosphorIconsLight.house),
  idea('Ideen', PhosphorIconsLight.lightbulb);

  final String label;
  final IconData icon;
  const FolderSymbol(this.label, this.icon);
}

/// [world] is the design the app wears in this folder.
typedef FolderLook = ({FolderColor? color, FolderSymbol symbol, String? world});

/// Colour and symbol of the folders, by their path on this device.
class FolderLooks {
  static const _key = 'inkaro_ordner';
  static const usual = (
    color: null as FolderColor?,
    symbol: FolderSymbol.folder,
    world: null as String?,
  );

  static final all = ValueNotifier<Map<String, FolderLook>>(const {});

  static FolderLook of(String path) => all.value[path] ?? usual;

  /// The world of the closest folder around [path] that has one.
  static String? worldAt(String? path) {
    while (path != null) {
      if (all.value[path]?.world case final world?) return world;
      final cut = path.lastIndexOf('/');
      path = cut < 0 ? null : path.substring(0, cut);
    }
    return null;
  }

  static void load(SharedPreferences prefs) =>
      all.value = read(prefs.getString(_key) ?? '');

  /// What cannot be read counts as not set.
  static Map<String, FolderLook> read(String source) {
    Object? json;
    try {
      json = jsonDecode(source);
    } catch (_) {}
    return {
      if (json is Map)
        for (final MapEntry(:key, :value) in json.entries)
          if (key is String && value is Map)
            key: (
              color: FolderColor.values
                  .where((e) => e.name == value['color'])
                  .firstOrNull,
              symbol:
                  FolderSymbol.values
                      .where((e) => e.name == value['symbol'])
                      .firstOrNull ??
                  FolderSymbol.folder,
              world: switch (value['world']) {
                final String design when Trio.of(design) != null => design,
                _ => null,
              },
            ),
    };
  }

  static Future<void> _save(Map<String, FolderLook> looks) async {
    all.value = Map.unmodifiable({
      for (final e in looks.entries)
        if (e.value != usual) e.key: e.value,
    });
    await (await SharedPreferences.getInstance()).setString(
      _key,
      jsonEncode({
        for (final e in all.value.entries)
          e.key: {
            'color': ?e.value.color?.name,
            'symbol': e.value.symbol.name,
            'world': ?e.value.world,
          },
      }),
    );
  }

  static Future<void> put(String path, FolderLook look) =>
      _save({...all.value, path: look});

  /// Goes along with a folder and all below it.
  static Future<void> moved(String from, String to) async {
    String clean(String path) =>
        path.split('/').where((e) => e.isNotEmpty).join('/');
    from = clean(from);
    to = clean(to);
    bool isBelow(String path) => path == from || path.startsWith('$from/');
    if (from == to || !all.value.keys.any(isBelow)) return;
    await _save({
      for (final MapEntry(:key, :value) in all.value.entries)
        isBelow(key) ? '$to${key.substring(from.length)}' : key: value,
    });
  }
}
