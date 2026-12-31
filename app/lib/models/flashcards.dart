import 'dart:convert';
import 'dart:math';
import 'dart:ui';

import 'package:butterfly/handlers/handler.dart';
import 'package:butterfly/models/memory.dart';
import 'package:butterfly_api/butterfly_api.dart';

/// Where a notebook keeps what is asked and how well it is known already. It
/// lies in the notebook itself, so that it comes along to every device.
const flashcardsKey = 'karten';

/// The fixed pauses from before the app learned how fast somebody forgets.
/// Notebooks from then only know how often in a row something was known.
const _pauses = [1, 3, 7, 16, 35, 80, 180];

/// So many answers of a card are kept, enough to learn from.
const _mostAnswers = 24;

/// Days since 1970, the same number everywhere on earth.
int dayNumber(DateTime day) =>
    DateTime.utc(day.year, day.month, day.day).millisecondsSinceEpoch ~/
    Duration.millisecondsPerDay;

enum Known {
  no('Nochmal', forgotten),
  yes('Gewusst', remembered),
  easy('Leicht', easily);

  final String label;
  final int grade;
  const Known(this.label, this.grade);
}

/// How well one card is known. [step] counts how often in a row it was.
class Progress {
  final int step, due;

  /// Null as long as it was never asked.
  final Memory? memory;

  /// The day of the last answer.
  final int last;
  final List<Answer> answers;
  const Progress([
    this.step = 0,
    this.due = 0,
    this.memory,
    this.last = 0,
    this.answers = const [],
  ]);

  /// [pace] is how much longer than usual this person remembers.
  Progress next(Known known, int today, {double pace = 1}) {
    final memory = this.memory, days = max(0, today - last);
    Memory after(Known known) =>
        memory?.next(known.grade, days, pace: pace) ??
        Memory.first(known.grade);
    final now = after(known);
    final step = known == Known.no ? 0 : min(this.step + 1, _pauses.length);
    return Progress(
      step,
      today +
          switch (known) {
            Known.no => 0,
            Known.yes => now.pause(pace),
            // Always worth more than the button beside it.
            Known.easy => max(
              now.pause(pace),
              min(after(Known.yes).pause(pace) + 1, longestPause),
            ),
          },
      now,
      today,
      [
        ...answers.skip(max(0, answers.length - _mostAnswers + 1)),
        // The same evening again says nothing about forgetting.
        if (memory != null && days > 0)
          Answer(today, known.grade, days, memory.stability),
      ],
    );
  }

  /// What the notebook remembers. Older versions read only "n" and "d".
  Map<String, dynamic> toEntry() => {
    'n': step,
    'd': due,
    if (memory case final memory?)
      'k': [_short(memory.stability), _short(memory.difficulty), last, due],
    if (answers.isNotEmpty)
      'v': [
        for (final e in answers) [e.day, e.grade, e.days, _short(e.stability)],
      ],
  };
}

double _short(double value) => (value * 1000).round() / 1000;

/// How much longer than usual the cards of a notebook are remembered.
double paceOfCards(Iterable<Flashcard> cards) =>
    paceOf([for (final card in cards) ...card.progress.answers]);

/// "morgen", "in 3 Tagen" or "in 2 Monaten".
String pauseText(int days) => switch (days) {
  <= 0 => 'gleich',
  1 => 'morgen',
  < 45 => 'in $days Tagen',
  _ => 'in ${(days / 30).round()} Monaten',
};

/// Something to be asked. Its answer is always a part of a page, so that a
/// correction on the page also corrects the card.
class Flashcard {
  final String id, page;

  /// The answer, in the coordinates of the page.
  final Rect rect;

  /// What was typed, or empty: then the answer is covered at its place.
  final String question;

  /// A strip of tape is a card on its own.
  final bool isTape;
  final Progress progress;

