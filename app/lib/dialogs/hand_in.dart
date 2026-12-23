import 'dart:async';

import 'package:butterfly/bloc/document_bloc.dart';
import 'package:butterfly/dialogs/new_notebook.dart';
import 'package:butterfly/models/paper.dart';
import 'package:butterfly/services/hand_in.dart';
import 'package:butterfly/services/logger.dart';
import 'package:butterfly/services/note_cover.dart';
import 'package:butterfly/services/note_export.dart';
import 'package:butterfly/widgets/feel.dart';
import 'package:butterfly/widgets/motion.dart';
import 'package:butterfly/widgets/symbol.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:lw_sysapi/lw_sysapi.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:synchronized/synchronized.dart';

/// Turns pages of the open notebook into one PDF with name and page numbers.
Future<void> showHandInDialog(BuildContext context) async {
  final state = context.read<DocumentBloc>().state;
  if (state is! DocumentLoadSuccess) return;
  final note = await state.saveData();
  final prefs = await SharedPreferences.getInstance();
  if (!context.mounted) return;
  await openDialog<void>(
    context: context,
    builder: (_) => HandInDialog(
      note: note,
      prefs: prefs,
      course: state.metadata.name,
      page: state.pageName,
    ),
  );
}

class HandInDialog extends StatefulWidget {
  final NoteData note;
  final SharedPreferences prefs;
  final String course;

  /// The page that is open.
  final String? page;
  const HandInDialog({
    super.key,
    required this.note,
    required this.prefs,
    required this.course,
    this.page,
  });

  @override
  State<HandInDialog> createState() => _HandInDialogState();
}

class _HandInDialogState extends State<HandInDialog> {
  static const _nameKey = 'abgabe_name',
      _numberKey = 'abgabe_nummer',
      _patternKey = 'abgabe_muster',
      _lightKey = 'abgabe_hell';

  late final _pages = widget.note.getPagesWithNames();
  late final _dark = _pages.any(
    (e) => isDarkPaper(widget.note.getPage(e.$2)?.backgrounds ?? const []),
  );
  late final _name = TextEditingController(
    text: widget.prefs.getString(_nameKey),
  );
  late final _course = TextEditingController(text: widget.course);
  final _title = TextEditingController();
  late final _number = TextEditingController(
    text: widget.prefs.getString(_numberKey),
  );
  late final _pattern = TextEditingController(
    text: widget.prefs.getString(_patternKey) ?? HandIn.usualPattern,
  );
  late bool _light = widget.prefs.getBool(_lightKey) ?? true;
  bool _numbers = true;

  /// Everything but the title page, which is only for the start page.
  late final _chosen = <String>{
    for (final (_, id) in _pages)
      if (_pages.length == 1 || !_isCover(id)) id,
  };

  final _drawing = Lock();
  final _pictures = <String, Future<Uint8List?>>{};
  Future<Uint8List?>? _preview;
  Timer? _typing;
  double? _progress;
  String? _message;

  bool _isCover(String id) {
    final page = widget.note.getPage(id);
    return page != null &&
        page.backgrounds.any((e) => e.extra['papier'] == 'titelblatt');
  }

  HandIn get _handIn => HandIn(
    name: _name.text,
    student: _number.text,
    pattern: _pattern.text,
    course: _course.text,
    title: _title.text,
    numbers: _numbers,
    light: _dark && _light,
  );

  /// In the order of the notebook, not in the one of the taps.
  List<String> get _order => [
    for (final (_, id) in _pages)
      if (_chosen.contains(id)) id,
  ];

  @override
  void initState() {
    super.initState();
    _draw();
  }

  @override
  void dispose() {
    _typing?.cancel();
    _name.dispose();
    _course.dispose();
    _title.dispose();
    _number.dispose();
    _pattern.dispose();
    super.dispose();
  }

