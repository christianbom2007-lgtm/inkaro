import 'package:butterfly/api/file_system.dart';
import 'package:butterfly/api/open.dart';
import 'package:butterfly/services/logger.dart';
import 'package:butterfly/views/note_links.dart';
import 'package:butterfly/views/home/notes.dart';
import 'package:butterfly/widgets/feel.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:lw_file_system/lw_file_system.dart';
import 'package:material_ui/material_ui.dart';

/// Leads from a widget on the home screen to its place in the app: a section
/// of the start page, a new notebook, the search or a notebook that exists.
class PlaceRoute extends StatefulWidget {
  final String place;
  const PlaceRoute({super.key, required this.place});

  static const book = 'heft:';

  @override
  State<PlaceRoute> createState() => _PlaceRouteState();
}

class _PlaceRouteState extends State<PlaceRoute> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _open());
  }

  Future<void> _open() async {
    final place = widget.place;
    if (place.startsWith(PlaceRoute.book)) {
      try {
        final system = context
            .read<ButterflyFileSystem>()
            .buildDocumentSystem();
        final path = resolveNoteLink(
          place.substring(PlaceRoute.book.length),
          await noteFiles(system),
        );
        if (!mounted) return;
        if (path != null) {
          return await openFile(context, true, AssetLocation.local(path));
        }
      } catch (error, stackTrace) {
        talker.error('Notizbuch aus dem Widget', error, stackTrace);
      }
      if (!mounted) return;
      // It was moved or thrown away since the widget was drawn.
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Dieses Notizbuch gibt es hier nicht mehr.'),
        ),
      );
    } else {
      _wanted = place;
    }
    context.go('/');
  }

  String? _wanted;

  @override
  void dispose() {
    // A dialog that opened earlier would disappear together with this page.
    if (_wanted case final wanted?) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => NotesHomeState.wanted.value = wanted,
      );
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const Scaffold(body: Loading());
}
