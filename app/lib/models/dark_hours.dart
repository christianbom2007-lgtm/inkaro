/// The dark part of the day, in minutes since midnight.
class DarkHours {
  final int from, to;
  const DarkHours(this.from, this.to);

  static const usual = DarkHours(19 * 60, 7 * 60), mark = 'dunkel_';

  String toFlag() => '$mark${from}_$to';

  static DarkHours? parse(String flag) {
    if (!flag.startsWith(mark)) return null;
    final parts = flag.substring(mark.length).split('_').map(int.tryParse);
    if (parts.length != 2) return null;
    final from = parts.first, to = parts.last;
    if (from == null || to == null || from == to) return null;
    if (from < 0 || to < 0 || from >= 1440 || to >= 1440) return null;
    return DarkHours(from, to);
  }

  bool isDark(DateTime time) {
    final now = time.hour * 60 + time.minute;
    return from < to ? now >= from && now < to : now >= from || now < to;
  }

  /// Until the next of the two times. It is looked at again at least every
  /// quarter of an hour, because a sleeping device does not count on.
  Duration untilChange(DateTime time) {
    final now = time.hour * 60 + time.minute;
    final next = [from, to]
        .map((e) => (e - now + 1440) % 1440)
        .map((e) => e == 0 ? 1440 : e)
        .reduce((a, b) => a < b ? a : b);
    final wait = Duration(minutes: next) - Duration(seconds: time.second);
    return wait > const Duration(minutes: 15)
        ? const Duration(minutes: 15)
        : wait;
  }
}
