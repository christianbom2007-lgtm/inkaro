import 'dart:async';

import 'package:butterfly/api/file_system.dart';
import 'package:butterfly/cubits/settings.dart';
import 'package:butterfly/dialogs/unused.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:lw_file_system/lw_file_system.dart';
import 'package:material_leap/material_leap.dart';
import 'package:material_ui/material_ui.dart';

import '../../main.dart';
import 'notes.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final GlobalKey<NotesHomeState> _notesKey = GlobalKey();
  late final StreamSubscription<void> _documentClosed;
  ExternalStorage? _remote;

  @override
  void initState() {
    super.initState();
    _remote = context.read<SettingsCubit>().state.getDefaultRemote();
    _documentClosed = context
        .read<ButterflyFileSystem>()
        .onDocumentClosed
        .listen((_) {
          _notesKey.currentState?.reload();
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) offerToTidy(context);
          });
        });
  }

  @override
  void dispose() {
    _documentClosed.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    // Even an empty bar takes the space of the Android status bar.
    appBar: isWindow
        ? WindowTitleBar<SettingsCubit, ButterflySettings>(
            title: const Text(applicationName),
            onlyShowOnDesktop: true,
          )
        : null,
    body: NotesHome(key: _notesKey, remote: _remote),
  );
}
