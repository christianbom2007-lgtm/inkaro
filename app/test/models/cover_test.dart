import 'dart:convert';
import 'dart:math';
import 'dart:ui' show Color;

import 'package:butterfly/dialogs/new_notebook.dart';
import 'package:butterfly/models/cover.dart';
import 'package:butterfly/models/cover_art.dart';
import 'package:butterfly/models/paper.dart';
import 'package:butterfly/services/favorites.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xml/xml.dart';

void main() {
  test('eigene Farben überstehen das Speichern, Fremdes fällt weg', () {
    final palette = CoverPalette.own('Mein\nBlau ', const [
      Color(0xFF000001),
      Color(0xFFABCDEF),
      Color(0x80FFFFFF),
      Color(0xFF123456),
    ])!;
    expect(palette.colors, ['#000001', '#abcdef', '#ffffff', '#123456']);
    expect(palette.name, 'MeinBlau');
    expect(Favorites.readOwn(jsonEncode([palette])), [palette]);
    for (final junk in [
      null,
      '{',
      '{}',
      '[7,[1,2,3,4,5],["a","#fff","#fff","#fff","#fff"]]',
      '[["a","#000000","#000000","#000000","url(#x)"]]',
      '[["a","#000000","#000000","#000000","#000000\\n"]]',
    ]) {
      expect(Favorites.readOwn(junk), isEmpty, reason: junk);
    }
  });

  test('eigene Farben anlegen, ändern und löschen', () async {
    SharedPreferences.setMockInitialValues({});
    addTearDown(() => Favorites.current.value = const Favorites());
    CoverPalette mix(String name) =>
        CoverPalette.own(name, List.filled(4, const Color(0xFF112233)))!;
    await Favorites.current.value.replaceOwn(null, mix('A'));
    await Favorites.current.value.replaceOwn(null, mix('B'));
    await Favorites.current.value.copyWith(palette: mix('A')).save();
    await Favorites.current.value.replaceOwn(mix('A'), mix('C'));
    Favorites.load(await SharedPreferences.getInstance());
    expect(Favorites.current.value.own, [mix('C'), mix('B')]);
    expect(Favorites.current.value.palette, mix('C'));
    await Favorites.current.value.replaceOwn(mix('C'), null);
    expect(Favorites.current.value.own, [mix('B')]);
    expect(Favorites.current.value.palette, CoverPalette.inkaro);
  });

  TestWidgetsFlutterBinding.ensureInitialized();

  test('Titelblätter sind gültig und verschieden', () {
    final all = Cover.all.map((e) => e.toSvg()).toList();
    expect(all.toSet().length, all.length);
    for (final svg in all) {
      expect(() => XmlDocument.parse(svg), returnsNormally);
      expect(svg, isNot(contains('NaN')));
    }
  });

  test('jedes Bild geht in jedem Stil und bleibt lesbar', () {
    double contrast(String a, String b) {
      final x = coverLuminance(a), y = coverLuminance(b);
      return (max(x, y) + .05) / (min(x, y) + .05);
    }

    for (final style in CoverStyle.values) {
      for (final palette in CoverPalette.all) {
        final colors = Cover(CoverDesign.maths, palette, style: style).colors;
        final name = '${palette.name}, ${style.label}';
        expect(
          contrast(colors.ink, colors.ground),
          greaterThan(7),
          reason: name,
        );
        if (style == CoverStyle.flat) continue;
        expect(
          contrast(colors.shape, colors.ground),
          greaterThan(2.4),
          reason: name,
        );
        expect(
          contrast(colors.accent, colors.ground),
          greaterThan(2.4),
          reason: name,
        );
      }
      final all = {
        for (final design in CoverDesign.values)
          Cover(design, CoverPalette.inkaro, style: style).toSvg(),
      };
      expect(all, hasLength(CoverDesign.values.length));
      for (final svg in all) {
        expect(() => XmlDocument.parse(svg), returnsNormally);
        expect(svg, isNot(anyOf(contains('NaN'), contains('Infinity'))));
      }
    }
  });

  test('jedes Bild ist in einer Fachrichtung zu finden', () {
    final found = {for (final group in CoverGroup.values) ...group.designs};
    expect(found, CoverDesign.values.toSet());
    expect(
      CoverDesign.values.map((e) => e.label).toSet(),
      hasLength(CoverDesign.values.length),
    );
    expect({
      for (final design in CoverGroup.school.designs) design.style,
    }, CoverStyle.values.toSet());
  });

  test('ein Notizbuch übersteht Speichern und Öffnen', () async {
    final note = await buildNotebook(
      'Statistik & Übungen',
      Paper.standardDark,
      Cover.all.first,
    );
    final loaded = NoteData.fromData(note.toFile().data);
    final pages = loaded.getPages(true);
    expect(pages, hasLength(2));
    expect(hasCover(loaded), isTrue);
    expect(isPaper(loaded.getPage(pages.last)!.backgrounds), isTrue);
    expect(loaded.getPage(pages.last)!.areas.single.isInitial, isTrue);
    expect(loaded.name, 'Statistik & Übungen');
    expect(loaded.getThumbnail(), isNotEmpty);
  }, timeout: const Timeout(Duration(seconds: 30)));
}
