import 'package:butterfly/services/tags.dart';
import 'package:butterfly/widgets/feel.dart';
import 'package:butterfly/widgets/symbol.dart';
import 'package:material_ui/material_ui.dart';

/// Lets the person choose the tags of a notebook. Null if nothing should
/// change.
Future<List<String>?> showTagsDialog(
  BuildContext context, {
  required String name,
  required List<String> own,
  List<String> typed = const [],
  List<String> known = const [],
}) => openDialog<List<String>>(
  context: context,
  builder: (_) => TagsDialog(name: name, own: own, typed: typed, known: known),
);

class TagsDialog extends StatefulWidget {
  final String name;

  /// The tags of the notebook, those typed on its pages and those of all
  /// notebooks.
  final List<String> own, typed, known;
  const TagsDialog({
    super.key,
    required this.name,
    required this.own,
    this.typed = const [],
    this.known = const [],
  });

  @override
  State<TagsDialog> createState() => _TagsDialogState();
}

class _TagsDialogState extends State<TagsDialog> {
  final _text = TextEditingController(), _focus = FocusNode();
  late List<String> _tags = uniqueTags(widget.own);

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  /// Several at once are fine, with commas or signs between them.
  Iterable<String> _read(String text) => text.split(RegExp(r'[,;#\n]+'));

  void _add(String text) => setState(() {
    _tags = uniqueTags([..._tags, ..._read(text)]);
    _text.clear();
    _focus.requestFocus();
  });

  @override
  Widget build(BuildContext context) {
    final texts = TextTheme.of(context);
    final wanted = cleanTag(_text.text).toLowerCase();
    final taken = {
      for (final tag in [..._tags, ...widget.typed]) tag.toLowerCase(),
    };
    final offered = [
      for (final tag in widget.known)
        if (!taken.contains(tag.toLowerCase()) &&
            tag.toLowerCase().contains(wanted))
          tag,
    ];
    return AlertDialog(
      title: Text('Schlagwörter für „${widget.name}“'),
      scrollable: true,
      content: SizedBox(
        width: 460,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _text,
              focusNode: _focus,
              autofocus: true,
              maxLength: 60,
              textInputAction: TextInputAction.done,
              onChanged: (value) =>
                  value.endsWith(',') ? _add(value) : setState(() {}),
              onSubmitted: _add,
              decoration: InputDecoration(
                labelText: 'Neues Schlagwort',
                prefixText: '#',
                counterText: '',
                suffixIcon: IconButton(
                  icon: const PhosphorIcon(PhosphorIconsLight.plus),
                  tooltip: 'Hinzufügen',
                  onPressed: wanted.isEmpty ? null : () => _add(_text.text),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final tag in _tags)
                  InputChip(
                    label: Text('#$tag'),
                    deleteButtonTooltipMessage: 'Entfernen',
                    deleteIcon: const PhosphorIcon(
                      PhosphorIconsLight.x,
                      size: 14,
                    ),
                    onDeleted: () =>
                        setState(() => _tags = [..._tags]..remove(tag)),
                  ),
              ],
            ),
            if (widget.typed.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text('Auf den Seiten geschrieben', style: texts.labelLarge),
              const SizedBox(height: 4),
              Text(widget.typed.map((e) => '#$e').join('  ')),
            ],
            if (offered.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text('Schon benutzt', style: texts.labelLarge),
              const SizedBox(height: 4),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final tag in offered.take(16))
                    ActionChip(
                      label: Text('#$tag'),
                      onPressed: () => _add(tag),
                    ),
                ],
              ),
            ],
            const SizedBox(height: 16),
            Text(
              'Die Suche auf der Startseite findet Notizbücher mit #. '
              'Getippter Text wie #klausur zählt von selbst.',
              style: texts.bodySmall?.copyWith(
                color: ColorScheme.of(context).onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Abbrechen'),
        ),
        FilledButton(
          // What is still in the field counts too.
          onPressed: () => Navigator.pop(
            context,
            uniqueTags([..._tags, ..._read(_text.text)]),
          ),
          child: const Text('Speichern'),
        ),
      ],
    );
  }
}
