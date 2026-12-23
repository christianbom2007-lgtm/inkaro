import 'dart:math';

import 'package:butterfly/cubits/settings.dart';
import 'package:butterfly/models/kit.dart';
import 'package:butterfly/models/kit_presets.dart';
import 'package:butterfly/widgets/look.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('every preset survives being stored', () {
    for (final preset in KitPreset.values) {
      expect(Kit.parse(preset.kit.toString()), preset.kit);
    }
    final own = const Kit().copyWith(
      place: () => (.25, .75),
      bars: {
        Part.bar: const Tint(Color(0xFF123456)),
        Part.symbol: const Tint.like(Part.accent, -20),
      },
      buttons: [TitleButton.scan],
      sections: ['all', '-map'],
      dayParts: ['tasks', '-weather'],
    );
    expect(Kit.parse(own.toString()), own);
    expect(own.copyWith(place: () => null, bars: {}).bars, isEmpty);
  });

  test('nothing wrong or foreign gets through', () {
    for (final junk in [
      'nope',
      '[]',
      '42',
      'null',
      '{',
      '{"look":"<script>"}',
      ' ' * (Kit.maxLength + 1),
      '{"radius":1e999,"bar":"javascript:alert(1)","place":[1]}',
      '{"merged":"yes","buttons":"scan","look":7,"symbol":"#12345"}',
      '{"bar":"#123456\\n","mark":"url(#x)"}',
    ]) {
      expect(Kit.parse(junk), const Kit(), reason: junk.trim());
    }
    final kit = Kit.parse(
      '{"radius":9000,"inset":-5,"shadow":99,"place":[-3,7],'
      '"buttons":["scan","scan","hack"],"extra":{"a":1},'
      '"sections":["day","-map","../x",7,"<b>"]}',
    );
    expect(kit.radius, Kit.radiusRange.$2);
    expect(kit.inset, 0);
    expect(kit.shadow, Kit.shadowRange.$2);
    expect(kit.place, (0.0, 1.0));
    expect(kit.buttons, [TitleButton.scan]);
    expect(kit.sections, ['day', '-map']);
    expect(kit.toString(), isNot(contains('extra')));
  });

  test('random values never break it', () {
    final random = Random(7);
    Object? any(int depth) => switch (random.nextInt(depth > 2 ? 5 : 7)) {
      0 => null,
      1 => random.nextBool(),
      2 => random.nextInt(1 << 32) * (random.nextBool() ? 1 : -1),
      3 => random.nextDouble() * 100,
      4 => String.fromCharCodes([
        for (var i = 0; i < random.nextInt(9); i++) random.nextInt(0x300),
      ]),
      5 => [for (var i = 0; i < random.nextInt(4); i++) any(depth + 1)],
      _ => {'${random.nextInt(9)}': any(depth + 1)},
    };
    for (var i = 0; i < 3000; i++) {
      final kit = Kit.fromJson({
        for (final key in const Kit(place: (0, 0)).toJson().keys) key: any(0),
        'bar': any(0),
      });
      expect(kit.radius, inInclusiveRange(0, 28));
      expect(Kit.parse(kit.toString()), kit);
    }
  });

  test('symbols can always be made readable', () {
    final random = Random(3);
    for (var i = 0; i < 500; i++) {
      final ground = Color(0xFF000000 | random.nextInt(1 << 24));
      final ink = Color(0xFF000000 | random.nextInt(1 << 24));
      expect(
        contrastOf(ground, readableOn(ground, ink, least: 4.5)),
        greaterThanOrEqualTo(4.4),
      );
      final colors = barTheme(
        ThemeData(),
        Kit(bars: {Part.bar: Tint(ground)}),
      ).colorScheme;
      expect(contrastOf(ground, colors.onSurface), greaterThan(4.4));
      expect(
        contrastOf(colors.primaryContainer, colors.onPrimaryContainer),
        greaterThan(4.4),
      );
    }
  });

  test('a bar let go near an edge goes there', () {
    const size = Size(1280, 800);
    expect(edgeAt(const Offset(30, 400), size), BarEdge.left);
    expect(edgeAt(const Offset(1250, 400), size), BarEdge.right);
    expect(edgeAt(const Offset(640, 20), size), BarEdge.top);
    expect(edgeAt(const Offset(640, 790), size), BarEdge.bottom);
    expect(edgeAt(const Offset(640, 400), size), isNull);
  });

  test('presets, one step back and the way to the start', () async {
    SharedPreferences.setMockInitialValues({});
    final cubit = SettingsCubit(await SharedPreferences.getInstance());
    addTearDown(cubit.close);
    expect(KitPreset.of(cubit.state), KitPreset.usual);
    for (final preset in KitPreset.values) {
      await preset.choose(cubit);
      expect(KitPreset.of(cubit.state), preset);
    }
    await cubit.changeKit((kit) => kit.copyWith(radius: 3));
    expect(KitPreset.of(cubit.state), isNull);
    await cubit.undoKit();
    expect(KitPreset.of(cubit.state), KitPreset.values.last);

    await cubit.changeKit((kit) => kit.copyWith(place: () => (.5, .5)));
    expect(cubit.state.dock, isNull);
    final again = ButterflySettings.fromPrefs(
      await SharedPreferences.getInstance(),
    );
    expect(again.kit.place, (.5, .5));
    await cubit.changeToolbarPosition(ToolbarPosition.left);
    expect(cubit.state.dock, ToolbarPosition.left);
    await cubit.resetKit();
    expect(cubit.state.kitData, '');
    expect(KitPreset.of(cubit.state), KitPreset.usual);
  });
}
