import 'dart:async';
import 'dart:ui' as ui;

import 'package:butterfly/widgets/feel.dart';
import 'package:material_ui/material_ui.dart';

/// Shows [picture] on the whole screen, to be enlarged with two fingers. The
/// picture is thrown away afterwards.
Future<void> showPicture(
  BuildContext context,
  String title,
  Future<ui.Image> picture,
) => Navigator.of(context, rootNavigator: true).push(
  MaterialPageRoute<void>(
    fullscreenDialog: true,
    builder: (_) => _PicturePage(title: title, picture: picture),
  ),
);

class _PicturePage extends StatefulWidget {
  final String title;
  final Future<ui.Image> picture;
  const _PicturePage({required this.title, required this.picture});

  @override
  State<_PicturePage> createState() => _PicturePageState();
}

class _PicturePageState extends State<_PicturePage> {
  // The error is shown on the page.
  late final _picture = widget.picture.then<ui.Image?>(
    (e) => e,
    onError: (_) => null,
  );

  @override
  void dispose() {
    unawaited(_picture.then((e) => e?.dispose()));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.title, overflow: TextOverflow.ellipsis)),
    body: FutureBuilder(
      future: _picture,
      builder: (context, snapshot) => switch (snapshot) {
        AsyncSnapshot(:final data?) => InteractiveViewer(
          maxScale: 8,
          child: SizedBox.expand(
            child: RawImage(
              image: data,
              fit: BoxFit.contain,
              filterQuality: FilterQuality.medium,
            ),
          ),
        ),
        AsyncSnapshot(connectionState: ConnectionState.done) => const Center(
          child: Text('Diese Seite ließ sich nicht zeichnen.'),
        ),
        _ => const Loading(),
      },
    ),
  );
}
