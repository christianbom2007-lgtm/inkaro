import 'package:butterfly/widgets/bars.dart';
import 'package:butterfly/widgets/look.dart';
import 'package:butterfly/cubits/editor_controller.dart';
import 'package:butterfly/cubits/settings.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'dart:math';

import '../floating_style.dart';

const kToolbarSmall = Size.fromHeight(48.0);
const kToolbarLarge = Size.fromHeight(75.0);

class ToolbarView extends StatefulWidget {
  final bool edgeAttached;

  /// Height of the bars beside it in the top row, which it then matches.
  final double? headerExtent;

  const ToolbarView({super.key, this.edgeAttached = false, this.headerExtent});

  @override
  State<ToolbarView> createState() => _ToolbarViewState();
}

class _ToolbarViewState extends State<ToolbarView> {
  String? currentPalette;
  final GlobalKey _animatedKey = .new();

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<SettingsCubit, ButterflySettings>(
      buildWhen: (previous, current) =>
          previous.toolbarPosition != current.toolbarPosition,
      builder: (context, state) {
        final extent = widget.headerExtent;
        return Align(
          alignment: extent == null ? Alignment.center : Alignment.topCenter,
          child: BlocBuilder<ToolCubit, ToolRuntimeState>(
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
              return YieldsToPen(
                child: GlassCard(
                  margin: extent != null
                      ? EdgeInsets.zero
                      : widget.edgeAttached
                      ? toolbar == null
                            ? EdgeInsets.zero
                            : EdgeInsets.all(max(barInset(context), 4))
                      : null,
                  shape: widget.edgeAttached ? kFloatingEditorShape : null,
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
            },
          ),
        );
      },
    );
  }
}
