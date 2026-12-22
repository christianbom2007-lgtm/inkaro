part of '../selection.dart';

class PdfElementSelection extends ElementSelection<PdfElement> {
  PdfElementSelection(super.selected);

  @override
  List<Widget> buildProperties(BuildContext context) {
    final element = selected.first.element;
    return [
      ...super.buildProperties(context),
      ListTile(
        leading: const PhosphorIcon(PhosphorIconsLight.crop),
        title: const Text('Ausschnitt oder Text kopieren'),
        onTap: () => editPicture(
          context,
          context.read<DocumentBloc>(),
          context.read<ClipboardManager>(),
          selected.first,
        ),
      ),
      CheckboxListTile(
        value: element.invert,
        onChanged: (value) => updateElements(
          context,
          elements.map((e) => e.copyWith(invert: value ?? false)).toList(),
        ),
        title: const Text('Dunkel anzeigen'),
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
      ColorField(
        title: Text(AppLocalizations.of(context).background),
        value: element.background.withValues(a: 255),
        onChanged: (color) => updateElements(
          context,
          elements
              .map(
                (e) =>
                    e.copyWith(background: color.withValues(a: e.background.a)),
              )
              .toList(),
        ),
      ),
      ExactSlider(
        value: element.background.a.toDouble(),
        header: Text(AppLocalizations.of(context).alpha),
        fractionDigits: 0,
        max: 255,
        sliderStep: 1,
        min: 0,
        defaultValue: 255,
        onChangeEnd: (value) => updateElements(
          context,
          elements
              .map(
                (e) => e.copyWith(
                  background: e.background.withValues(a: value.toInt()),
                ),
              )
              .toList(),
        ),
      ),
    ];
  }

  @override
  Selection insert(element) {
    if (element is Renderer<PdfElement>) {
      return PdfElementSelection([...selected, element]);
    }
    return super.insert(element);
  }

  @override
  PhosphorIconData icon({bool filled = false}) =>
      filled ? PhosphorIconsFill.filePdf : PhosphorIconsLight.filePdf;

  @override
  String getLocalizedName(BuildContext context) =>
      AppLocalizations.of(context).pdf;
}
