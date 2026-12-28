import 'package:collection/collection.dart';

import '../models/asset.dart';

extension AssetFileTypeHelper on AssetFileType {
  List<String> getUniformTypeIdentifiers() => switch (this) {
    .note => ['dev.linwood.butterfly.note'],
    .textNote => ['dev.linwood.butterfly.textnote'],
    .image => ['public.image'],
    .pdf => ['com.adobe.pdf'],
    .svg => ['public.svg-image'],
    .markdown => ['public.plain-text'],
    .page => [],
    .xopp => ['dev.linwood.butterfly.xopp'],
    .oneNote => ['com.microsoft.onenote.one'],
    .oneNotePackage => ['com.microsoft.onenote.onepkg'],
    .rawText => ['public.plain-text'],
    .archive => ['public.archive'],
    .office => ['public.composite-content'],
    .code => ['public.source-code'],
    .foreignNotes => [],
  };

  List<String> getFileExtensions() => switch (this) {
    .note => ['bfly'],
    .textNote => ['tbfly'],
    .image => [
      'png',
      'jpg',
      'jpeg',
      'gif',
      'bmp',
      'ico',
      'webp',
      'heic',
      'heif',
      'tif',
      'tiff',
    ],
    .pdf => ['pdf'],
    .svg => ['svg'],
    .markdown => ['md', 'markdown'],
    .page => [],
    .xopp => ['xopp'],
    .oneNote => ['one'],
    .oneNotePackage => ['onepkg'],
    .rawText => ['txt'],
    .archive => ['zip'],
    .office => [
      'docx', 'docm', 'dotx', 'pptx', 'pptm', 'ppsx', 'xlsx', 'xlsm', //
      'odt', 'odp', 'ods', 'rtf', 'csv', 'tsv', 'doc', 'ppt', 'xls',
    ],
    .code => [
      'py', 'ipynb', 'java', 'js', 'mjs', 'ts', 'jsx', 'tsx', 'html', 'htm', //
      'css', 'scss', 'sql', 'json', 'xml', 'yaml', 'yml', 'toml', 'ini', 'c',
      'h', 'cpp', 'cc', 'hpp', 'cs', 'dart', 'go', 'rs', 'kt', 'kts', 'swift',
      'php', 'rb', 'r', 'jl', 'm', 'sh', 'bash', 'ps1', 'bat', 'lua', 'pl',
      'scala', 'hs', 'vue', 'tex', 'bib', 'log', 'gradle', 'asm', 'vhd', 'v',
    ],
    .foreignNotes => ['goodnotes', 'note', 'ntb', 'sdocx', 'sdoc'],
  };

  List<String> getMimeTypes() => switch (this) {
    .note => [
      'application/x-butterfly',
      'application/octet-stream',
      'application/zip',
    ],
    .textNote => ['application/x-text-butterfly', 'application/json'],
    .image => [
      'image/png',
      // Prefer the lossless Windows DIB fallback over a simultaneous JFIF copy.
      'image/bmp',
      'image/jpeg',
      'image/gif',
      'image/x-icon',
      'image/webp',
      'image/heic',
      'image/heif',
      'image/tiff',
    ],
    .markdown => ['text/markdown'],
    .pdf => ['application/pdf'],
    .svg => ['image/svg+xml'],
    .page => ['application/x-butterfly-page', 'application/json'],
    .xopp => ['application/zip'],
    .oneNote => [
      'application/onenote',
      'application/msonenote',
      'application/x-onenote',
    ],
    .oneNotePackage => [
      'application/onenote',
      'application/msonenote',
      'application/x-onenote',
    ],
    .archive => [
      'application/zip',
      'application/x-tar',
      'application/x-gzip',
      'application/x-bzip2',
      'application/x-7z-compressed',
    ],
    .rawText => ['text/plain'],
    .office => [
      'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
      'application/vnd.openxmlformats-officedocument.presentationml.presentation',
      'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      'application/vnd.oasis.opendocument.text',
      'application/vnd.oasis.opendocument.presentation',
      'application/vnd.oasis.opendocument.spreadsheet',
      'application/msword',
      'application/vnd.ms-powerpoint',
      'application/vnd.ms-excel',
      'application/rtf',
      'text/rtf',
      'text/csv',
    ],
    .code => [
      'text/x-python',
      'text/x-java-source',
      'text/javascript',
      'text/css',
      'text/x-c',
      'text/x-c++src',
      'application/sql',
      'application/x-ipynb+json',
    ],
    .foreignNotes => ['application/sdocx', 'application/vnd.samsung.sdocx'],
  };

  bool isMimeType(String mimeType) => getMimeTypes().contains(mimeType);

  bool isNote() => this == .note || this == .textNote;

  static AssetFileType? fromFileExtension(String? ext) {
    if (ext?.startsWith('.') ?? false) {
      ext = ext?.substring(1);
    }
    ext = ext?.toLowerCase();
    return AssetFileType.values.firstWhereOrNull(
      (type) => type.getFileExtensions().contains(ext),
    );
  }

  static AssetFileType? fromMime(String mime) {
    return AssetFileType.values.firstWhereOrNull(
      (type) => type.isMimeType(mime),
    );
  }
}
