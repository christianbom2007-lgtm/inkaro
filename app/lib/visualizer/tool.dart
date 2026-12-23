// ignore_for_file: prefer_const_constructors

import 'dart:io';

import 'package:butterfly/visualizer/element.dart';
import 'package:butterfly/visualizer/icon.dart';
import 'package:butterfly/visualizer/property.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:butterfly_api/butterfly_models.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:butterfly/src/generated/i18n/app_localizations.dart';
import 'package:material_leap/material_leap.dart';
import 'package:butterfly/widgets/symbol.dart';

extension ToolCategoryVisualizer on ToolCategory {
  PhosphorIconData icon({bool filled = false}) => switch (this) {
    .normal =>
      filled ? PhosphorIconsFill.paintBrush : PhosphorIconsLight.paintBrush,
    .import =>
      filled
          ? PhosphorIconsFill.arrowSquareIn
          : PhosphorIconsLight.arrowSquareIn,
    .surface => filled ? PhosphorIconsFill.monitor : PhosphorIconsLight.monitor,
    .action => filled ? PhosphorIconsFill.play : PhosphorIconsLight.play,
    .view => filled ? PhosphorIconsFill.eye : PhosphorIconsLight.eye,
  };

  String getLocalizedName(BuildContext context) => switch (this) {
    .normal => AppLocalizations.of(context).normal,
    .import => AppLocalizations.of(context).import,
    .surface => AppLocalizations.of(context).surface,
    .action => AppLocalizations.of(context).action,
    .view => AppLocalizations.of(context).view,
  };
}

extension BarcodeTypeVisualizer on BarcodeType {
  String getLocalizedName(BuildContext context) => switch (this) {
    .qrCode => AppLocalizations.of(context).qrCode,
    .dataMatrix => AppLocalizations.of(context).dataMatrix,
    .code128 => AppLocalizations.of(context).code128,
  };

  PhosphorIconData icon({bool filled = false}) => switch (this) {
    .qrCode => filled ? PhosphorIconsFill.qrCode : PhosphorIconsLight.qrCode,
    .dataMatrix => filled ? PhosphorIconsFill.scan : PhosphorIconsLight.scan,
    .code128 => filled ? PhosphorIconsFill.barcode : PhosphorIconsLight.barcode,
  };
}

extension SelectModeVisualizer on SelectMode {
  String getLocalizedName(BuildContext context) => switch (this) {
    .rectangle => AppLocalizations.of(context).rectangle,
    .lasso => AppLocalizations.of(context).lasso,
  };

  PhosphorIconData icon({bool filled = false}) => switch (this) {
    .rectangle =>
      filled ? PhosphorIconsFill.selection : PhosphorIconsLight.selection,
    .lasso => filled ? PhosphorIconsFill.lasso : PhosphorIconsLight.lasso,
  };
}

extension EraserModeVisualizer on EraserMode {
  String getLocalizedName(BuildContext context) => switch (this) {
    // The names of the format sound the other way round.
    .stroke => 'Nur die Stelle',
    .path => 'Ganzer Strich',
  };

  PhosphorIconData icon({bool filled = false}) => switch (this) {
    .stroke => filled ? PhosphorIconsFill.eraser : PhosphorIconsLight.eraser,
    .path => filled ? PhosphorIconsFill.broom : PhosphorIconsLight.broom,
  };
}

extension Axis2DVisualizer on Axis2D {
  String getLocalizedName(BuildContext context) => switch (this) {
    .horizontal => AppLocalizations.of(context).horizontal,
    .vertical => AppLocalizations.of(context).vertical,
  };

  PhosphorIconData icon({bool filled = false}) => switch (this) {
    .horizontal =>
      filled
          ? PhosphorIconsFill.splitHorizontal
          : PhosphorIconsLight.splitHorizontal,
    .vertical =>
      filled
          ? PhosphorIconsFill.splitVertical
          : PhosphorIconsLight.splitVertical,
  };
}

extension GuideKindVisualizer on GuideKind {
  String get title => switch (this) {
    .mirror => 'Links und rechts',
    .flip => 'Oben und unten',
    .quarters => 'Vierfach',
    .mandala => 'Mandala',
    .onePoint => 'Ein Fluchtpunkt',
    .twoPoints => 'Zwei Fluchtpunkte',
    .threePoints => 'Drei Fluchtpunkte',
    .isometric => 'Isometrie',
    .ellipse => 'Ellipse',
  };

