import 'dart:math';
import 'dart:typed_data';

import 'package:butterfly/services/logger.dart';
import 'package:butterfly/services/version_compare.dart';
import 'package:butterfly/widgets/feel.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:material_ui/material_ui.dart';
import 'package:synchronized/synchronized.dart';

/// One state of a notebook that can be compared.
class const NoteVersion({
  required final String label,
  required final Future<Uint8List> Function() read,
});

/// Shows page by page what changed between two states of a notebook.
Future<void> showCompareDialog(
  BuildContext context, {
  required List<NoteVersion> versions,
  required int before,
  int after = 0,
}) => openDialog<void>(
  context: context,
  builder: (_) =>
      CompareDialog(versions: versions, before: before, after: after),
);

class CompareDialog extends StatefulWidget {
  /// From the newest to the oldest.
  final List<NoteVersion> versions;
  final int before, after;
  const CompareDialog({
    super.key,
    required this.versions,
    required this.before,
    this.after = 0,
  });

  @override
  State<CompareDialog> createState() => _CompareDialogState();
}

Color _colorOf(Change change, Brightness brightness) => switch (change) {
  Change.added => const Color(0xFF2E9E5B),
  Change.removed => const Color(0xFFD9483B),
  Change.changed =>
    brightness == Brightness.dark
        ? const Color(0xFFE0A030)
        : const Color(0xFFB87700),
};

class _CompareDialogState extends State<CompareDialog> {
  late int _before = widget.before, _after = widget.after;
  late Future<Comparison> _comparison = _compare();

  /// One page after the other, or many at once would fill the memory.
  final _drawing = Lock();

  Future<Comparison> _compare() async {
    try {
      final before = await widget.versions[_before].read();
      return await compareFiles(before, await widget.versions[_after].read());
    } catch (error, stackTrace) {
      talker.error('Fassungen vergleichen', error, stackTrace);
      rethrow;
    }
  }

  void _choose({int? before, int? after}) => setState(() {
    _before = before ?? _before;
    _after = after ?? _after;
    _comparison = _compare();
  });

  Widget _chooser(String label, int value, void Function(int) onChanged) =>
      Flexible(
        flex: MediaQuery.sizeOf(context).width < 600 ? 0 : 1,
        child: DropdownMenuFormField<int>(
          key: ValueKey((label, value)),
          initialSelection: value,
          expandedInsets: EdgeInsets.zero,
          label: Text(label),
          dropdownMenuEntries: [
            for (final (index, version) in widget.versions.indexed)
              DropdownMenuEntry(value: index, label: version.label),
          ],
          onSelected: (index) {
            if (index != null && index != value) onChanged(index);
          },
        ),
      );

  Widget _message(String text) =>
      Center(child: Text(text, textAlign: TextAlign.center));

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Fassungen vergleichen'),
    content: SizedBox(
      width: 860,
      height: 640,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 8),
            // Beside each other the time would not fit on a phone.
            child: Flex(
              direction: MediaQuery.sizeOf(context).width < 600
                  ? Axis.vertical
                  : Axis.horizontal,
              mainAxisSize: MainAxisSize.min,
              spacing: 16,
              children: [
                _chooser('Links', _before, (e) => _choose(before: e)),
                _chooser('Rechts', _after, (e) => _choose(after: e)),
              ],
            ),
          ),
          const SizedBox(height: 12),
          const _Legend(),
          const SizedBox(height: 12),
          Expanded(
            child: FutureBuilder(
              // A new choice must not show the old result for a moment.
              key: ValueKey((_before, _after)),
              future: _comparison,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return _message('Eine der Fassungen ist nicht lesbar.');
                }
                final data = snapshot.data;
                if (data == null) {
                  return const Loading(label: 'Seiten werden verglichen');
                }
                final (:before, :after, :pages) = data;
                if (before == null || after == null) {
                  return _message(
                    'Verschlüsselte Notizbücher lassen sich nicht vergleichen.',
                  );
                }
                final changed = pages.where((e) => !e.isSame).toList();
                if (changed.isEmpty) {
                  return _message('Beide Fassungen sind gleich.');
                }
                final same = pages.length - changed.length;
                return ListView.separated(
                  itemCount: changed.length + 1,
                  separatorBuilder: (_, _) => const SizedBox(height: 24),
                  itemBuilder: (context, index) => index == changed.length
                      ? Text(
                          switch (same) {
                            0 => 'Jede Seite ist anders.',
                            1 => 'Eine weitere Seite ist gleich geblieben.',
                            _ => '$same weitere Seiten sind gleich geblieben.',
                          },
                          textAlign: TextAlign.center,
                          style: TextTheme.of(context).bodySmall,
                        )
                      : _PagePair(
                          key: ValueKey((
                            changed[index].before,
                            changed[index].after,
                          )),
                          before: before,
                          after: after,
                          difference: changed[index],
                          drawing: _drawing,
                        ),
                );
              },
            ),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Schließen'),
      ),
    ],
  );
}

