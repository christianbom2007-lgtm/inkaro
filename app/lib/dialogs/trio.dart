import 'package:butterfly/services/logger.dart';
import 'package:butterfly/services/photo_colors.dart';
import 'package:butterfly/theme.dart';
import 'package:butterfly/widgets/app_picture.dart';
import 'package:butterfly/widgets/feel.dart';
import 'package:butterfly/widgets/look.dart';
import 'package:butterfly/widgets/look_picker.dart';
import 'package:butterfly/widgets/symbol.dart';
import 'package:butterfly/models/kit.dart';
import 'package:lw_sysapi/lw_sysapi.dart' show SystemFileDialogs;
import 'package:material_ui/material_ui.dart';

/// Three own colours, picked by hand or taken from a photo.
Future<Trio?> editTrio(BuildContext context, Trio start) =>
    openDialog<Trio>(context: context, builder: (_) => _TrioDialog(start));

class _TrioDialog extends StatefulWidget {
  final Trio start;
  const _TrioDialog(this.start);

  @override
  State<_TrioDialog> createState() => _TrioDialogState();
}

class _TrioDialogState extends State<_TrioDialog> {
  late Trio _trio = widget.start;
  bool _busy = false;
  String? _problem;

  Future<void> _photo() async {
    setState(() {
      _busy = true;
      _problem = null;
    });
    try {
      final file = await SystemFileDialogs.pickFile(
        extensions: const ['png', 'jpg', 'jpeg', 'webp', 'bmp', 'gif'],
      );
      if (file != null) {
        final trio = await trioOfPhoto(await file.readAsBytes());
        if (mounted) setState(() => _trio = trio);
      }
    } catch (error, stackTrace) {
      talker.warning('Farben aus einem Foto', error, stackTrace);
      if (mounted) {
        setState(() => _problem = 'Dieses Bild lässt sich nicht lesen.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final parts = [
      (
        'Hauptfarbe',
        _trio.main,
        (Color c) => Trio(c, _trio.paper, _trio.accent),
      ),
      (
        'Helle Farbe',
        _trio.paper,
        (Color c) => Trio(_trio.main, c, _trio.accent),
      ),
      ('Akzent', _trio.accent, (Color c) => Trio(_trio.main, _trio.paper, c)),
    ];
    return AlertDialog(
      title: const Text('Eigene Farbwelt'),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AppPicture(
                colors: _trio.scheme(dark),
                kit: Look.of(context)?.kit ?? const Kit(),
              ),
              const SizedBox(height: 8),
              for (final (name, color, change) in parts)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: color,
                      border: Border.all(
                        color: ColorScheme.of(context).outlineVariant,
                      ),
                    ),
                  ),
                  title: Text(name),
                  onTap: () async {
                    final picked = await pickLookColor(context, color);
                    if (picked != null && mounted) {
                      setState(() => _trio = change(picked));
                    }
                  },
                ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: _busy ? null : _photo,
                icon: const PhosphorIcon(PhosphorIconsLight.image),
                label: Text(_busy ? 'Bild wird gelesen' : 'Aus einem Foto'),
              ),
              if (_problem case final problem?)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    problem,
                    style: TextStyle(color: ColorScheme.of(context).error),
                  ),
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
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_trio),
          child: const Text('Übernehmen'),
        ),
      ],
    );
  }
}