  PhosphorIconData icon({bool filled = false}) => switch (this) {
    .mirror =>
      filled
          ? PhosphorIconsFill.flipHorizontal
          : PhosphorIconsLight.flipHorizontal,
    .flip =>
      filled ? PhosphorIconsFill.flipVertical : PhosphorIconsLight.flipVertical,
    .quarters =>
      filled ? PhosphorIconsFill.squaresFour : PhosphorIconsLight.squaresFour,
    .mandala =>
      filled ? PhosphorIconsFill.flowerLotus : PhosphorIconsLight.flowerLotus,
    .onePoint || .twoPoints || .threePoints =>
      filled ? PhosphorIconsFill.perspective : PhosphorIconsLight.perspective,
    .isometric => filled ? PhosphorIconsFill.cube : PhosphorIconsLight.cube,
    .ellipse => filled ? PhosphorIconsFill.circle : PhosphorIconsLight.circle,
  };
}

extension ToolVisualizer on Tool {
  String getDisplay(BuildContext context) {
    if (name.trim().isEmpty) return getLocalizedName(context);
    return name;
  }

  String getLocalizedName(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return switch (this) {
      HandTool() => loc.hand,
      SelectTool() => loc.select,
      ImportTool() => loc.import,
      UndoTool() => loc.undo,
      RedoTool() => loc.redo,
      LabelTool() => loc.label,
      PenTool() => loc.pen,
      EraserTool() => loc.eraser,
      CollectionTool() => loc.collection,
      AreaTool() => loc.area,
      LaserTool() => 'Laserpointer',
      ShapeTool() => loc.shape,
      TableTool() => loc.table,
      SpacerTool() => loc.spacer,
      StampTool() => loc.stamp,
      TextureTool() => loc.texture,
      PresentationTool() => loc.presentation,
      FullScreenTool() => LeapLocalizations.of(context).fullScreen,
      AssetTool e => e.importType.getLocalizedName(context),
      EyeDropperTool() => loc.eyeDropper,
      ExportTool() => loc.export,
      GridTool() => loc.grid,
      RulerTool tool => tool.shape == .setSquare ? 'Geodreieck' : loc.ruler,
      BarcodeTool() => loc.barcode,
      PolygonTool() => loc.polygon,
      TapeTool() => 'Klebeband',
      GuideTool() => 'Zeichenhilfe',
      FillTool() => 'Füllen',
      SmudgeTool() => 'Verwischen',
      SecretTool() => 'Geheimtinte',
      MindmapTool() => 'Mindmap',
      DiagramTool() => 'ER-Modell',
    };
  }

  String getLocalizedCaption(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return switch (this) {
      SpacerTool e => e.axis.getLocalizedName(context),
      SelectTool e => e.mode.getLocalizedName(context),
      EraserTool e => e.mode.getLocalizedName(context),
      ExportTool e => switch (e.options) {
        ImageExportOptions() => loc.image,
        SvgExportOptions() => loc.svg,
      },
      ShapeTool e => e.property.shape.getLocalizedName(context),
      GuideTool e => e.kind.title,
      BarcodeTool e => e.barcodeType.getLocalizedName(context),
      _ => '',
    };
  }

