import 'dart:convert';
import 'dart:math';

import 'package:barcode/barcode.dart';
import 'package:butterfly/cubits/settings.dart';
import 'package:butterfly/models/design.dart';
import 'package:butterfly/models/kit_presets.dart';
import 'package:butterfly/services/logger.dart';
import 'package:butterfly/theme.dart';
import 'package:butterfly/widgets/app_picture.dart';
import 'package:butterfly/widgets/feel.dart';
import 'package:butterfly/widgets/motion.dart';
import 'package:butterfly/widgets/symbol.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:lw_sysapi/lw_sysapi.dart' show SystemFileDialogs, exportFile;
import 'package:material_ui/material_ui.dart';

final _schemes = Expando<ColorScheme>();

/// The colours [design] would give the app. Kept, as they are not quick to
/// work out.
ColorScheme schemeOfDesign(Design design, Brightness system) {
  final dark = switch (design.mode) {
    ThemeMode.dark => true,
    ThemeMode.light => false,
    ThemeMode.system => system == Brightness.dark,
  };
  return _schemes[design] ??= getThemeData(
    design.colors,
    dark,
    null,
    null,
    false,
    design.font,
    design.kit,
  ).colorScheme;
}

/// A design as a picture of a page with its bars.
class DesignPicture extends StatelessWidget {
  final Design design;
  final double shrink;
  const DesignPicture(this.design, {super.key, this.shrink = 5.6});

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(
      size: const Size(168, 105),
      painter: KitPainter(
        kit: design.kit,
        position: design.position,
        panel: design.panel,
        glass: design.glass,
        colors: schemeOfDesign(
          design,
          MediaQuery.platformBrightnessOf(context),
        ),
        shrink: shrink,
      ),
    ),
  );
}

Future<String?> askDesignName(BuildContext context, String start) =>
    openDialog<String>(
      context: context,
      builder: (_) => _NameDialog(start: start),
    );

class _NameDialog extends StatefulWidget {
  final String start;
  const _NameDialog({required this.start});

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final _name = TextEditingController(text: widget.start)
    ..selection = TextSelection(
      baseOffset: 0,
      extentOffset: widget.start.length,
    );

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _done() {
    if (_name.text.trim().isNotEmpty) Navigator.of(context).pop(_name.text);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Name des Designs'),
    content: TextField(
      controller: _name,
      autofocus: true,
      maxLength: 40,
      onSubmitted: (_) => _done(),
      decoration: const InputDecoration(
        filled: true,
        hintText: 'Zum Beispiel Vorlesung',
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Abbrechen'),
      ),
      ValueListenableBuilder(
        valueListenable: _name,
        builder: (context, value, _) => FilledButton(
          onPressed: value.text.trim().isEmpty ? null : _done,
          child: const Text('Speichern'),
        ),
      ),
    ],
  );
}

Future<void> exportDesign(BuildContext context, Design design, bool share) =>
    exportFile(
      context: context,
      bytes: Uint8List.fromList(utf8.encode(design.toFile())),
      fileName: design.fileName,
      fileExtension: Design.fileEnding,
      mimeType: 'application/json',
      uniformTypeIdentifier: 'public.json',
      share: share,
      label: 'Design speichern',
    );

/// The design as a code another tablet can read with its camera.
Future<void> showDesignCode(BuildContext context, Design design) =>
    openDialog<void>(
      context: context,
      builder: (context) => _CodeDialog(design),
    );

class _CodeDialog extends StatelessWidget {
  final Design design;
  const _CodeDialog(this.design);

