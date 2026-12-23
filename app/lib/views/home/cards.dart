import 'dart:math';

import 'package:butterfly/models/flashcards.dart';
import 'package:butterfly/services/card_index.dart';
import 'package:butterfly/views/home/day.dart';
import 'package:butterfly/widgets/motion.dart';
import 'package:butterfly/widgets/symbol.dart';
import 'package:material_ui/material_ui.dart';

/// What is asked today, by notebook.
class CardsPanel extends StatelessWidget {
  final DateTime today;
  final List<LearnedNote> notes;
  final ValueChanged<String> onLearn;
  const CardsPanel({
    super.key,
    required this.today,
    required this.notes,
    required this.onLearn,
  });

  static const _most = 4;

  @override
  Widget build(BuildContext context) {
    final texts = TextTheme.of(context);
    final colors = ColorScheme.of(context);
    final day = dayNumber(today);
    final due = [
      for (final note in notes)
        if (note.dueOn(day) > 0) note,
    ]..sort((a, b) => b.dueOn(day).compareTo(a.dueOn(day)));
    final next = [for (final note in notes) ...note.days].fold(day + 9999, min);
    return DayPanel(
      padding: const EdgeInsets.fromLTRB(20, 16, 12, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Karteikarten', style: texts.titleMedium),
          const SizedBox(height: 8),
          if (due.isEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                'Für heute ist alles gelernt. '
                'Die nächste Karte kommt ${pauseText(next - day)}.',
                style: TextStyle(color: colors.onSurfaceVariant),
              ),
            ),
          for (final note in due.take(_most))
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          note.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: texts.bodyLarge,
                        ),
                        Text(
                          switch (note.dueOn(day)) {
                            1 => '1 Karte',
                            final count => '$count Karten',
                          },
                          style: texts.bodySmall?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Press(
                    child: FilledButton.tonalIcon(
                      onPressed: () => onLearn(note.path),
                      icon: const PhosphorIcon(PhosphorIconsLight.cards),
                      label: const Text('Lernen'),
                    ),
                  ),
                ],
              ),
            ),
          if (due.length > _most)
            Text(
              'und ${due.length - _most} weitere Notizbücher',
              style: texts.bodySmall?.copyWith(color: colors.onSurfaceVariant),
            ),
        ],
      ),
    );
  }
}