  void _draw() {
    final order = _order, handIn = _handIn;
    _preview = order.isEmpty
        ? Future.value()
        : _drawing.synchronized(() async {
            // While somebody types only the newest one counts.
            if (!mounted) return null;
            try {
              final sheet = await handIn.drawSheet(
                widget.note,
                order.first,
                1,
                order.length,
                quality: .7,
              );
              if (sheet == null) return null;
              return await imageToJpeg(sheet.image)
                  .whenComplete(sheet.image.dispose);
            } catch (error, stackTrace) {
              talker.warning('Vorschau der Abgabe', error, stackTrace);
              return null;
            }
          });
  }

  void _changed(VoidCallback change) => setState(() {
    change();
    _draw();
  });

  void _typed(String _) {
    _typing?.cancel();
    _typing = Timer(const Duration(milliseconds: 350), () {
      if (mounted) _changed(() {});
    });
  }

  Future<Uint8List?> _pictureOf(String id) => _pictures.putIfAbsent(
    id,
    () => _drawing.synchronized(() async {
      if (!mounted) return null;
      try {
        return await drawCover(widget.note, id, width: 200);
      } catch (error, stackTrace) {
        talker.warning('Bild der Seite', error, stackTrace);
        return null;
      }
    }),
  );

  Future<void> _finish({required bool share}) async {
    if (_progress != null) return;
    final handIn = _handIn;
    setState(() {
      _progress = 0;
      _message = null;
    });
    try {
      unawaited(widget.prefs.setString(_nameKey, handIn.name.trim()));
      unawaited(widget.prefs.setString(_numberKey, handIn.student.trim()));
      unawaited(widget.prefs.setString(_patternKey, handIn.pattern));
      if (_dark) unawaited(widget.prefs.setBool(_lightKey, _light));
      final bytes = await handIn.toPdf(
        widget.note,
        _order,
        onProgress: (done) {
          if (mounted) setState(() => _progress = done);
        },
      );
      if (!mounted) return;
      await exportFile(
        context: context,
        bytes: bytes,
        mimeType: 'application/pdf',
        uniformTypeIdentifier: 'com.adobe.pdf',
        fileName: handIn.fileName,
        label: 'Abgabe speichern',
        share: share,
      );
      if (mounted) Navigator.pop(context);
    } catch (error, stackTrace) {
      talker.error('Abgabe', error, stackTrace);
      if (mounted) {
        setState(() {
          _progress = null;
          _message = 'Das PDF ließ sich nicht erstellen.';
        });
      }
    }
  }

