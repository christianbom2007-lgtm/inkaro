import 'dart:ui' as ui;

import 'package:butterfly/services/page_strip.dart';
import 'package:butterfly/cubits/settings.dart';
import 'package:butterfly/helpers/brightness.dart';
import 'package:butterfly/helpers/rect.dart';
import 'package:butterfly/models/paper.dart';
import 'package:butterfly/models/viewport.dart';
import 'package:butterfly/renderers/renderer.dart';
import 'package:butterfly/views/navigator/constants.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:material_leap/material_leap.dart';

import 'cubits/transform.dart';
import 'selections/selection.dart';

void _paintRenderer(
  Canvas canvas,
  Size size,
  NoteData document,
  DocumentPage page,
  DocumentInfo info,
  CameraTransform transform,
  ColorScheme? colorScheme,
  Renderer renderer, {
  bool foreground = false,
  bool combined = false,
}) {
  final transformed = renderer.transformCanvas(canvas);
  if (combined && renderer is PenRenderer) {
    renderer.buildCombined(canvas);
  } else {
    renderer.build(
      canvas,
      size,
      document,
      page,
      info,
      transform,
      colorScheme,
      foreground,
    );
  }
  if (transformed) canvas.restore();
}

/// Puts highlighter strokes below the ink, but above the pictures and PDF pages
/// they were drawn on.
List<Renderer> orderHighlighters(List<Renderer> renderers) {
  if (!renderers.any((e) => e is PenRenderer && e.isHighlighter)) {
    return renderers;
  }
  final result = <Renderer>[];
  var position = 0;
  for (final renderer in renderers) {
    if (renderer is PenRenderer && renderer.isHighlighter) {
      result.insert(position++, renderer);
      continue;
    }
    result.add(renderer);
    if (renderer.element
        case PdfElement() ||
            ImageElement() ||
            SvgElement() ||
            TextureElement()) {
      position = result.length;
    }
  }
  return result;
}

Rect? _groupBounds(Iterable<PenRenderer> renderers) {
  Rect? bounds;
  for (final renderer in renderers) {
    final rect = renderer.expandedRect;
    final property = renderer.element.property;
    // Let the canvas determine the layer bounds when blur extends past them.
    if (rect.isEmpty ||
        renderer.isGlowing ||
        property.paint.blur > 0 ||
        property.fillPaint.blur > 0) {
      return null;
    }
    bounds = bounds?.expandToInclude(rect) ?? rect;
  }
  return bounds;
}

ui.BlendMode blendOf(LayerBlend blend) => switch (blend) {
  .normal => BlendMode.srcOver,
  .multiply => BlendMode.multiply,
  .screen => BlendMode.screen,
  .overlay => BlendMode.overlay,
  .darken => BlendMode.darken,
  .lighten => BlendMode.lighten,
  .add => BlendMode.plus,
};

