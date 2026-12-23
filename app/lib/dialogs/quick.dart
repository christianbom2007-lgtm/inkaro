import 'package:butterfly/models/edition.dart';
import 'package:butterfly/cubits/settings.dart';
import 'package:butterfly/models/quick.dart';
import 'package:butterfly/views/quick_bar.dart';
import 'package:butterfly/widgets/feel.dart';
import 'package:butterfly/widgets/symbol.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

/// Lets somebody build a new button.
Future<void> addQuick(BuildContext context) async {
  final cubit = context.read<SettingsCubit>();
  if (cubit.state.kit.quick.length >= QuickButton.maxCount) return;
  final result = await openDialog<(QuickButton?,)>(
    context: context,
    builder: (_) => const _QuickDialog(null),
  );
  if (result case (final button?,)) {
    await cubit.changeKit((kit) => kit.copyWith(quick: [...kit.quick, button]));
  }
}

/// Changes or removes one that is there.
Future<void> changeQuick(BuildContext context, int index) async {
  final cubit = context.read<SettingsCubit>();
  final old = cubit.state.kit.quick.elementAtOrNull(index);
  if (old == null) return;
  final result = await openDialog<(QuickButton?,)>(
    context: context,
    builder: (_) => _QuickDialog(old),
  );
  if (result == null) return;
  await cubit.changeKit(
    (kit) => kit.copyWith(
      quick: [
        for (final (i, button) in kit.quick.indexed)
          if (i != index) button else ?result.$1,
      ],
    ),
  );
}

class _QuickDialog extends StatefulWidget {
  final QuickButton? old;
  const _QuickDialog(this.old);

  @override
  State<_QuickDialog> createState() => _QuickDialogState();
}

class _QuickDialogState extends State<_QuickDialog> {
  late QuickButton _button = widget.old ?? const QuickButton();
  late final _name = TextEditingController(text: _button.name);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _steps(List<QuickStep> steps) =>
      setState(() => _button = _button.copyWith(steps: steps));

  @override
  Widget build(BuildContext context) {
    final colors = ColorScheme.of(context), texts = TextTheme.of(context);
    final steps = _button.steps;
    final ready = steps.isNotEmpty || _button.tool != null;
    return AlertDialog(
      title: Text(widget.old == null ? 'Eigene Aktion' : 'Knopf ändern'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: _name,
                maxLength: 40,
                decoration: InputDecoration(
                  labelText: 'Name',
                  hintText: ready
                      ? quickName(context, _button.copyWith(name: ''))
                      : 'Zum Beispiel Neue Mitschrift',
                  counterText: '',
                ),
              ),
              const SizedBox(height: 20),
              Text('Was passiert, der Reihe nach', style: texts.titleSmall),
              const SizedBox(height: 4),
              ReorderableListView(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                buildDefaultDragHandles: false,
                onReorderItem: (from, to) {
                  final order = [...steps];
                  order.insert(to, order.removeAt(from));
                  _steps(order);
                },
                children: [
                  for (final (index, step) in steps.indexed)
                    ListTile(
                      key: ValueKey((index, step)),
                      contentPadding: EdgeInsets.zero,
                      leading: ReorderableDragStartListener(
                        index: index,
                        child: const SizedBox.square(
                          dimension: 40,
                          child: Center(
                            child: PhosphorIcon(
                              PhosphorIconsLight.dotsSixVertical,
                            ),
                          ),
                        ),
                      ),
                      title: Row(
                        children: [
                          PhosphorIcon(step.icon),
                          const SizedBox(width: 12),
                          Expanded(child: Text(step.label)),
                        ],
                      ),
                      trailing: IconButton(
                        tooltip: 'Schritt entfernen',
                        icon: const PhosphorIcon(PhosphorIconsLight.x),
                        onPressed: () => _steps([...steps]..removeAt(index)),
                      ),
                    ),
                ],
              ),
              if (steps.length < QuickButton.maxSteps)
                MenuAnchor(
                  style: const MenuStyle(
                    maximumSize: WidgetStatePropertyAll(Size(360, 400)),
                  ),
                  menuChildren: [
                    for (final step in QuickStep.values)
                      if (step != QuickStep.calculator ||
                          AppPart.calculator.isOn(
                            context.read<SettingsCubit>().state,
                          ))
                        MenuItemButton(
                          leadingIcon: PhosphorIcon(step.icon),
                          onPressed: () => _steps([...steps, step]),
                          child: Text(step.label),
                        ),
                  ],
                  builder: (context, menu, _) => TextButton.icon(
                    onPressed: () => menu.isOpen ? menu.close() : menu.open(),
                    icon: const PhosphorIcon(PhosphorIconsLight.plus),
                    label: const Text('Schritt hinzufügen'),
                  ),
                ),
              if (_button.tool != null)
                ListTile(
                  contentPadding: const EdgeInsets.only(left: 8),
                  leading: QuickFace(QuickButton(tool: _button.tool)),
                  title: Text(
                    '${quickName(context, QuickButton(tool: _button.tool))} '
                    'nehmen',
                  ),
                  subtitle: const Text('Mit Farbe und Dicke, wie gemerkt'),
                  trailing: IconButton(
                    tooltip: 'Stift entfernen',
                    icon: const PhosphorIcon(PhosphorIconsLight.x),
                    onPressed: () => setState(
                      () => _button = _button.copyWith(tool: () => null),
                    ),
                  ),
                ),
              const SizedBox(height: 16),
              Text('Symbol', style: texts.titleSmall),
              const SizedBox(height: 8),
              Wrap(
                spacing: 4,
                runSpacing: 4,
                children: [
                  for (final MapEntry(:key, value: icon)
                      in quickSymbols.entries)
                    IconButton(
                      isSelected: _button.symbol == key,
                      tooltip: 'Symbol wählen',
                      style: IconButton.styleFrom(
                        backgroundColor: _button.symbol == key
                            ? colors.primaryContainer
                            : null,
                      ),
                      icon: PhosphorIcon(icon),
                      onPressed: () => setState(
                        () => _button = _button.copyWith(
                          symbol: _button.symbol == key ? '' : key,
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
      actions: [
        if (widget.old != null)
          TextButton(
            style: TextButton.styleFrom(foregroundColor: colors.error),
            onPressed: () => Navigator.of(context).pop((null,)),
            child: const Text('Entfernen'),
          ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Abbrechen'),
        ),
        SaysWhy(
          reason: ready ? null : 'Erst einen Schritt hinzufügen',
          child: FilledButton(
            onPressed: ready
                ? () => Navigator.of(context)
                      .pop((_button.copyWith(name: cleanLine(_name.text, 40)),))
                : null,
            child: const Text('Fertig'),
          ),
        ),
      ],
    );
  }
}
