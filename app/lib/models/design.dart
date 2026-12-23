import 'dart:convert';
import 'dart:io' show ZLibCodec;

import 'package:butterfly/cubits/settings.dart';
import 'package:butterfly/models/kit.dart';
import 'package:butterfly/theme.dart';
import 'package:flex_color_scheme/flex_color_scheme.dart';
import 'package:material_ui/material_ui.dart';

/// Everything about the look of the app and the place of its bars under one
/// name. It is kept, sent as a file or as a code, and holds nothing but values
/// from fixed choices: no pictures, no addresses and nothing that could run.
class Design {
  final String name, colors;
  final Kit kit;
  final ThemeMode mode;
  final AppFont font;
  final bool glass;
  final double strength;
  final ToolbarPosition position;
  final OptionsPanelPosition panel;
  final ToolbarSize size;
  final int rows;

  const Design({
    required this.name,
    this.colors = '',
    this.kit = const Kit(),
    this.mode = ThemeMode.dark,
    this.font = AppFont.comfortaa,
    this.glass = false,
    this.strength = .5,
    this.position = ToolbarPosition.right,
    this.panel = OptionsPanelPosition.top,
    this.size = ToolbarSize.normal,
    this.rows = 1,
  });

  Design.of(ButterflySettings settings, String name)
    : this(
        name: cleanName(name),
        colors: cleanColors(settings.design),
        kit: settings.kit.copyWith(folded: false),
        mode: settings.theme,
        font: settings.appFont,
        glass: settings.hasFlag(_glass),
        strength: settings.glassStrength,
        position: settings.toolbarPosition,
        panel: settings.optionsPanelPosition,
        size: settings.toolbarSize,
        rows: settings.toolbarRows,
      );

  static const _glass = 'glas', _mark = 'inkaro-design';
  static const fileEnding = 'inkaro-design';
  static const maxCount = 40, _maxName = 40;

  /// A name is one short line, without signs that hide or turn text around.
  static String cleanName(String name) {
    final clean = String.fromCharCodes(
      name.runes
          .where(
            (e) =>
                e >= 0x20 &&
                !(e >= 0x7F && e < 0xA0) &&
                !(e >= 0x200B && e <= 0x200F) &&
                !(e >= 0x2028 && e <= 0x202E) &&
                !(e >= 0x2066 && e <= 0x2069) &&
                !(e >= 0xD800 && e <= 0xDFFF) &&
                e != 0xFEFF,
          )
          .take(_maxName),
    ).trim();
    return clean.isEmpty ? 'Ohne Namen' : clean;
  }

  static String cleanColors(Object? design) =>
      design is String &&
          (readHex(design) != null ||
              Trio.of(design) != null ||
              FlexColor.schemesList.any((e) => e.name == design))
      ? design
      : '';

  static Design? fromJson(Object? json) {
    if (json is! Map || json[_mark] != 1) return null;
    T one<T extends Enum>(String key, List<T> values, T fallback) =>
        values.where((e) => e.name == json[key]).firstOrNull ?? fallback;
    return Design(
      name: cleanName(switch (json['name']) {
        final String name when name.length < 1000 => name,
        _ => '',
      }),
      colors: cleanColors(json['colors']),
      kit: switch (json['kit']) {
        final Map kit => Kit.fromJson(kit).copyWith(folded: false),
        _ => const Kit(),
      },
      mode: one('mode', ThemeMode.values, ThemeMode.dark),
      font: one('font', AppFont.values, AppFont.comfortaa),
      glass: json['glass'] == true,
      strength: switch (json['strength']) {
        final num n when n.isFinite => n.toDouble().clamp(0, 1),
        _ => .5,
      },
      position: one('position', ToolbarPosition.values, ToolbarPosition.right),
      panel: one(
        'panel',
        OptionsPanelPosition.values,
        OptionsPanelPosition.top,
      ),
      size: one('size', ToolbarSize.values, ToolbarSize.normal),
      rows: switch (json['rows']) {
        final int n => n.clamp(1, 4),
        _ => 1,
      },
    );
  }

  /// Reads a file. Null if it is something else.
  static Design? parse(String source) {
    if (source.length > Kit.maxLength) return null;
    try {
      return fromJson(jsonDecode(source));
    } catch (_) {
      return null;
    }
  }

  Map<String, Object?> toJson() => {
    _mark: 1,
    'name': name,
    if (colors.isNotEmpty) 'colors': colors,
    if (kit != const Kit()) 'kit': kit.toJson(),
    if (mode != ThemeMode.dark) 'mode': mode.name,
    if (font != AppFont.comfortaa) 'font': font.name,
    if (glass) 'glass': true,
    if (strength != .5) 'strength': strength,
    if (position != ToolbarPosition.right) 'position': position.name,
    if (panel != OptionsPanelPosition.top) 'panel': panel.name,
    if (size != ToolbarSize.normal) 'size': size.name,
    if (rows != 1) 'rows': rows,
  };

  /// Laid out so that somebody can read and change it by hand.
  String toFile() => const JsonEncoder.withIndent('  ').convert(toJson());

  String get fileName =>
      '${name.replaceAll(RegExp(r'[^\p{L}\p{N} _-]', unicode: true), '').trim()}'
      '.$fileEnding';

  static const linkStart = 'inkaro://design?d=';

  static final _pack = ZLibCodec(raw: true, level: 9);

  /// The same as one line, to be sent or shown as a QR code. The shorter it
  /// is, the coarser the code and the easier it is to read.
  String toLink() =>
      linkStart +
      base64Url
          .encode(_pack.encode(utf8.encode(jsonEncode(toJson()))))
          .replaceAll('=', '');

  /// No real design comes near. What unpacks from it stays small as well.
  static const _maxCode = 4000;

  /// Finds a design in a link, wherever it stands in the text.
  static Design? parseLink(String text) {
    if (text.length > 2 * Kit.maxLength) return null;
    final at = text.indexOf(linkStart);
    return at < 0
        ? null
        : parseCode(
            RegExp(r'^[A-Za-z0-9_-]*')
                .stringMatch(text.substring(at + linkStart.length))!,
          );
  }

  static Design? parseCode(String? code) {
    if (code == null || code.isEmpty || code.length > _maxCode) {
      return null;
    }
    try {
      return parse(
        utf8.decode(_pack.decode(base64Url.decode(base64Url.normalize(code)))),
      );
    } catch (_) {
      return null;
    }
  }

  /// What somebody pasted: a link, or the text of a file.
  static Design? parseAny(String text) => parseLink(text) ?? parse(text.trim());

  static (String, List<Design>) _last = ('', const []);

  /// The designs kept in the settings.
  static List<Design> parseList(String source) {
    if (source.isEmpty || source.length > maxCount * Kit.maxLength) {
      return const [];
    }
    if (_last.$1 == source) return _last.$2;
    var list = const <Design>[];
    try {
      if (jsonDecode(source) case final List json) {
        list = List.unmodifiable(
          json.take(maxCount).map(fromJson).whereType<Design>(),
        );
      }
    } catch (_) {}
    _last = (source, list);
    return list;
  }

  static String writeList(List<Design> designs) =>
      designs.isEmpty ? '' : jsonEncode([for (final e in designs) e.toJson()]);

  Design renamed(String name) => fromJson({...toJson(), 'name': name})!;

  @override
  bool operator ==(Object other) =>
      other is Design && jsonEncode(other.toJson()) == jsonEncode(toJson());

  @override
  int get hashCode => jsonEncode(toJson()).hashCode;
}
