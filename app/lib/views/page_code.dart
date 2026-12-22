import 'dart:async';

import 'package:butterfly/api/file_system.dart';
import 'package:butterfly/api/open.dart';
import 'package:butterfly/services/logger.dart';
import 'package:butterfly/services/page_code.dart';
import 'package:butterfly/views/main.dart';
import 'package:butterfly/views/note_links.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:lw_file_system/lw_file_system.dart';
import 'package:material_ui/material_ui.dart';

/// Opens the page a printed sheet belongs to. False if the note is gone.
Future<bool> openPageCode(BuildContext context, PageCode code) async {
  final system = context.read<ButterflyFileSystem>().buildDocumentSystem();
  final path = resolveNoteLink(code.path, await noteFiles(system));
  if (path == null || !context.mounted) return false;
  ProjectPage.openAt(path, code.page);
  unawaited(openFile(context, false, AssetLocation.local(path)));
  return true;
}

/// Where the camera app of the device leads to when it reads such a code.
class PageCodeRoute extends StatefulWidget {
  final PageCode? code;
  const PageCodeRoute({super.key, required this.code});

  @override
  State<PageCodeRoute> createState() => _PageCodeRouteState();
}

class _PageCodeRouteState extends State<PageCodeRoute> {
  bool _missing = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _open());
  }

  Future<void> _open() async {
    final code = widget.code;
    try {
      if (code != null) {
        final system = context
            .read<ButterflyFileSystem>()
            .buildDocumentSystem();
        final path = resolveNoteLink(code.path, await noteFiles(system));
        if (!mounted) return;
        if (path != null) {
          ProjectPage.openAt(path, code.page);
          return await openFile(context, true, AssetLocation.local(path));
        }
      }
    } catch (error, stackTrace) {
      talker.error('QR-Code öffnen', error, stackTrace);
    }
    if (mounted) setState(() => _missing = true);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: !_missing
          ? const CircularProgressIndicator()
          : Column(
              mainAxisSize: MainAxisSize.min,
              spacing: 16,
              children: [
                Text(
                  widget.code == null
                      ? 'Dieser Code gehört zu keiner Seite.'
                      : 'Das Notizbuch „${widget.code!.name}“ ist nicht auf '
                            'diesem Gerät.',
                  textAlign: TextAlign.center,
                ),
                FilledButton(
                  onPressed: () => context.go('/'),
                  child: const Text('Zur Startseite'),
                ),
              ],
            ),
    ),
  );
}
