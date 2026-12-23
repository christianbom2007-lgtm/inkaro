import 'package:butterfly/widgets/feel.dart';
import 'package:butterfly/widgets/look_picker.dart';
import 'package:butterfly/cubits/settings.dart';
import 'package:butterfly/dialogs/connections.dart';
import 'package:butterfly/dialogs/new_notebook.dart';
import 'package:butterfly/models/cover.dart';
import 'package:butterfly/dialogs/paper.dart';
import 'package:butterfly/dialogs/tutorial.dart';
import 'package:butterfly/models/paper.dart';
import 'package:butterfly/api/file_system.dart';
import 'package:butterfly/services/drive_sync.dart';
import 'package:butterfly/services/favorites.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

Future<void> showWelcome(BuildContext context) async {
  final wantsTutorial = await openDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const WelcomeDialog(),
  );
  await Favorites.finishWelcome();
  if (wantsTutorial == true && context.mounted) await showTutorial(context);
}

/// The short introduction: everything can be picked by looking at it, takes
/// effect at once and can be changed again later.
class WelcomeDialog extends StatefulWidget {
  /// Tests run without a window whose frame could change its colour.
  @visibleForTesting
  static bool changesWindow = true;

  const WelcomeDialog({super.key});

  @override
  State<WelcomeDialog> createState() => _WelcomeDialogState();
}

class _WelcomeDialogState extends State<WelcomeDialog> {
  static const _titles = [
    'Willkommen bei Inkaro',
    'Mit welcher Hand schreibst du?',
    'Wie möchtest du schreiben?',
    'Dein Lieblingspapier',
    'Dein Titelblatt',
    'Überall dabei',
  ];
  static const _hints = [
    'Ein paar Fragen, dann ist alles so, wie du es magst. '
        'Wie soll es aussehen?',
    'Seitenleiste und Einstellungen liegen dann auf der Seite deiner '
        'Schreibhand, der Rest gehört dem Blatt.',
    'Auf dem Tablet kann der Finger blättern, während der Stift schreibt.',
    'Neue Notizbücher beginnen damit. Du kannst es jedes Mal ändern.',
    'Such dir Farbe und Muster aus.',
    'So sind deine Notizen gesichert und auf allen Geräten '
        'gleich. Das geht auch später.',
  ];
  int _step = 0;

  Favorites get _favorites => Favorites.current.value;

  Future<void> _save(Favorites value) async {
    setState(() => Favorites.current.value = value);
    await value.save();
  }

