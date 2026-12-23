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

  const Favorites({
    this.paper = Paper.standardDark,
    this.palette = CoverPalette.inkaro,
    this.design = CoverDesign.diamond,
    this.style,
  });

  static final current = ValueNotifier(const Favorites());

  static const _paper = 'inkaro_paper',
      _palette = 'inkaro_palette',
      _design = 'inkaro_design',
      _style = 'inkaro_cover_style',
      _welcome = 'inkaro_welcome_done';

  static void load(SharedPreferences prefs) {
    final design = prefs.getString(_design);
    current.value = Favorites(
      paper:
          Paper.all
              .where((e) => e.name == prefs.getString(_paper))
              .firstOrNull ??
          Paper.standardDark,
      palette:
          CoverPalette.all
              .where((e) => e.name == prefs.getString(_palette))
              .firstOrNull ??
          CoverPalette.inkaro,
      design: design == ''
          ? null
          : CoverDesign.values.where((e) => e.name == design).firstOrNull ??
                CoverDesign.diamond,
      style: CoverStyle.values
          .where((e) => e.name == prefs.getString(_style))
          .firstOrNull,
    );
  }

  Future<void> save() async {
    current.value = this;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_paper, paper.name);
    await prefs.setString(_palette, palette.name);
    await prefs.setString(_design, design?.name ?? '');
    await prefs.setString(_style, style?.name ?? '');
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
  }) => Favorites(
    paper: paper ?? this.paper,
    palette: palette ?? this.palette,
    design: design == null ? this.design : design(),
    style: style == null ? this.style : style(),
  );
}
