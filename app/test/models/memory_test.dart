import 'package:butterfly/models/flashcards.dart';
import 'package:butterfly/models/memory.dart';
import 'package:flutter_test/flutter_test.dart';

/// Days since the last answer, grade, then stability, difficulty and pause as
/// the reference implementation py-fsrs 6.3.5 calculates them.
const _reference = [
  [
    (0, 3, 2.306500, 2.118104, 2),
    (2, 3, 10.964332, 2.111214, 11),
    (9, 3, 41.464533, 2.104331, 41),
    (30, 1, 2.712377, 7.389976, 3),
    (0, 3, 2.712377, 7.377814, 3),
    (1, 3, 4.750751, 7.365665, 5),
    (5, 4, 18.686493, 6.470621, 19),
  ],
  [
    (0, 1, 0.212000, 6.413300, 1),
    (0, 3, 0.246689, 6.402115, 1),
    (1, 4, 3.570690, 5.185098, 4),
    (12, 3, 22.547657, 5.175141, 23),
  ],
  [
    (0, 4, 8.295600, 1.000000, 8),
    (20, 4, 111.586292, 1.000000, 112),
    (200, 1, 4.636840, 7.026990, 5),
    (3, 1, 0.854355, 9.008020, 1),
    (2, 3, 2.479353, 8.994240, 2),
  ],
];

void main() {
  test('rechnet wie das Vorbild FSRS', () {
    for (final reviews in _reference) {
      Memory? memory;
      for (final (days, grade, stability, difficulty, pause) in reviews) {
        memory = memory?.next(grade, days) ?? Memory.first(grade);
        expect(memory.stability, closeTo(stability, .0001));
        expect(memory.difficulty, closeTo(difficulty, .0001));
        expect(memory.pause(1), pause);
      }
    }
    expect(recall(10, 10), closeTo(.9, 1e-9));
  });

  test('das Tempo folgt den Antworten, aber nicht den ersten', () {
    List<Answer> answers(int known, int wrong) => [
      for (var i = 0; i < known; i++) const Answer(1, remembered, 10, 10),
      for (var i = 0; i < wrong; i++) const Answer(1, forgotten, 10, 10),
    ];
    expect(paceOf(const []), 1);
    // As predicted: nine of ten.
    expect(paceOf(answers(90, 10)), closeTo(1, .06));
    expect(paceOf(answers(1, 0)), closeTo(1, .06));
    expect(paceOf(answers(100, 0)), greaterThan(1.5));
    expect(paceOf(answers(60, 40)), lessThan(.6));
  });

  test('wer langsamer vergisst, wird später gefragt', () {
    const card = Progress(3, 100, Memory(20, 5), 80);
    int pause(double pace) => card.next(Known.yes, 100, pace: pace).due - 100;
    expect(pause(.6), lessThan(pause(1)));
    expect(pause(1.6), greaterThan(pause(1)));
    for (final memory in const [
      null,
      Memory(.3, 9),
      Memory(20, 5),
      Memory(300, 2),
    ]) {
      final progress = Progress(1, 100, memory, 99);
      final [no, yes, easy] = [
        for (final known in Known.values) progress.next(known, 100).due,
      ];
      expect(no, 100);
      expect(yes, greaterThan(no));
      expect(easy, greaterThanOrEqualTo(yes));
      expect(easy, lessThanOrEqualTo(100 + longestPause));
    }
  });
}
