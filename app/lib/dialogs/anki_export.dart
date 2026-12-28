import 'dart:async';

import 'package:butterfly/api/save.dart';
import 'package:butterfly/models/flashcards.dart';
import 'package:butterfly/services/anki/anki_package.dart';
import 'package:butterfly/services/asset.dart';
import 'package:butterfly/services/card_pictures.dart';
import 'package:butterfly/services/logger.dart';
import 'package:butterfly/services/note_export.dart';
import 'package:butterfly/widgets/feel.dart';
import 'package:butterfly/widgets/symbol.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:flutter/foundation.dart';
import 'package:lw_sysapi/lw_sysapi.dart';
import 'package:material_ui/material_ui.dart';

/// Draws [cards] as Anki needs them. Returns null once [isStopped] says so.
/// Pages that cannot be drawn are left out and counted.
Future<({List<AnkiCard> cards, int failed})?> drawAnkiCards(
  NoteData note,
  List<Flashcard> cards, {
  void Function(double done)? onProgress,
  bool Function()? isStopped,
}) async {
  final name = note.name ?? 'Notizbuch';
  final pages = note.getPages(true);
  // Imported documents stay open for the next card.
  final assets = AssetService();
  final result = <AnkiCard>[];
  var failed = 0;
  Future<Uint8List> picture(Flashcard card, bool answer) async {
    final image = await drawCard(
      note,
      card,
      answer: answer,
      readable: true,
      assets: assets,
    );
    try {
      return await imageToJpeg(image);
    } finally {
      image.dispose();
    }
  }

  try {
    for (final (index, card) in cards.indexed) {
      if (isStopped?.call() ?? false) return null;
      try {
        result.add(
          AnkiCard(
            id: card.id,
            question: card.question,
            front: card.question.isEmpty ? await picture(card, false) : null,
            back: await picture(card, true),
            source: '$name, Seite ${pages.indexOf(card.page) + 1}',
            progress: card.progress,
          ),
        );
      } catch (error, stackTrace) {
        talker.error('Karte für Anki', error, stackTrace);
        failed++;
      }
      onProgress?.call((index + 1) / cards.length);
    }
  } finally {
    await assets.dispose();
  }
  return (cards: result, failed: failed);
}

/// Offers the cards of a notebook as a file for Anki.
Future<void> showAnkiExport(
  BuildContext context, {
  required NoteData note,
  required List<Flashcard> cards,
  double pace = 1,
}) => openDialog<void>(
  context: context,
  builder: (_) => AnkiExportDialog(note: note, cards: cards, pace: pace),
);

class AnkiExportDialog extends StatefulWidget {
  final NoteData note;
  final List<Flashcard> cards;
  final double pace;
  const AnkiExportDialog({
    super.key,
    required this.note,
    required this.cards,
    this.pace = 1,
  });

  @override
  State<AnkiExportDialog> createState() => _AnkiExportDialogState();
}

class _AnkiExportDialogState extends State<AnkiExportDialog> {
  double? _progress;
  String? _message;

  String get _name => widget.note.name ?? 'Notizbuch';

  Future<void> _finish({required bool share}) async {
    if (_progress != null) return;
    setState(() {
      _progress = 0;
      _message = null;
    });
    String? message;
    try {
      final drawn = await drawAnkiCards(
        widget.note,
        widget.cards,
        onProgress: (done) {
          if (mounted) setState(() => _progress = done);
        },
        isStopped: () => !mounted,
      );
      if (drawn == null) return;
      final (:cards, :failed) = drawn;
      if (cards.isEmpty) throw StateError('Keine Karte ließ sich zeichnen');
      final bytes = await compute(writeAnkiPackage, (
        deck: _name,
        cards: cards,
        pace: widget.pace,
        now: DateTime.now(),
      ));
      if (!mounted) return;
      await exportFile(
        context: context,
        bytes: bytes,
        fileName: '${sanitizeExportFileName(_name)} Karteikarten',
        fileExtension: 'apkg',
        mimeType: 'application/apkg',
        uniformTypeIdentifier: 'net.ankiweb.apkg',
        label: 'Karten für Anki speichern',
        share: share,
      );
      if (!mounted) return;
      if (failed == 0) return Navigator.pop(context);
      message = failed == 1
          ? 'Eine Karte fehlt, ihre Seite ließ sich nicht zeichnen.'
          : '$failed Karten fehlen, ihre Seiten ließen sich nicht zeichnen.';
    } catch (error, stackTrace) {
      talker.error('Anki', error, stackTrace);
      message = 'Die Datei für Anki ließ sich nicht erstellen.';
    }
    if (mounted) {
      setState(() {
        _progress = null;
        _message = message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = ColorScheme.of(context);
    final busy = _progress != null;
    final count = widget.cards.length;
    final learned = widget.cards.any((e) => e.progress.memory != null);
    return AlertDialog(
      title: const Text('Nach Anki ausgeben'),
      scrollable: true,
      content: SizedBox(
        width: 440,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '${count == 1 ? '1 Karte' : '$count Karten'} aus „$_name“ '
              'als Stapel für Anki und AnkiDroid. '
              'Öffne die Datei dort, um sie zu importieren.',
            ),
            const SizedBox(height: 12),
            Text(
              [
                if (learned)
                  'Dein Lernstand ist dabei. Schalte ihn beim Import mit '
                      '„Lernfortschritt ebenfalls importieren“ ein.',
                'Gibst du das Notizbuch später noch einmal aus, erneuert Anki '
                    'die Karten, statt sie doppelt anzulegen.',
              ].join('\n\n'),
              style: TextStyle(color: colors.onSurfaceVariant),
            ),
            if (busy) ...[
              const SizedBox(height: 16),
              LinearProgressIndicator(
                // Packing at the end cannot be measured.
                value: _progress! < 1 ? _progress : null,
                semanticsLabel: 'Fortschritt',
              ),
            ],
            if (_message case final message?) ...[
              const SizedBox(height: 16),
              Text(message, style: TextStyle(color: colors.error)),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Abbrechen'),
        ),
        if (defaultTargetPlatform == TargetPlatform.android)
          TextButton.icon(
            onPressed: busy ? null : () => _finish(share: true),
            icon: const PhosphorIcon(PhosphorIconsLight.shareNetwork),
            label: const Text('Teilen'),
          ),
        FilledButton(
          onPressed: busy ? null : () => _finish(share: false),
          child: const Text('Datei speichern'),
        ),
      ],
    );
  }
}
