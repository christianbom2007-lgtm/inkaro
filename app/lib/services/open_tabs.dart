import 'dart:convert';

import 'package:butterfly_api/butterfly_api.dart';
import 'package:flutter/foundation.dart';
import 'package:lw_file_system/lw_file_system.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The notebooks that are open beside each other. Only the one in front is in
/// memory. Every notebook remembers its page and place by itself, so going back
/// to another one continues where it was left.
abstract final class OpenTabs {
  static const _key = 'inkaro_tabs';

  /// Beyond this the names could not be read anymore.
  static const most = 8;

  static final list = ValueNotifier<List<AssetLocation>>(const []);

  /// The one used last is at the end.
  static final _used = <AssetLocation>[];

  static void load(SharedPreferences prefs) {
    _used.clear();
    final result = <AssetLocation>[];
    try {
      for (final item in jsonDecode(prefs.getString(_key) ?? '[]') as List) {
        final tab = AssetLocation(
          remote: item['remote'] as String? ?? '',
          path: item['path'] as String,
        );
        if (tab.path.isEmpty || indexOf(tab, result) >= 0) continue;
        if (result.length < most) result.add(tab);
      }
    } catch (_) {
      result.clear();
    }
    list.value = List.unmodifiable(result);
  }

  static String _clean(String path) =>
      path.split('/').where((e) => e.isNotEmpty).join('/');

  static bool same(AssetLocation a, AssetLocation b) =>
      a.remote == b.remote && _clean(a.path) == _clean(b.path);

  static int indexOf(AssetLocation tab, [List<AssetLocation>? tabs]) =>
      (tabs ?? list.value).indexWhere((e) => same(e, tab));

  static String nameOf(AssetLocation tab) =>
      _clean(tab.path)
          .split('/')
          .last
          .replaceFirst(RegExp(r'\.t?bfly$', caseSensitive: false), '');

  static String folderOf(AssetLocation tab) {
    final parts = _clean(tab.path).split('/');
    return parts.sublist(0, parts.length - 1).join(' › ');
  }

  /// Files outside of the notes of the app are only looked at.
  static bool fits(AssetLocation location) =>
      !location.absolute &&
      _clean(location.path).isNotEmpty &&
      (location.fileType?.isNote() ?? false);

  /// [location] is in front now.
  static Future<void> opened(AssetLocation location) async {
    if (!fits(location)) return;
    _used
      ..removeWhere((e) => same(e, location))
      ..add(location);
    if (indexOf(location) >= 0) return;
    final tabs = [...list.value, location];
    while (tabs.length > most) {
      // The one that was not needed for the longest time makes room.
      int since(AssetLocation tab) => indexOf(tab, _used);
      tabs.remove(tabs.reduce((a, b) => since(b) < since(a) ? b : a));
    }
    await _save(tabs);
  }

  static Future<void> close(AssetLocation tab) =>
      _save([...list.value]..removeWhere((e) => same(e, tab)));

  static Future<void> closeOthers(AssetLocation tab) =>
      _save([...list.value]..removeWhere((e) => !same(e, tab)));

  /// The notebook or the folder at [location] is gone.
  static Future<void> removed(AssetLocation location) {
    final gone = _clean(location.path);
    return _save([
      for (final tab in list.value)
        if (tab.remote != location.remote ||
            _clean(tab.path) != gone && !_clean(tab.path).startsWith('$gone/'))
          tab,
    ]);
  }

  static Future<void> moved(
    AssetLocation from,
    AssetLocation to, {
    bool directory = false,
  }) {
    if (from.absolute || to.absolute) return Future.value();
    final before = _clean(from.path), after = _clean(to.path);
    final tabs = <AssetLocation>[];
    for (final tab in list.value) {
      final path = _clean(tab.path);
      final moved = tab.remote != from.remote
          ? tab
          : path == before
          ? to
          : directory && path.startsWith('$before/')
          ? to.copyWith(path: '$after${path.substring(before.length)}')
          : tab;
      if (indexOf(moved, tabs) < 0) tabs.add(moved);
    }
    return _save(tabs);
  }

  static Future<void> _save(List<AssetLocation> tabs) async {
    if (listEquals(tabs, list.value)) return;
    list.value = List.unmodifiable(tabs);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _key,
      jsonEncode([
        for (final tab in tabs) {'remote': tab.remote, 'path': tab.path},
      ]),
    );
  }
}
