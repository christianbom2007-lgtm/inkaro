import 'dart:math';

/// The parameters of FSRS-6, learned from the reviews of very many people. The
/// order is that of the published algorithm.
/// https://github.com/open-spaced-repetition/awesome-fsrs/wiki/The-Algorithm
const _w = [
  0.212, 1.2931, 2.3065, 8.2956, 6.4133, 0.8334, 3.0194, 0.001, //
  1.8722, 0.1666, 0.796, 1.4835, 0.0614, 0.2629, 1.6483, 0.6014,
  1.8729, 0.5425, 0.0912, 0.0658, 0.1542,
];
final double _factor = pow(.9, -1 / _w[20]) - 1;

/// Longer than a year nothing waits, however well it is known.
const longestPause = 365;

/// The numbers FSRS gives the answers. Two would be "hard", which has no button.
const forgotten = 1, remembered = 3, easily = 4;

/// How likely something is still known after [days], if after [stability] days
/// nine of ten would know it.
double recall(num days, double stability) =>
    pow(1 + _factor * max(0, days) / stability, -_w[20]).toDouble();

/// What FSRS believes about one card.
class Memory {
  /// After how many days nine of ten answers would still be right.
  final double stability;

  /// From 1 to 10.
  final double difficulty;
  const Memory(this.stability, this.difficulty);

  factory Memory.first(int grade) =>
      Memory(_w[grade - 1], _firstDifficulty(grade).clamp(1, 10).toDouble());

  /// Something learned with fixed pauses, before there was more to know: what
  /// was asked after [pause] days was meant to be still known then.
  factory Memory.fromPause(int pause) => Memory(
    max(1, pause).toDouble(),
    _firstDifficulty(remembered).clamp(1, 10).toDouble(),
  );

  static double _firstDifficulty(int grade) =>
      _w[4] - exp(_w[5] * (grade - 1)) + 1;

  /// After an answer [days] days after the last one. [pace] is how much longer
  /// than usual this person remembers.
  Memory next(int grade, int days, {double pace = 1}) {
    final s = stability, d = difficulty;
    double after;
    if (days < 1) {
      final growth =
          exp(_w[17] * (grade - 3 + _w[18])) * pow(s, -_w[19]).toDouble();
      after = s * (grade == forgotten ? growth : max(1, growth));
    } else {
      final r = recall(days, s * pace);
      after = grade == forgotten
          ? min(
              _w[11] *
                  pow(d, -_w[12]) *
                  (pow(s + 1, _w[13]) - 1) *
                  exp((1 - r) * _w[14]),
              s / exp(_w[17] * _w[18]),
            )
          : s *
                (1 +
                    exp(_w[8]) *
                        (11 - d) *
                        pow(s, -_w[9]) *
                        (exp((1 - r) * _w[10]) - 1) *
                        (grade == easily ? _w[16] : 1));
    }
    final moved = d - _w[6] * (grade - 3) * (10 - d) / 9;
    return Memory(
      after.clamp(.001, 36500).toDouble(),
      (_w[7] * _firstDifficulty(easily) + (1 - _w[7]) * moved)
          .clamp(1, 10)
          .toDouble(),
    );
  }

  /// The days until one of ten would have forgotten it.
  int pause(double pace) =>
      (stability * pace).round().clamp(1, longestPause).toInt();
}

/// An answer that says something about how fast this person forgets.
class Answer {
  final int day, grade;

  /// Since the last answer, at least one.
  final int days;

  /// What was believed before.
  final double stability;
  const Answer(this.day, this.grade, this.days, this.stability);
}

/// How much longer than usual somebody remembers, from what was predicted and
/// what happened. Few answers hardly move it away from 1.
double paceOf(Iterable<Answer> answers) {
  // Which value explains the answers best, if most people are close to 1.
  const spread = .35;
  var best = 1.0, most = double.negativeInfinity;
  for (var step = -36; step <= 36; step++) {
    final far = step / 40, pace = exp(far);
    var likely = -far * far / (2 * spread * spread);
    for (final answer in answers) {
      final r = recall(answer.days, answer.stability * pace);
      likely += answer.grade == forgotten ? log(1 - min(r, .9999)) : log(r);
    }
    if (likely > most) (best, most) = (pace, likely);
  }
  return best;
}