  @override
  Widget build(BuildContext context) {
    final link = design.toLink();
    List<BarcodeBar>? bars;
    try {
      // More would be too fine for a camera.
      if (link.length <= 1200) {
        bars = Barcode.qrCode(errorCorrectLevel: BarcodeQRCorrectionLevel.low)
            .make(link, width: 1000, height: 1000)
            .whereType<BarcodeBar>()
            .where((bar) => bar.black)
            .toList();
      }
    } catch (error) {
      talker.warning('QR-Code eines Designs', error);
    }
    return AlertDialog(
      title: Text(design.name),
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 16,
          children: [
            if (bars case final bars?)
              Semantics(
                label: 'QR-Code des Designs',
                child: Container(
                  width: 360,
                  height: 360,
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: CustomPaint(
                    painter: _CodePainter(
                      bars,
                      MediaQuery.devicePixelRatioOf(context),
                    ),
                  ),
                ),
              ),
            Text(
              bars == null
                  ? 'Dieses Design ist für einen QR-Code zu groß. Als Datei '
                        'oder Link geht es.'
                  : 'Mit der Kamera eines anderen Tablets lesen, auf dem '
                        'Inkaro installiert ist.',
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Schließen'),
        ),
        CopyButton(
          onCopy: () => Clipboard.setData(ClipboardData(text: link)),
          icon: const PhosphorIcon(PhosphorIconsLight.link),
          label: 'Link kopieren',
        ),
      ],
    );
  }
}

class _CodePainter extends CustomPainter {
  final List<BarcodeBar> bars;
  final double pixels;
  const _CodePainter(this.bars, this.pixels);