  const Flashcard({
    required this.id,
    required this.page,
    required this.rect,
    this.question = '',
    this.isTape = false,
    this.progress = const Progress(),
  });

  Flashcard withProgress(Progress progress) => Flashcard(
    id: id,
    page: page,
    rect: rect,
    question: question,
    isTape: isTape,
    progress: progress,
  );
}

Map<String, dynamic>? _entry(Object? json) =>
    json is Map ? {for (final e in json.entries) '${e.key}': e.value} : null;

/// The piece of [part] that can be read on a phone. What is asked mostly
/// stands before the answer, so more of that side stays.
Rect readablePart(Rect part, Rect answer) {
  const widest = 820.0;
  if (part.width <= widest) return part;
  final width = max(widest, answer.width + 80);
  final left = min(
    answer.right + 40 - width,
    answer.left - 40,
  ).clamp(part.left, max(part.left, part.right - width)).toDouble();
  return Rect.fromLTWH(left, part.top, width, part.height);
}

/// Everything the notebook knows about its cards, by their ids.
Map<String, Map<String, dynamic>> storedCards(Map<String, dynamic> extra) => {
  if (extra[flashcardsKey] case final Map cards)
    for (final MapEntry(:key, :value) in cards.entries) '$key': ?_entry(value),
};

Progress _progressOf(Map<String, dynamic> entry) {
  final step = switch (entry['n']) {
    final int step => step.clamp(0, _pauses.length),
    _ => 0,
  };
  final due = switch (entry['d']) {
    final int due => due,
    _ => 0,
  };
  final answers = <Answer>[
    if (entry['v'] case final List all)
      for (final one in all)
        if (one
            case [
              final int day,
              final int grade,
              final int days,
              final num stability,
            ]
            when grade >= 1 && grade <= 4 && days > 0 && _isSound(stability))
          Answer(day, grade, days, stability.toDouble()),
  ];
  // A device with an older version only moves "d". What stands in "k" is then
  // no longer true.
  if (entry['k']
      case [
        final num stability,
        final num difficulty,
        final int last,
        final int of,
      ]
      when of == due && _isSound(stability) && _isSound(difficulty)) {
    return Progress(
      step,
      due,
      Memory(stability.toDouble(), difficulty.clamp(1, 10).toDouble()),
      last,
      answers,
    );
  }
  if (step == 0) return Progress(0, due, null, 0, answers);
  // Learned with the fixed pauses: nothing starts from the beginning.
  final pause = _pauses[step - 1];
  return Progress(step, due, Memory.fromPause(pause), due - pause, answers);
}

bool _isSound(num value) => value.isFinite && value > 0;

/// The days on which something is asked. Notebooks nobody learns from have
/// none, even if there is tape on their pages.
List<int> dueDays(Map<String, dynamic> extra) => [
  for (final entry in storedCards(extra).values)
    if (entry['x'] != true && entry['weg'] != true) _progressOf(entry).due,
]..sort();

/// Where an element stands. A card moves along with it.
Point<double> _anchor(PadElement element) {
  final json = jsonDecode(jsonEncode(element)) as Map;
  Point<double>? point(Object? value) => switch (value) {
    {'x': final num x, 'y': final num y} => Point(x.toDouble(), y.toDouble()),
    [final num x, final num y, ...] => Point(x.toDouble(), y.toDouble()),
    _ => null,
  };
  return point(json['position']) ??
      point(json['firstPosition']) ??
      switch (json['points']) {
        [final first, ...] => point(first),
        _ => null,
      } ??
      const Point(0, 0);
}

/// What the notebook remembers about a card made of [elements].
Map<String, dynamic> newCard({
  required String page,
  required List<PadElement> elements,
  required Rect rect,
  required int today,
  String question = '',
}) {
  final anchor = _anchor(elements.first);
  return {
    'n': 0,
    'd': today,
    if (question.trim().isNotEmpty) 'f': question.trim(),
    'p': page,
    'e': elements.first.id,
    'a': [anchor.x, anchor.y],
    'r': [rect.left, rect.top, rect.right, rect.bottom],
  };
}

