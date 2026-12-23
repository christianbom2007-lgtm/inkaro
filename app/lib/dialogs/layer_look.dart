import 'package:butterfly/widgets/feel.dart';
import 'package:butterfly/bloc/document_bloc.dart';
import 'package:butterfly/widgets/symbol.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_leap/material_leap.dart';
import 'package:material_ui/material_ui.dart';

String nameOfBlend(LayerBlend blend) => switch (blend) {
  .normal => 'Normal',
  .multiply => 'Multiplizieren',
  .screen => 'Aufhellen',
  .overlay => 'Überlagern',
  .darken => 'Nur dunkler',
  .lighten => 'Nur heller',
  .add => 'Leuchten',
};

/// What makes a layer different from one that is just laid on top.
String? describeLayer(DocumentLayer layer) {
  final parts = [
    if (layer.locked) 'gesperrt',
    if (layer.opacity < 1) '${(layer.opacity * 100).round()} %',
    if (layer.blend != .normal) nameOfBlend(layer.blend),
    if (layer.masked) 'Umrissmaske',
  ];
  return parts.isEmpty ? null : parts.join(', ');
}

/// Changes how a layer is shown. The page behind it follows at once.
class LayerLookDialog extends StatelessWidget {
  final String id;
  const LayerLookDialog(this.id, {super.key});

  @override
  Widget build(BuildContext context) =>
      BlocBuilder<DocumentBloc, DocumentState>(
        builder: (context, state) {
          if (state is! DocumentLoadSuccess) return const SizedBox.shrink();
          final layers = state.page.layers;
          final index = layers.indexWhere((e) => e.id == id);
          if (index < 0) return const SizedBox.shrink();
          final layer = layers[index];
          void change({double? opacity, LayerBlend? blend, bool? masked}) =>
              context.read<DocumentBloc>().add(
                LayerChanged(
                  id,
                  opacity: opacity,
                  blend: blend,
                  masked: masked,
                  pageName: state.pageName,
                ),
              );
          return AlertDialog(
            title: Text(layer.name.isEmpty ? 'Ebene' : layer.name),
            scrollable: true,
            content: SizedBox(
              width: 380,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ExactSlider(
                    header: const Text('Deckkraft in Prozent'),
                    contentPadding: EdgeInsets.zero,
                    value: layer.opacity * 100,
                    min: 0,
                    max: 100,
                    sliderStep: 5,
                    fractionDigits: 0,
                    defaultValue: 100,
                    onChangeEnd: (value) => change(opacity: value / 100),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Mit den Ebenen darunter',
                    style: TextTheme.of(context).titleSmall,
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final blend in LayerBlend.values)
                        ChoiceChip(
                          label: Text(nameOfBlend(blend)),
                          showCheckmark: false,
                          selected: layer.blend == blend,
                          onSelected: (_) => change(blend: blend),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Umrissmaske'),
                    subtitle: Text(
                      index == 0
                          ? 'Dafür muss eine Ebene darunter liegen.'
                          : 'Nur sichtbar, wo die Ebene darunter etwas hat.',
                    ),
                    value: layer.masked,
                    onChanged: index == 0 && !layer.masked
                        ? null
                        : (value) => change(masked: value),
                  ),
                ],
              ),
            ),
            actions: [
              FilledButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Fertig'),
              ),
            ],
          );
        },
      );
}

/// Makes a layer pale and firm and goes on with one above it.
void traceLayer(DocumentBloc bloc, DocumentLoadSuccess state, String id) {
  final layers = state.page.layers;
  final index = layers.indexWhere((e) => e.id == id);
  if (index < 0) return;
  bloc.add(
    LayerChanged(id, opacity: .35, locked: true, pageName: state.pageName),
  );
  var above = index + 1 < layers.length ? layers[index + 1] : null;
  if (above?.locked ?? false) above = null;
  final next = above?.id ?? createUniqueId();
  if (above?.id == null) {
    bloc
      ..add(LayerCreated(id: next, name: 'Zeichnung', pageName: state.pageName))
      ..add(LayerOrderChanged(next, index + 1, pageName: state.pageName));
  }
  bloc.add(CurrentLayerChanged(next));
}

/// The entries for a layer that go beyond its name.
List<Widget> layerLookActions(
  BuildContext context,
  DocumentLoadSuccess state,
  DocumentLayer layer,
) {
  final bloc = context.read<DocumentBloc>();
  final id = layer.id ?? '';
  return [
    MenuItemButton(
      leadingIcon: const PhosphorIcon(PhosphorIconsLight.slidersHorizontal),
      onPressed: () => openDialog(
        context: context,
        builder: (_) =>
            BlocProvider.value(value: bloc, child: LayerLookDialog(id)),
      ),
      child: const Text('Aussehen'),
    ),
    MenuItemButton(
      leadingIcon: PhosphorIcon(
        layer.locked
            ? PhosphorIconsLight.lockOpen
            : PhosphorIconsLight.lockSimple,
      ),
      onPressed: () => bloc.add(
        LayerChanged(id, locked: !layer.locked, pageName: state.pageName),
      ),
      child: Text(layer.locked ? 'Entsperren' : 'Sperren'),
    ),
    MenuItemButton(
      leadingIcon: const PhosphorIcon(PhosphorIconsLight.images),
      onPressed: layer.content.isEmpty
          ? null
          : () => traceLayer(bloc, state, id),
      child: const Text('Zum Abpausen'),
    ),
  ];
}
