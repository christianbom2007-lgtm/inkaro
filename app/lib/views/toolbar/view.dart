import 'package:butterfly/widgets/bars.dart';
import 'package:butterfly/widgets/look.dart';
import 'package:butterfly/cubits/editor_controller.dart';
import 'package:butterfly/cubits/settings.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'dart:math';

import 'package:butterfly/dialogs/bars.dart';

import '../floating_style.dart';

const kToolbarSmall = Size.fromHeight(48.0);
const kToolbarLarge = Size.fromHeight(75.0);

class ToolbarView extends StatefulWidget {
  final bool edgeAttached;

  /// Height of the bars beside it in the top row, which it then matches.
  final double? headerExtent;

  /// Hangs below the tools as if both were one bar.
  final bool hangs;

  /// Floats on its own and has a handle.
  final bool free;

  const ToolbarView({
    super.key,
    this.edgeAttached = false,
    this.headerExtent,
    this.hangs = false,
    this.free = false,
  });

  @override
  State<ToolbarView> createState() => _ToolbarViewState();
}

class _ToolbarViewState extends State<ToolbarView> {
  String? currentPalette;
  final GlobalKey _animatedKey = .new();

  /// Not disposed: the bar still writes down that it has gone after this
  /// widget is gone, and without listeners there is nothing to free.
  final _own = ValueNotifier<Rect?>(null);

  /// One shape with the tools, unless this bar is the wider one of the two.
  bool _fits(BuildContext context) {
    final tools = toolBarPlace.value, own = _own.value;
    final corner = Look.of(context)?.kit.radius ?? 16;
    return tools != null &&
        own != null &&
        own.left >= tools.left + corner - 1 &&
        own.right <= tools.right - corner + 1;
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<SettingsCubit, ButterflySettings>(
      buildWhen: (previous, current) =>
          previous.toolbarPosition != current.toolbarPosition,
      builder: (context, state) {
        final extent = widget.headerExtent;
        final bar = ListenableBuilder(
          listenable: Listenable.merge([
            if (widget.hangs) ...[toolBarPlace, _own],
          ]),
          builder: (context, _) => BlocBuilder<ToolCubit, ToolRuntimeState>(
            buildWhen: (previous, current) =>
                previous.temporaryToolbar != current.temporaryToolbar ||
                previous.toolbar != current.toolbar,
            builder: (context, toolState) {
              Widget? child;
              var height = 0.0;
              final toolbar = toolState.temporaryToolbar ?? toolState.toolbar;
              if (toolbar != null) {
                final own = height = toolbar.preferredSize.height;
                child = toolbar;
                if (extent != null && extent > own) {
                  height = extent;
                  child = Center(
                    widthFactor: 1,
                    child: SizedBox(height: own, child: toolbar),
                  );
                }
              }
              if (child != null && widget.free) {
                child = Row(
                  mainAxisSize: .min,
                  children: [
                    ColorsHandle(extent: height),
                    Flexible(child: child),
                  ],
                );
              }
              final hangs = widget.hangs && _fits(context);
              final inset = max(barInset(context), 4.0);
              final card = YieldsToPen(
                child: GlassCard(
                  margin: extent != null
                      ? EdgeInsets.zero
                      : widget.edgeAttached
                      ? toolbar == null
                            ? EdgeInsets.zero
                            : EdgeInsets.only(
                                top: hangs ? 0 : inset,
                                left: widget.hangs ? 0 : inset,
                                right: widget.hangs ? 0 : inset,
                                bottom: inset,
                              )
                      : null,
                  shape: widget.edgeAttached ? BarShape(hangs: hangs) : null,
                  child: AnimatedContainer(
                    height: height,
                    key: _animatedKey,
                    curve: Curves.fastOutSlowIn,
                    duration: const Duration(milliseconds: 200),
                    child: AnimatedSize(
                      duration: const Duration(milliseconds: 100),
                      curve: Curves.fastOutSlowIn,
                      child: child,
                    ),
                  ),
                ),
              );
              return widget.hangs ? MarksPlace(place: _own, child: card) : card;
            },
          ),
        );
        if (widget.free) return bar;
        return widget.hangs
            ? BelowToolBar(margin: barInset(context), child: bar)
            : Align(
                alignment: extent == null
                    ? Alignment.center
                    : Alignment.topCenter,
                child: bar,
              );
      },
    );
  }
}
