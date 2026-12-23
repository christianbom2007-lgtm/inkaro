import 'dart:convert';

import 'package:butterfly/models/cover.dart';
import 'package:butterfly/models/cover_art.dart';
import 'package:butterfly/models/paper.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// What the person picked in the introduction. New notebooks start with it.
class Favorites {
  final Paper paper;
  final CoverPalette palette;
  final CoverDesign? design;

  /// Null for the style that suits each picture.
  final CoverStyle? style;

  /// Colours somebody mixed.
  final List<CoverPalette> own;

  const Favorites({
    this.paper = Paper.standardDark,
    this.palette = CoverPalette.inkaro,
    this.design = CoverDesign.diamond,
    this.style,
    this.own = const [],
  });

  static final current = ValueNotifier(const Favorites());

  static const _paper = 'inkaro_paper',
      _palette = 'inkaro_palette',
      _design = 'inkaro_design',
      _style = 'inkaro_cover_style',
      _own = 'inkaro_paletten',
      _welcome = 'inkaro_welcome_done';

  static void load(SharedPreferences prefs) {
    final design = prefs.getString(_design);
    final own = readOwn(prefs.getString(_own));
    current.value = Favorites(
      paper:
          Paper.all
              .where((e) => e.name == prefs.getString(_paper))
              .firstOrNull ??
          Paper.standardDark,
      palette:
          [
            ...own,
            ...CoverPalette.all,
          ].where((e) => e.name == prefs.getString(_palette)).firstOrNull ??
          CoverPalette.inkaro,
      design: design == ''
          ? null
          : CoverDesign.values.where((e) => e.name == design).firstOrNull ??
                CoverDesign.diamond,
      style: CoverStyle.values
          .where((e) => e.name == prefs.getString(_style))
          .firstOrNull,
      own: own,
    );
  }

  static const maxOwn = 12;

  static List<CoverPalette> readOwn(String? stored) {
    if (stored == null || stored.length > 4000) return const [];
    try {
      return [
        for (final item in (jsonDecode(stored) as List).take(maxOwn))
          ?CoverPalette.parse(item),
      ];
    } catch (_) {
      return const [];
    }
  }

  /// Puts [palette] in the place of [old]. Without one of them it is added or
  /// taken away.
  Future<void> replaceOwn(CoverPalette? old, CoverPalette? palette) async {
    final list = [
      for (final e in own)
        if (e == old) ?palette else if (e != palette) e,
      if (palette != null && !own.contains(old)) palette,
    ];
    await copyWith(
      own: list.length > maxOwn ? list.sublist(list.length - maxOwn) : list,
      palette: old != null && old == this.palette
          ? palette ?? CoverPalette.inkaro
          : null,
    ).save();
  }

  Future<void> save() async {
    current.value = this;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_paper, paper.name);
    await prefs.setString(_palette, palette.name);
    await prefs.setString(_design, design?.name ?? '');
    await prefs.setString(_style, style?.name ?? '');
    await prefs.setString(_own, jsonEncode(own));
  }

  static Future<bool> get isWelcomeDone async =>
      (await SharedPreferences.getInstance()).getBool(_welcome) ?? false;

  static Future<void> finishWelcome() async =>
      (await SharedPreferences.getInstance()).setBool(_welcome, true);

  Favorites copyWith({
    Paper? paper,
    CoverPalette? palette,
    CoverDesign? Function()? design,
    CoverStyle? Function()? style,
    List<CoverPalette>? own,
  }) => Favorites(
    paper: paper ?? this.paper,
    palette: palette ?? this.palette,
    design: design == null ? this.design : design(),
    style: style == null ? this.style : style(),
    own: own ?? this.own,
  );
}
