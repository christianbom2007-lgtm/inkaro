import 'dart:async';
import 'dart:typed_data';

import 'package:butterfly/actions/new.dart';
import 'package:butterfly/actions/settings.dart';
import 'package:butterfly/api/file_system.dart';
import 'package:butterfly/api/open.dart';
import 'package:butterfly/cubits/settings.dart';
import 'package:butterfly/dialogs/connections.dart';
import 'package:butterfly/dialogs/file_system/move.dart';
import 'package:butterfly/dialogs/new_notebook.dart';
import 'package:butterfly/main.dart';
import 'package:butterfly/models/defaults.dart';
import 'package:butterfly/models/paper.dart';
import 'package:butterfly/renderers/renderer.dart';
import 'package:butterfly/dialogs/welcome.dart';
import 'package:butterfly/services/drive_sync.dart';
import 'package:butterfly/services/favorites.dart';
import 'package:butterfly/services/import.dart';
import 'package:butterfly/services/logger.dart';
import 'package:butterfly/services/obsidian_sync.dart';
import 'package:butterfly/services/trash.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';
import 'package:lw_file_system/lw_file_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

enum NotesSection {
  all('Alle Notizen', PhosphorIconsLight.notebook),
  recent('Zuletzt bearbeitet', PhosphorIconsLight.clock),
  favorites('Favoriten', PhosphorIconsLight.star),
  unsorted('Ungeordnet', PhosphorIconsLight.tray),
  highlighted('Hervorgehoben', PhosphorIconsLight.highlighterCircle),
  tasks('Aufgaben', PhosphorIconsLight.checkSquare),
  folder('Ordner', PhosphorIconsLight.folder),
  stationery('Schreibwaren', PhosphorIconsLight.gridFour),
  trash('Papierkorb', PhosphorIconsLight.trash);

  final String label;
  final IconData icon;
  const NotesSection(this.label, this.icon);
}

typedef _Info = ({Uint8List? thumbnail, DateTime? updated, bool highlighted});

/// The start screen: sections and folders on the left, notes on the right.
class NotesHome extends StatefulWidget {
  final ExternalStorage? remote;
  const NotesHome({super.key, this.remote});

  @override
  State<NotesHome> createState() => NotesHomeState();
}

class NotesHomeState extends State<NotesHome> {
  late DocumentFileSystem _system;
  NotesSection _section = NotesSection.all;
  String _folder = '', _search = '';
  List<FileSystemFile<NoteFile>> _files = [];
  List<FileSystemDirectory<NoteFile>> _folders = [];
  List<TrashEntry> _trash = [];
  bool _loading = true;
  Object? _error;
  int _run = 0;
  late final StreamSubscription<void> _changes;

  /// By path and time of the last change, so every note is read once only.
  final _infos = <String, Future<_Info>>{};

