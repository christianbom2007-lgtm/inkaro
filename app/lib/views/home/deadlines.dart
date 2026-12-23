import 'package:butterfly/services/google_tasks.dart';
import 'package:butterfly/services/own_tasks.dart';
import 'package:butterfly/services/task_text.dart';
import 'package:butterfly/views/home/day.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

/// What has to be done by when, counted in days. What is due today or late
/// already stands in the tasks.
class DeadlinesPanel extends StatelessWidget {
  final DateTime today;
  const DeadlinesPanel({super.key, required this.today});

  static const _most = 4;

  @override
  Widget build(BuildContext context) {
    final texts = TextTheme.of(context);
    final colors = ColorScheme.of(context);
    final next =
        [
            for (final task in context.watch<OwnTasks>().state.open)
              if (task.due case final due?) (task.title, due),
            for (final task in context.watch<GoogleTasks>().state.tasks)
              if (task.due case final due?) (task.title, due),
          ].where((e) => daysUntil(e.$2, today) > 0).toList()
          ..sort((a, b) => a.$2.compareTo(b.$2));
    return DayPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Fristen', style: texts.titleMedium),
          const SizedBox(height: 8),
          if (next.isEmpty)
            Text(
              'Keine Aufgabe mit Datum in den nächsten Tagen.',
              style: TextStyle(color: colors.onSurfaceVariant),
            ),
          for (final (title, due) in next.take(_most))
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  SizedBox(
                    width: 64,
                    child: Column(
                      children: [
                        Text(
                          '${daysUntil(due, today)}',
                          style: texts.headlineSmall?.copyWith(
                            height: 1.1,
                            // Close ones catch the eye.
                            color: daysUntil(due, today) <= 3
                                ? colors.error
                                : colors.primary,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                        Text(
                          daysUntil(due, today) == 1 ? 'Tag' : 'Tage',
                          style: texts.labelSmall,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: texts.bodyLarge,
                        ),
                        Text(
                          shortDay(due, today),
                          style: texts.bodySmall?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
