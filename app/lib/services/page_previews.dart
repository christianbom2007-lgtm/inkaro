import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:butterfly/helpers/brightness.dart';
import 'package:butterfly/services/asset.dart';
import 'package:butterfly/services/logger.dart';
import 'package:butterfly/services/note_export.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// A small picture of a page. [size] is the size of its sheet, null for a
/// whiteboard without an edge.
class PagePreview {
  final ui.Image image;
  final ui.Size? size;
  const PagePreview(this.image, this.size);
}

/// Small pictures of the pages of a notebook, so that none of them is ever
/// empty while somebody scrolls quickly.
///
/// They are found by what is on the page, not by its name. That way they stay
/// right when pages are moved, and an edited page gets a new one. On the device
/// they lie in the cache, except for notebooks with a password.
class PagePreviews {
  static const width = 320.0, _mostInMemory = 64;
  static const _mostOnDisk = 160 * 1024 * 1024;

  /// Where the pictures are kept. Tests set their own place.
  static Future<Directory> Function() openFolder = () async =>
      Directory('${(await getApplicationCacheDirectory()).path}/seitenbilder');

  final _known = <String, PagePreview>{};
  final _keys = <String, String?>{};
  static final _hashes = Expando<String>();
  NoteData? _data;
  bool _dark = false, _disposed = false;
  String _salt = '';
  AssetService _assets = AssetService();
  Future<Directory?>? _folder;

  void use(NoteData data, DocumentInfo info) {
    final dark = hasDarkImports(info);
    if (identical(data, _data) && dark == _dark) return;
    _data = data;
    _dark = dark;
    _keys.clear();
    if (_salt.isEmpty) {
      final created = data.getMetadata()?.createdAt;
      _salt = '${created?.microsecondsSinceEpoch}';
    }
  }

  String? _keyOf(String id) => _keys[id] ??= switch (_data?.getRawPage(id)) {
    null => null,
    final raw => '${_hashes[raw] ??= '${sha1.convert(raw)}'}$_salt$_dark',
  };

  PagePreview? of(String id) => _known[_keyOf(id)];

  bool get _onDisk => _data != null && _data!.password == null && !kIsWeb;

  Future<Directory?> _open() async {
    try {
      final folder = await (await openFolder()).create(recursive: true);
      unawaited(compute(_tidy, (folder.path, _mostOnDisk)));
      return folder;
    } catch (_) {
      // Without a place for them they are drawn anew each time.
      return null;
    }
  }

  Future<File?> _file(String key) async {
    if (!_onDisk) return null;
    final folder = await (_folder ??= _open());
    return folder == null
        ? null
        : File('${folder.path}/${sha1.convert(utf8.encode(key))}');
  }

  /// Takes the picture from the device. False if there is none.
  Future<bool> load(String id) async {
    final key = _keyOf(id);
    if (key == null || _known.containsKey(key)) return key != null;
    try {
      final file = await _file(key);
      if (file == null || !await file.exists()) return false;
      final bytes = await file.readAsBytes();
      final head = ByteData.sublistView(bytes, 0, 8);
      final size = ui.Size(head.getFloat32(0), head.getFloat32(4));
      final codec = await ui.instantiateImageCodec(
        Uint8List.sublistView(bytes, 8),
      );
      final image = (await codec.getNextFrame()).image;
      codec.dispose();
      _keep(key, PagePreview(image, size.isEmpty ? null : size));
      return true;
    } catch (error) {
      talker.warning('Seitenbild vom Gerät', error);
      return false;
    }
  }

  Future<bool> isStored(String id) async {
    final key = _keyOf(id);
    if (key == null) return true;
    return await (await _file(key))?.exists() ?? true;
  }

  /// Draws [page], keeps the picture and puts it on the device.
  Future<void> draw(
    String id,
    DocumentPage page,
    DocumentInfo info,
    ui.Size? size,
  ) async {
    final key = _keyOf(id), data = _data;
    if (key == null || data == null) return;
    final image = await drawPage(
      data,
      page,
      scaleFor: (bounds) => width / bounds.width,
      info: info,
      assets: _assets,
      pdfScale: size == null ? 1 : (width * 1.5 / size.width).clamp(.05, 2),
    );
    await add(key, PagePreview(image, size));
  }

  /// Makes a small picture out of a large one that is there already.
  Future<void> shrink(String id, ui.Image large, ui.Size? size) async {
    final key = _keyOf(id);
    if (key == null || _known.containsKey(key)) return;
    final small = ui.Size(width, width * large.height / large.width);
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder).drawImageRect(
      large,
      ui.Offset.zero & ui.Size(large.width.toDouble(), large.height.toDouble()),
      ui.Offset.zero & small,
      ui.Paint()..filterQuality = ui.FilterQuality.medium,
    );
    final picture = recorder.endRecording();
    final image = picture.toImageSync(small.width.ceil(), small.height.ceil());
    picture.dispose();
    await add(key, PagePreview(image, size));
  }

  Future<void> add(String key, PagePreview preview) async {
    // Whoever tidies up meanwhile must not take the picture away.
    final copy = preview.image.clone();
    _keep(key, preview);
    try {
      final file = await _file(key);
      if (file == null) return;
      final png = await copy.toByteData(format: ui.ImageByteFormat.png);
      if (png == null) return;
      final head = ByteData(8)
        ..setFloat32(0, preview.size?.width ?? 0)
        ..setFloat32(4, preview.size?.height ?? 0);
      final part = File('${file.path}.neu');
      await part.writeAsBytes([
        ...head.buffer.asUint8List(),
        ...png.buffer.asUint8List(png.offsetInBytes, png.lengthInBytes),
      ]);
      await part.rename(file.path);
    } catch (error) {
      talker.warning('Seitenbild ablegen', error);
    } finally {
      copy.dispose();
    }
  }

  void _keep(String key, PagePreview preview) {
    if (_disposed) return preview.image.dispose();
    _known.remove(key)?.image.dispose();
    _known[key] = preview;
  }

  /// Only the pages around the open one stay in memory. [near] starts with the
  /// closest one.
  void forgetAllBut(Iterable<String> near) {
    if (_known.length <= _mostInMemory) return;
    final keep = near.take(_mostInMemory).map(_keyOf).toSet();
    _known.removeWhere((key, preview) {
      if (keep.contains(key)) return false;
      preview.image.dispose();
      return true;
    });
  }

  /// The documents behind imported pages take room while they are open.
  Future<void> closeDocuments() async {
    final old = _assets;
    _assets = AssetService();
    await old.dispose();
  }

  AssetService get assets => _assets;

  void dispose() {
    _disposed = true;
    for (final preview in _known.values) {
      preview.image.dispose();
    }
    _known.clear();
    unawaited(_assets.dispose());
  }
}

/// Removes what was not needed for the longest time once it is too much.
void _tidy((String, int) input) {
  final (path, most) = input;
  try {
    final files = [
      for (final file in Directory(path).listSync().whereType<File>())
        (file, file.statSync()),
    ]..sort((a, b) => b.$2.modified.compareTo(a.$2.modified));
    var sum = 0;
    for (final (file, stat) in files) {
      sum += stat.size;
      if (sum > most) file.deleteSync();
    }
  } on FileSystemException {
    // Next time.
  }
}
