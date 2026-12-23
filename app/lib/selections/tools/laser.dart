part of '../selection.dart';

class LaserToolSelection extends ToolSelection<LaserTool> {
  LaserToolSelection(super.selected);

  @override
  List<Widget> buildProperties(BuildContext context) {
    return [
      ...super.buildProperties(context),
      ExactSlider(
        header: Text(AppLocalizations.of(context).strokeWidth),
        value: selected.first.strokeWidth,
        min: 1,
        max: 70,
        sliderStep: 1,
        defaultValue: 6,
        onChangeEnd: (value) => update(
          context,
          selected.map((e) => e.copyWith(strokeWidth: value)).toList(),
        ),
      ),
      ColorField(
        value: selected.first.color,
        onChanged: (value) => update(
          context,
          selected.map((e) => e.copyWith(color: value)).toList(),
        ),
        title: Text(LeapLocalizations.of(context).color),
      ),
      ExactSlider(
        value: selected.first.duration,
        min: 0,
        max: 20,
        sliderStep: .1,
        defaultValue: .3,
        header: const Text('Sekunden, bis die Spur verglüht'),
        onChangeEnd: (value) => update(
          context,
          selected.map((e) => e.copyWith(duration: value)).toList(),
        ),
      ),
      ExactSlider(
        value: selected.first.hideDuration,
        min: 0.1,
        max: 5,
        sliderStep: .1,
        defaultValue: 1.1,
        header: const Text('Sekunden, die das Verglühen dauert'),
        onChangeEnd: (value) => update(
          context,
          selected.map((e) => e.copyWith(hideDuration: value)).toList(),
        ),
      ),
      ListTile(
        title: const Text('Verglühen'),
        trailing: DropdownMenu<LaserAnimation>(
          dropdownMenuEntries: LaserAnimation.values
              .map(
                (e) => DropdownMenuEntry(
                  value: e,
                  label: switch (e) {
                    .fade => 'Alles zusammen',
                    .path => 'Vom Anfang her',
                  },
                  leadingIcon: PhosphorIcon(switch (e) {
                    .fade => PhosphorIconsLight.circleHalf,
                    .path => PhosphorIconsLight.path,
                  }),
                ),
              )
              .toList(),
          initialSelection: selected.first.animation,
          onSelected: (value) {
            if (value != null) {
              update(
                context,
                selected.map((e) => e.copyWith(animation: value)).toList(),
              );
            }
          },
        ),
      ),
    ];
  }

  @override
  Selection insert(dynamic element) {
    if (element is LaserTool) {
      return LaserToolSelection([...selected, element]);
    }
    return super.insert(element);
  }
}
