part of '../selection.dart';

class GuideToolSelection extends ToolSelection<GuideTool> {
  GuideToolSelection(super.selected);

  @override
  List<Widget> buildProperties(BuildContext context) {
    final tool = selected.first;
    void change(GuideTool Function(GuideTool) change) =>
        update(context, selected.map(change).toList());
    Widget group(String title, List<GuideKind> kinds) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          Text(title, style: TextTheme.of(context).titleSmall),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final kind in kinds)
                ChoiceChip(
                  avatar: PhosphorIcon(kind.icon()),
                  label: Text(kind.title),
                  showCheckmark: false,
                  selected: tool.kind == kind,
                  onSelected: (_) => change((e) => e.copyWith(kind: kind)),
                ),
            ],
          ),
        ],
      ),
    );
    return [
      ...super.buildProperties(context),
      group('Symmetrie', const [.mirror, .flip, .quarters, .mandala]),
      if (tool.kind == GuideKind.mandala)
        ExactSlider(
          header: const Text('Teile'),
          value: tool.parts.toDouble(),
          min: 2,
          max: 24,
          sliderStep: 1,
          fractionDigits: 0,
          defaultValue: 8,
          onChangeEnd: (value) =>
              change((e) => e.copyWith(parts: value.round().clamp(2, 24))),
        ),
      group('Perspektive', const [
        .onePoint,
        .twoPoints,
        .threePoints,
        .isometric,
        .ellipse,
      ]),
      if (!isSymmetry(tool.kind))
        SwitchListTile(
          title: const Text('Stift führen'),
          subtitle: Text(
            tool.kind == GuideKind.ellipse
                ? 'Striche nahe am Rand folgen der Ellipse.'
                : 'Striche folgen den Linien. Aus heißt nur ansehen.',
          ),
          value: tool.snap,
          onChanged: (value) => change((e) => e.copyWith(snap: value)),
        ),
      if (tool.kind != GuideKind.isometric)
        const ListTile(
          leading: PhosphorIcon(PhosphorIconsLight.arrowsOutCardinal),
          title: Text('Die Kreise auf dem Blatt lassen sich ziehen.'),
        ),
    ];
  }

  @override
  Selection insert(dynamic element) => element is GuideTool
      ? GuideToolSelection([...selected, element])
      : super.insert(element);
}
