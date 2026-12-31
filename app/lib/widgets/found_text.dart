import 'package:material_ui/material_ui.dart';

/// The part of a text around the first match, with every match standing out.
class FoundText extends StatelessWidget {
  final String text;
  final RegExp pattern;
  final TextStyle? style;

  const FoundText(this.text, {super.key, required this.pattern, this.style});

  @override
  Widget build(BuildContext context) {
    final line = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    final first = pattern.firstMatch(line)?.start ?? 0;
    final start = first < 48 ? 0 : first - 32;
    final end = start + 200 < line.length ? start + 200 : line.length;
    final excerpt =
        '${start > 0 ? '…' : ''}${line.substring(start, end)}'
        '${end < line.length ? '…' : ''}';
    final spans = <TextSpan>[];
    var last = 0;
    for (final match in pattern.allMatches(excerpt)) {
      spans
        ..add(TextSpan(text: excerpt.substring(last, match.start)))
        ..add(
          TextSpan(
            text: match[0],
            style: TextStyle(
              fontWeight: FontWeight.bold,
              color: ColorScheme.of(context).primary,
            ),
          ),
        );
      last = match.end;
    }
    spans.add(TextSpan(text: excerpt.substring(last)));
    return Text.rich(
      TextSpan(children: spans),
      style: style,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
    );
  }
}
