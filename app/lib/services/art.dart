import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:archive/archive.dart';
import 'package:butterfly/services/note_export.dart';
import 'package:butterfly/services/photo.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:image/image.dart' as img;

/// Colours that go well with [base], each group with its name.
List<(String, List<Color>)> matchingColors(Color base) {
  final color = HSLColor.fromColor(base);
  // Grey has no opposite, so it gets a hint of blue.
  final from = color.saturation < .08
      ? HSLColor.fromAHSL(1, 218, .55, color.lightness.clamp(.3, .7))
      : color;
  Color turned(double by) => from.withHue((from.hue + by) % 360).toColor();
  return [
    ('Gegenüber', [from.toColor(), turned(180)]),
    ('Nachbarn', [turned(-30), from.toColor(), turned(30)]),
    ('Dreiklang', [from.toColor(), turned(120), turned(240)]),
    ('Halb gegenüber', [from.toColor(), turned(150), turned(210)]),
    ('Vierklang', [from.toColor(), turned(90), turned(180), turned(270)]),
    (
      'Hell bis dunkel',
      [
        for (final light in const [.88, .72, .56, .4, .24])
          color.withLightness(light).toColor(),
      ],
    ),
  ];
}

/// The colours a photo mostly consists of, light ones first.
Future<List<Color>> colorsOfPhoto(Uint8List bytes, {int count = 6}) async =>
    colorsOfPixels((await Pixels.decode(bytes, longest: 96)).rgba, count);

List<Color> colorsOfPixels(Uint8List rgba, int count) {
  final sums = <int, List<int>>{};
  for (var i = 0; i + 3 < rgba.length; i += 4) {
    if (rgba[i + 3] < 128) continue;
    final (r, g, b) = (rgba[i], rgba[i + 1], rgba[i + 2]);
    final sum = sums.putIfAbsent(
      r >> 4 << 8 | g >> 4 << 4 | b >> 4,
      () => <int>[0, 0, 0, 0],
    );
    sum[0]++;
    sum[1] += r;
    sum[2] += g;
    sum[3] += b;
  }
  final found = [
    for (final [int n, int r, int g, int b] in sums.values)
      (Color.fromARGB(255, r ~/ n, g ~/ n, b ~/ n), sqrt(n)),
  ];
  double distance(Color a, Color b) => sqrt(
    pow(a.r - b.r, 2) * .9 + pow(a.g - b.g, 2) * 1.4 + pow(a.b - b.b, 2) * .7,
  );
  final picked = <Color>[];
  while (picked.length < count && found.isNotEmpty) {
    // Frequent, but not what is there already.
    double worth((Color, double) e) =>
        e.$2 *
        (.2 + HSLColor.fromColor(e.$1).saturation) *
        (picked.isEmpty
            ? 1
            : pow(picked.map((p) => distance(p, e.$1)).reduce(min), 1.5));
    final best = found.reduce((a, b) => worth(b) > worth(a) ? b : a);
    if (picked.any((e) => distance(e, best.$1) < .06)) break;
    picked.add(best.$1);
    found.remove(best);
  }
  return picked
    ..sort((a, b) => b.computeLuminance().compareTo(a.computeLuminance()));
}

/// One moment of a drawing. It only holds what was added.
typedef ReplayStep = ({
  DocumentPage page,

  /// A stroke that is still going on, the next step shows it longer.
  bool passing,
});

int _weightOf(PadElement element) =>
    element is PenElement ? max(1, element.points.length) : 24;

