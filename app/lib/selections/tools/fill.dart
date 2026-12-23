part of '../selection.dart';

class FillToolSelection extends ToolSelection<FillTool> {
  FillToolSelection(super.selected);

  @override
  List<Widget> buildProperties(BuildContext context) {
    final tool = selected.first;
    void change(FillTool Function(FillTool) change) =>
        update(context, selected.map(change).toList());
    return [
      ...super.buildProperties(context),
      const ListTile(
        title: Text('Tippe in eine Fläche zwischen Linien.'),
        subtitle: Text('Füllen geht auch mit Verlauf oder Muster.'),
      ),
      TexturePaintField(
        value: tool.paint,
        title: const Text('Füllung'),
        onChanged: (paint) => change((e) => e.copyWith(paint: paint(e.paint))),
      ),
      ExactSlider(
        header: const Text('Lücken schließen'),
        value: tool.gap,
        min: 0,
        max: 24,
        sliderStep: 1,
        defaultValue: 4,
        onChangeEnd: (value) => change((e) => e.copyWith(gap: value)),
      ),
      ExactSlider(
        header: const Text('Farbunterschied, der noch dazugehört'),
        value: tool.tolerance,
        min: 0,
        max: 1,
        sliderStep: .05,
        defaultValue: .2,
        onChangeEnd: (value) => change((e) => e.copyWith(tolerance: value)),
      ),
    ];
  }

  @override
  Selection insert(dynamic element) => element is FillTool
      ? FillToolSelection([...selected, element])
      : super.insert(element);
}

class SmudgeToolSelection extends ToolSelection<SmudgeTool> {
  SmudgeToolSelection(super.selected);

  @override
  List<Widget> buildProperties(BuildContext context) {
    final tool = selected.first;
    void change(SmudgeTool Function(SmudgeTool) change) =>
        update(context, selected.map(change).toList());
    return [
      ...super.buildProperties(context),
      const ListTile(
        title: Text('Reibe über Striche, um sie zu verwischen.'),
        subtitle: Text('Berührte Striche werden dabei zu einem Bild.'),
      ),
      ExactSlider(
        header: const Text('Breite'),
        value: tool.strokeWidth,
        min: 6,
        max: 120,
        sliderStep: 2,
        defaultValue: 30,
        onChangeEnd: (value) => change((e) => e.copyWith(strokeWidth: value)),
      ),
      ExactSlider(
        header: const Text('Stärke'),
        value: tool.strength,
        min: .1,
        max: 1,
        sliderStep: .1,
        defaultValue: .6,
        onChangeEnd: (value) => change((e) => e.copyWith(strength: value)),
      ),
    ];
  }

  @override
  Selection insert(dynamic element) => element is SmudgeTool
      ? SmudgeToolSelection([...selected, element])
      : super.insert(element);
}
