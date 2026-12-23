import 'dart:async';
import 'dart:typed_data';

import 'package:butterfly/services/logger.dart';
import 'package:butterfly/services/note_cover.dart';
import 'package:butterfly/widgets/feel.dart';
import 'package:butterfly/widgets/motion.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';
import 'package:synchronized/synchronized.dart';

/// The pages of a notebook side by side, each a way into it. The notebook is
/// only read when the row comes into view, and forgotten when it leaves.
class Leaves extends StatefulWidget {
  /// Changes with the notebook, so that new writing is seen.
  final String version;
  final Future<NoteData?> Function() read;
  final ValueChanged<String> onOpen;
  const Leaves({
    super.key,
    required this.version,
    required this.read,
    required this.onOpen,
  });

  @override
  State<Leaves> createState() => _LeavesState();
}

class _LeavesState extends State<Leaves> {
  /// Pages of all rows are drawn one after the other, so that scrolling stays
  /// smooth.
  static final _drawing = Lock();

  /// Small pictures that were drawn before, the newest last.
  static final _known = <String, Uint8List>{};
  static const _most = 240;

  late Future<NoteData?> _note = _read();
  final _pictures = <String, Future<Uint8List?>>{};

  Future<NoteData?> _read() async {
    // Whoever scrolls past does not want to see it.
    while (mounted && Scrollable.recommendDeferredLoadingForContext(context)) {
      await SchedulerBinding.instance.endOfFrame;
    }
    return mounted ? await widget.read() : null;
  }

  @override
  void didUpdateWidget(Leaves old) {
    super.didUpdateWidget(old);
    if (old.version == widget.version) return;
    _pictures.clear();
    _note = _read();
  }

  Future<Uint8List?> _picture(NoteData note, String id) =>
      _pictures.putIfAbsent(id, () async {
        final key = '${widget.version}/$id';
        final known = _known.remove(key);
        if (known != null) return _known[key] = known;
        return _drawing.synchronized(() async {
          if (!mounted) return null;
          try {
            final picture = await drawCover(note, id, width: 260);
            if (picture == null) return null;
            if (_known.length >= _most) _known.remove(_known.keys.first);
            return _known[key] = picture;
          } catch (error, stackTrace) {
            talker.warning('Bild der Seite', error, stackTrace);
            return null;
          }
        });
      });

  Widget _leaf(BuildContext context, NoteData note, (String, String) page) {
    final colors = ColorScheme.of(context);
    return AspectRatio(
      aspectRatio: .72,
      child: Semantics(
        button: true,
        label: 'Seite ${page.$1}',
        child: Press(
          depth: .04,
          child: Material(
            color: colors.surfaceContainerHigh,
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
              side: BorderSide(color: colors.outlineVariant),
            ),
            child: Stack(
              fit: StackFit.expand,
              children: [
                FutureBuilder(
                  future: _picture(note, page.$2),
                  builder: (context, snapshot) => SkeletonHandoff(
                    ready: snapshot.connectionState == ConnectionState.done,
                    skeleton: const Skeleton(),
                    child: switch (snapshot.data) {
                      final picture? => Image.memory(
                        picture,
                        fit: BoxFit.cover,
                        alignment: Alignment.topCenter,
                        gaplessPlayback: true,
                      ),
                      null => const SizedBox.expand(),
                    },
                  ),
                ),
                Material(
                  type: MaterialType.transparency,
                  child: InkWell(onTap: () => widget.onOpen(page.$1)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _note,
    builder: (context, snapshot) {
      final note = snapshot.data;
      final pages = note?.getPagesWithNames() ?? const [];
      if (note == null && snapshot.connectionState == ConnectionState.done) {
        return Align(
          alignment: Alignment.centerLeft,
          child: Text(
            'Die Seiten sind verschlüsselt oder nicht lesbar.',
            style: TextStyle(color: ColorScheme.of(context).onSurfaceVariant),
          ),
        );
      }
      return SideFade(
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: note == null ? 4 : pages.length,
          separatorBuilder: (_, _) => const SizedBox(width: 12),
          itemBuilder: (context, index) => note == null
              ? const AspectRatio(
                  aspectRatio: .72,
                  child: ClipRRect(
                    borderRadius: BorderRadius.all(Radius.circular(8)),
                    child: Skeleton(),
                  ),
                )
              : _leaf(context, note, pages[index]),
        ),
      );
    },
  );
}
