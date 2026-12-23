import 'package:butterfly_api/butterfly_api.dart';
import 'package:dart_leap/dart_leap.dart';

PenTool _brush(
  String name,
  String icon, {
  required double width,
  BrushTip? tip,
  double thinning = .4,
  double? taper,
  int color = 0xFFFFFFFF,
  double steadiness = .15,
}) => PenTool(
  name: name,
  displayIcon: icon,
  steadiness: steadiness,
  property: PenProperty(
    strokeWidth: width,
    thinning: thinning,
    streamline: .4,
    tip: tip,
    // The icon of a nib alone would make it a fountain pen.
    nib: icon == 'penNib' ? 0 : null,
    taper: taper,
    paint: ElementPaint.solid(color: SRGBColor(color)),
  ),
);

/// The brushes for drawing. For writing there are the pens.
Map<String, PenTool> createBrushes() => {
  'brush-pencil': _brush(
    'Bleistift',
    'pencil',
    width: 2.6,
    tip: const BrushTip(grain: .45, softness: .35, flow: .75),
  ),
  'brush-charcoal': _brush(
    'Kohle',
    'scribble',
    width: 15,
    tip: const BrushTip(kind: .charcoal, grain: .45, softness: .5, flow: .7),
  ),
  'brush-chalk': _brush(
    'Kreide',
    'crayon',
    width: 12,
    tip: const BrushTip(kind: .chalk, grain: .45, softness: .15, flow: .5),
  ),
  'brush-ink': _brush(
    'Tusche',
    'penNib',
    width: 4,
    thinning: .75,
    taper: .35,
    steadiness: .3,
  ),
  'brush-pen': _brush(
    'Pinselstift',
    'paintBrush',
    width: 13,
    thinning: .95,
    taper: .5,
    steadiness: .3,
  ),
  'brush-watercolor': _brush(
    'Aquarell',
    'drop',
    width: 34,
    thinning: .35,
    tip: const BrushTip(kind: .watercolor, softness: .4, flow: .5),
  ),
  'brush-airbrush': _brush(
    'Airbrush',
    'sprayBottle',
    width: 40,
    thinning: .3,
    tip: const BrushTip(kind: .airbrush, softness: .6, flow: .8),
  ),
};

/// Everything but a pen for writing.
bool isBrush(Tool tool) =>
    tool is PenTool &&
    (tool.property.tip != null || (tool.property.taper ?? 0) > 0);
