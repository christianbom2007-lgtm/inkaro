import 'package:butterfly_api/butterfly_api.dart';
import 'package:lw_file_system_api/lw_file_system_api.dart';

enum AssetFileType {
  note,
  textNote,
  page,
  image,
  markdown,
  rawText,
  pdf,
  svg,
  xopp,
  oneNote,
  oneNotePackage,
  archive,

  /// Documents of office programs. They are turned into a PDF.
  office,

  /// Source code. It is set as a PDF as well.
  code,
}

extension AssetLocationFileTypeExtension on AssetLocation {
  AssetFileType? get fileType =>
      AssetFileTypeHelper.fromFileExtension(fileExtension);
}