  Widget _field(TextEditingController controller, String label, String hint) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextField(
          controller: controller,
          onChanged: _typed,
          textInputAction: TextInputAction.next,
          decoration: InputDecoration(labelText: label, hintText: hint),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final colors = ColorScheme.of(context);
    final texts = TextTheme.of(context);
    final busy = _progress != null;
    final none = _chosen.isEmpty ? 'Wähle mindestens eine Seite' : null;
    return AlertDialog(
      title: const Text('Abgabe als PDF'),
      scrollable: true,
      content: SizedBox(
        width: 720,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Wrap(
              spacing: 24,
              runSpacing: 16,
              children: [
                SizedBox(
                  width: 260,
                  height: 340,
                  child: FutureBuilder(
                    future: _preview,
                    builder: (context, snapshot) => switch (snapshot.data) {
                      final picture? => Center(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            border: Border.all(color: colors.outlineVariant),
                          ),
                          child: Image.memory(
                            picture,
                            gaplessPlayback: true,
                            fit: BoxFit.contain,
                            semanticLabel: 'So sieht die erste Seite aus',
                          ),
                        ),
                      ),
                      null when snapshot.connectionState != .done =>
                        const Skeleton(),
                      null => Center(
                        child: Text(
                          'Keine Seite gewählt',
                          style: TextStyle(color: colors.onSurfaceVariant),
                        ),
                      ),
                    },
                  ),
                ),
                SizedBox(
                  width: 400,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            flex: 3,
                            child: _field(_name, 'Name', 'Steht links oben'),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            flex: 2,
                            child: _field(_number, 'Matrikelnummer', ''),
                          ),
                        ],
                      ),
                      _field(_course, 'Fach', 'Steht neben dem Namen'),
                      _field(_title, 'Titel', 'Zum Beispiel Blatt 3'),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Seitenzahlen'),
                        value: _numbers,
                        onChanged: (value) => _changed(() => _numbers = value),
                      ),
                      if (_dark)
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Auf weißem Papier'),
                          subtitle: const Text(
                            'Dunkle Blätter werden hell, die Schrift dunkel. '
                            'Dein Notizbuch bleibt, wie es ist.',
                          ),
                          value: _light,
                          onChanged: (value) => _changed(() => _light = value),
                        ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${_chosen.length} von ${_pages.length} Seiten',
                    style: texts.titleMedium,
                  ),
                ),
                if (widget.page case final page?)
                  TextButton(
                    onPressed: () => _changed(() {
                      final id = widget.note.resolvePageId(page) ?? page;
                      _chosen
                        ..clear()
                        ..addAll([
                          for (final (_, e) in _pages)
                            if (e == id) e,
                        ]);
                    }),
                    child: const Text('Nur diese'),
                  ),
                TextButton(
                  onPressed: () => _changed(
                    () => _chosen.addAll([for (final (_, id) in _pages) id]),
                  ),
                  child: const Text('Alle'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            SizedBox(
              height: 150,
              child: SideFade(
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: _pages.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 12),
                  itemBuilder: (context, index) {
                    final (name, id) = _pages[index];
                    return PreviewTile(
                      label: name,
                      selected: _chosen.contains(id),
                      onTap: () => _changed(() {
                        if (!_chosen.remove(id)) _chosen.add(id);
                      }),
                      child: FutureBuilder(
                        future: _pictureOf(id),
                        builder: (context, snapshot) => switch (snapshot.data) {
                          final picture? => Image.memory(
                            picture,
                            fit: BoxFit.cover,
                            gaplessPlayback: true,
                          ),
                          null when snapshot.connectionState != .done =>
                            const Skeleton(),
                          null => const SizedBox.expand(),
                        },
                      ),
                    );
                  },
                ),
              ),
            ),
            const SizedBox(height: 8),
            if (_message case final message?)
              Text(message, style: TextStyle(color: colors.error))
            else if (busy)
              LinearProgressIndicator(value: _progress)
            else
              TextField(
                controller: _pattern,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  labelText: 'Dateiname nach Muster',
                  helperText: 'Ergibt ${_handIn.fileName}',
                  suffixIcon: MenuAnchor(
                    menuChildren: [
                      for (final (label, field) in const [
                        ('Name', '{name}'),
                        ('Matrikelnummer', '{nummer}'),
                        ('Fach', '{fach}'),
                        ('Titel', '{titel}'),
                        ('Datum', '{datum}'),
                      ])
                        MenuItemButton(
                          onPressed: () => setState(
                            () => _pattern.text +=
                                '${_pattern.text.isEmpty ? '' : '_'}$field',
                          ),
                          child: Text(label),
                        ),
                    ],
                    builder: (_, menu, _) => IconButton(
                      tooltip: 'Baustein anhängen',
                      onPressed: () => menu.isOpen ? menu.close() : menu.open(),
                      icon: const PhosphorIcon(PhosphorIconsLight.plus),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Abbrechen'),
        ),
        if (defaultTargetPlatform == TargetPlatform.android)
          SaysWhy(
            reason: none,
            child: TextButton.icon(
              onPressed: busy || none != null
                  ? null
                  : () => _finish(share: true),
              icon: const PhosphorIcon(PhosphorIconsLight.shareNetwork),
              label: const Text('Teilen'),
            ),
          ),
        SaysWhy(
          reason: none,
          child: FilledButton(
            onPressed: busy || none != null
                ? null
                : () => _finish(share: false),
            child: const Text('PDF speichern'),
          ),
        ),
      ],
    );
  }
}
