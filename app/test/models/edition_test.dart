import 'dart:convert';
import 'dart:io';

import 'package:butterfly/cubits/settings.dart';
import 'package:butterfly/models/design.dart';
import 'package:butterfly/models/edition.dart';
import 'package:butterfly/models/kit.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('jede Datei der Galerie ist ein gültiges Design', () {
    final files = Directory('designs').listSync().whereType<File>().toList();
    expect(files, isNotEmpty);
    final names = <String>{};
    for (final file in files) {
      final name = file.uri.pathSegments.last;
      expect(name, matches(r'^[a-z0-9-]+\.inkaro-design$'));
      final design = Design.parse(file.readAsStringSync());
      expect(design, isNotNull, reason: name);
      // Nothing was misspelt and therefore dropped.
      expect(
        design!.toJson(),
        jsonDecode(file.readAsStringSync()),
        reason: name,
      );
      expect(names.add(design.name), isTrue, reason: name);
    }
  });

  test('ein Bereich lässt sich ausschalten', () {
    const all = ButterflySettings();
    expect(AppPart.choices.every((e) => e.isOn(all)), isTrue);
    final without = all.copyWith(flags: [AppPart.calculator.flag]);
    expect(AppPart.calculator.isOn(without), isFalse);
    expect(TitleButton.calculator.isOn(without), isFalse);
    expect(TitleButton.scan.isOn(without), isTrue);
  });
}
