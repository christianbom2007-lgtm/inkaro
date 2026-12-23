import 'dart:async';

import 'package:butterfly/cubits/settings.dart';
import 'package:butterfly/models/kit.dart';
import 'package:butterfly/models/order.dart';
import 'package:butterfly/views/home/day.dart';
import 'package:butterfly/views/home/notes.dart';
import 'package:butterfly/widgets/feel.dart';
import 'package:butterfly/widgets/symbol.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

/// Order and choice of the sections on the left of the start page. Behind the
/// dialog the sidebar changes at once.
Future<void> showSidebarDialog(BuildContext context) => openDialog<void>(
  context: context,
  builder: (_) => _OrderDialog<NotesSection>(
    title: 'Seitenleiste ordnen',
    stored: (kit) => kit.sections,
    plan: NotesSection.plan,
    write: (kit, names) => kit.copyWith(sections: names),
    look: (e) => (e.label, e.icon),
    whyFixed: (e) =>
        e == NotesSection.all ? 'Hier findest du immer alles wieder' : null,
  ),
);

/// The same for the fields of the day page.
Future<void> showDayPartsDialog(BuildContext context) => openDialog<void>(
  context: context,
  builder: (_) => _OrderDialog<DayPart>(
    title: 'Tagesseite ordnen',
    stored: (kit) => kit.dayParts,
    plan: DayPart.plan,
    write: (kit, names) => kit.copyWith(dayParts: names),
    look: (e) => (e.label, e.icon),
  ),
);

class _OrderDialog<T extends Enum> extends StatelessWidget {
  final String title;
  final List<String> Function(Kit) stored;
  final List<(T, bool)> Function(Kit) plan;
  final Kit Function(Kit, List<String>) write;
  final (String, PhosphorIconData) Function(T) look;

  /// Why a part cannot be hidden, null if it can.
  final String? Function(T)? whyFixed;
  const _OrderDialog({
    required this.title,
    required this.stored,
    required this.plan,
    required this.write,
    required this.look,
    this.whyFixed,
  });

  void _save(BuildContext context, List<(T, bool)> plan) =>
      _write(context, writeOrder(plan));

  void _write(BuildContext context, List<String> names) => unawaited(
    context.read<SettingsCubit>().changeKit((kit) => write(kit, names)),
  );

  @override
  Widget build(BuildContext context) =>
      BlocBuilder<SettingsCubit, ButterflySettings>(
        builder: (context, settings) {
          final plan = this.plan(settings.kit);
          final colors = ColorScheme.of(context);
          return AlertDialog(
            title: Text(title),
            contentPadding: const EdgeInsets.fromLTRB(8, 12, 8, 0),
            content: SizedBox(
              width: 400,
              child: ReorderableListView(
                shrinkWrap: true,
                buildDefaultDragHandles: false,
                onReorderItem: (from, to) {
                  final order = [...plan];
                  order.insert(to, order.removeAt(from));
                  _save(context, order);
                },
                children: [
                  for (final (index, (section, shown)) in plan.indexed)
                    ListTile(
                      key: ValueKey(section),
                      contentPadding: const EdgeInsets.only(left: 4, right: 12),
                      leading: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          ReorderableDragStartListener(
                            index: index,
                            child: const SizedBox.square(
                              dimension: 48,
                              child: Center(
                                child: PhosphorIcon(
                                  PhosphorIconsLight.dotsSixVertical,
                                ),
                              ),
                            ),
                          ),
                          PhosphorIcon(
                            look(section).$2,
                            color: shown ? null : colors.outline,
                          ),
                        ],
                      ),
                      title: Text(
                        look(section).$1,
                        style: shown ? null : TextStyle(color: colors.outline),
                      ),
                      trailing: SaysWhy(
                        reason: whyFixed?.call(section),
                        child: Switch(
                          value: shown,
                          onChanged: whyFixed?.call(section) != null
                              ? null
                              : (value) => _save(context, [
                                  for (final (e, on) in plan)
                                    (e, e == section ? value : on),
                                ]),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            actions: [
              if (stored(settings.kit).isNotEmpty)
                TextButton(
                  onPressed: () => _write(context, const []),
                  child: const Text('Wie am Anfang'),
                ),
              FilledButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Fertig'),
              ),
            ],
          );
        },
      );
}
