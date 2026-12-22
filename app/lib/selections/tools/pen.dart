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