Rect? _rectOf(Object? json) {
  if (json is! List || json.length != 4) return null;
  final numbers = [
    for (final value in json)
      if (value is num && value.isFinite) value.toDouble(),
  ];
  if (numbers.length != 4) return null;
  final rect = Rect.fromLTRB(numbers[0], numbers[1], numbers[2], numbers[3]);
  return rect.isEmpty ? null : rect;
}

Rect _tapeRect(ShapeElement tape) {
  final rect = Rect.fromPoints(
    Offset(tape.firstPosition.x, tape.firstPosition.y),
    Offset(tape.secondPosition.x, tape.secondPosition.y),
  );
  final angle = tape.rotation * pi / 180;
  final c = cos(angle).abs(), s = sin(angle).abs();
  return Rect.fromCenter(
    center: rect.center,
    width: rect.width * c + rect.height * s,
    height: rect.width * s + rect.height * c,
  );
}

/// All cards of a notebook in the order of its pages, and what it should
/// remember about them from now on.
Future<(List<Flashcard>, Map<String, Map<String, dynamic>>)> findCards(
  NoteData note,
  Map<String, dynamic> extra,
  int today,
) async {
  final stored = storedCards(extra);
  final own = {
    for (final MapEntry(:key, :value) in stored.entries)
      if (value['e'] case final String element) key: element,
  };
  final cards = <Flashcard>[], seen = <String>{};
  final kept = {...stored};
  for (final page in note.getPages(true)) {
    final raw = note.getRawPage(page);
    if (raw == null) continue;
    // Pages without any card need not be read as a whole.
    final text = utf8.decode(raw, allowMalformed: true);
    final here = own.entries.where((e) => text.contains('"${e.value}"'));
    if (here.isEmpty && !text.contains('"$tapeKey":true')) continue;
    // Thick notebooks must not stop the picture.
    await Future<void>.delayed(Duration.zero);
    final content = note.getPage(page)?.content ?? const <PadElement>[];
    final found = <Flashcard>[];
    for (final element in content) {
      final id = element.id;
      if (id == null) continue;
      if (element is ShapeElement && isTape(element)) {
        // A copied page has the same strips once more.
        if (!seen.add(id)) continue;
        final entry = kept[id] ??= {'n': 0, 'd': today};
        if (entry['x'] == true) continue;
        found.add(
          Flashcard(
            id: id,
            page: page,
            rect: _tapeRect(element),
            isTape: true,
            progress: _progressOf(entry),
          ),
        );
      }
      for (final MapEntry(:key) in here.where((e) => e.value == id)) {
        final entry = kept[key]!;
        final rect = _rectOf(entry['r']);
        if (rect == null || !seen.add(key) || entry['x'] == true) continue;
        final now = _anchor(element);
        final shift = switch (entry['a']) {
          [final num x, final num y] => Offset(now.x - x, now.y - y),
          _ => Offset.zero,
        };
        found.add(
          Flashcard(
            id: key,
            page: page,
            rect: rect.shift(shift),
            question: switch (entry['f']) {
              final String question => question,
              _ => '',
            },
            progress: _progressOf(entry),
          ),
        );
      }
    }
    // As they are read, whatever was drawn first.
    found.sort((a, b) {
      final rows = a.rect.center.dy - b.rect.center.dy;
      return rows.abs() > 20
          ? rows.sign.toInt()
          : a.rect.left.compareTo(b.rect.left);
    });
    cards.addAll(found);
  }
  // What was erased may come back by taking a step back.
  for (final key in kept.keys.toList()) {
    final entry = {...kept[key]!}..remove('weg');
    if (!seen.contains(key)) entry['weg'] = true;
    kept[key] = entry;
  }
  return (cards, kept);
}