/// Paints layer by layer if one of them is more than just laid on top.
void _paintRenderers(
  Canvas canvas,
  Size size,
  NoteData document,
  DocumentPage page,
  DocumentInfo info,
  CameraTransform transform,
  ColorScheme? colorScheme,
  Iterable<Renderer> renderers, {
  bool foreground = false,
  Iterable<Renderer>? ground,
  Offset offset = Offset.zero,
}) {
  final list = renderers is List<Renderer> ? renderers : renderers.toList();
  void paint(List<Renderer> part) => _paintPlain(
    canvas,
    size,
    document,
    page,
    info,
    transform,
    colorScheme,
    part,
    foreground: foreground,
    ground: ground ?? list,
    offset: offset,
  );
  final special = {
    for (final layer in page.layers)
      if (!layer.isPlain) layer.id,
  };
  if (special.isEmpty || !list.any((e) => special.contains(e.layer))) {
    return paint(list);
  }
  final parts = <String?, List<Renderer>>{};
  for (final renderer in list) {
    (parts[renderer.layer] ??= []).add(renderer);
  }
  final layers = page.layers;
  Paint look(DocumentLayer layer, [BlendMode? mode]) => Paint()
    ..color = Color.fromRGBO(0, 0, 0, layer.opacity.clamp(0.0, 1.0))
    ..blendMode = mode ?? blendOf(layer.blend);
  var plain = <Renderer>[];
  void flush() {
    if (plain.isNotEmpty) paint(plain);
    plain = [];
  }

  for (var i = 0; i < layers.length; i++) {
    final layer = layers[i];
    final own = parts.remove(layer.id);
    // The layers above that only show where this one has something.
    final masked = <(DocumentLayer, List<Renderer>)>[];
    if (!layer.masked || i == 0) {
      for (final above in layers.skip(i + 1).takeWhile((e) => e.masked)) {
        if (own == null) continue;
        if (parts.remove(above.id) case final part?) masked.add((above, part));
      }
    }
    if (own == null) continue;
    if (masked.isEmpty && layer.opacity >= 1 && layer.blend == .normal) {
      plain.addAll(own);
      continue;
    }
    flush();
    canvas.saveLayer(null, look(layer));
    paint(own);
    for (final (above, part) in masked) {
      if (above.blend == .normal) {
        canvas.saveLayer(null, look(above, BlendMode.srcATop));
        paint(part);
        canvas.restore();
      } else {
        // Blends first and is cut out afterwards.
        canvas.saveLayer(null, look(above));
        paint(part);
        canvas
          ..restore()
          ..saveLayer(null, Paint()..blendMode = BlendMode.dstIn);
        paint(own);
        canvas.restore();
      }
    }
    canvas.restore();
  }
  // Strokes that are being drawn belong to no layer yet.
  for (final part in parts.values) {
    plain.addAll(part);
  }
  flush();
}

void _paintPlain(
  Canvas canvas,
  Size size,
  NoteData document,
  DocumentPage page,
  DocumentInfo info,
  CameraTransform transform,
  ColorScheme? colorScheme,
  Iterable<Renderer> renderers, {
  bool foreground = false,
  Iterable<Renderer>? ground,
  Offset offset = Offset.zero,
}) {
  final rendererList = orderHighlighters(
    renderers is List<Renderer> ? renderers : renderers.toList(),
  );
  for (final renderer in rendererList) {
    if (renderer is! PenRenderer || !renderer.isHighlighter) continue;
    renderer.onDarkGround = isDarkBelow(
      renderer.expandedRect.shift(offset),
      ground ?? rendererList,
      page,
      info,
    );
  }
  Map<String, List<PenRenderer>>? groups;
  for (final renderer in rendererList.whereType<PenRenderer>()) {
    final combineId = renderer.element.combineId;
    if (combineId != null) {
      (groups ??= {}).putIfAbsent(combineId, () => []).add(renderer);
    }
  }
  if (groups == null) {
    for (final renderer in rendererList) {
      _paintRenderer(
        canvas,
        size,
        document,
        page,
        info,
        transform,
        colorScheme,
        renderer,
        foreground: foreground,
      );
    }
    return;
  }
  final paintedGroups = <String>{};
  for (final renderer in rendererList) {
    final combineId = renderer is PenRenderer
        ? renderer.element.combineId
        : null;
    if (combineId == null) {
      _paintRenderer(
        canvas,
        size,
        document,
        page,
        info,
        transform,
        colorScheme,
        renderer,
        foreground: foreground,
      );
      continue;
    }
    if (!paintedGroups.add(combineId)) continue;
    final group = groups[combineId]!;
    if (group.length == 1 && !group.single.hasStrokeAndFill) {
      _paintRenderer(
        canvas,
        size,
        document,
        page,
        info,
        transform,
        colorScheme,
        group.first,
        foreground: foreground,
      );
      continue;
    }
    canvas.saveLayer(
      _groupBounds(group),
      Paint()
        ..blendMode = group.every((e) => e.isHighlighter)
            ? group.first.highlighterBlend
            : BlendMode.srcOver,
    );
    for (final groupedRenderer in group) {
      _paintRenderer(
        canvas,
        size,
        document,
        page,
        info,
        transform,
        colorScheme,
        groupedRenderer,
        foreground: foreground,
        combined: true,
      );
    }
    canvas.restore();
  }
}

