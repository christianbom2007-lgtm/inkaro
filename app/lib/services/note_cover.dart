import 'dart:convert';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:butterfly/helpers/brightness.dart';
import 'package:butterfly/helpers/rect.dart';
import 'package:butterfly/models/cover.dart';
import 'package:butterfly/models/paper.dart';
import 'package:butterfly/renderers/renderer.dart';
import 'package:butterfly/services/logger.dart';
import 'package:butterfly/services/note_export.dart';
import 'package:butterfly/services/photo.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:collection/collection.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:material_leap/material_leap.dart';

/// What a notebook shows on the start page. It lies in the notebook itself, so
/// that every device shows the same.
class CoverChoice {
  static const file = '$kBflyArchiveDirectory/cover.json';

  /// The name of the page that is shown. Null for the first one.
  final String? page;

  /// A picture that does not follow any page.
  final bool fixed;

  /// Tells whether the page still looks like the picture.
  final String? look;
  const CoverChoice({this.page, this.fixed = false, this.look});
  static const own = CoverChoice(fixed: true);

  static CoverChoice of(NoteData note) {
    try {
      final json = jsonDecode(utf8.decode(note.getAsset(file)!)) as Map;
      return CoverChoice(
        page: json['page'] as String?,
        fixed: json['fixed'] == true,
        look: json['look'] as String?,
      );
    } catch (_) {
      return const CoverChoice();
    }
  }

  Uint8List toBytes() => utf8.encode(
    jsonEncode({'page': ?page, if (fixed) 'fixed': true, 'look': ?look}),
  );
}

NoteData setCover(NoteData note, Uint8List picture, CoverChoice choice) =>
    note.setThumbnail(picture).setAsset(CoverChoice.file, choice.toBytes());

/// Sharp enough for the largest cover on a tablet, small enough for a start
/// page full of them.
const coverWidth = 600;

/// Covers stand upright on the start page.
const _coverRatio = .73;

/// A page as it is shown in lists. Sheets are never cut: a wide one lies on a
/// calm ground. Next to an imported page the column for notes is left out.
Future<Uint8List?> drawCover(
  NoteData note,
  String pageId, {
  int width = coverWidth,
}) async {
  final page = note.getPage(pageId);
  if (page == null) return null;
  final sheet = isPaper(page.backgrounds) || page.areas.length == 1
      ? page.areas.firstOrNull?.rect
      : null;
  final part = sheet == null ? null : _importedPart(page, sheet);
  final shown = part ?? sheet;
  final image = await drawPage(
    note,
    page,
    ratio: _coverRatio,
    scaleFor: (bounds) {
      final visible = shown ?? bounds;
      return min(width / visible.width, 2 * width / visible.height);
    },
  );
  if (shown == null || (part == null && shown.width / shown.height < .8)) {
    return _jpeg(image);
  }
  final scale = image.width / sheet!.width;
  final source = shown.shift(-sheet.topLeft);
  final size = shown.size * scale;
  final height = size.width / size.height < .8
      ? size.height
      : size.width / _coverRatio;
  final ground =
      page.backgrounds.firstOrNull?.defaultColor.toColor() ??
      const ui.Color(0xFFFFFFFF);
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder)
    ..drawColor(
      ui.Color.lerp(
        ground,
        ground.computeLuminance() > .4
            ? const ui.Color(0xFF3A4660)
            : const ui.Color(0xFFFFFFFF),
        .14,
      )!,
      ui.BlendMode.src,
    )
    ..drawImageRect(
      image,
      ui.Rect.fromLTWH(
        source.left * scale,
        source.top * scale,
        size.width,
        size.height,
      ),
      ui.Offset(0, (height - size.height) / 2) & size,
      ui.Paint(),
    );
  image.dispose();
  final picture = recorder.endRecording();
  try {
    return await _jpeg(
      await picture.toImage(size.width.round(), height.round()),
    );
  } finally {
    picture.dispose();
  }
}

/// Where the imported page lies if there is a column for notes beside it.
ui.Rect? _importedPart(DocumentPage page, ui.Rect sheet) {
  final pdf = page.content.whereType<PdfElement>().firstOrNull;
  if (pdf == null || pdf.rotation != 0) return null;
  final part = Renderer.fromInstance(pdf).rect?.intersect(sheet);
  if (part == null || part.height < sheet.height * .8) return null;
  return part.width < sheet.width * .3 || part.width > sheet.width * .97
      ? null
      : part;
}

Future<Uint8List> _jpeg(ui.Image image) async {
  try {
    return await imageToJpeg(image);
  } finally {
    image.dispose();
  }
}

/// A photo or a drawing, small enough to be carried along.
Future<Uint8List> coverFromPicture(Uint8List bytes) async =>
    _jpeg(await (await Pixels.decode(bytes, longest: 1000)).toImage());

/// The notebook with a new picture if the page that it shows has changed, or
/// null if there is nothing to do.
Future<NoteData?> refreshCover(NoteData note) async {
  final choice = CoverChoice.of(note);
  if (choice.fixed) return null;
  final pages = note.getPagesWithNames();
  final page =
      pages.firstWhereOrNull((e) => e.$1 == choice.page) ?? pages.firstOrNull;
  if (page == null) return null;
  // A title page brings its own picture along.
  if (choice.page == null && hasCover(note)) return null;
  final dark = hasDarkImports(note.getInfo() ?? const DocumentInfo());
  // Raise the number when pages are drawn differently.
  final look = '4-$dark-${md5.convert(note.getRawPage(page.$2) ?? const [])}';
  if (look == choice.look) return null;
  final picture = await drawCover(note, page.$2);
  return picture == null
      ? null
      : setCover(note, picture, CoverChoice(page: choice.page, look: look));
}

/// For new notebooks, where a missing picture is no reason to fail.
Future<NoteData> withCover(NoteData note) async {
  try {
    return await refreshCover(note) ?? note;
  } catch (error, stackTrace) {
    talker.warning('Titelblatt', error, stackTrace);
    return note;
  }
}