  @override
  void paint(Canvas canvas, Size size) {
    // Squares of whole pixels are all equally large and sharp.
    final module = bars.map((bar) => bar.width).reduce(min);
    final count = (1000 / module).round();
    final square =
        max(1, (size.width * pixels / count).floorToDouble()) / pixels;
    final edge =
        ((size.width - square * count) / 2 * pixels).roundToDouble() / pixels;
    double at(double value) => edge + (value / module).round() * square;
    final paint = Paint()
      ..color = Colors.black
      ..isAntiAlias = false;
    for (final bar in bars) {
      canvas.drawRect(
        Rect.fromLTRB(
          at(bar.left),
          at(bar.top),
          at(bar.left + bar.width),
          at(bar.top + bar.height),
        ),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_CodePainter old) =>
      old.bars != bars || old.pixels != pixels;
}

/// Reads a design from a file and shows it before anything changes.
Future<void> openDesignFile(BuildContext context) async {
  Design? design;
  try {
    final file = await SystemFileDialogs.pickFile(
      dialogTitle: 'Design öffnen',
      extensions: const [Design.fileEnding, 'json', 'txt'],
    );
    if (file == null) return;
    final bytes = await file.readAsBytes();
    if (bytes.length <= 100000) {
      design = Design.parseAny(utf8.decode(bytes, allowMalformed: true));
    }
  } catch (error, stackTrace) {
    talker.warning('Design öffnen', error, stackTrace);
  }
  if (context.mounted) await _offer(context, design);
}

/// Takes a link or the text of a file from the clipboard.
Future<void> pasteDesign(BuildContext context) async {
  final data = await Clipboard.getData(Clipboard.kTextPlain);
  if (context.mounted) {
    await _offer(
      context,
      Design.parseAny(data?.text ?? ''),
      problem: 'In der Zwischenablage liegt kein Design.',
    );
  }
}

/// The designs that come with the app. Whoever puts a file into the folder
/// `designs` adds one.
Future<List<Design>> galleryDesigns() async {
  final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
  final designs = <Design>[];
  for (final file in manifest.listAssets()) {
    if (!file.startsWith('designs/')) continue;
    final design = Design.parse(await rootBundle.loadString(file));
    if (design == null) {
      talker.warning('Kein Design: $file');
    } else {
      designs.add(design);
    }
  }
  return designs;
}

Future<void> showDesignGallery(BuildContext context) =>
    openDialog<void>(context: context, builder: (_) => const _GalleryDialog());

class _GalleryDialog extends StatefulWidget {
  const _GalleryDialog();

  @override
  State<_GalleryDialog> createState() => _GalleryDialogState();
}

class _GalleryDialogState extends State<_GalleryDialog> {
  late final _designs = galleryDesigns();

  @override
  Widget build(BuildContext context) {
    final colors = ColorScheme.of(context), texts = TextTheme.of(context);
    return AlertDialog(
      title: const Text('Galerie'),
      content: SizedBox(
        width: 720,
        child: FutureBuilder(
          future: _designs,
          builder: (context, snapshot) {
            final designs = snapshot.data;
            if (designs == null) {
              return const SizedBox(height: 240, child: Loading());
            }
            return SingleChildScrollView(
              child: Wrap(
                spacing: 12,
                runSpacing: 12,
                alignment: WrapAlignment.center,
                children: [
                  for (final (index, design) in designs.indexed)
                    Appear(
                      index: index,
                      child: Press(
                        child: SizedBox(
                          width: 168,
                          child: Material(
                            color: colors.surfaceContainer,
                            clipBehavior: Clip.antiAlias,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                              side: BorderSide(color: colors.outlineVariant),
                            ),
                            child: InkWell(
                              onTap: () => offerDesign(context, design),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  DesignPicture(design),
                                  Padding(
                                    padding: const EdgeInsets.all(12),
                                    child: Text(
                                      design.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: texts.titleSmall,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            );
          },
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Schließen'),
        ),
      ],
    );
  }
}

Future<void> _offer(
  BuildContext context,
  Design? design, {
  String problem = 'Das ist kein Design von Inkaro.',
}) async {
  if (design != null) return offerDesign(context, design);
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(problem)));
}

/// Shows a design that came from elsewhere. Nothing changes before somebody
/// says so.
Future<void> offerDesign(BuildContext context, Design design) =>
    openDialog<void>(context: context, builder: (_) => _OfferDialog(design));

class _OfferDialog extends StatelessWidget {
  final Design design;
  const _OfferDialog(this.design);

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<SettingsCubit>();
    final full = cubit.state.designs.length >= Design.maxCount;
    final messenger = ScaffoldMessenger.maybeOf(context);
    Future<void> keep() async {
      final all = cubit.state.designs;
      if (!full && !all.contains(design)) {
        await cubit.changeDesigns([...all, design]);
      }
    }

    return AlertDialog(
      title: Text(design.name),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: 16,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: AspectRatio(
                  aspectRatio: 1.6,
                  child: DesignPicture(design, shrink: 2.7),
                ),
              ),
              AppPicture(
                colors: schemeOfDesign(
                  design,
                  MediaQuery.platformBrightnessOf(context),
                ),
                kit: design.kit,
              ),
              const Text(
                'Ein Design ändert nur Farben, Symbole und Leisten. Deine '
                'Notizen bleiben, wie sie sind.',
              ),
              if (full)
                const Text(
                  'Mehr als ${Design.maxCount} Designs passen nicht. Lösche '
                  'erst eines, wenn du dieses behalten willst.',
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Abbrechen'),
        ),
        TextButton(
          onPressed: full
              ? null
              : () {
                  keep();
                  Navigator.of(context).pop();
                },
          child: const Text('Nur speichern'),
        ),
        FilledButton(
          onPressed: () async {
            Navigator.of(context).pop();
            await keep();
            await cubit.applyDesign(design);
            messenger?.showSnackBar(
              SnackBar(
                persist: false,
                content: Text('Design „${design.name}“ ist aktiv.'),
                action: SnackBarAction(
                  label: 'Rückgängig',
                  onPressed: cubit.undoKit,
                ),
              ),
            );
          },
          child: const Text('Verwenden'),
        ),
      ],
    );
  }
}

/// Where the camera leads to when it read the code of a design.
class DesignRoute extends StatefulWidget {
  final Design? design;
  const DesignRoute({super.key, required this.design});

  @override
  State<DesignRoute> createState() => _DesignRouteState();
}

class _DesignRouteState extends State<DesignRoute> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (widget.design case final design?) {
        await offerDesign(context, design);
        if (mounted) context.go('/');
      }
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: widget.design != null
        ? const SizedBox.expand()
        : Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              spacing: 16,
              children: [
                const Text('In diesem Link steckt kein Design.'),
                FilledButton(
                  onPressed: () => context.go('/'),
                  child: const Text('Zur Startseite'),
                ),
              ],
            ),
          ),
  );
}
