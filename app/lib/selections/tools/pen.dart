part of '../selection.dart';

class _ShapeDetectionView extends StatefulWidget {
  final List<PenTool> selected;
  final Function(BuildContext, List<PenTool>) update;

  const _ShapeDetectionView({required this.selected, required this.update});

  @override
  __ShapeDetectionViewState createState() => __ShapeDetectionViewState();
}

class __ShapeDetectionViewState extends State<_ShapeDetectionView> {
  bool _isPanelOpen = false;

  void _updateShapeDetectionTime(double value) {
    widget.update(
      context,
      widget.selected
          .map((tool) => tool.copyWith(shapeDetectionTime: value))
          .toList(),
    );
  }

  void _updateShapeDetectionEnabled(bool? value) {
    if (value != null) {
      setState(() {
        widget.update(
          context,
          widget.selected
              .map((e) => e.copyWith(shapeDetectionEnabled: value))
              .toList(),
        );
      });
    }
  }

  @override
  void didUpdateWidget(covariant _ShapeDetectionView oldWidget) {
    super.didUpdateWidget(oldWidget);

    // Control if PenTool is changed
    if (oldWidget.selected != widget.selected) {
      // if change force update
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    return ExpansionPanelList(
      expansionCallback: (int index, bool isExpanded) {
        setState(() {
          _isPanelOpen = !_isPanelOpen;
        });
      },
      children: [
        ExpansionPanel(
          canTapOnHeader: true,
          headerBuilder: (BuildContext context, bool isExpanded) {
            return ListTile(
              title: Text(AppLocalizations.of(context).shapeDetection),
              leading: Checkbox(
                value: widget.selected.first.shapeDetectionEnabled,
                onChanged: _updateShapeDetectionEnabled,
              ),
            );
          },
          body: ExactSlider(
            header: Text(AppLocalizations.of(context).delay),
            value: widget.selected.first.shapeDetectionTime,
            min: 0,
            max: 1,
            sliderStep: 0.1,
            defaultValue: 0.5,
            onChangeEnd: _updateShapeDetectionTime,
          ),
          isExpanded: _isPanelOpen,
        ),
      ],
    );
  }
}

class _StrokeSample extends StatelessWidget {
  final StrokeStyle style;
  const _StrokeSample(this.style);

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: const Size(40, 20),
    painter: _StrokeSamplePainter(
      style,
      IconTheme.of(context).color ?? Colors.grey,
    ),
  );
}

