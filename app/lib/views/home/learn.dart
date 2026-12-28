import 'dart:math';

import 'package:butterfly/models/flashcards.dart';
import 'package:butterfly/services/card_index.dart';
import 'package:butterfly/widgets/feel.dart';
import 'package:butterfly/widgets/motion.dart';
import 'package:butterfly/widgets/symbol.dart';
import 'package:material_ui/material_ui.dart';

String _cards(int count) => count == 1 ? '1 Karte' : '$count Karten';

/// Everything that can be learned, with what is due today above.
class LearnView extends StatelessWidget {
  final Future<List<LearnedNote>> notes;
  final DateTime today;

  /// Starts with the cards of these notebooks, one after the other.
  final ValueChanged<List<String>> onLearn;
  const LearnView({
    super.key,
    required this.notes,
    required this.today,
    required this.onLearn,
  });

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: notes,
    builder: (context, snapshot) => switch (snapshot.data) {
      null => const Loading(),
      [] => const _NothingYet(),
      final notes => _list(context, notes),
    },
  );

  Widget _list(BuildContext context, List<LearnedNote> notes) {
    final texts = TextTheme.of(context), colors = ColorScheme.of(context);
    final day = dayNumber(today);
    final sorted = [...notes]
      ..sort((a, b) {
        final due = b.dueOn(day).compareTo(a.dueOn(day));
        return due != 0 ? due : a.days.first.compareTo(b.days.first);
      });
    final due = [
      for (final note in sorted)
        if (note.dueOn(day) > 0) note,
    ];
    final count = due.fold(0, (sum, e) => sum + e.dueOn(day));
    final next = sorted.map((e) => e.days.first).reduce(min) - day;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
      children: [
        Material(
          color: colors.primaryContainer,
          borderRadius: BorderRadius.circular(20),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  count == 0 ? 'Alles gelernt' : '${_cards(count)} für heute',
                  style: texts.headlineSmall?.copyWith(
                    color: colors.onPrimaryContainer,
                  ),
                ),
                const SizedBox(height: 4),
                Text(switch (due.length) {
                  0 => 'Die nächste Karte kommt ${pauseText(next)}.',
                  1 => 'Aus „${due.single.name}“.',
                  final books => 'Aus $books Notizbüchern.',
                }, style: TextStyle(color: colors.onPrimaryContainer)),
                if (count > 0) ...[
                  const SizedBox(height: 16),
                  Press(
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(52),
                      ),
                      onPressed: () => onLearn([for (final e in due) e.path]),
                      icon: const PhosphorIcon(PhosphorIconsLight.cards),
                      label: const Text('Jetzt lernen'),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        for (final (index, note) in sorted.indexed)
          Appear(
            index: index,
            child: ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 8),
              leading: const PhosphorIcon(PhosphorIconsLight.notebook),
              title: Text(note.name, overflow: TextOverflow.ellipsis),
              subtitle: Text(
                note.dueOn(day) > 0
                    ? '${note.dueOn(day)} von ${_cards(note.days.length)} fällig'
                    : '${_cards(note.days.length)}, weiter '
                          '${pauseText(note.days.first - day)}',
              ),
              trailing: const PhosphorIcon(PhosphorIconsLight.caretRight),
              onTap: () => onLearn([note.path]),
            ),
          ),
      ],
    );
  }
}

class _NothingYet extends StatelessWidget {
  const _NothingYet();

  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(32),
      child: Column(
        children: [
          PhosphorIcon(
            PhosphorIconsLight.cards,
            size: 56,
            color: ColorScheme.of(context).primary,
          ),
          const SizedBox(height: 16),
          Text(
            'Noch keine Karteikarten',
            style: TextTheme.of(context).titleLarge,
          ),
          const SizedBox(height: 8),
          const Text(
            'Decke in einem Notizbuch etwas mit Klebeband ab. Halte es dann '
            'unter „Notizen“ gedrückt und wähle „Karteikarten lernen“. Danach '
            'erscheint es hier von selbst.',
            textAlign: TextAlign.center,
          ),
        ],
      ),
    ),
  );
}
