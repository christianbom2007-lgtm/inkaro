import 'dart:convert';

import 'package:butterfly/models/dark_hours.dart';
import 'package:butterfly/models/kit.dart';
import 'package:butterfly/models/quick.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:dart_leap/dart_leap.dart' show SRGBColor;
import 'package:flutter_test/flutter_test.dart';

void main() {
  const blue = SolidElementPaint(color: SRGBColor(0xFF2F5FD0));
  final pen = PenTool(
    id: 'a',
    property: const PenProperty(strokeWidth: 3, paint: blue),
  );

  test('favourites come back as they were kept', () {
    final kit = Kit(
      quick: [
        QuickButton(tool: pen),
        const QuickButton(
          name: 'Mitschrift',
          symbol: 'cap',
          steps: [QuickStep.newPage, QuickStep.date],
        ),
      ],
      quickPlace: (.2, .3),
      tabs: true,
      backdrop: Backdrop.waves,
      backdropStrength: .7,
    );
    final back = Kit.parse(kit.toString());
    expect(back, kit);
    expect((back.quick.first.tool as PenTool).property, pen.property);
    expect(back.quick.last.steps, [QuickStep.newPage, QuickStep.date]);
    expect(back.backdrop, Backdrop.waves);
  });

  test('foreign buttons hold nothing but known steps and plain pens', () {
    final picture = pen.copyWith(
      property: const PenProperty(
        paint: ElementPaint.image(source: 'https://example.com/spy.png'),
      ),
    );
    final buttons = QuickButton.readAll([
      {
        'name': 'a\u202Eb${'x' * 100}',
        'symbol': '../x',
        'steps': ['newPage', 'formatDisk', 7, null],
      },
      {'tool': jsonDecode(jsonEncode(picture.toJson()))},
      {'tool': jsonDecode(jsonEncode(HandTool().toJson()))},
      {
        'steps': [for (var i = 0; i < 500; i++) 'undo'],
      },
      'x',
      null,
    ]);
    expect(buttons, hasLength(2));
    expect(buttons.first.steps, [QuickStep.newPage]);
    expect(buttons.first.symbol, '');
    expect(buttons.first.name.length, lessThanOrEqualTo(40));
    expect(buttons.first.name, isNot(contains('\u202E')));
    expect(buttons.last.steps, hasLength(QuickButton.maxSteps));
    expect(
      QuickButton.readAll([
        for (var i = 0; i < 500; i++)
          {
            'steps': ['undo'],
          },
      ]),
      hasLength(QuickButton.maxCount),
    );
  });

  test('a favourite finds its own pen and not the marker', () {
    final marker = PenTool(
      id: 'm',
      property: const PenProperty(
        paint: SolidElementPaint(color: SRGBColor(0x66FFFF00)),
      ),
    );
    expect(matchingTool([marker, HandTool(), pen], pen), 2);
    expect(matchingTool([marker, pen], pen.copyWith(id: 'other')), 1);
    expect(matchingTool([HandTool()], pen), -1);
  });

  test('dark hours also run past midnight', () {
    const night = DarkHours(19 * 60, 7 * 60);
    DateTime at(int hour, [int minute = 0]) =>
        DateTime(2026, 1, 1, hour, minute);
    expect(night.isDark(at(23)), isTrue);
    expect(night.isDark(at(6, 59)), isTrue);
    expect(night.isDark(at(7)), isFalse);
    expect(night.isDark(at(19)), isTrue);
    expect(night.untilChange(at(6, 58)), const Duration(minutes: 2));
    expect(DarkHours.parse(night.toFlag())?.from, 19 * 60);
    expect(DarkHours.parse('dunkel_5_5'), isNull);
    expect(DarkHours.parse('dunkel_1_9999'), isNull);
  });
}