/// Cuts a page into at most about [most] moments of similar length.
List<ReplayStep> replaySteps(
  DocumentPage page, {
  int most = 48,
  Set<String> hidden = const {},
}) {
  final layers = [
    for (final layer in page.layers)
      if (!hidden.contains(layer.id)) layer,
  ];
  final all = [
    for (final layer in layers)
      for (final element in layer.content) (layer, element),
  ];
  if (all.isEmpty) return const [];
  final whole = all.fold(0, (sum, e) => sum + _weightOf(e.$2));
  final each = max(1.0, whole / most);
  final steps = <ReplayStep>[];
  final held = <(DocumentLayer, PadElement)>[];
  var weight = 0.0;
  void close({bool passing = false}) {
    if (held.isEmpty) return;
    steps.add((
      page: page.copyWith(
        backgrounds: const [],
        layers: [
          for (final layer in layers)
            if (held.any((e) => identical(e.$1, layer)))
              layer.copyWith(
                masked: false,
                content: [
                  for (final (of, element) in held)
                    if (identical(of, layer)) element,
                ],
              ),
        ],
      ),
      passing: passing,
    ));
    held.clear();
    weight = 0;
  }

  for (final (layer, element) in all) {
    final own = _weightOf(element);
    if (element is PenElement && own > each * 1.5) {
      close();
      final parts = (own / each).ceil();
      for (var i = 1; i < parts; i++) {
        final until = max(2, own * i ~/ parts);
        held.add((
          layer,
          element.copyWith(points: element.points.sublist(0, until)),
        ));
        close(passing: true);
      }
      held.add((layer, element));
      close();
      continue;
    }
    held.add((layer, element));
    weight += own;
    if (weight >= each) close();
  }
  close();
  return steps;
}

/// A film made of pictures of the same size.
class Reel {
  final int width, height;

  /// Lies beneath all others.
  final ui.Image? ground;
  final List<({ui.Image image, bool passing})> images;

  /// Every picture stands alone instead of lying on those before it.
  final bool pages;

  /// Replaces everything once it is over.
  final ui.Image? last;

  const Reel({
    required this.width,
    required this.height,
    required this.images,
    this.ground,
    this.last,
    this.pages = false,
  });

  int get length => images.length;

  /// What is seen when [at] of all pictures have passed.
  void paint(Canvas canvas, Size size, double at) {
    canvas
      ..save()
      ..scale(size.width / width, size.height / height);
    final paint = Paint()..filterQuality = FilterQuality.medium;
    void draw(ui.Image image, [double alpha = 1]) => canvas.drawImage(
      image,
      Offset.zero,
      paint..color = Color.fromRGBO(0, 0, 0, alpha.clamp(0, 1)),
    );
    if (pages) {
      if (images.isNotEmpty) {
        draw(images[at.floor().clamp(0, length - 1)].image);
      }
    } else if (last != null && at >= length) {
      draw(last!);
    } else {
      if (ground != null) draw(ground!);
      final now = min(at.floor(), max(0, length - 1));
      for (var i = 0; i < now; i++) {
        if (!images[i].passing) draw(images[i].image);
      }
      if (now < length) {
        // A stroke in progress does not start again from nothing.
        final goes = now > 0 && images[now - 1].passing;
        if (goes) draw(images[now - 1].image);
        draw(images[now].image, at - now);
      }
    }
    canvas.restore();
  }

  void dispose() {
    ground?.dispose();
    last?.dispose();
    for (final e in images) {
      e.image.dispose();
    }
  }
}

/// How the page came to be, stroke by stroke. [go] says whether to go on.
Future<Reel?> filmPage(
  NoteData note,
  DocumentPage page, {
  Set<String> hidden = const {},
  int longest = 900,
  bool Function(double done)? go,
}) async {
  final steps = replaySteps(page, hidden: hidden);
  if (steps.isEmpty) return null;
  late Rect bounds;
  late double scale;
  final last = await drawPage(
    note,
    page,
    invisibleLayers: hidden,
    scaleFor: (b) {
      bounds = b;
      return scale = longest / b.longestSide;
    },
  );
  final images = <({ui.Image image, bool passing})>[];
  ui.Image? ground;
  Reel reel() => Reel(
    width: last.width,
    height: last.height,
    ground: ground,
    images: images,
    last: last,
  );
  try {
    ground = await drawPage(
      note,
      page.copyWith(
        layers: [for (final e in page.layers) e.copyWith(content: const [])],
      ),
      part: bounds,
      scaleFor: (_) => scale,
    );
    for (final (index, step) in steps.indexed) {
      if (go?.call(index / steps.length) == false) {
        reel().dispose();
        return null;
      }
      images.add((
        image: await drawPage(
          note,
          step.page,
          part: bounds,
          background: false,
          scaleFor: (_) => scale,
        ),
        passing: step.passing,
      ));
    }
    return reel();
  } catch (_) {
    reel().dispose();
    rethrow;
  }
}

