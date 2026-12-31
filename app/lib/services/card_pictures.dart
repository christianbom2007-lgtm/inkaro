import 'dart:convert';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:butterfly/handlers/handler.dart';
import 'package:butterfly/models/flashcards.dart';
import 'package:butterfly/services/asset.dart';
import 'package:butterfly/services/note_export.dart';
import 'package:butterfly/services/page_strip.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:crypto/crypto.dart';
import 'package:dart_leap/dart_leap.dart';

/// The part of the page a card asks for, covered or with its [answer].
Future<ui.Image> drawCard(
  NoteData note,
  Flashcard card, {
  required bool answer,

  /// A whole row of a large sheet is too small to read on a phone.
  bool readable = false,
  AssetService? assets,
}) {
  final page = note.getPage(card.page)!;
  final sheet = sheetOf(page);
  final alone = card.question.isNotEmpty;
  // What stands around the answer is part of the question.
  var part = alone
      ? card.rect.inflate(24)
      : ui.Rect.fromLTRB(
          sheet?.left ?? card.rect.left - 320,
          card.rect.top - 190,
          sheet?.right ?? card.rect.right + 320,
          card.rect.bottom + 130,
        );
  if (readable && !alone) part = readablePart(part, card.rect);
  if (sheet != null && part.overlaps(sheet)) part = part.intersect(sheet);
  final cover = alone || card.isTape || answer
      ? null
      : createTape(
          card.rect.centerLeft,
          card.rect.centerRight,
          width: card.rect.height,
          color: SRGBColor(0xFFF3C969),
        );
  return drawPage(
    note,
    page.copyWith(
      layers: [
        for (final (index, layer) in page.layers.indexed)
          layer.copyWith(
            content: [
              for (final element in layer.content)
                if (element is ShapeElement && isTape(element))
                  // The other answers are not given away. Tape on an answer
                  // that was asked for in words would hide it.
                  setTapeOpen(
                    element,
                    answer && (alone || element.id == card.id),
                  )
                else
                  element,
              if (index == page.layers.length - 1) ?cover,
            ],
          ),
      ],
    ),
    part: part,
    scaleFor: (bounds) => min(2, 2000 / bounds.longestSide),
    assets: assets,
  );
}

/// Changes whenever the pictures of [card] would look different.
String cardLook(NoteData note, Flashcard card) => md5
    .convert([
      ...?note.getRawPage(card.page),
      ...utf8.encode('${card.rect}${card.question}'),
    ])
    .toString()
    .substring(0, 12);
