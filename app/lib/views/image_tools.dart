import 'dart:math';

import 'package:butterfly/api/save.dart';
import 'package:butterfly/bloc/document_bloc.dart';
import 'package:butterfly/dialogs/photo_editor.dart';
import 'package:butterfly/renderers/renderer.dart';
import 'package:butterfly/services/logger.dart';
import 'package:butterfly/services/photo.dart';
import 'package:butterfly/views/scanner.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;
import 'package:lw_sysapi/lw_sysapi.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';

bool canCrop(Renderer<PadElement> renderer) =>
    renderer.element is ImageElement || renderer.element is PdfElement;

/// The cut part of [element], at the same place and in the same size as
/// before. [bounds] is where the whole picture lies before it is turned.
ImageElement placeCrop(
  ImageElement element, {
  required Rect bounds,
  required Size original,
  required Corners corners,
  required int quarterTurns,
  required Size cut,
  required String source,
}) {
  final constraints = element.constraints;
  final (flipX, flipY) = constraints is ScaledElementConstraints
      ? (constraints.scaleX < 0, constraints.scaleY < 0)
      : (false, false);
  // How large one pixel of the picture is on the page.
  final pixel = (
    bounds.width / original.width,
    bounds.height / original.height,
  );
  final turned = quarterTurns.isOdd;
  final width = cut.width * (turned ? pixel.$2 : pixel.$1);
  final height = cut.height * (turned ? pixel.$1 : pixel.$2);
  final part = corners.center;
  final inside = Offset(
    bounds.left + bounds.width * (flipX ? 1 - part.dx : part.dx),
    bounds.top + bounds.height * (flipY ? 1 - part.dy : part.dy),
  );
  final angle = element.rotation * pi / 180;
  final arm = inside - bounds.center;
  final center =
      bounds.center +
      Offset(
        arm.dx * cos(angle) - arm.dy * sin(angle),
        arm.dx * sin(angle) + arm.dy * cos(angle),
      );
  final signed = Offset(flipX ? -width : width, flipY ? -height : height);
  final position = center - signed / 2;
  return element.copyWith(
    source: source,
    width: cut.width,
    height: cut.height,
    position: Point(position.dx, position.dy),
    constraints: ElementConstraints.scaled(
      scaleX: signed.dx / cut.width,
      scaleY: signed.dy / cut.height,
    ),
  );
}

Uint8List _png(Pixels pixels) => img.encodePng(
  img.Image.fromBytes(
    width: pixels.width,
    height: pixels.height,
    bytes: pixels.rgba.buffer,
    bytesOffset: pixels.rgba.offsetInBytes,
    numChannels: 4,
  ),
);

/// The text of a PDF page inside [part], given as fractions from the top left.
String textInPart(PdfPageRawText text, Size page, Rect part) {
  final buffer = StringBuffer();
  for (var i = 0; i < text.fullText.length; i++) {
    final character = text.fullText[i];
    if (character == '\n' || character == '\r') {
      if (buffer.isNotEmpty) buffer.write(character);
      continue;
    }
    if (i >= text.charRects.length) break;
    final rect = text.charRects[i];
    final center = Offset(
      (rect.left + rect.right) / 2 / page.width,
      1 - (rect.top + rect.bottom) / 2 / page.height,
    );
    if (part.contains(center)) buffer.write(character);
  }
  return buffer
      .toString()
      .replaceAll('\r', '')
      .replaceAll(RegExp(r'\n{2,}'), '\n')
      .trim();
}

/// Opens the picture or the page of a PDF, to cut it or to copy parts of it.
Future<void> editPicture(
  BuildContext context,
  DocumentBloc bloc,
  ClipboardManager clipboard,
  Renderer<PadElement> renderer,
) async {
  final state = bloc.state;
  final bounds = renderer.rect;
  if (state is! DocumentLoadSuccess || bounds == null) return;
  final messenger = ScaffoldMessenger.of(context);
  final element = renderer.element;
  try {
    final Pixels pixels;
    Future<bool> Function(Rect)? copyText;
    if (element is ImageElement) {
      final image = await state.assetService.getImage(
        element.source,
        state.data,
      );
      if (image == null) return;
      pixels = await Pixels.fromImage(image);
      image.dispose();
    } else if (element is PdfElement) {
      final document = await state.assetService.getPdfDocument(
        element.source,
        state.data,
      );
      final page = document?.pages.elementAtOrNull(element.page);
      if (page == null) return;
      final scale = 2800 / max(page.width, page.height);
      final width = (page.width * scale).round();
      final height = (page.height * scale).round();
      final rendered = await page.render(
        width: width,
        height: height,
        fullWidth: width.toDouble(),
        fullHeight: height.toDouble(),
        backgroundColor: 0xFFFFFFFF,
      );
      if (rendered == null) return;
      final image = await rendered.createImage();
      rendered.dispose();
      pixels = await Pixels.fromImage(image);
      image.dispose();
      final text = await page.loadText();
      if (text != null && text.fullText.trim().isNotEmpty) {
        copyText = (part) async {
          final found = textInPart(text, Size(page.width, page.height), part);
          if (found.isEmpty) return false;
          await Clipboard.setData(ClipboardData(text: found));
          return true;
        };
      }
    } else {
      return;
    }
    if (!context.mounted) return;
    final edit = await showPhotoEditor(
      context,
      PhotoEditor(
        source: pixels,
        title: element is PdfElement ? 'Aus der Seite kopieren' : 'Zuschneiden',
        canReplace: element is ImageElement,
        canCopy: true,
        copyText: copyText,
      ),
    );
    if (edit == null) return;
    if (edit.action == PhotoAction.copy) {
      final copied = await writeClipboardData(
        clipboard,
        AssetFileType.image,
        await compute(_png, edit.result),
      );
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            copied
                ? 'Ausschnitt kopiert.'
                : 'Der Ausschnitt ließ sich nicht kopieren.',
          ),
        ),
      );
      return;
    }
    final sheet = await ScannedSheet.of(edit);
    final current = bloc.state;
    if (current is! DocumentLoadSuccess) return;
    final template = element is ImageElement
        ? element
        : PadElement.image(
            source: '',
            width: bounds.width,
            height: bounds.height,
            position: Point(bounds.left, bounds.top),
          ) as ImageElement;
    final placed = placeCrop(
      template,
      bounds: bounds,
      original: Size(pixels.width.toDouble(), pixels.height.toDouble()),
      corners: edit.corners,
      quarterTurns: edit.quarterTurns,
      cut: Size(sheet.width.toDouble(), sheet.height.toDouble()),
      source: sheet.source,
    );
    if (edit.action == PhotoAction.insert) {
      bloc.add(
        ElementsCreated([
          placed.copyWith(
            id: createUniqueId(),
            position: Point(placed.position.x + 32, placed.position.y + 32),
          ),
        ], pageName: current.pageName),
      );
      return;
    }
    // The old picture stays in the notebook until it is saved, so that undo
    // brings it back.
    final (data, path) = current.data.importImage(sheet.bytes, sheet.extension);
    final stored = data.getAsset(path);
    final id = element.id;
    if (stored == null || id == null) return;
    bloc
      ..add(AssetUpdated(path, stored))
      ..add(
        ElementsChanged({
          id: [placed.copyWith(source: path)],
        }, pageName: current.pageName),
      );
    bloc.delayedBake();
  } catch (error, stackTrace) {
    talker.error('Bild bearbeiten', error, stackTrace);
    messenger.showSnackBar(
      const SnackBar(content: Text('Das hat nicht geklappt.')),
    );
  }
}