  PhosphorIconData icon({bool filled = false}) => switch (this) {
    HandTool() => filled ? PhosphorIconsFill.hand : PhosphorIconsLight.hand,
    SelectTool tool =>
      tool.mode == .lasso
          ? (filled ? PhosphorIconsFill.lasso : PhosphorIconsLight.lasso)
          : (filled
                ? PhosphorIconsFill.selection
                : PhosphorIconsLight.selection),
    ImportTool() =>
      filled
          ? PhosphorIconsFill.arrowSquareIn
          : PhosphorIconsLight.arrowSquareIn,
    UndoTool() =>
      filled
          ? PhosphorIconsFill.arrowCounterClockwise
          : PhosphorIconsLight.arrowCounterClockwise,
    RedoTool() =>
      filled
          ? PhosphorIconsFill.arrowClockwise
          : PhosphorIconsLight.arrowClockwise,
    LabelTool tool =>
      tool.mode == .markdown
          ? (filled ? PhosphorIconsFill.textbox : PhosphorIconsLight.textbox)
          : (filled ? PhosphorIconsFill.textT : PhosphorIconsLight.textT),
    PenTool tool => DisplayIcons.from(tool, filled: filled),
    EraserTool tool => tool.mode.icon(filled: filled),
    CollectionTool() =>
      filled ? PhosphorIconsFill.folder : PhosphorIconsLight.folder,
    AreaTool() =>
      filled ? PhosphorIconsFill.monitor : PhosphorIconsLight.monitor,
    LaserTool() =>
      filled ? PhosphorIconsFill.flashlight : PhosphorIconsLight.flashlight,
    ShapeTool tool => tool.property.shape.icon(filled: filled),
    TableTool() => filled ? PhosphorIconsFill.table : PhosphorIconsLight.table,
    SpacerTool tool =>
      tool.axis == .horizontal
          ? (filled
                ? PhosphorIconsFill.splitHorizontal
                : PhosphorIconsLight.splitHorizontal)
          : (filled
                ? PhosphorIconsFill.splitVertical
                : PhosphorIconsLight.splitVertical),
    StampTool() => filled ? PhosphorIconsFill.stamp : PhosphorIconsLight.stamp,
    TextureTool tool => tool.texture.icon(filled: filled),
    PresentationTool() =>
      filled ? PhosphorIconsFill.presentation : PhosphorIconsLight.presentation,
    FullScreenTool() =>
      filled ? PhosphorIconsFill.arrowsOut : PhosphorIconsLight.arrowsOut,
    AssetTool tool => tool.importType.icon(filled: filled),
    EyeDropperTool() =>
      filled ? PhosphorIconsFill.eyedropper : PhosphorIconsLight.eyedropper,
    ExportTool() =>
      filled ? PhosphorIconsFill.export : PhosphorIconsLight.export,
    GridTool() =>
      filled ? PhosphorIconsFill.gridFour : PhosphorIconsLight.gridFour,
    RulerTool tool =>
      tool.shape == .setSquare
          ? (filled ? PhosphorIconsFill.angle : PhosphorIconsLight.angle)
          : (filled ? PhosphorIconsFill.ruler : PhosphorIconsLight.ruler),
    BarcodeTool tool => tool.barcodeType.icon(filled: filled),
    PolygonTool() =>
      filled ? PhosphorIconsFill.polygon : PhosphorIconsLight.polygon,
    SecretTool() =>
      filled ? PhosphorIconsFill.detective : PhosphorIconsLight.detective,
    TapeTool() =>
      filled ? PhosphorIconsFill.eyeSlash : PhosphorIconsLight.eyeSlash,
    MindmapTool() =>
      filled
          ? PhosphorIconsFill.treeStructure
          : PhosphorIconsLight.treeStructure,
    GuideTool tool => tool.kind.icon(filled: filled),
    FillTool() =>
      filled ? PhosphorIconsFill.paintBucket : PhosphorIconsLight.paintBucket,
    SmudgeTool() =>
      filled ? PhosphorIconsFill.handPointing : PhosphorIconsLight.handPointing,
    DiagramTool() =>
      filled ? PhosphorIconsFill.database : PhosphorIconsLight.database,
  };

  bool isAction() {
    return switch (this) {
      ImportTool() => true,
      UndoTool() => true,
      RedoTool() => true,
      FullScreenTool() => true,
      ExportTool() => true,
      CollectionTool() => true,
      EyeDropperTool() => true,
      _ => false,
    };
  }
}

extension ImportTypeVisualizer on ImportType {
  String getLocalizedName(BuildContext context) => switch (this) {
    .file => AppLocalizations.of(context).import,
    .oneNote => 'OneNote',
    .document => AppLocalizations.of(context).document,
    .image => AppLocalizations.of(context).image,
    .pdf => AppLocalizations.of(context).pdf,
    .svg => AppLocalizations.of(context).svg,
    .svgText => AppLocalizations.of(context).svgText,
    .camera => AppLocalizations.of(context).camera,
    .markdown => AppLocalizations.of(context).markdown,
    .xopp => 'Xournal++',
  };

  PhosphorIconData icon({bool filled = false}) => switch (this) {
    .file =>
      filled ? PhosphorIconsFill.fileArrowUp : PhosphorIconsLight.fileArrowUp,
    .oneNote || ImportType.xopp =>
      filled ? PhosphorIconsFill.notebook : PhosphorIconsLight.notebook,
    .document =>
      filled ? PhosphorIconsFill.fileText : PhosphorIconsLight.fileText,
    .image => filled ? PhosphorIconsFill.image : PhosphorIconsLight.image,
    .pdf => filled ? PhosphorIconsFill.filePdf : PhosphorIconsLight.filePdf,
    .svg => filled ? PhosphorIconsFill.fileSvg : PhosphorIconsLight.fileSvg,
    .svgText => filled ? PhosphorIconsFill.article : PhosphorIconsLight.article,
    .camera => filled ? PhosphorIconsFill.camera : PhosphorIconsLight.camera,
    .markdown =>
      filled ? PhosphorIconsFill.textbox : PhosphorIconsLight.textbox,
  };

  Future<bool> isAvailable() async {
    return switch (this) {
      .camera =>
        kIsWeb || Platform.isWindows || Platform.isAndroid || Platform.isIOS,
      _ => true,
    };
  }
}