class _Legend extends StatelessWidget {
  const _Legend();

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 16,
    runSpacing: 4,
    children: [
      for (final change in Change.values)
        Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 6,
          children: [
            ExcludeSemantics(child: _Badge(change)),
            Text(switch (change) {
              Change.added => 'Dazugekommen',
              Change.removed => 'Entfernt',
              Change.changed => 'Geändert',
            }, style: TextTheme.of(context).bodySmall),
          ],
        ),
    ],
  );
}

/// The sign tells the changes apart for those who do not see the colours.
class _Badge extends StatelessWidget {
  final Change change;
  const _Badge(this.change);

  @override
  Widget build(BuildContext context) => Container(
    width: 16,
    height: 16,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: _colorOf(change, Theme.of(context).brightness),
      borderRadius: BorderRadius.circular(4),
    ),
    child: Text(
      change.sign,
      textScaler: TextScaler.noScaling,
      style: const TextStyle(
        color: Colors.white,
        fontSize: 12,
        height: 1,
        fontWeight: FontWeight.w700,
      ),
    ),
  );
}

class _PagePair extends StatefulWidget {
  final NoteData before, after;
  final PageDifference difference;
  final Lock drawing;

  /// How many pixels the longer side gets.
  final double longest;
  final bool large;
  const _PagePair({
    super.key,
    required this.before,
    required this.after,
    required this.difference,
    required this.drawing,
    this.longest = 1200,
    this.large = false,
  });

  @override
  State<_PagePair> createState() => _PagePairState();
}