class _StrokeSamplePainter extends CustomPainter {
  final StrokeStyle style;
  final Color color;
  const _StrokeSamplePainter(this.style, this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 2.5
      ..strokeCap = .round;
    final (dash, step) = switch (style) {
      .solid => (size.width, size.width + 1),
      .dashed => (7.0, 13.2),
      .dotted => (.1, 7.9),
    };
    for (var x = 0.0; x <= size.width; x += step) {
      canvas.drawLine(
        Offset(x, size.height / 2),
        Offset(min(x + dash, size.width), size.height / 2),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_StrokeSamplePainter old) =>
      old.style != style || old.color != color;
}

/// What the pen draws with, how it reacts and how it looks then.
class _BrushWorkshop extends StatelessWidget {
  final PenTool tool;
  final ValueChanged<PenTool Function(PenTool)> onChanged;
  const _BrushWorkshop(this.tool, this.onChanged);

  static const _tips = <(BrushKind?, String, IconData)>[
    (null, 'Tinte', PhosphorIconsLight.pen),
    (.pencil, 'Bleistift', PhosphorIconsLight.pencil),
    (.charcoal, 'Kohle', PhosphorIconsLight.scribbleLoop),
    (.chalk, 'Kreide', PhosphorIconsLight.pencilLine),
    (.watercolor, 'Aquarell', PhosphorIconsLight.drop),
    (.airbrush, 'Airbrush', PhosphorIconsLight.sprayBottle),
  ];

  @override
  Widget build(BuildContext context) {
    final property = tool.property;
    final tip = property.tip;
    void change(PenProperty Function(PenProperty) change) =>
        onChanged((e) => e.copyWith(property: change(e.property)));
    Widget slider(
      String title,
      double value,
      double standard,
      ValueChanged<double> onChanged,
    ) => ExactSlider(
      header: Text(title),
      value: value,
      min: 0,
      max: 1,
      sliderStep: .1,
      defaultValue: standard,
      onChangeEnd: onChanged,
    );
    Widget tipSlider(
      String title,
      double value,
      double standard,
      BrushTip Function(BrushTip tip, double value) set,
    ) => slider(
      title,
      value,
      standard,
      (value) =>
          change((e) => e.copyWith(tip: set(e.tip ?? const BrushTip(), value))),
    );
    return ExpansionTile(
      key: ValueKey(('brush', tool.id)),
      initiallyExpanded: isBrush(tool),
      leading: const PhosphorIcon(PhosphorIconsLight.paintBrush),
      title: const Text('Zeichnen'),
      subtitle: const Text('Spitze, ruhige Hand und auslaufende Enden'),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: ColorScheme.of(context).surfaceContainerHighest,
              borderRadius: BorderRadius.circular(12),
            ),
            child: BrushSample(
              property,
              color: ColorScheme.of(context).onSurface
                  .withValues(alpha: property.paint.previewColor.a / 255),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final (kind, name, icon) in _tips)
                ChoiceChip(
                  avatar: PhosphorIcon(icon),
                  label: Text(name),
                  showCheckmark: false,
                  selected: tip?.kind == kind,
                  onSelected: (_) => change(
                    (e) => e.copyWith(
                      tip: kind == null
                          ? null
                          : (e.tip ?? const BrushTip()).copyWith(kind: kind),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        if (tip != null) ...[
          if (tip.kind != BrushKind.airbrush)
            tipSlider(
              'Papierstruktur',
              tip.grain,
              .45,
              (tip, value) => tip.copyWith(grain: value),
            ),
          tipSlider(
            'Weicher Rand',
            tip.softness,
            .4,
            (tip, value) => tip.copyWith(softness: value),
          ),
          tipSlider(
            tip.kind == BrushKind.watercolor
                ? 'Mehr Wasser'
                : 'Druck macht dunkler',
            tip.flow,
            .6,
            (tip, value) => tip.copyWith(flow: value),
          ),
          if (tip.kind != BrushKind.watercolor)
            tipSlider(
              'Geneigt zeichnet breiter',
              tip.tilt,
              .5,
              (tip, value) => tip.copyWith(tilt: value),
            ),
        ],
        slider(
          'Auslaufende Enden',
          property.taper ?? 0,
          0,
          (value) =>
              change((e) => e.copyWith(taper: value == 0 ? null : value)),
        ),
        slider(
          'Ruhige Hand',
          tool.steadiness,
          0,
          (value) => onChanged((e) => e.copyWith(steadiness: value)),
        ),
      ],
    );
  }
}

class PenToolSelection extends ToolSelection<PenTool> {
  final _propertySelection = PenPropertySelection();

  PenToolSelection(super.selected);

  @override
  List<Widget> buildProperties(BuildContext context) {
    final property = selected.first.property;
    void updateProperty(PenProperty Function(PenProperty) change) => update(
      context,
      selected.map((e) => e.copyWith(property: change(e.property))).toList(),
    );
    return [
      ...super.buildProperties(context),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
        child: SegmentedButton<StrokeStyle>(
          showSelectedIcon: false,
          segments: [
            for (final style in const [
              StrokeStyle.solid,
              StrokeStyle.dashed,
              StrokeStyle.dotted,
            ])
              ButtonSegment(
                value: style,
                icon: _StrokeSample(style),
                tooltip: style.getLocalizedName(context),
              ),
          ],
          selected: {property.strokeStyle},
          onSelectionChanged: (value) => updateProperty(
            (current) => current.copyWith(strokeStyle: value.single),
          ),
        ),
      ),
      SwitchListTile(
        value: selected.first.fillShapes,
        title: const Text('Formen füllen'),
        subtitle: const Text('Gehaltene Kreise und Vielecke bekommen Farbe.'),
        onChanged: (value) => update(
          context,
          selected.map((e) => e.copyWith(fillShapes: value)).toList(),
        ),
      ),
      CheckboxListTile(
        value: selected.first.zoomDependent,
        title: Text(AppLocalizations.of(context).zoomDependent),
        onChanged: (value) => update(
          context,
          selected
              .map(
                (e) => e.copyWith(
                  zoomDependent: value ?? selected.first.zoomDependent,
                ),
              )
              .toList(),
        ),
      ),
      CheckboxListTile(
        value: selected.first.combinePaths,
        title: Text(AppLocalizations.of(context).combinePaths),
        onChanged: (value) => update(
          context,
          selected
              .map((e) => e.copyWith(combinePaths: value ?? false))
              .toList(),
        ),
      ),
      const SizedBox(height: 16),
      _ShapeDetectionView(selected: selected, update: update),
      const SizedBox(height: 16),
      ..._propertySelection.build(context, property, updateProperty),
      _BrushWorkshop(
        selected.first,
        (change) => update(context, selected.map(change).toList()),
      ),
    ];
  }

  @override
  Selection insert(dynamic element) {
    if (element is PenTool) {
      return PenToolSelection([...selected, element]);
    }
    return super.insert(element);
  }
}