class ForegroundPainter extends CustomPainter {
  final ColorScheme colorScheme;
  final NoteData document;
  final DocumentPage page;
  final DocumentInfo info;
  final List<Renderer> renderers;
  final CameraTransform transform;
  final Selection? selection;
  final NavigatorPosition navigatorPosition;

  /// What lies on the page below the strokes that are being drawn.
  final List<Renderer>? ground;

  ForegroundPainter(
    this.renderers,
    this.document,
    this.page,
    this.info,
    this.colorScheme, [
    this.transform = const CameraTransform(),
    this.selection,
    this.navigatorPosition = .left,
    this.ground,
  ]);

  @override
  void paint(Canvas canvas, Size size) {
    final sel = selection;
    if (renderers.isEmpty && sel == null) return;
    transform.applyToCanvas(canvas);
    void paintAll(List<Renderer> renderers, [Offset offset = Offset.zero]) {
      if (renderers.isEmpty) return;
      canvas.save();
      canvas.translate(offset.dx, offset.dy);
      _paintRenderers(
        canvas,
        size,
        document,
        page,
        info,
        transform,
        colorScheme,
        renderers,
        foreground: true,
        ground: ground,
        offset: offset,
      );
      canvas.restore();
    }

    final moved = <Offset, List<Renderer>>{};
    final others = <Renderer>[];
    for (final renderer in renderers) {
      switch (renderer) {
        case MovedElementRenderer(:final offset, :final source):
          (moved[offset] ??= []).add(source);
        case BorrowedElementRenderer(:final source):
          others.add(source);
        default:
          others.add(renderer);
      }
    }
    for (final entry in moved.entries) {
      paintAll(entry.value, entry.key);
    }
    paintAll(others);
    if (sel is ElementSelection) {
      _drawSelection(canvas, size, sel);
    }
  }

  void _drawSelection(Canvas canvas, Size size, ElementSelection selection) {
    final rect = selection.expandedRect;
    if (rect == null) return;
    // Don't allow drawing outside the bounds of the viewport.
    var viewport =
        Offset.zero & Size(size.width - kNavigationRailWidth, size.height);
    if (navigatorPosition == .left) {
      viewport = viewport.translate(kNavigationRailWidth, 0);
    }
    final bounds = transform.localToGlobalRect(viewport);
    final intersection = rect.intersect(bounds);
    if (intersection.isEmpty) return;
    canvas.drawRRect(
      RRect.fromRectAndRadius(intersection, const Radius.circular(2)),
      Paint()
        ..style = PaintingStyle.stroke
        ..color = colorScheme.primary
        ..strokeWidth = 5 / transform.size,
    );
  }

  @override
  bool shouldRepaint(ForegroundPainter oldDelegate) =>
      oldDelegate.renderers != renderers ||
      oldDelegate.transform != transform ||
      oldDelegate.selection != selection ||
      oldDelegate.colorScheme != colorScheme;
}

class ViewPainter extends CustomPainter {
  final NoteData document;
  final DocumentPage page;
  final DocumentInfo info;
  final Area? currentArea;
  final bool renderBackground, renderBaked, renderBakedLayers;
  final CameraViewport cameraViewport;
  final CameraTransform transform;
  final ColorScheme? colorScheme;
  final Set<String>? invisibleLayers;

  /// The other pages of the notebook around this one.
  final PageStrip? strip;

  /// The elements still belong to the page before.
  final bool loading;

  /// Something else lies behind the sheet and has to stay visible.
  final bool clearDesk;

  const ViewPainter(
    this.document,
    this.page,
    this.info, {
    super.repaint,
    this.currentArea,
    this.invisibleLayers,
    this.renderBackground = true,
    this.renderBaked = true,
    this.renderBakedLayers = true,
    required this.cameraViewport,
    this.strip,
    this.loading = false,
    this.clearDesk = false,
    this.colorScheme,
    this.transform = const CameraTransform(),
  });