/// All pages one after the other, like a flip book.
Future<Reel?> filmPages(
  NoteData note, {
  DocumentPage? current,
  String? currentName,
  int longest = 900,
  int most = 120,
  bool Function(double done)? go,
}) async {
  final ids = [for (final (_, id) in note.getPagesWithNames()) id];
  final images = <({ui.Image image, bool passing})>[];
  late Rect bounds;
  late double scale;
  Reel reel() => Reel(
    width: images.first.image.width,
    height: images.first.image.height,
    images: images,
    pages: true,
  );
  // Many pages get smaller pictures, so that they still fit into memory.
  final side = ids.length > 40 ? longest * .7 : longest.toDouble();
  try {
    for (final (index, id) in ids.take(most).indexed) {
      if (go?.call(index / ids.length) == false) {
        if (images.isNotEmpty) reel().dispose();
        return null;
      }
      final page = id == currentName ? current : note.getPage(id);
      if (page == null) continue;
      final first = images.isEmpty;
      final image = await drawPage(
        note,
        page,
        part: first ? null : bounds,
        scaleFor: (b) {
          if (!first) return scale;
          bounds = b;
          return scale = side / b.longestSide;
        },
      );
      images.add((image: image, passing: false));
    }
    return images.isEmpty ? null : reel();
  } catch (_) {
    if (images.isNotEmpty) reel().dispose();
    rethrow;
  }
}

/// The film as a GIF of [seconds]. The end stays a little longer.
Future<Uint8List> encodeReel(Reel reel, double seconds) async {
  const longest = 720;
  final scale = min(1.0, longest / max(reel.width, reel.height));
  final width = max(1, (reel.width * scale).round());
  final height = max(1, (reel.height * scale).round());
  final frames = <Uint8List>[];
  final count = reel.length;
  for (var i = 0; i <= count; i++) {
    if (reel.pages && i == count) break;
    final recorder = ui.PictureRecorder();
    reel.paint(
      Canvas(recorder),
      Size(width.toDouble(), height.toDouble()),
      reel.pages || i == count ? i.toDouble() : i + .999,
    );
    final picture = recorder.endRecording();
    final image = await picture.toImage(width, height);
    picture.dispose();
    final data = await image.toByteData();
    image.dispose();
    frames.add(data!.buffer.asUint8List());
  }
  final each = max(2, (seconds * 100 / max(1, frames.length)).round());
  return compute(_encodeGif, (frames, width, height, each));
}