  @override
  void initState() {
    super.initState();
    _changes = context.read<DriveSync>().filesChanged.listen((_) => reload());
    _connect();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (await Favorites.isWelcomeDone || !mounted) return;
      await showWelcome(context);
    });
  }

  @override
  void dispose() {
    _changes.cancel();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant NotesHome oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.remote != widget.remote) _connect();
  }

  void _connect() {
    _system = context.read<ButterflyFileSystem>().buildDocumentSystem(
      widget.remote,
    );
    _infos.clear();
    reload();
  }

  Future<void> reload() async {
    final run = ++_run;
    try {
      final root = await _system.getAsset(
        '',
        listLevel: allListLevel,
        readData: false,
      );
      final files = <FileSystemFile<NoteFile>>[];
      final folders = <FileSystemDirectory<NoteFile>>[];
      void collect(FileSystemDirectory<NoteFile> directory) {
        for (final asset in directory.assets) {
          if (asset is FileSystemDirectory<NoteFile>) {
            folders.add(asset);
            collect(asset);
          } else if (asset is FileSystemFile<NoteFile>) {
            files.add(asset);
          }
        }
      }

      if (root is FileSystemDirectory<NoteFile>) collect(root);
      if (!mounted || run != _run) return;
      folders.sort((a, b) => _compare(a.path, b.path));
      setState(() {
        _files = files;
        _folders = folders;
        _loading = false;
        _error = null;
      });
      await _loadTrash(run);
    } catch (error, stackTrace) {
      talker.error('Notizen konnten nicht gelesen werden', error, stackTrace);
      if (!mounted || run != _run) return;
      setState(() {
        _loading = false;
        _error = error;
      });
    }
  }

  /// Trouble with the trash must not hold up the notes.
  Future<void> _loadTrash(int run) async {
    var trash = <TrashEntry>[];
    if (widget.remote == null) {
      try {
        trash = await (await openNoteStore()).trashEntries();
      } catch (error, stackTrace) {
        talker.error('Papierkorb nicht lesbar', error, stackTrace);
        return;
      }
    }
    if (mounted && run == _run) setState(() => _trash = trash);
  }

  static int _compare(String a, String b) =>
      a.toLowerCase().compareTo(b.toLowerCase());

  static String _clean(String path) =>
      path.split('/').where((e) => e.isNotEmpty).join('/');

  static String _parent(String path) {
    final parts = _clean(path).split('/');
    return parts.sublist(0, parts.length - 1).join('/');
  }

  String _keyOf(FileSystemFile<NoteFile> file) =>
      '${file.path}@${file.lastModified?.microsecondsSinceEpoch}';

  Future<_Info> _infoOf(FileSystemFile<NoteFile> file) =>
      _infos.putIfAbsent(_keyOf(file), () async {
        const empty = (thumbnail: null, updated: null, highlighted: false);
        try {
          final asset = await _system.getAsset(file.path);
          if (asset is! FileSystemFile<NoteFile>) return empty;
          final data = asset.data == null
              ? null
              : displayConnectionNoteFile(widget.remote, asset.data!);
          if (data == null) return empty;
          final note = asset.data!.isEncrypted() ? null : asset.data!.load();
          return (
            thumbnail: data.getThumbnail(),
            updated: data.getMetadata()?.updatedAt,
            highlighted: (note?.getPages(true) ?? const <String>[]).any(
              (name) =>
                  note!
                      .getPage(name)
                      ?.content
                      .whereType<PenElement>()
                      .any((e) => PenRenderer(e).isHighlighter) ??
                  false,
            ),
          );
        } catch (error, stackTrace) {
          talker.error('${file.path} ist nicht lesbar', error, stackTrace);
          return empty;
        }
      });

  Future<void> _perform(Future<void> Function() action, String failure) async {
    try {
      await action();
    } catch (error, stackTrace) {
      talker.error(failure, error, stackTrace);
      _say('$failure. Einzelheiten stehen im Fehlerprotokoll.');
    }
    if (mounted) await reload();
  }

  void _say(String message, [SnackBarAction? action]) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(message), action: action, persist: false),
      );
  }

  Future<void> _delete(FileSystemEntity<NoteFile> entity) => _perform(() async {
    await trashAsset(_system, entity.path);
    _say(
      '„${entity.fileNameWithoutExtension}“ liegt im Papierkorb.',
      widget.remote != null
          ? null
          : SnackBarAction(
              label: 'Rückgängig',
              onPressed: () => _perform(() async {
                final store = await openNoteStore();
                final path = _clean(entity.path);
                final entry = (await store.trashEntries()).firstWhere(
                  (e) => e.path == path,
                );
                await store.restore(entry);
              }, 'Wiederherstellen ging nicht'),
            ),
    );
  }, 'Verschieben in den Papierkorb ging nicht');

  Future<String?> _askName(String title, [String initial = '']) =>
      showDialog<String>(
        context: context,
        builder: (context) => _NameDialog(title, initial),
      );

  Future<void> _rename(FileSystemEntity<NoteFile> entity) async {
    final name = await _askName('Umbenennen', entity.fileNameWithoutExtension);
    if (name == null || !mounted) return;
    final settings = context.read<SettingsCubit>();
    await _perform(
      () => renameDocumentAsset(_system, settings, entity, name),
      'Umbenennen ging nicht',
    );
  }

  Future<void> _move(FileSystemEntity<NoteFile> entity) async {
    await showDialog(
      context: context,
      builder: (_) => FileSystemAssetMoveDialog(
        assets: [entity.location],
        fileSystem: _system,
      ),
    );
    if (mounted) await reload();
  }

  Future<void> _createFolder([String parent = '']) async {
    final name = await _askName(
      parent.isEmpty ? 'Neuer Ordner' : 'Neuer Ordner in „$parent“',
    );
    if (name == null) return;
    final safe = name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '-');
    await _perform(
      () => _system.createDirectory(
        '/${[parent, safe].where((e) => e.isNotEmpty).join('/')}',
      ),
      'Der Ordner konnte nicht angelegt werden',
    );
  }

  String get _target => _section == NotesSection.folder ? _folder : '';

  Future<void> _import() => _perform(() async {
    final files = await pickImportFiles();
    for (final file in files) {
      final (bytes, extension, name) = await readImportFile(file);
      if (!mounted) return;
      final template = await DocumentDefaults.createPaperTemplate(
        Favorites.current.value.paper,
      );
      if (!mounted) return;
      final result =
          await ImportService(
            context,
            storage: widget.remote,
            path: _target,
            useDefaultStorage: false,
          ).load(
            data: bytes,
            type: extension == 'bin' ? '' : extension,
            document: template.createDocument(name: name),
            preserveEncrypted: true,
          );
      if (result == null) continue;
      final note = result.file ?? (await result.export()).toFile();
      await _system.createFileWithName(
        directory: _target,
        name: name,
        suffix: '.bfly',
        note,
      );
    }
  }, 'Der Import ging nicht');

  Future<void> _newNotebook([Paper? paper]) => _perform(
    () => showNewNotebookDialog(
      context,
      directory: _target,
      storage: widget.remote,
      paper: paper,
    ),
    'Das Notizbuch konnte nicht angelegt werden',
  );

  Future<void> _newWhiteboard() async {
    final template = await DocumentDefaults.createTemplate(
      backgrounds: [
        Background.texture(texture: PatternTemplate.dottedDark.create()),
      ],
    );
    if (!mounted) return;
    await openNewDocument(context, false, template: template, autoSave: false);
    if (mounted) await reload();
  }

  List<FileSystemFile<NoteFile>> get _visible {
    final starred = context.read<SettingsCubit>().state;
    final result = _files.where((file) {
      if (_search.isNotEmpty) {
        return _clean(file.path).toLowerCase().contains(_search.toLowerCase());
      }
      return switch (_section) {
        NotesSection.favorites => starred.isStarred(file.location),
        NotesSection.unsorted => _parent(file.path).isEmpty,
        NotesSection.folder => _parent(file.path) == _folder,
        _ => true,
      };
    }).toList();
    if (_section == NotesSection.folder) {
      result.sort((a, b) => _compare(a.fileName, b.fileName));
    } else {
      final old = DateTime(1970);
      result.sort(
        (a, b) => (b.lastModified ?? old).compareTo(a.lastModified ?? old),
      );
    }
    return _section == NotesSection.recent ? result.take(20).toList() : result;
  }

  void _show(NotesSection section, [String folder = '']) => setState(() {
    _section = section;
    _folder = folder;
  });

  Widget _entry(
    String label,
    IconData icon,
    bool selected,
    VoidCallback onTap, {
    int? count,
    double indent = 0,
    Widget? trailing,
  }) {
    final colors = ColorScheme.of(context);
    final color = selected ? colors.onPrimaryContainer : colors.onSurface;
    return Padding(
      padding: EdgeInsets.only(left: 12 + indent, right: 12, bottom: 2),
      child: Material(
        color: selected ? colors.primaryContainer : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            height: 46,
            child: Row(
              children: [
                const SizedBox(width: 12),
                Icon(icon, size: 22, color: color),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    label,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: color, fontSize: 15),
                  ),
                ),
                if (count != null)
                  Text('$count', style: TextStyle(color: color)),
                trailing ?? const SizedBox(width: 14),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _sidebar() {
    final colors = ColorScheme.of(context);
    final settings = context.read<SettingsCubit>().state;
    int? countOf(NotesSection section) => switch (section) {
      NotesSection.all => _files.length,
      NotesSection.favorites =>
        _files.where((e) => settings.isStarred(e.location)).length,
      NotesSection.unsorted =>
        _files.where((e) => _parent(e.path).isEmpty).length,
      NotesSection.trash => _trash.length,
      _ => null,
    };
    Widget section(NotesSection section) => _entry(
      section.label,
      section.icon,
      _section == section,
      () => _show(section),
      count: countOf(section),
    );
    // Material instead of a plain colour, so that touches are visible on it.
    return Material(
      color: colors.surfaceContainerLow,
      child: SizedBox(
        width: 276,
        child: SafeArea(
          right: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 12, 12),
                child: Row(
                  children: [
                    Image.asset(logoAsset, width: 36, height: 36),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        shortApplicationName,
                        style: TextTheme.of(context).headlineSmall,
                      ),
                    ),
                    IconButton(
                      icon: const Icon(PhosphorIconsLight.magicWand),
                      tooltip: 'Einführung',
                      onPressed: () => showWelcome(context),
                    ),
                    IconButton(
                      icon: const Icon(PhosphorIconsLight.gear),
                      tooltip: 'Einstellungen',
                      onPressed: () => openSettings(context),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: ListView(
                  children: [
                    section(NotesSection.all),
                    section(NotesSection.recent),
                    section(NotesSection.favorites),
                    section(NotesSection.unsorted),
                    section(NotesSection.highlighted),
                    if (ObsidianSync.isAvailable)
                      BlocBuilder<ObsidianSync, ObsidianState>(
                        builder: (_, state) => state.path == null
                            ? const SizedBox.shrink()
                            : _entry(
                                NotesSection.tasks.label,
                                NotesSection.tasks.icon,
                                _section == NotesSection.tasks,
                                () => _show(NotesSection.tasks),
                                count: state.tasks.length,
                              ),
                      ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(26, 10, 12, 0),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Ordner',
                              style: TextStyle(color: colors.onSurfaceVariant),
                            ),
                          ),
                          IconButton(
                            icon: const Icon(PhosphorIconsLight.folderPlus),
                            tooltip: 'Neuer Ordner',
                            onPressed: _createFolder,
                          ),
                        ],
                      ),
                    ),
                    for (final folder in _folders)
                      _entry(
                        folder.fileName,
                        PhosphorIconsLight.folder,
                        _section == NotesSection.folder &&
                            _folder == _clean(folder.path),
                        () => _show(NotesSection.folder, _clean(folder.path)),
                        indent:
                            (_clean(folder.path).split('/').length - 1).clamp(
                              0,
                              6,
                            ) *
                            16.0,
                        trailing: _EntityMenu(
                          onNewFolder: () => _createFolder(_clean(folder.path)),
                          onRename: () => _rename(folder),
                          onMove: () => _move(folder),
                          onDelete: () async {
                            await _delete(folder);
                            if (!mounted) return;
                            if (_folder == _clean(folder.path)) {
                              _show(NotesSection.all);
                            }
                          },
                        ),
                      ),
                    const Divider(indent: 24, endIndent: 24, height: 24),
                    section(NotesSection.stationery),
                    section(NotesSection.trash),
                    const SizedBox(height: 12),
                  ],
                ),
              ),
              BlocBuilder<DriveSync, DriveState>(
                builder: (context, state) => ListTile(
                  contentPadding: const EdgeInsets.only(left: 24, right: 8),
                  leading: Icon(driveIcon(state)),
                  title: Text(
                    driveLabel(state),
                    style: const TextStyle(fontSize: 14),
                  ),
                  trailing: state.status == DriveStatus.signedOut
                      ? null
                      : IconButton(
                          icon: const Icon(PhosphorIconsLight.arrowsClockwise),
                          tooltip: 'Jetzt abgleichen',
                          onPressed: state.status == DriveStatus.syncing
                              ? null
                              : context.read<DriveSync>().syncNow,
                        ),
                  onTap: () => showDialog(
                    context: context,
                    builder: (_) => const ConnectionsDialog(),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _grid(List<Widget> children, {double ratio = .62}) => GridView.builder(
    padding: const EdgeInsets.fromLTRB(28, 8, 28, 28),
    gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
      maxCrossAxisExtent: 210,
      mainAxisSpacing: 24,
      crossAxisSpacing: 24,
      childAspectRatio: ratio,
    ),
    itemCount: children.length,
    itemBuilder: (_, index) => children[index],
  );

  Widget _empty(IconData icon, String message) => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 48, color: ColorScheme.of(context).onSurfaceVariant),
        const SizedBox(height: 12),
        Text(message, textAlign: TextAlign.center),
      ],
    ),
  );

  Widget _card(FileSystemFile<NoteFile> file) {
    final settings = context.read<SettingsCubit>();
    return _NoteCard(
      key: ValueKey(_keyOf(file)),
      name: file.fileNameWithoutExtension,
      folder: _section == NotesSection.folder ? '' : _parent(file.path),
      changed: file.lastModified,
      info: _infoOf(file),
      starred: settings.state.isStarred(file.location),
      onTap: () async {
        await openFile(context, false, file.location);
        if (mounted) await reload();
      },
      menu: _EntityMenu(
        starred: settings.state.isStarred(file.location),
        onStar: () async {
          await settings.toggleStarred(file.location);
          if (mounted) setState(() {});
        },
        onRename: () => _rename(file),
        onMove: () => _move(file),
        onDelete: () => _delete(file),
      ),
    );
  }

  Widget _notes() {
    final files = _visible;
    if (_section == NotesSection.highlighted && _search.isEmpty) {
      return FutureBuilder(
        future: Future.wait([for (final file in files) _infoOf(file)]),
        builder: (context, snapshot) {
          final infos = snapshot.data;
          if (infos == null || infos.length != files.length) {
            return const Center(child: CircularProgressIndicator());
          }
          final marked = [
            for (final (index, file) in files.indexed)
              if (infos[index].highlighted) _card(file),
          ];
          return marked.isEmpty
              ? _empty(
                  PhosphorIconsLight.highlighterCircle,
                  'Notizen, in denen du etwas mit dem Marker\n'
                  'hervorhebst, erscheinen hier.',
                )
              : _grid(marked);
        },
      );
    }
    if (files.isEmpty) {
      return _empty(
        PhosphorIconsLight.notebook,
        _search.isNotEmpty
            ? 'Nichts gefunden.'
            : 'Hier ist noch nichts. Lege oben ein Notizbuch an.',
      );
    }
    return _grid([for (final file in files) _card(file)]);
  }

  Widget _stationery() => _grid([
    for (final paper in [
      ...Paper.all.where((e) => e.dark),
      ...Paper.all.where((e) => !e.dark),
    ])
      _PaperCard(paper, onTap: () => _newNotebook(paper)),
  ]);

  Widget _trashList() {
    if (_trash.isEmpty) {
      return _empty(PhosphorIconsLight.trash, 'Der Papierkorb ist leer.');
    }
    return ListView(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      children: [
        for (final entry in _trash)
          ListTile(
            leading: Icon(
              entry.isFolder
                  ? PhosphorIconsLight.folder
                  : PhosphorIconsLight.notebook,
            ),
            title: Text(entry.path.replaceFirst(RegExp(r'\.bfly$'), '')),
            subtitle: Text('Gelöscht am ${_date(entry.deleted)}'),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                FilledButton.tonal(
                  onPressed: () => _perform(() async {
                    await (await openNoteStore()).restore(entry);
                  }, 'Wiederherstellen ging nicht'),
                  child: const Text('Wiederherstellen'),
                ),
                IconButton(
                  icon: const Icon(PhosphorIconsLight.x),
                  tooltip: 'Endgültig löschen',
                  onPressed: () => _deleteForever(entry),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Future<void> _deleteForever(TrashEntry entry) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Endgültig löschen?'),
        content: Text('„${entry.path}“ lässt sich danach nicht zurückholen.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Behalten'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Endgültig löschen'),
          ),
        ],
      ),
    );
    if (sure != true) return;
    await _perform(() async {
      await (await openNoteStore()).deleteForever(entry);
    }, 'Löschen ging nicht');
  }

  @override
  Widget build(BuildContext context) {
    final title = _section == NotesSection.folder
        ? _folder.replaceAll('/', ' › ')
        : _section.label;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _sidebar(),
        Expanded(
          child: SafeArea(
            left: false,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(28, 18, 28, 12),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          title,
                          overflow: TextOverflow.ellipsis,
                          style: TextTheme.of(context).headlineMedium,
                        ),
                      ),
                      SizedBox(
                        width: 200,
                        child: TextField(
                          decoration: const InputDecoration(
                            hintText: 'Suchen',
                            isDense: true,
                            prefixIcon: Icon(
                              PhosphorIconsLight.magnifyingGlass,
                            ),
                          ),
                          onChanged: (value) =>
                              setState(() => _search = value.trim()),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(PhosphorIconsLight.arrowClockwise),
                        tooltip: 'Aktualisieren',
                        onPressed: reload,
                      ),
                      IconButton(
                        icon: const Icon(PhosphorIconsLight.downloadSimple),
                        tooltip: 'Dateien importieren',
                        onPressed: _import,
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton.icon(
                        onPressed: _newWhiteboard,
                        icon: const Icon(PhosphorIconsLight.graph),
                        label: const Text('Whiteboard'),
                      ),
                      const SizedBox(width: 8),
                      FilledButton.icon(
                        onPressed: _newNotebook,
                        icon: const Icon(PhosphorIconsLight.plus),
                        label: const Text('Notizbuch'),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: _loading
                      ? const Center(child: CircularProgressIndicator())
                      : _error != null
                      ? _empty(
                          PhosphorIconsLight.warning,
                          'Die Notizen konnten nicht gelesen werden.\n$_error',
                        )
                      : _search.isNotEmpty
                      ? _notes()
                      : switch (_section) {
                          NotesSection.trash => _trashList(),
                          NotesSection.tasks => const _TaskList(),
                          NotesSection.stationery => _stationery(),
                          _ => _notes(),
                        },
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _TaskList extends StatelessWidget {
  const _TaskList();

  @override
  Widget build(BuildContext context) =>
      BlocBuilder<ObsidianSync, ObsidianState>(
        builder: (context, state) {
          if (state.tasks.isEmpty) {
            return const Center(child: Text('Keine offenen Aufgaben.'));
          }
          return ListView.builder(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            itemCount: state.tasks.length,
            itemBuilder: (context, index) {
              final task = state.tasks[index];
              return CheckboxListTile(
                controlAffinity: ListTileControlAffinity.leading,
                value: false,
                title: Text(task.text),
                subtitle: Text(task.file.replaceFirst(RegExp(r'\.md$'), '')),
                onChanged: (_) async {
                  final messenger = ScaffoldMessenger.of(context);
                  if (await context.read<ObsidianSync>().complete(task)) return;
                  messenger.showSnackBar(
                    const SnackBar(
                      content: Text(
                        'Die Aufgabe hat sich in Obsidian geändert.',
                      ),
                    ),
                  );
                },
              );
            },
          );
        },
      );
}

String _date(DateTime time) =>
    DateFormat('d.M.y, HH:mm').format(time.toLocal());

class _EntityMenu extends StatelessWidget {
  final VoidCallback onRename, onMove, onDelete;
  final VoidCallback? onStar, onNewFolder;
  final bool starred;
  const _EntityMenu({
    required this.onRename,
    required this.onMove,
    required this.onDelete,
    this.onStar,
    this.onNewFolder,
    this.starred = false,
  });

  @override
  Widget build(BuildContext context) => PopupMenuButton<VoidCallback>(
    tooltip: 'Mehr',
    icon: const Icon(PhosphorIconsLight.dotsThreeVertical, size: 20),
    onSelected: (action) => action(),
    itemBuilder: (_) => [
      if (onNewFolder != null)
        PopupMenuItem(value: onNewFolder, child: const Text('Unterordner')),
      if (onStar != null)
        PopupMenuItem(
          value: onStar,
          child: Text(starred ? 'Kein Favorit mehr' : 'Zu den Favoriten'),
        ),
      PopupMenuItem(value: onRename, child: const Text('Umbenennen')),
      PopupMenuItem(value: onMove, child: const Text('Verschieben')),
      PopupMenuItem(value: onDelete, child: const Text('In den Papierkorb')),
    ],
  );
}

class _NoteCard extends StatelessWidget {
  final String name, folder;
  final DateTime? changed;
  final Future<_Info> info;
  final bool starred;
  final VoidCallback onTap;
  final Widget menu;
  const _NoteCard({
    super.key,
    required this.name,
    required this.folder,
    required this.changed,
    required this.info,
    required this.starred,
    required this.onTap,
    required this.menu,
  });

  @override
  Widget build(BuildContext context) {
    final colors = ColorScheme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: Material(
            color: colors.surfaceContainerHigh,
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
              side: BorderSide(color: colors.outlineVariant),
            ),
            child: Stack(
              fit: StackFit.expand,
              children: [
                FutureBuilder(
                  future: info,
                  builder: (context, snapshot) {
                    final image = snapshot.data?.thumbnail;
                    if (image == null || image.isEmpty) {
                      return const SizedBox.expand();
                    }
                    return Image.memory(
                      image,
                      fit: BoxFit.cover,
                      gaplessPlayback: true,
                      errorBuilder: (_, _, _) => const SizedBox.expand(),
                    );
                  },
                ),
                if (starred)
                  Positioned(
                    top: 8,
                    right: 8,
                    child: Icon(PhosphorIconsFill.star, color: colors.primary),
                  ),
                Material(
                  type: MaterialType.transparency,
                  child: InkWell(onTap: onTap),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextTheme.of(context).titleSmall,
                  ),
                  Text(
                    [
                      if (folder.isNotEmpty) folder,
                      if (changed != null) _date(changed!),
                    ].join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            menu,
          ],
        ),
      ],
    );
  }
}

class _PaperCard extends StatelessWidget {
  final Paper paper;
  final VoidCallback onTap;
  const _PaperCard(this.paper, {required this.onTap});

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Expanded(
        child: Material(
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
            side: BorderSide(color: ColorScheme.of(context).outlineVariant),
          ),
          child: Stack(
            fit: StackFit.expand,
            children: [
              FutureBuilder(
                future: paper.toImage(),
                builder: (_, snapshot) => snapshot.data == null
                    ? const SizedBox.expand()
                    : Image.memory(snapshot.data!, fit: BoxFit.contain),
              ),
              Material(
                type: MaterialType.transparency,
                child: InkWell(onTap: onTap),
              ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 8),
      Text(paper.name, maxLines: 2, overflow: TextOverflow.ellipsis),
    ],
  );
}

class _NameDialog extends StatefulWidget {
  final String title, initial;
  const _NameDialog(this.title, this.initial);

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final _controller = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _controller.text.trim();
    if (name.isEmpty) return;
    Navigator.pop(context, name);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: TextField(
      controller: _controller,
      autofocus: true,
      decoration: const InputDecoration(labelText: 'Name'),
      onSubmitted: (_) => _submit(),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Abbrechen'),
      ),
      FilledButton(onPressed: _submit, child: const Text('Speichern')),
    ],
  );
}