  @override
  void paint(Canvas canvas, Size size) {
    final clearDesk =
        this.clearDesk &&
        currentArea != null &&
        colorScheme != null &&
        (strip != null || isPaper(page.backgrounds));
    if (renderBackground && !clearDesk) {
      // Shines through at the edges of a sheet, where pixels are only half
      // covered. White would be a bright line around dark paper.
      final ground = page.backgrounds.firstOrNull?.defaultColor.toColor();
      canvas.drawColor(
        ground != null && ground.a == 1 ? ground : Colors.white,
        BlendMode.src,
      );
    }
    canvas.save();
    transform.applyToCanvas(canvas);
    if (renderBackground) {
      final sheet = currentArea?.rect;
      final isSheet =
          sheet != null &&
          colorScheme != null &&
          (strip != null || isPaper(page.backgrounds));
      canvas.save();
      // Lines beside the sheet would only be painted over again.
      if (isSheet) {
        canvas.clipRect(clearDesk ? sheet : sheet.inflate(2 / transform.size));
      }
      for (final e in cameraViewport.backgrounds) {
        e.build(canvas, size, document, page, info, transform, colorScheme);
      }
      canvas.restore();
      if (isSheet) {
        // Show one sheet lying on a desk instead of repeating the paper.
        if (!clearDesk) {
          final desk = transform
              .localToGlobalRect(Offset.zero & size)
              .inflate(4);
          canvas.drawPath(
            Path()
              ..fillType = PathFillType.evenOdd
              ..addRect(desk)
              ..addRect(sheet),
            Paint()..color = colorScheme!.surfaceContainerHighest,
          );
        }
        strip?.paint(canvas, colorScheme!, loading: loading);
      }
    }
    if (loading) {
      canvas.restore();
      return;
    }
    bool waits(Renderer renderer) =>
        renderer is PdfRenderer && renderer.image == null;
    final arriving =
        strip?.paintArriving(
          canvas,
          complete: !cameraViewport.visibleElements.any(waits),
        ) ??
        false;
    final belowLayerImage = cameraViewport.belowLayerImage;
    final bakedRect = cameraViewport.toRect();
    final screen = transform.localToGlobalRect(Offset.zero & size);
    // Cached rasters need interpolation when rotated or rescaled on screen.
    final imagePaint = Paint()..filterQuality = FilterQuality.medium;
    if (renderBaked && cameraViewport.baked) {
      _paintBesideImage(canvas, size, bakedRect, screen);
    }
    if (renderBakedLayers && belowLayerImage != null) {
      canvas.drawImageRect(
        belowLayerImage,
        cameraViewport.toImageSourceRect(
          Size(
            belowLayerImage.width.toDouble(),
            belowLayerImage.height.toDouble(),
          ),
        ),
        bakedRect,
        imagePaint,
      );
    }
    final areaRect = currentArea?.rect;
    final scheme = colorScheme;
    final areaSelectionWidth = 5 / transform.size;
    if (areaRect != null) {
      // The frame helps while working and has no place in what is saved or
      // sent.
      if (scheme != null && strip == null && !isPaper(page.backgrounds)) {
        final visibleRect = transform.localToGlobalRect(Offset.zero & size);
        final currentAreaColor = currentArea?.color?.toColor();
        final paint = Paint()
          ..style = PaintingStyle.stroke
          ..color = currentAreaColor ?? scheme.primary
          ..strokeWidth = areaSelectionWidth;
        canvas.drawRect(areaRect.inflate(areaSelectionWidth / 2), paint);
        for (final area in page.areas) {
          if (area == currentArea || !area.rect.overlaps(visibleRect)) continue;
          if (areaRect.overlaps(area.rect)) continue;
          final areaPaint = Paint()
            ..style = PaintingStyle.stroke
            ..color = area.color?.toColor() ?? scheme.secondary
            ..strokeWidth = areaSelectionWidth;
          canvas.drawRect(area.rect.inflate(areaSelectionWidth / 2), areaPaint);
        }
      }
      canvas.clipRect(areaRect);
    }
    final image = cameraViewport.image;
    // Without baked elements the image is from before a change. Everything is
    // drawn directly then, and the image would show things where they were.
    if (image != null &&
        renderBaked &&
        cameraViewport.bakedElements.isNotEmpty) {
      // Draw our baked image, scaling it down with drawImageRect.
      try {
        canvas.drawImageRect(
          image,
          cameraViewport.toImageSourceRect(
            Size(image.width.toDouble(), image.height.toDouble()),
          ),
          bakedRect,
          imagePaint,
        );
      } catch (_) {}
    }
    final renderers = cameraViewport.visibleUnbakedElements.where((renderer) {
      final state = cameraViewport.rendererStates[renderer.id];
      return !(invisibleLayers?.contains(renderer.layer) ?? false) &&
          state != .hidden &&
          !(arriving && waits(renderer));
    });
    _paintRenderers(
      canvas,
      size,
      document,
      page,
      info,
      transform,
      colorScheme,
      renderers,
      ground: cameraViewport.visibleElements,
    );
    final aboveLayerImage = cameraViewport.aboveLayerImage;
    if (renderBakedLayers && aboveLayerImage != null) {
      canvas.drawImageRect(
        aboveLayerImage,
        cameraViewport.toImageSourceRect(
          Size(
            aboveLayerImage.width.toDouble(),
            aboveLayerImage.height.toDouble(),
          ),
        ),
        bakedRect,
        imagePaint,
      );
    }
    canvas.restore();
  }

