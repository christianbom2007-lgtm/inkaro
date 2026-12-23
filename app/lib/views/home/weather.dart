import 'dart:async';
import 'dart:math';

import 'package:butterfly/services/logger.dart';
import 'package:butterfly/services/task_text.dart';
import 'package:butterfly/services/weather.dart';
import 'package:butterfly/views/home/day.dart';
import 'package:butterfly/widgets/feel.dart';
import 'package:butterfly/widgets/motion.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:butterfly/widgets/symbol.dart';
import 'package:url_launcher/url_launcher.dart';

/// The weather of one day, hour by hour.
class WeatherPanel extends StatefulWidget {
  final DateTime day, now;
  const WeatherPanel({super.key, required this.day, required this.now});

  @override
  State<WeatherPanel> createState() => _WeatherPanelState();
}

class _WeatherPanelState extends State<WeatherPanel> {
  /// The hour under the finger or the mouse.
  int? _hour;

  @override
  void didUpdateWidget(WeatherPanel old) {
    super.didUpdateWidget(old);
    if (old.day != widget.day) _hour = null;
  }

  void _choose() => unawaited(
    openDialog<void>(
      context: context,
      builder: (_) => PlaceDialog(weather: context.read<Weather>()),
    ),
  );

  void _compare() => unawaited(
    openDialog<void>(
      context: context,
      builder: (_) =>
          SourceDialog(weather: context.read<Weather>(), day: widget.day),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final state = context.watch<Weather>().state;
    final colors = ColorScheme.of(context);
    final texts = TextTheme.of(context);
    final quiet = TextStyle(color: colors.onSurfaceVariant);
    final place = state.place;
    if (place == null) {
      return DayPanel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Wetter', style: texts.titleMedium),
            const SizedBox(height: 10),
            Text(
              'Wähle einmal deinen Ort, dann siehst du hier jede Stunde des '
              'Tages. Nach deinem Standort fragt Inkaro nicht.',
              style: quiet,
            ),
            const SizedBox(height: 14),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: FilledButton.icon(
                onPressed: _choose,
                icon: const PhosphorIcon(PhosphorIconsLight.mapPin),
                label: const Text('Ort wählen'),
              ),
            ),
          ],
        ),
      );
    }

    final forecast = state.forecast;
    final now = forecast?.clock(widget.now) ?? widget.now;
    final isToday = dayOf(now) == widget.day;
    final hours = forecast?.hoursOf(widget.day) ?? const <WeatherHour>[];
    final day = forecast?.dayAt(widget.day);
    final chosen = hours.where((e) => e.time.hour == _hour).firstOrNull;
    final shown = chosen ?? (isToday ? forecast?.hourAt(now) : null);
    return DayPanel(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text('Wetter', style: texts.titleMedium),
              const SizedBox(width: 12),
              Expanded(
                child: Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: TextButton.icon(
                    onPressed: _choose,
                    icon: const PhosphorIcon(
                      PhosphorIconsLight.mapPin,
                      size: 18,
                    ),
                    label: Text(place.name, overflow: TextOverflow.ellipsis),
                  ),
                ),
              ),
            ],
          ),
          if (hours.length < 2 || day == null)
            state.loading || state.message == null
                ? const SizedBox(height: 250, child: Skeleton(radius: 12))
                : Padding(
                    padding: const EdgeInsets.symmetric(vertical: 24),
                    child: Row(
                      children: [
                        PhosphorIcon(
                          PhosphorIconsLight.cloudSlash,
                          color: colors.error,
                        ),
                        const SizedBox(width: 12),
                        Expanded(child: Text(state.message!)),
                        TextButton(
                          onPressed: () =>
                              unawaited(context.read<Weather>().refresh()),
                          child: const Text('Nochmal'),
                        ),
                      ],
                    ),
                  )
          else ...[
            Row(
              children: [
                PhosphorIcon(
                  shown?.sky.icon(day: shown.day) ?? day.sky.icon(),
                  size: 44,
                  color: colors.primary,
                ),
                const SizedBox(width: 14),
                Text(
                  '${(shown?.temperature ?? day.high).round()}°',
                  style: texts.displaySmall,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        chosen != null
                            ? '${chosen.time.hour} Uhr, ${chosen.sky.label}'
                            : shown?.sky.label ?? day.sky.label,
                        style: texts.titleSmall,
                      ),
                      Text(
                        shown != null && chosen != null
                            ? 'Regen ${chosen.chance} %, '
                                  'Wind ${chosen.wind.round()} km/h'
                            : isToday
                            ? forecast!.hint(now) ?? ''
                            : 'nachts ${day.low.round()}°',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: quiet,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (state.source == null)
              if (forecast?.doubt(widget.day) case final doubt?)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Row(
                    children: [
                      PhosphorIcon(
                        PhosphorIconsLight.scales,
                        size: 18,
                        color: colors.tertiary,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text('Die Vorhersagen sind uneins. $doubt'),
                      ),
                    ],
                  ),
                ),
            const SizedBox(height: 12),
            _HourChart(
              hours: hours,
              day: day,
              now: isToday ? now : null,
              chosen: _hour,
              onChosen: (hour) {
                if (hour != _hour) setState(() => _hour = hour);
              },
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 20,
              runSpacing: 8,
              children: [
                _fact(
                  PhosphorIconsLight.thermometerSimple,
                  '${day.low.round()}° bis ${day.high.round()}°',
                ),
                _fact(
                  PhosphorIconsLight.wind,
                  'bis ${hours.map((e) => e.wind).reduce(max).round()} km/h',
                ),
                if (day.sunrise case final time?)
                  _fact(PhosphorIconsLight.sunHorizon, clockTime(time)),
                if (day.sunset case final time?)
                  _fact(PhosphorIconsLight.moon, clockTime(time)),
              ],
            ),
            if (state.message case final message?)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  '$message Du siehst den letzten Stand.',
                  style: quiet,
                ),
              ),
          ],
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              TextButton.icon(
                onPressed: state.average == null ? null : _compare,
                icon: const PhosphorIcon(PhosphorIconsLight.scales, size: 18),
                label: Text(switch (state) {
                  WeatherState(:final source?) => source.label,
                  WeatherState(:final average?) when average.parts.isNotEmpty =>
                    'Durchschnitt aus ${average.parts.length} Diensten',
                  _ => 'Wetterquelle',
                }),
              ),
              TextButton(
                style: TextButton.styleFrom(
                  foregroundColor: colors.onSurfaceVariant,
                  textStyle: texts.labelSmall,
                ),
                onPressed: () => unawaited(
                  launchUrl(
                    Uri.https('open-meteo.com', '/'),
                    mode: LaunchMode.externalApplication,
                  ),
                ),
                child: const Text('Wetterdaten von Open-Meteo.com, CC BY 4.0'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _fact(IconData icon, String text) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      PhosphorIcon(
        icon,
        size: 18,
        color: ColorScheme.of(context).onSurfaceVariant,
      ),
      const SizedBox(width: 6),
      Text(text, style: TextTheme.of(context).bodyMedium),
    ],
  );
}

