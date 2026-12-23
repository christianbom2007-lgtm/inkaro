import 'dart:convert';

import 'package:butterfly/models/paper.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:material_ui/material_ui.dart';

const _colorKeys = {
  'color',
  'foreground',
  'background',
  'fillColor',
  'tint',
  'decorationColor',
  'backgroundColor',
};

/// What dark paper is made of and what light paper has in its place.
const _paper = {
  '#1f2126': '#ffffff',
  '#454a54': '#c7ccd6',
  '#6b7280': '#8d96a6',
  '#c75c5c': '#d97373',
};

/// Light becomes dark and the other way round, the hue stays. Markers keep
/// what they are, since they are seen through.
int lightInk(int argb) {
  final color = Color(argb);
  if (color.a < .8) return argb;
  final hsl = HSLColor.fromColor(color);
  var turned = hsl.withLightness(1 - hsl.lightness).toColor();
  // A yellow pen would hardly be seen on white.
  if (hsl.lightness > .4 && turned.computeLuminance() > .5) {
    turned = HSLColor.fromColor(turned).withLightness(.36).toColor();
  }
  return turned.toARGB32();
}

Object? _turn(Object? json) => switch (json) {
  final Map map => {
    for (final MapEntry(:key, :value) in map.entries)
      key: _colorKeys.contains(key) && value is int
          ? lightInk(value)
          : _turn(value),
  },
  final List list => [for (final item in list) _turn(item)],
  _ => json,
};

PadElement _turnElement(PadElement element) => switch (element) {
  // A picture would look like a negative.
  ImageElement() || SvgElement() || PdfElement() => element,
  _ => PadElement.fromJson(
    (_turn(jsonDecode(jsonEncode(element))) as Map).cast<String, dynamic>(),
  ),
};

/// The page as it would be on white paper, so that printing it does not cost
/// half a cartridge. Light pages and covers come back as they are.
DocumentPage lightPage(DocumentPage page) {
  if (!isDarkPaper(page.backgrounds)) return page;
  return page.copyWith(
    backgrounds: [
      for (final background in page.backgrounds)
        if (background is SvgBackground &&
            background.extra['papier'] == 'dunkel')
          background.copyWith(
            source: _turnPaper(background.source),
            extra: {...background.extra, 'papier': 'hell'},
          )
        else
          background,
    ],
    layers: [
      for (final layer in page.layers)
        layer.copyWith(
          content: [for (final element in layer.content) _turnElement(element)],
        ),
    ],
  );
}

String _turnPaper(String source) {
  final data = Uri.tryParse(source)?.data;
  if (data == null) return source;
  final svg = utf8
      .decode(data.contentAsBytes())
      .replaceAllMapped(
        RegExp('#[0-9a-fA-F]{6}'),
        (e) => _paper[e[0]!.toLowerCase()] ?? e[0]!,
      );
  return UriData.fromBytes(
    utf8.encode(svg),
    mimeType: 'image/svg+xml',
  ).toString();
}
