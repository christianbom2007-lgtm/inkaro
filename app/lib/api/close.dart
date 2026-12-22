import 'package:butterfly/widgets/feel.dart';

import 'dart:async';

import 'package:butterfly/api/close_stub.dart'
    if (dart.library.io) 'package:butterfly/api/close_io.dart'
    if (dart.library.js) 'package:butterfly/api/close_html.dart'
    as close;
import 'package:material_ui/material_ui.dart';
import 'package:butterfly/services/logger.dart';
import 'package:butterfly/src/generated/i18n/app_localizations.dart';

typedef OnCloseCallback = FutureOr<CloseRequest?> Function();

class CloseRequest {
  final String message;
  final FutureOr<bool> Function()? onSave;

  /// Save without a question. It is only asked if that fails.
  final bool saveQuietly;

  const CloseRequest({
    required this.message,
    this.onSave,
    this.saveQuietly = false,
  });
}

enum _CloseDecision { save, discard }

Future<bool> confirmClose(
  BuildContext context,
  CloseRequest request, {
  ValueChanged<Object?>? onSaveFailed,
}) async {
  if (request.saveQuietly) {
    try {
      if (await request.onSave?.call() ?? false) return true;
    } catch (error, stackTrace) {
      talker.warning('Speichern beim Schließen', error, stackTrace);
    }
    if (!context.mounted) return false;
  }
  final decision = await openDialog<_CloseDecision>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(AppLocalizations.of(context).sureClose),
      content: Text(request.message),
      actions: [
        ElevatedButton(
          onPressed: () => Navigator.of(context).pop(_CloseDecision.save),
          child: Text(MaterialLocalizations.of(context).saveButtonLabel),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(_CloseDecision.discard),
          child: Text(AppLocalizations.of(context).discardChanges),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
        ),
      ],
    ),
  );
  if (decision != .save) {
    return decision == .discard;
  }
  Object? failure;
  try {
    if (await request.onSave?.call() ?? true) return true;
  } catch (error) {
    failure = error;
  }
  onSaveFailed?.call(failure);
  return false;
}

CloseSubscription onPreventClose(
  BuildContext context,
  OnCloseCallback onClose,
) => close.onPreventClose(context, onClose);

abstract class CloseSubscription {
  void dispose();
}