/// Temperature as a line, below it on its own scale the chance of rain.
class _HourChart extends StatelessWidget {
  final List<WeatherHour> hours;
  final WeatherDay day;
  final DateTime? now;
  final int? chosen;
  final ValueChanged<int?> onChosen;
  const _HourChart({
    required this.hours,
    required this.day,
    required this.now,
    required this.chosen,
    required this.onChosen,
  });

  @override
  Widget build(BuildContext context) {
    final colors = ColorScheme.of(context);
    final small = TextTheme.of(context).labelSmall!;
    return LayoutBuilder(
      builder: (context, size) {
        int hourAt(Offset position) =>
            ((position.dx / size.maxWidth).clamp(0.0, 1.0) * 23).round();
        void at(Offset position) => onChosen(hourAt(position));

        final every = size.maxWidth < 420 ? 4 : 3;
        return MouseRegion(
          onHover: (e) => at(e.localPosition),
          onExit: (_) => onChosen(null),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            // The same hour once more leads back to now.
            onTapUp: (e) {
              final hour = hourAt(e.localPosition);
              onChosen(hour == chosen && e.kind != .mouse ? null : hour);
            },
            onHorizontalDragStart: (e) => at(e.localPosition),
            onHorizontalDragUpdate: (e) => at(e.localPosition),
            onHorizontalDragEnd: (_) => onChosen(null),
            child: Semantics(
              label: [
                for (final hour in hours.where((e) => e.time.hour % 3 == 0))
                  '${hour.time.hour} Uhr ${hour.temperature.round()} Grad, '
                      '${hour.sky.label}, Regen ${hour.chance} Prozent',
              ].join('. '),
              child: Column(
                children: [
                  SizedBox(
                    height: 22,
                    child: Stack(
                      children: [
                        for (final hour in hours)
                          if (hour.time.hour % every == every ~/ 2)
                            Positioned(
                              left: hour.time.hour / 23 * size.maxWidth - 10,
                              child: PhosphorIcon(
                                hour.sky.icon(day: hour.day),
                                size: 20,
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 4),
                  TweenAnimationBuilder<double>(
                    key: ValueKey(day.day),
                    tween: Tween(begin: 0, end: 1),
                    duration: motion(context, 700),
                    curve: Curves.easeOutCubic,
                    builder: (context, progress, _) => CustomPaint(
                      size: Size(size.maxWidth, 204),
                      painter: _HourPainter(
                        hours: hours,
                        day: day,
                        now: now,
                        chosen: chosen,
                        every: every,
                        progress: progress,
                        colors: colors,
                        text: small,
                        scaler: MediaQuery.textScalerOf(context)
                            .clamp(maxScaleFactor: 1.3),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _HourPainter extends CustomPainter {
  final List<WeatherHour> hours;
  final WeatherDay day;
  final DateTime? now;
  final int? chosen;
  final int every;
  final double progress;
  final ColorScheme colors;
  final TextStyle text;
  final TextScaler scaler;
  const _HourPainter({
    required this.hours,
    required this.day,
    required this.now,
    required this.chosen,
    required this.every,
    required this.progress,
    required this.colors,
    required this.text,
    required this.scaler,
  });

  /// Slopes for a round line without peaks that nobody has predicted.
  static List<double> _slopes(List<Offset> points) {
    final steps = [
      for (var i = 1; i < points.length; i++)
        (points[i].dy - points[i - 1].dy) / (points[i].dx - points[i - 1].dx),
    ];
    return [
      for (var i = 0; i < points.length; i++)
        if (i == 0)
          steps.first
        else if (i == points.length - 1)
          steps.last
        else if (steps[i - 1] * steps[i] <= 0)
          0
        else
          2 * steps[i - 1] * steps[i] / (steps[i - 1] + steps[i]),
    ];
  }

  static double _hourOf(DateTime time) => time.hour + time.minute / 60;

  @override
  void paint(Canvas canvas, Size size) {
    const top = 22.0, curveEnd = 100.0, rainTop = 142.0;
    final rainEnd = size.height - 22;
    double x(num hour) => hour / 23 * size.width;
    final low = hours.map((e) => e.temperature).reduce(min);
    final high = hours.map((e) => e.temperature).reduce(max);
    // A mild day must not look like a jump from winter to summer.
    final span = max(high - low, 6.0);
    final middle = (high + low) / 2;
    double y(double degrees) =>
        (top + curveEnd) / 2 - (degrees - middle) / span * (curveEnd - top);

    void write(
      String value,
      Offset at, {
      Color? color,
      bool above = false,
      bool strong = false,
    }) {
      final painter = TextPainter(
        text: TextSpan(
          text: value,
          style: text.copyWith(
            color: color ?? colors.onSurfaceVariant,
            fontWeight: strong ? FontWeight.w600 : null,
          ),
        ),
        textScaler: scaler,
        textDirection: TextDirection.ltr,
      )..layout();
      painter.paint(
        canvas,
        Offset(
          (at.dx - painter.width / 2).clamp(0, size.width - painter.width),
          above ? at.dy - painter.height : at.dy,
        ),
      );
      painter.dispose();
    }

    // The night, before sunrise and after sunset.
    final night = Paint()..color = colors.onSurface.withValues(alpha: .05);
    if (day.sunrise case final time?) {
      canvas.drawRect(Rect.fromLTRB(0, 0, x(_hourOf(time)), rainEnd), night);
    }
    if (day.sunset case final time?) {
      canvas.drawRect(
        Rect.fromLTRB(x(_hourOf(time)), 0, size.width, rainEnd),
        night,
      );
    }
    canvas.drawLine(
      Offset(0, rainEnd),
      Offset(size.width, rainEnd),
      Paint()..color = colors.outlineVariant,
    );
    for (var hour = 0; hour < 24; hour += every) {
      write('$hour', Offset(x(hour), rainEnd + 5));
    }

    // The curve goes exactly through the hours and never swings beyond them.
    final points = [
      for (final e in hours) Offset(x(e.time.hour), y(e.temperature)),
    ];
    final slopes = _slopes(points);
    final line = Path()..moveTo(points.first.dx, points.first.dy);
    for (var i = 1; i < points.length; i++) {
      final a = points[i - 1], b = points[i], third = (b.dx - a.dx) / 3;
      line.cubicTo(
        a.dx + third,
        a.dy + slopes[i - 1] * third,
        b.dx - third,
        b.dy - slopes[i] * third,
        b.dx,
        b.dy,
      );
    }
    // Where the services do not agree, the line stands in a wide band.
    final ranges = [
      for (final e in hours)
        if (e.range case final range?) (x(e.time.hour), range),
    ];
    if (ranges.length > 1) {
      double inside(double degrees) => y(degrees).clamp(0, curveEnd + 24);
      canvas
        ..save()
        ..clipRect(Rect.fromLTRB(0, 0, size.width * progress, size.height))
        ..drawPath(
          Path()..addPolygon([
            for (final (at, (_, high)) in ranges) Offset(at, inside(high)),
            for (final (at, (low, _)) in ranges.reversed)
              Offset(at, inside(low)),
          ], true),
          Paint()..color = colors.primary.withValues(alpha: .16),
        )
        ..restore();
    }
    final area = Path.from(line)
      ..lineTo(points.last.dx, curveEnd + 12)
      ..lineTo(points.first.dx, curveEnd + 12)
      ..close();
    canvas
      ..save()
      ..clipRect(Rect.fromLTRB(0, 0, size.width * progress, size.height))
      ..drawPath(
        area,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              colors.primary.withValues(alpha: .28),
              colors.primary.withValues(alpha: 0),
            ],
          ).createShader(Rect.fromLTRB(0, top, size.width, curveEnd + 12)),
      )
      ..drawPath(
        line,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..color = colors.primary,
      )
      ..restore();

    final width = min(12.0, size.width / 24 - 2);
    var wettest = hours.first;
    for (final hour in hours) {
      if (hour.chance > wettest.chance) wettest = hour;
      final height = (rainEnd - rainTop) * hour.chance / 100 * progress;
      if (height < 1) continue;
      final center = x(hour.time.hour).clamp(width / 2, size.width - width / 2);
      canvas.drawRRect(
        RRect.fromRectAndCorners(
          Rect.fromLTRB(
            center - width / 2,
            rainEnd - height,
            center + width / 2,
            rainEnd,
          ),
          topLeft: const Radius.circular(3),
          topRight: const Radius.circular(3),
        ),
        Paint()
          ..color = colors.tertiary.withValues(
            alpha: chosen == null || chosen == hour.time.hour ? .85 : .4,
          ),
      );
    }
    write(
      wettest.chance < 10
          ? 'Kein Regen erwartet'
          : 'Regen bis ${wettest.chance} %',
      Offset(0, rainTop - 6),
      above: true,
    );

    final mark = chosen ?? (now == null ? null : _hourOf(now!));
    if (mark != null) {
      final at = x(mark);
      canvas.drawLine(
        Offset(at, 0),
        Offset(at, rainEnd),
        Paint()
          ..strokeWidth = 1.5
          ..color = chosen == null
              ? colors.error
              : colors.onSurface.withValues(alpha: .5),
      );
      final i = hours.lastIndexWhere((e) => e.time.hour <= mark);
      if (i >= 0) {
        final a = points[i], b = points[min(i + 1, points.length - 1)];
        final width = b.dx - a.dx;
        final t = width == 0 ? 0.0 : ((at - a.dx) / width).clamp(0.0, 1.0);
        // The same curve as the line.
        final height =
            a.dy * (1 + 2 * t) * (1 - t) * (1 - t) +
            b.dy * t * t * (3 - 2 * t) +
            width *
                (slopes[i] * t * (1 - t) * (1 - t) -
                    slopes[min(i + 1, points.length - 1)] * t * t * (1 - t));
        final spot = Offset(at, height);
        canvas
          ..drawCircle(spot, 7, Paint()..color = colors.surfaceContainerLow)
          ..drawCircle(spot, 5, Paint()..color = colors.primary);
      }
    }
    if (chosen == null) {
      final warm = hours.firstWhere((e) => e.temperature == high);
      final cold = hours.firstWhere((e) => e.temperature == low);
      // Beside the line of the current time, never under it.
      double beside(double at) {
        final line = mark == null ? null : x(mark);
        if (line == null || (at - line).abs() > 20) return at;
        return line > size.width - 48 ? line - 20 : line + 20;
      }

      write(
        '${high.round()}°',
        Offset(beside(x(warm.time.hour)), y(high) - 6),
        above: true,
        strong: true,
        color: colors.onSurface,
      );
      if (high - low >= 2) {
        write(
          '${low.round()}°',
          Offset(beside(x(cold.time.hour)), y(low) - 6),
          above: true,
          strong: true,
          color: colors.onSurface,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_HourPainter old) =>
      old.hours != hours ||
      old.now != now ||
      old.chosen != chosen ||
      old.progress != progress ||
      old.every != every ||
      old.colors != colors;
}

/// Shows what each weather service expects, and lets one of them be chosen.
class SourceDialog extends StatelessWidget {
  final Weather weather;
  final DateTime day;
  const SourceDialog({super.key, required this.weather, required this.day});

  @override
  Widget build(BuildContext context) => BlocBuilder<Weather, WeatherState>(
    bloc: weather,
    builder: (context, state) {
      final all = state.average;
      Widget row(WeatherSource? source, String label, Forecast? forecast) {
        final expected = forecast?.dayAt(day);
        return RadioListTile<WeatherSource?>(
          value: source,
          enabled: source == null || expected != null,
          contentPadding: EdgeInsets.zero,
          title: Text(label),
          subtitle: Text(
            expected == null
                ? 'Für diesen Tag und Ort nichts bekannt'
                : '${expected.low.round()}° bis ${expected.high.round()}°, '
                      '${expected.sky.label}',
          ),
          secondary: expected == null
              ? null
              : PhosphorIcon(expected.sky.icon()),
        );
      }

      return AlertDialog(
        title: const Text('Wetterquelle'),
        scrollable: true,
        content: SizedBox(
          width: 420,
          child: RadioGroup<WeatherSource?>(
            groupValue: state.source,
            onChanged: (source) => unawaited(weather.prefer(source)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                row(null, 'Durchschnitt aus allen', all),
                for (final source in WeatherSource.values)
                  row(source, source.label, all?.parts[source]),
                const SizedBox(height: 12),
                Text(
                  'Der Durchschnitt liegt meist näher am echten Wetter als ein '
                  'einzelner Dienst. Sind sich die Dienste uneins, steht es '
                  'auf der Tagesseite.',
                  style: TextTheme.of(context).bodySmall?.copyWith(
                    color: ColorScheme.of(context).onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Fertig'),
          ),
        ],
      );
    },
  );
}

/// Finds the place by its name.
class PlaceDialog extends StatefulWidget {
  final Weather weather;
  const PlaceDialog({super.key, required this.weather});

  @override
  State<PlaceDialog> createState() => _PlaceDialogState();
}

class _PlaceDialogState extends State<PlaceDialog> {
  final _name = TextEditingController();
  Timer? _wait;
  List<WeatherPlace>? _found;
  String? _message;
  bool _busy = false;

  /// Answers to an earlier word come too late.
  int _run = 0;

  @override
  void dispose() {
    _wait?.cancel();
    _name.dispose();
    super.dispose();
  }

  void _typed(String _) {
    _wait?.cancel();
    _wait = Timer(const Duration(milliseconds: 400), _search);
  }

  Future<void> _search() async {
    _wait?.cancel();
    final name = _name.text.trim();
    final run = ++_run;
    if (name.length < 2) {
      return setState(() {
        _found = null;
        _message = null;
        _busy = false;
      });
    }
    setState(() => _busy = true);
    List<WeatherPlace>? found;
    String? message;
    try {
      found = await widget.weather.search(name);
      if (found.isEmpty) message = 'Kein Ort mit diesem Namen gefunden.';
    } catch (error, stackTrace) {
      talker.warning('Ortssuche', error, stackTrace);
      message = 'Die Ortssuche ist gerade nicht erreichbar.';
    }
    if (!mounted || run != _run) return;
    setState(() {
      _found = found;
      _message = message;
      _busy = false;
    });
  }

  void _take(WeatherPlace? place) {
    unawaited(widget.weather.choose(place));
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Ort für das Wetter'),
    scrollable: true,
    content: SizedBox(
      width: 420,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _name,
            autofocus: true,
            textCapitalization: TextCapitalization.words,
            textInputAction: TextInputAction.search,
            onChanged: _typed,
            onSubmitted: (_) => _search(),
            decoration: InputDecoration(
              labelText: 'Stadt oder Stadtteil',
              hintText: 'z. B. Hamburg Altona',
              suffixIcon: _busy
                  ? const Padding(
                      padding: EdgeInsets.all(14),
                      child: SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    )
                  : null,
            ),
          ),
          const SizedBox(height: 8),
          if (_message case final message?)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(message),
            ),
          for (final place in _found ?? const <WeatherPlace>[])
            ListTile(
              leading: const PhosphorIcon(PhosphorIconsLight.mapPin),
              title: Text(place.name),
              subtitle: place.region.isEmpty ? null : Text(place.region),
              onTap: () => _take(place),
            ),
          const SizedBox(height: 8),
          Text(
            'Suche und Wetter kommen von Open-Meteo. Übertragen werden nur der '
            'Suchtext und die ungefähre Lage des Ortes.',
            style: TextTheme.of(context).bodySmall
                ?.copyWith(color: ColorScheme.of(context).onSurfaceVariant),
          ),
        ],
      ),
    ),
    actions: [
      if (widget.weather.state.place != null)
        TextButton(
          onPressed: () => _take(null),
          child: const Text('Wetter ausschalten'),
        ),
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Abbrechen'),
      ),
    ],
  );
}
