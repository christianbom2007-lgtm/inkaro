import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:butterfly/cubits/settings.dart';
import 'package:butterfly/models/design.dart';
import 'package:butterfly/models/kit.dart';
import 'package:butterfly/models/kit_presets.dart';
import 'package:butterfly/services/photo_colors.dart';
import 'package:butterfly/theme.dart';
import 'package:butterfly/widgets/look.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

const own = Design(
  name: 'Vorlesung 1',
  colors: 'welt:#112233#eeeeee#ff8800',
  kit: Kit(
    symbols: SymbolStyle.duo,
    tempo: 1.5,
    otherHeadings: true,
    dark: {
      Part.ground: Tint(Color(0xFF101820)),
      Part.panel: Tint.like(Part.ground, 12),
    },
    bars: {Part.mark: Tint.like(Part.accent, -20)},
  ),
  mode: ThemeMode.light,
  font: AppFont.roboto,
  glass: true,
  strength: .8,
  position: ToolbarPosition.left,
  panel: OptionsPanelPosition.bottom,
  size: ToolbarSize.compact,
  rows: 2,
);

void main() {
  test('a design survives the file, the link and the settings', () {
    expect(Design.parse(own.toFile()), own);
    expect(Design.parseAny('Schau mal: ${own.toLink()} !'), own);
    final query = Uri.parse(own.toLink()).queryParameters['d'];
    expect(Design.parseCode(query), own);
    expect(Design.parseList(Design.writeList([own, own])), [own, own]);
    // A camera has to read it.
    expect(own.toLink().length, lessThan(500));
  });

  test('what others send cannot do harm', () {
    for (final junk in [
      '',
      '{}',
      '[]',
      'inkaro://design?d=',
      'inkaro://design?d=%%%',
      'inkaro://design?d=AAAA',
      '{"inkaro-design":2}',
      ' ' * 200000,
      '${'[' * 9000}${']' * 9000}',
    ]) {
      expect(Design.parseAny(junk), isNull);
    }
    final design = Design.parse(
      jsonEncode({
        'inkaro-design': 1,
        'name': 'a\u202Eb\u200B\n\u0007${'x' * 500}',
        'colors': 'https://example.com',
        'strength': 99,
        'rows': 1000,
        'position': 'nowhere',
        'glass': 'yes',
        'kit': {
          'tempo': 1e9,
          'dark': {
            'ground': 'panel+0',
            'panel': 'ground+0',
            'ink': '#12345g',
            'accent': 'accent+5',
            'line': 'x' * 100,
          },
        },
      }),
    )!;
    expect(design.name, startsWith('abx'));
    expect(design.name.length, 40);
    expect(design.colors, '');
    expect(design.rows, 4);
    expect(design.strength, 1);
    expect(design.glass, isFalse);
    expect(design.kit.tempo, 2);
    // Two that follow each other end at what the design has.
    final colors = getThemeData(
      '',
      true,
      null,
      null,
      false,
      AppFont.comfortaa,
      design.kit,
    ).colorScheme;
    expect(colors.surface, inkaroDark.surface);
  });

  test('no choice of colours makes the text unreadable', () {
    final random = Random(5);
    Tint any() => random.nextInt(4) == 0
        ? Tint.like(
            Part.values[random.nextInt(Part.values.length)],
            random.nextInt(200) - 100,
          )
        : Tint(Color(0xFF000000 | random.nextInt(1 << 24)));
    for (var i = 0; i < 2000; i++) {
      final tints = {
        for (final part in Part.ofApp)
          if (random.nextBool()) part: any(),
      };
      final colors = paintScheme(i.isEven ? inkaroDark : inkaroLight, tints);
      for (final ground in [
        colors.surface,
        colors.surfaceContainerLow,
        colors.surfaceContainer,
        colors.surfaceContainerHigh,
      ]) {
        if (!tints.containsKey(Part.ground) && !tints.containsKey(Part.panel)) {
          break;
        }
        expect(
          contrastOf(ground, colors.onSurface),
          greaterThan(4.3),
          reason: '$tints',
        );
      }
      expect(
        contrastOf(colors.primaryContainer, colors.onPrimaryContainer),
        greaterThan(4.4),
      );
      final bar = barScheme(
        colors,
        Kit(bars: {for (final part in Part.ofBars) part: any()}),
      );
      expect(
        contrastOf(bar.surfaceContainerLow, bar.onSurface),
        greaterThan(1.7),
      );
    }
  });

  test('a followed colour changes with the one it follows', () {
    const tints = {Part.line: Tint.like(Part.accent, -20)};
    Color line(Color accent) => colorOf(Part.line, tints, (part) => accent);
    expect(line(const Color(0xFFFFFFFF)), const Color(0xFFCCCCCC));
    expect(line(const Color(0xFF000000)), const Color(0xFF000000));
  });

  test('the logo wears the accent that was chosen', () {
    const orange = Color(0xFFD9824A);
    const kit = Kit(dark: {Part.accent: Tint(orange)});
    expect(accentInUse('', kit, true), orange);
    expect(accentInUse('', kit, false), inkaroBlue);
    expect(accentInUse('welt:forest', kit, false), ColorWorld.forest.main);
    expect(crystalSvg(orange), isNot(contains('#14161b')));
  });

  test('a photo gives a colour world', () {
    final pixels = BytesBuilder();
    void area(int count, int r, int g, int b) {
      for (var i = 0; i < count; i++) {
        pixels.add([r, g, b, 255]);
      }
    }

    area(2000, 20, 50, 110);
    area(1500, 235, 230, 215);
    area(300, 240, 130, 30);
    final trio = trioOfPixels(pixels.toBytes());
    expect(HSLColor.fromColor(trio.main).hue, closeTo(220, 15));
    expect(trio.paper.computeLuminance(), greaterThan(.75));
    expect(HSLColor.fromColor(trio.accent).hue, closeTo(29, 15));
    expect(Trio.of(trio.design)?.design, trio.design);
    expect(trioOfPixels(Uint8List(0)), isA<Trio>());
  });

  test('one step back restores what a design changed', () async {
    SharedPreferences.setMockInitialValues({});
    final cubit = SettingsCubit(await SharedPreferences.getInstance());
    final before = cubit.state;
    await cubit.applyDesign(own);
    expect(Design.of(cubit.state, own.name), own);
    // Another arrangement of the bars leaves the colours alone.
    await KitPreset.thumb.choose(cubit);
    expect(cubit.state.kit.dark, own.kit.dark);
    expect(cubit.state.kit.symbols, SymbolStyle.duo);
    expect(KitPreset.of(cubit.state), KitPreset.thumb);
    await cubit.undoKit();
    await cubit.changeDesigns([own]);
    await cubit.undoKit();
    expect(Design.of(cubit.state, 'x'), Design.of(before, 'x'));
    expect(cubit.state.designs, [own]);
  });
}