  Widget _choice(
    String label,
    IconData icon,
    bool selected,
    VoidCallback onTap, {
    String? hint,
  }) {
    final colors = ColorScheme.of(context);
    return Semantics(
      button: true,
      selected: selected,
      child: SizedBox(
        width: 210,
        height: 170,
        child: Material(
          color: selected ? colors.primaryContainer : colors.surfaceContainer,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(
              color: selected ? colors.primary : colors.outlineVariant,
              width: selected ? 3 : 1,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, size: 40),
                  const SizedBox(height: 12),
                  Text(label, textAlign: TextAlign.center),
                  if (hint != null)
                    Text(
                      hint,
                      textAlign: TextAlign.center,
                      style: TextTheme.of(context).bodySmall,
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _choices(List<Widget> children) => Center(
    child: Wrap(
      spacing: 16,
      runSpacing: 16,
      alignment: WrapAlignment.center,
      children: children,
    ),
  );

  Widget _look(ButterflySettings settings, SettingsCubit cubit) {
    Widget option(String label, IconData icon, ThemeMode mode) =>
        _choice(label, icon, settings.theme == mode, () {
          cubit.changeTheme(mode, WelcomeDialog.changesWindow ? context : null);
          final dark = switch (mode) {
            ThemeMode.dark => true,
            ThemeMode.light => false,
            ThemeMode.system =>
              MediaQuery.platformBrightnessOf(context) == Brightness.dark,
          };
          if (_favorites.paper.dark != dark) {
            _save(_favorites.copyWith(paper: _favorites.paper.toned(dark)));
          }
        });
    return ListView(
      children: [
        _choices([
          option('Dunkel', PhosphorIconsLight.moon, ThemeMode.dark),
          option('Hell', PhosphorIconsLight.sun, ThemeMode.light),
          option(
            'Wie das Gerät',
            PhosphorIconsLight.deviceTablet,
            ThemeMode.system,
          ),
        ]),
        const SizedBox(height: 24),
        SettingsLookPicker(state: settings),
      ],
    );
  }

  Widget _hand(ButterflySettings settings, SettingsCubit cubit) => _choices([
    _choice(
      'Links',
      PhosphorIconsLight.handPalm,
      settings.navigatorPosition == .left,
      () => cubit.changeNavigatorPosition(.left),
    ),
    _choice(
      'Rechts',
      PhosphorIconsLight.handPalm,
      settings.navigatorPosition == .right,
      () => cubit.changeNavigatorPosition(.right),
    ),
  ]);

  Widget _writing(ButterflySettings settings, SettingsCubit cubit) => ListView(
    children: [
      _choices([
        _choice(
          'Automatisch',
          PhosphorIconsLight.magicWand,
          settings.penOnlyInput == null,
          () => cubit.changePenOnlyInput(null),
          hint: 'Sobald ein Stift benutzt wird, blättert der Finger',
        ),
        _choice(
          'Nur mit Stift',
          PhosphorIconsLight.penNib,
          settings.penOnlyInput == true,
          () => cubit.changePenOnlyInput(true),
          hint: 'Der Finger verschiebt immer das Blatt',
        ),
        _choice(
          'Stift und Finger',
          PhosphorIconsLight.handPointing,
          settings.penOnlyInput == false,
          () => cubit.changePenOnlyInput(false),
          hint: 'Beide schreiben',
        ),
      ]),
      const SizedBox(height: 24),
      Text(
        'Was soll der Knopf am Stift tun, solange du ihn drückst?',
        style: TextTheme.of(context).titleMedium,
        textAlign: TextAlign.center,
      ),
      const SizedBox(height: 12),
      Wrap(
        alignment: WrapAlignment.center,
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final (label, icon, mapping) in _penButton)
            ChoiceChip(
              label: Text(label),
              avatar: Icon(icon, size: 18),
              showCheckmark: false,
              selected: settings.inputConfiguration.firstPenButton == mapping,
              onSelected: (_) => cubit.changeInputConfiguration(
                settings.inputConfiguration.copyWith(firstPenButton: mapping),
              ),
            ),
        ],
      ),
    ],
  );

  static const _penButton = [
    ('Radieren', PhosphorIconsLight.eraser, InputMappingDefault.firstPenButton),
    (
      'Markieren',
      PhosphorIconsLight.highlighter,
      InputMapping.preset(PackAssetLocation(kCorePackFileName, 'marker')),
    ),
    (
      'Laserpointer',
      PhosphorIconsLight.flashlight,
      InputMapping.preset(PackAssetLocation(kCorePackFileName, 'laser')),
    ),
    (
      'Auswählen',
      PhosphorIconsLight.lasso,
      InputMapping.preset(PackAssetLocation(kCorePackFileName, 'select-lasso')),
    ),
    (
      'Rückgängig',
      PhosphorIconsLight.arrowCounterClockwise,
      InputMapping.preset(PackAssetLocation(kCorePackFileName, 'undo')),
    ),
    (
      'Blatt verschieben',
      PhosphorIconsLight.hand,
      InputMapping(InputMapping.handToolValue),
    ),
  ];

  Widget _paper() {
    final dark = _favorites.paper.dark;
    return Column(
      children: [
        SegmentedButton(
          segments: const [
            ButtonSegment(value: true, label: Text('Dunkles Papier')),
            ButtonSegment(value: false, label: Text('Helles Papier')),
          ],
          selected: {dark},
          onSelectionChanged: (value) => _save(
            _favorites.copyWith(paper: _favorites.paper.toned(value.single)),
          ),
        ),
        const SizedBox(height: 16),
        Expanded(
          child: GridView.extent(
            maxCrossAxisExtent: 150,
            childAspectRatio: .62,
            crossAxisSpacing: 12,
            mainAxisSpacing: 12,
            children: [
              for (final paper in Paper.all.where((e) => e.dark == dark))
                PreviewTile(
                  label: paper.name.replaceFirst(RegExp(r' dunkel$'), ''),
                  selected: paper.name == _favorites.paper.name,
                  onTap: () => _save(_favorites.copyWith(paper: paper)),
                  landscape: paper.landscape,
                  child: PaperImage(paper),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _cover() => Column(
    children: [
      PaletteChips(
        selected: _favorites.palette,
        onSelected: (e) => _save(_favorites.copyWith(palette: e)),
      ),
      const SizedBox(height: 16),
      Expanded(
        child: GridView.extent(
          maxCrossAxisExtent: 150,
          childAspectRatio: .62,
          crossAxisSpacing: 12,
          mainAxisSpacing: 12,
          children: [
            for (final design in CoverDesign.values)
              PreviewTile(
                label: design.label,
                selected: design == _favorites.design,
                onTap: () => _save(_favorites.copyWith(design: () => design)),
                child: CoverImage(Cover(design, _favorites.palette)),
              ),
          ],
        ),
      ),
    ],
  );

  Widget _connect() => BlocBuilder<DriveSync, DriveState>(
    builder: (context, state) => Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(driveIcon(state), size: 64),
          const SizedBox(height: 12),
          Text(state.email ?? driveLabel(state)),
          const SizedBox(height: 20),
          FilledButton.icon(
            icon: const Icon(PhosphorIconsLight.plugsConnected),
            label: const Text('Speicher und Obsidian verbinden'),
            onPressed: () => openDialog<void>(
              context: context,
              builder: (_) => const ConnectionsDialog(),
            ),
          ),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final text = TextTheme.of(context);
    final cubit = context.read<SettingsCubit>();
    final last = _step == _titles.length - 1;
    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 820, maxHeight: 660),
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: BlocBuilder<SettingsCubit, ButterflySettings>(
            builder: (context, settings) => Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(_titles[_step], style: text.headlineMedium),
                const SizedBox(height: 8),
                Text(_hints[_step], style: text.bodyLarge),
                const SizedBox(height: 20),
                Expanded(
                  child: switch (_step) {
                    0 => _look(settings, cubit),
                    1 => _hand(settings, cubit),
                    2 => _writing(settings, cubit),
                    3 => _paper(),
                    4 => _cover(),
                    _ => _connect(),
                  },
                ),
                const SizedBox(height: 16),
                LinearProgressIndicator(value: (_step + 1) / _titles.length),
                const SizedBox(height: 16),
                Row(
                  children: [
                    TextButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('Überspringen'),
                    ),
                    Expanded(
                      child: Wrap(
                        alignment: WrapAlignment.end,
                        spacing: 8,
                        runSpacing: 4,
                        children: [
                          if (_step > 0)
                            TextButton(
                              onPressed: () => setState(() => _step--),
                              child: const Text('Zurück'),
                            ),
                          if (last)
                            OutlinedButton(
                              onPressed: () => Navigator.of(context).pop(true),
                              child: const Text('Tutorial ansehen'),
                            ),
                          FilledButton(
                            onPressed: () => last
                                ? Navigator.of(context).pop()
                                : setState(() => _step++),
                            child: Text(last ? 'Los geht’s' : 'Weiter'),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