class _PagePairState extends State<_PagePair> {
  (ComparedPicture?, ComparedPicture?)? _pictures;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _draw();
  }

  Future<void> _draw() => widget.drawing.synchronized(() async {
    // It was scrolled past before its turn came.
    if (!mounted) return;
    try {
      final pictures = await drawDifference(
        widget.before,
        widget.after,
        widget.difference,
        longest: widget.longest,
      );
      if (mounted) {
        setState(() => _pictures = pictures);
      } else {
        pictures.$1?.image.dispose();
        pictures.$2?.image.dispose();
      }
    } catch (error, stackTrace) {
      talker.warning('Vergleich zeichnen', error, stackTrace);
      if (mounted) setState(() => _failed = true);
    }
  });

  @override
  void dispose() {
    _pictures?.$1?.image.dispose();
    _pictures?.$2?.image.dispose();
    super.dispose();
  }

  void _enlarge() => openDialog<void>(
    context: context,
    builder: (_) => _LargePair(
      before: widget.before,
      after: widget.after,
      difference: widget.difference,
      drawing: widget.drawing,
    ),
  );

  Widget _side(ComparedPicture? picture, String missing) => picture == null
      ? AspectRatio(
          aspectRatio: 1 / 1.414,
          child: DecoratedBox(
            decoration: BoxDecoration(
              border: Border.all(color: ColorScheme.of(context).outlineVariant),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Center(child: Text(missing, textAlign: TextAlign.center)),
          ),
        )
      : _Marked(picture);

  @override
  Widget build(BuildContext context) {
    final difference = widget.difference, pictures = _pictures;
    final Widget sides;
    if (_failed) {
      sides = const SizedBox(
        height: 120,
        child: Center(child: Text('Diese Seite ließ sich nicht zeichnen.')),
      );
    } else if (pictures == null) {
      // As high as two sheets, so that the list does not jump when they come.
      sides = const AspectRatio(aspectRatio: 1.414, child: Loading());
    } else {
      final both = [
        _side(pictures.$1, 'Gab es noch nicht'),
        _side(pictures.$2, 'Gibt es nicht mehr'),
      ];
      final size = MediaQuery.sizeOf(context);
      sides = widget.large && size.height > size.width
          ? Column(
              mainAxisSize: MainAxisSize.min,
              spacing: 12,
              children: [for (final side in both) Flexible(child: side)],
            )
          : Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 12,
              children: [for (final side in both) Expanded(child: side)],
            );
    }
    if (widget.large) return Center(child: sides);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        Text.rich(
          TextSpan(
            children: [
              TextSpan(
                text: difference.name,
                style: TextTheme.of(context).titleMedium,
              ),
              TextSpan(text: '   ${difference.summary}'),
            ],
          ),
        ),
        Semantics(
          button: pictures != null,
          label: '${difference.name} groß zeigen',
          child: InkWell(
            onTap: pictures == null ? null : _enlarge,
            borderRadius: BorderRadius.circular(8),
            child: sides,
          ),
        ),
      ],
    );
  }
}

class _LargePair extends StatelessWidget {
  final NoteData before, after;
  final PageDifference difference;
  final Lock drawing;
  const _LargePair({
    required this.before,
    required this.after,
    required this.difference,
    required this.drawing,
  });

  @override
  Widget build(BuildContext context) => Dialog(
    insetPadding: const EdgeInsets.all(16),
    clipBehavior: Clip.antiAlias,
    child: Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 8, 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '${difference.name}: ${difference.summary}',
                  style: TextTheme.of(context).titleMedium,
                ),
              ),
              const CloseButton(),
            ],
          ),
        ),
        Expanded(
          // Both lie in the same window, so they always show the same place.
          child: InteractiveViewer(
            maxScale: 8,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: _PagePair(
                before: before,
                after: after,
                difference: difference,
                drawing: drawing,
                longest: 2600,
                large: true,
              ),
            ),
          ),
        ),
      ],
    ),
  );
}

class _Marked extends StatelessWidget {
  final ComparedPicture picture;
  const _Marked(this.picture);

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    return AspectRatio(
      aspectRatio: picture.image.width / picture.image.height,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final size = constraints.biggest;
            return Stack(
              fit: StackFit.expand,
              children: [
                RawImage(
                  image: picture.image,
                  fit: BoxFit.fill,
                  filterQuality: FilterQuality.medium,
                ),
                for (final (change, share) in picture.frames)
                  ..._frame(change, share, size, brightness),
              ],
            );
          },
        ),
      ),
    );
  }

  List<Widget> _frame(
    Change change,
    Rect share,
    Size size,
    Brightness brightness,
  ) {
    final color = _colorOf(change, brightness);
    // A dot is as easy to find as a paragraph.
    final rect = Rect.fromCenter(
      center: Offset(
        share.center.dx * size.width,
        share.center.dy * size.height,
      ),
      width: max(share.width * size.width, 14),
      height: max(share.height * size.height, 14),
    );
    // The sign stands beside the frame, where it covers nothing of it.
    final outside = rect.right + 20 <= size.width;
    return [
      Positioned.fromRect(
        rect: rect,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: color.withValues(alpha: .12),
            border: Border.all(color: color, width: 2),
            borderRadius: BorderRadius.circular(4),
          ),
        ),
      ),
      Positioned(
        left: outside ? rect.right + 3 : max(0, rect.left - 19),
        top: rect.top.clamp(0, max(0, size.height - 16)),
        child: _Badge(change),
      ),
    ];
  }
}
