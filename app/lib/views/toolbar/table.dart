import 'package:material_ui/material_ui.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

/// Chooses how many columns or rows the next table gets.
class TableCount extends StatelessWidget {
  final String label;
  final int value;
  final ValueChanged<int> onChanged;
  const TableCount({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: .min,
    children: [
      const SizedBox(width: 8),
      Text(label),
      IconButton(
        tooltip: '$label weniger',
        onPressed: value > 1 ? () => onChanged(value - 1) : null,
        icon: const PhosphorIcon(PhosphorIconsLight.minus),
      ),
      SizedBox(
        width: 22,
        child: Text(
          '$value',
          textAlign: .center,
          style: TextTheme.of(context).titleMedium,
        ),
      ),
      IconButton(
        tooltip: '$label mehr',
        onPressed: value < 50 ? () => onChanged(value + 1) : null,
        icon: const PhosphorIcon(PhosphorIconsLight.plus),
      ),
    ],
  );
}

typedef TableAction = ({String label, IconData icon, VoidCallback? onPressed});

/// What can be done with the table that is selected on the page.
class TableActions extends StatelessWidget {
  final List<TableAction> actions;
  const TableActions({super.key, required this.actions});

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: .min,
    children: [
      for (final action in actions)
        IconButton(
          tooltip: action.label,
          onPressed: action.onPressed,
          icon: PhosphorIcon(action.icon, textDirection: .ltr),
        ),
    ],
  );
}

/// One of the two usual sizes. A tap on the page sets it, dragging gives it
/// any other size.
class TableSize extends StatelessWidget {
  final String name;
  final int columns, rows;
  final bool selected;
  final VoidCallback onPressed;
  const TableSize({
    super.key,
    required this.name,
    required this.columns,
    required this.rows,
    required this.selected,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 4),
    child: ChoiceChip(
      label: Text('$name $columns × $rows'),
      selected: selected,
      showCheckmark: false,
      onSelected: (_) => onPressed(),
    ),
  );
}