/// One palette for all frames, and in every frame only what is new. That is
/// quick to write, and small enough to be sent around.
Uint8List _encodeGif((List<Uint8List>, int, int, int) input) {
  final (frames, width, height, each) = input;
  final size = width * height;
  final picks = {frames.length - 1, frames.length ~/ 2, frames.length ~/ 4};
  final sample = img.Image(width: width, height: height * picks.length);
  final sampled = sample.toUint8List();
  var to = 0;
  for (final pick in picks) {
    final frame = frames[pick];
    for (var i = 0; i < frame.length; i += 4) {
      sampled[to++] = frame[i];
      sampled[to++] = frame[i + 1];
      sampled[to++] = frame[i + 2];
    }
  }
  // The last place is for what stays as it was.
  const same = 255;
  final quantizer = img.OctreeQuantizer(sample, numberOfColors: same);
  final palette = img.PaletteUint8(256, 4);
  for (var i = 0; i < min(same, quantizer.palette.numColors); i++) {
    palette.setRgba(
      i,
      quantizer.palette.getRed(i),
      quantizer.palette.getGreen(i),
      quantizer.palette.getBlue(i),
      255,
    );
  }
  for (var i = quantizer.palette.numColors; i < same; i++) {
    palette.setRgba(i, 0, 0, 0, 255);
  }
  palette.setRgba(same, 0, 0, 0, 0);

  final known = <int, int>{};
  final encoder = img.GifEncoder(dither: img.DitherKernel.none);
  Uint32List? before;
  for (final (index, frame) in frames.indexed) {
    final now = frame.buffer.asUint32List(frame.offsetInBytes, size);
    final image = img.Image(
      width: width,
      height: height,
      numChannels: 1,
      withPalette: true,
      palette: palette,
    );
    final places = image.toUint8List();
    for (var i = 0; i < size; i++) {
      final color = now[i];
      places[i] = before != null && before[i] == color
          ? same
          : known[color] ??= quantizer.getColorIndexRgb(
              frame[i * 4],
              frame[i * 4 + 1],
              frame[i * 4 + 2],
            );
    }
    before = now;
    encoder.addFrame(
      image,
      duration: index == frames.length - 1 ? max(each, 200) : each,
    );
  }
  final gif = encoder.finish()!;
  keepGifFrames(gif);
  return gif;
}

/// Lets every frame of [gif] stay below the next one. The encoder asks for an
/// empty ground each time.
@visibleForTesting
void keepGifFrames(Uint8List gif) {
  int table(int flags) => flags & 0x80 == 0 ? 0 : 3 * (2 << (flags & 7));
  var at = 13 + table(gif[10]);
  void skipBlocks() {
    while (gif[at] != 0) {
      at += gif[at] + 1;
    }
    at++;
  }

  while (at < gif.length) {
    switch (gif[at]) {
      case 0x21:
        if (gif[at + 1] == 0xF9) gif[at + 3] = gif[at + 3] & 0xE3 | 1 << 2;
        at += 2;
        skipBlocks();
      case 0x2C:
        at += 11 + table(gif[at + 9]);
        skipBlocks();
      default:
        return;
    }
  }
}

/// Every layer as its own clear picture, all of the same size.
Future<Uint8List?> layersAsZip(
  NoteData note,
  DocumentPage page, {
  double quality = 2,
  void Function(double done)? onDone,
}) async {
  final layers = [
    for (final layer in page.layers)
      if (layer.content.isNotEmpty) layer,
  ];
  if (layers.isEmpty) return null;
  late Rect bounds;
  late double scale;
  (await drawPage(
    note,
    page,
    scaleFor: (b) {
      bounds = b;
      return scale = min(quality, 6000 / b.longestSide);
    },
  )).dispose();
  final archive = Archive();
  for (final (index, layer) in layers.indexed) {
    onDone?.call(index / layers.length);
    final image = await drawPage(
      note,
      page.copyWith(
        backgrounds: const [],
        // Mixing and strength are up to the program that takes them.
        layers: [layer.copyWith(opacity: 1, blend: .normal, masked: false)],
      ),
      part: bounds,
      background: false,
      scaleFor: (_) => scale,
    );
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    final name = layer.name.replaceAll(RegExp(r'[^\w äöüÄÖÜß-]'), '').trim();
    archive.addFile(
      ArchiveFile.bytes(
        '${'${index + 1}'.padLeft(2, '0')} ${name.isEmpty ? 'Ebene' : name}.png',
        data!.buffer.asUint8List(),
      ),
    );
  }
  return Uint8List.fromList(ZipEncoder().encode(archive));
}
