import 'dart:math';

import 'package:butterfly/bloc/document_bloc.dart';
import 'package:butterfly/cubits/editor_controller.dart';
import 'package:butterfly/cubits/transform.dart';
import 'package:butterfly/services/page_strip.dart';
import 'package:butterfly/views/navigator/view.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_leap/material_leap.dart';
import 'package:material_ui/material_ui.dart';

/// Shows where the chapters of the open page begin, and lets them be pulled up
/// and down. Only while the list of chapters is open, so that nothing is in the
/// way of the pen.
class ChapterFlags extends StatelessWidget {
  final DocumentLoadSuccess state;
  const ChapterFlags({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    final sheet = sheetOf(state.page);
    final flags = state.page.waypoints
        .where((e) => e.name?.isNotEmpty ?? false)
        .toList();
    // Without room at the side the list is a dialog, not open next to the sheet.
    final aside = MediaQuery.sizeOf(context).width >= LeapBreakpoints.expanded;
    if (sheet == null || flags.isEmpty || !aside) {
      return const SizedBox.shrink();
    }
    return BlocBuilder<EditorViewCubit, EditorViewState>(
      builder: (context, view) =>
          !view.navigatorEnabled || view.navigatorPage != NavigatorPage.chapters
          ? const SizedBox.shrink()
          : BlocBuilder<TransformCubit, CameraTransform>(
              builder: (context, camera) => camera.rotation != 0
                  ? const SizedBox.shrink()
                  : Stack(
                      children: [
                        for (final flag in flags)
                          _Flag(
                            key: ValueKey((state.pageName, flag.name)),
                            flag: flag,
                            page: state.pageName,
                            sheet: sheet,
                            camera: camera,
                          ),
                      ],
                    ),
            ),
    );
  }
}

class _Flag extends StatefulWidget {
  final Waypoint flag;
  final String page;
  final Rect sheet;
  final CameraTransform camera;
  const _Flag({
    super.key,
    required this.flag,
    required this.page,
    required this.sheet,
    required this.camera,
  });

  @override
  State<_Flag> createState() => _FlagState();
}

class _FlagState extends State<_Flag> {
  static const _height = 32.0;
  double? _pulled;

  @override
  void didUpdateWidget(_Flag old) {
    super.didUpdateWidget(old);
    if (old.flag.position != widget.flag.position) _pulled = null;
  }

  void _letGo() {
    final y = _pulled;
    if (y == null) return;
    final flag = widget.flag;
    context.read<DocumentBloc>().add(
      WaypointChanged(
        flag.name,
        flag.copyWith(position: Point(flag.position.x, y)),
        pageName: widget.page,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final Waypoint flag = widget.flag;
    final sheet = widget.sheet, camera = widget.camera;
    final colors = ColorScheme.of(context);
    final y = _pulled ?? flag.position.y;
    final place = camera.globalToLocal(Offset(sheet.left, y));
    return Positioned(
      left: max(0, place.dx),
      top: place.dy - _height / 2,
      height: _height,
      child: MouseRegion(
        cursor: SystemMouseCursors.resizeUpDown,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onVerticalDragUpdate: (details) => setState(
            () => _pulled = (y + details.delta.dy / camera.size).clamp(
              sheet.top,
              sheet.bottom,
            ),
          ),
          onVerticalDragEnd: (_) => _letGo(),
          onVerticalDragCancel: () => setState(() => _pulled = null),
          child: Container(
            constraints: const BoxConstraints(maxWidth: 200),
            padding: const EdgeInsets.fromLTRB(8, 0, 14, 0),
            decoration: BoxDecoration(
              color: flag.sub ? colors.secondaryContainer : colors.primary,
              borderRadius: const BorderRadius.horizontal(
                right: Radius.circular(_height / 2),
              ),
            ),
            child: Center(
              widthFactor: 1,
              child: Text(
                flag.name ?? '',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextTheme.of(context).labelLarge?.copyWith(
                  color: flag.sub
                      ? colors.onSecondaryContainer
                      : colors.onPrimary,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