  /// While the camera moves, the picture of the page may not reach the edges of
  /// the screen any more. Only what is missing there is drawn directly.
  void _paintBesideImage(Canvas canvas, Size size, Rect image, Rect screen) {
    bool within(Rect outer, Rect inner) =>
        outer.left <= inner.left &&
        outer.top <= inner.top &&
        outer.right >= inner.right &&
        outer.bottom >= inner.bottom;
    final sheet = currentArea?.rect;
    final shown = sheet != null && (strip != null || isPaper(page.backgrounds))
        ? screen.intersect(sheet)
        : screen;
    if (shown.isEmpty || within(image, shown)) return;
    final unbaked = cameraViewport.visibleUnbakedElements.toSet();
    final missing = cameraViewport.visibleElements.where((renderer) {
      if (unbaked.contains(renderer) ||
          (invisibleLayers?.contains(renderer.layer) ?? false) ||
          cameraViewport.rendererStates[renderer.id] == .hidden) {
        return false;
      }
      final part = (renderer.expandedRect ?? shown).intersect(shown);
      return !part.isEmpty && !within(image, part);
    }).toList();
    if (missing.isEmpty) return;
    canvas.save();
    if (shown != screen) canvas.clipRect(shown);
    // The picture lies on top. A tiny overlap hides the seam.
    canvas.clipRect(
      image.deflate(.5 / transform.size),
      clipOp: ui.ClipOp.difference,
    );
    _paintRenderers(
      canvas,
      size,
      document,
      page,
      info,
      transform,
      colorScheme,
      missing,
      ground: cameraViewport.visibleElements,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(ViewPainter oldDelegate) {
    final shouldRepaint =
        !identical(document, oldDelegate.document) ||
        !identical(page, oldDelegate.page) ||
        !identical(info, oldDelegate.info) ||
        strip != oldDelegate.strip ||
        loading != oldDelegate.loading ||
        clearDesk != oldDelegate.clearDesk ||
        renderBackground != oldDelegate.renderBackground ||
        renderBaked != oldDelegate.renderBaked ||
        renderBakedLayers != oldDelegate.renderBakedLayers ||
        transform != oldDelegate.transform ||
        !identical(cameraViewport, oldDelegate.cameraViewport) ||
        (!identical(invisibleLayers, oldDelegate.invisibleLayers) &&
            !setEquals(invisibleLayers, oldDelegate.invisibleLayers)) ||
        !identical(currentArea, oldDelegate.currentArea) ||
        colorScheme != oldDelegate.colorScheme;
    return shouldRepaint;
  }
}
