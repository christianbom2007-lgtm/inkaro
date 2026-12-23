import 'package:butterfly/models/kit.dart';
import 'package:butterfly/widgets/feel.dart';
import 'package:butterfly/widgets/look_picker.dart';
import 'package:butterfly/widgets/symbol.dart';
import 'package:material_ui/material_ui.dart';

/// Changes one part. The answer holds the new colour, or null inside for
/// "as the design has it". No answer changes nothing.
Future<(Tint?,)?> editTint(
  BuildContext context, {
  required Part part,
  required Tints tints,
  required List<Part> others,
  required Color Function(Part part) usual,
}) => openDialog<(Tint?,)>(
  context: context,
  builder: (_) => _TintDialog(part, tints, others, usual),
);

class _TintDialog extends StatefulWidget {
  final Part part;
  final Tints tints;
  final List<Part> others;
  final Color Function(Part part) usual;
  const _TintDialog(this.part, this.tints, this.others, this.usual);

  @override
  State<_TintDialog> createState() => _TintDialogState();
}

class _TintDialogState extends State<_TintDialog> {
  late Tint? _tint = widget.tints[widget.part];

  Tints get _all => {
    for (final MapEntry(:key, :value) in widget.tints.entries)
      if (key != widget.part) key: value,
    widget.part: ?_tint,
  };

  Color _color(Part part) => colorOf(part, _all, widget.usual);

  /// Whether [other] itself follows this part, which would be a circle.
  bool _circle(Part other) {
    final seen = <Part>{};
    for (Part? at = other; at != null && seen.add(at);) {
      if (at == widget.part) return true;
      at = widget.tints[at]?.like;
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final colors = ColorScheme.of(context);
    final like = _tint?.like;
    final others = [
      for (final other in widget.others)
        if (!_circle(other)) other,
    ];
    return AlertDialog(
      title: Text(widget.part.label),
      content: SizedBox(
        width: 400,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(widget.part.hint),
              const SizedBox(height: 16),
              AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                height: 56,
                decoration: BoxDecoration(
                  color: _color(widget.part),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: colors.outlineVariant),
                ),
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ChoiceChip(
                    label: const Text('Wie das Design'),
                    selected: _tint == null,
                    onSelected: (_) => setState(() => _tint = null),
                  ),
                  ChoiceChip(
                    label: const Text('Eigene Farbe'),
                    selected: _tint?.color != null,
                    onSelected: (_) async {
                      final color = await pickLookColor(
                        context,
                        _color(widget.part),
                      );
                      if (color != null && mounted) {
                        setState(() => _tint = Tint(color));
                      }
                    },
                  ),
                ],
              ),
              if (others.isNotEmpty) ...[
                const SizedBox(height: 16),
                Text(
                  'Folgt einer anderen Farbe',
                  style: TextTheme.of(context).titleSmall,
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final other in others)
                      ChoiceChip(
                        avatar: CircleAvatar(backgroundColor: _color(other)),
                        label: Text(other.label),
                        selected: like == other,
                        onSelected: (_) => setState(
                          () => _tint = Tint.like(other, _tint?.shift ?? 0),
                        ),
                      ),
                  ],
                ),
              ],
              if (like != null) ...[
                const SizedBox(height: 16),
                Text(switch (_tint!.shift) {
                  0 => 'Genau wie ${like.label}',
                  < 0 => '${-_tint!.shift} % dunkler als ${like.label}',
                  _ => '${_tint!.shift} % heller als ${like.label}',
                }),
                Row(
                  children: [
                    const PhosphorIcon(PhosphorIconsLight.moon),
                    Expanded(
                      child: Slider(
                        min: -90,
                        max: 90,
                        divisions: 36,
                        value: _tint!.shift.toDouble().clamp(-90, 90),
                        onChanged: (value) => setState(
                          () => _tint = Tint.like(like, value.round()),
                        ),
                      ),
                    ),
                    const PhosphorIcon(PhosphorIconsLight.sun),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Abbrechen'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop((_tint,)),
          child: const Text('Übernehmen'),
        ),
      ],
    );
  }
}
