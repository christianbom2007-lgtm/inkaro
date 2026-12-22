import 'package:butterfly/widgets/feel.dart';

import 'dart:async';

import 'package:butterfly_api/butterfly_api.dart';
import 'package:material_ui/material_ui.dart';
import 'package:butterfly/src/generated/i18n/app_localizations.dart';

Future<NoteData?> checkFileChanges(BuildContext context, NoteData data) async {
  final metadata = data.getMetadata();
  if (metadata == null) return null;
  final version = metadata.fileVersion;
  if (version != null &&
      version >= 0 &&
      (version > kFileVersion || version < kBreakingChangesVersion)) {
    final result = await openDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(AppLocalizations.of(context).breakingChangesTitle),
        scrollable: true,
        content: SizedBox(
          width: 400,
          child: Column(
            mainAxisSize: .min,
            children: [
              Text(
                AppLocalizations.of(context)
                    .breakingChangesMessage(version, kFileVersion),
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(MaterialLocalizations.of(context).okButtonLabel),
          ),
        ],
      ),
    );
    if (result != true) return null;
  }
  return data;
}
