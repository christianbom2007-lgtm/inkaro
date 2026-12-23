import 'dart:math';

import 'package:butterfly/cubits/settings.dart';
import 'package:butterfly/widgets/look.dart';
import 'package:material_ui/material_ui.dart';

const kFloatingEditorInset = 6.0;
const kFloatingEditorRadius = Radius.circular(16);
const kFloatingEditorMaxTitleScale = 1.34;
const kFloatingEditorTitleVerticalInset = 2.0;
const kFloatingEditorShape = BarShape();

/// The distance of the bars to the edge of the screen.
double barInset(BuildContext context) =>
    Look.of(context)?.kit.inset ?? kFloatingEditorInset;

double floatingEditorHeaderExtent(BuildContext context, double toolSize) {
  // Fit a normal-density name field and one caption line without reserving
  // large-text space at the default scale.
  final caption = TextTheme.of(context).bodySmall;
  final scaler = MediaQuery.textScalerOf(context)
      .clamp(maxScaleFactor: kFloatingEditorMaxTitleScale);
  final captionHeight =
      scaler.scale(caption?.fontSize ?? 12) * (caption?.height ?? 4 / 3);
  return max(
    toolSize + 4,
    kMinInteractiveDimension +
        captionHeight.ceilToDouble() +
        2 * kFloatingEditorTitleVerticalInset,
  );
}

/// The options of the tool stand in the middle of the top row if there is room
/// for them beside the title.
bool optionsInHeader(BuildContext context, ButterflySettings settings) =>
    settings.hasFlag('floatingEditor') &&
    settings.optionsPanelPosition == .top &&
    !settings.isInline &&
    MediaQuery.sizeOf(context).width >= 1180;
