part of '../selection.dart';

class TapeToolSelection extends ToolSelection<TapeTool> {
  TapeToolSelection(super.selected);

  @override
  List<Widget> buildProperties(BuildContext context) => [
    ...super.buildProperties(context),
    const ListTile(
      title: Text('Ziehe einen Streifen über den Text.'),
      subtitle: Text('Antippen deckt ihn auf und wieder zu.'),
    ),
    ExactSlider(
      header: const Text('Breite'),
      value: selected.first.strokeWidth,
      min: 8,
      max: 200,
      defaultValue: 36,
      onChangeEnd: (value) => update(
        context,
        selected.map((e) => e.copyWith(strokeWidth: value)).toList(),
      ),
    ),
    ColorField(
      title: const Text('Farbe'),
      value: selected.first.color,
      onChanged: (value) => update(
        context,
        selected
            .map((e) => e.copyWith(color: value.withValues(a: 0xFF)))
            .toList(),
      ),
    ),
    Padding(
      padding: const EdgeInsets.all(16),
      child: Row(
        spacing: 8,
        children: [
          Expanded(
            child: OutlinedButton(
              onPressed: () => setAllTapes(context.read<DocumentBloc>(), true),
              child: const Text('Alle aufdecken'),
            ),
          ),
          Expanded(
            child: OutlinedButton(
              onPressed: () => setAllTapes(context.read<DocumentBloc>(), false),
              child: const Text('Alle zudecken'),
            ),
          ),
        ],
      ),
    ),
  ];

  @override
  Selection insert(dynamic element) => element is TapeTool
      ? TapeToolSelection([...selected, element])
      : super.insert(element);
}

class SecretToolSelection extends ToolSelection<SecretTool> {
  SecretToolSelection(super.selected);

  @override
  List<Widget> buildProperties(BuildContext context) => [
    ...super.buildProperties(context),
    const ListTile(
      title: Text('Die Schrift trocknet und ist dann kaum zu sehen.'),
      subtitle: Text('Stelle auf „Reiben“ und fahre darüber, um sie zu lesen.'),
    ),
    SwitchListTile(
      title: const Text('Reiben statt schreiben'),
      value: selected.first.rub,
      onChanged: (value) =>
          update(context, selected.map((e) => e.copyWith(rub: value)).toList()),
    ),
    ExactSlider(
      header: const Text('Strichstärke'),
      value: selected.first.strokeWidth,
      min: .5,
      max: 30,
      defaultValue: 3,
      onChangeEnd: (value) => update(
        context,
        selected.map((e) => e.copyWith(strokeWidth: value)).toList(),
      ),
    ),
    ColorField(
      title: const Text('Farbe'),
      value: selected.first.color,
      onChanged: (value) => update(
        context,
        selected
            .map((e) => e.copyWith(color: value.withValues(a: 0xFF)))
            .toList(),
      ),
    ),
  ];

  @override
  Selection insert(dynamic element) => element is SecretTool
      ? SecretToolSelection([...selected, element])
      : super.insert(element);
}

class MindmapToolSelection extends ToolSelection<MindmapTool> {
  MindmapToolSelection(super.selected);

  @override
  List<Widget> buildProperties(BuildContext context) => [
    ...super.buildProperties(context),
    const ListTile(
      title: Text('Tippe auf eine freie Stelle, um zu beginnen.'),
      subtitle: Text(
        'Ziehe Gedanken an einen anderen Platz. Mit Tastatur: Tab für einen '
        'Unterpunkt, Eingabe für einen Punkt daneben.',
      ),
    ),
    Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      child: SegmentedButton<MindmapLayout>(
        showSelectedIcon: false,
        segments: const [
          ButtonSegment(
            value: .both,
            icon: PhosphorIcon(PhosphorIconsLight.arrowsHorizontal),
            tooltip: 'Nach beiden Seiten',
          ),
          ButtonSegment(
            value: .right,
            icon: PhosphorIcon(PhosphorIconsLight.arrowRight),
            tooltip: 'Nach rechts',
          ),
          ButtonSegment(
            value: .down,
            icon: PhosphorIcon(PhosphorIconsLight.arrowDown),
            tooltip: 'Nach unten',
          ),
        ],
        selected: {selected.first.layout},
        onSelectionChanged: (value) => update(
          context,
          selected.map((e) => e.copyWith(layout: value.single)).toList(),
        ),
      ),
    ),
  ];

  @override
  Selection insert(dynamic element) => element is MindmapTool
      ? MindmapToolSelection([...selected, element])
      : super.insert(element);
}

class DiagramToolSelection extends ToolSelection<DiagramTool> {
  DiagramToolSelection(super.selected);

  @override
  List<Widget> buildProperties(BuildContext context) => [
    ...super.buildProperties(context),
    const ListTile(
      title: Text('Wähle ein Zeichen und tippe auf die Seite.'),
      subtitle: Text(
        'Tippe ein Zeichen an, um etwas anzuhängen oder es mit einem anderen '
        'zu verbinden. Ein Tipp auf eine Linie öffnet die Kardinalität.',
      ),
    ),
    for (final shape in DiagramShape.values)
      ListTile(
        leading: DiagramSymbol(shape),
        title: Text(diagramShapeName(shape)),
        selected: selected.first.shape == shape,
        onTap: () => update(
          context,
          selected.map((e) => e.copyWith(shape: shape)).toList(),
        ),
      ),
  ];

  @override
  Selection insert(dynamic element) => element is DiagramTool
      ? DiagramToolSelection([...selected, element])
      : super.insert(element);
}
