part of '../selection.dart';

class ImageElementSelection extends ElementSelection<ImageElement> {
  ImageElementSelection(super.selected);

  @override
  List<Widget> buildProperties(BuildContext context) {
    final element = selected.first.element;
    return [
      ...super.buildProperties(context),
      ListTile(
        leading: const PhosphorIcon(PhosphorIconsLight.crop),
        title: const Text('Zuschneiden und entzerren'),
        onTap: () => editPicture(
          context,
          context.read<DocumentBloc>(),
          context.read<ClipboardManager>(),
          selected.first,
        ),
      ),
      CheckboxListTile(
        value: element.extra[keepColorsKey] == true,
        onChanged: (value) => updateElements(
          context,
          elements
              .map(
                (e) => e.copyWith(
                  extra: {...e.extra, keepColorsKey: value ?? false},
                ),
              )
              .toList(),
        ),
        title: const Text('Immer in Originalfarben'),
        subtitle: const Text('Auch wenn Importe dunkel gezeigt werden'),
      ),
      ConstraintsView(
        enableScaled: true,
        initialConstraints: element.constraints,
        onChanged: (change) => updateElements(
          context,
          elements
              .map((e) => e.copyWith(constraints: change(e.constraints)))
              .toList(),
        ),
      ),
    ];
  }

  @override
  Selection insert(element) {
    if (element is Renderer<ImageElement>) {
      return ImageElementSelection([...selected, element]);
    }
    return super.insert(element);
  }

  @override
  PhosphorIconData icon({bool filled = false}) =>
      filled ? PhosphorIconsFill.image : PhosphorIconsLight.image;

  @override
  String getLocalizedName(BuildContext context) =>
      AppLocalizations.of(context).image;
}
