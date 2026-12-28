import 'package:butterfly/models/edition.dart';
import 'package:butterfly/services/google_calendar.dart';
import 'package:butterfly/services/other_calendars.dart';
import 'package:butterfly/services/weather.dart';
import 'package:butterfly/services/card_index.dart';
import 'package:butterfly/dialogs/paper.dart';
import 'package:butterfly/dialogs/cover.dart';
import 'package:butterfly/services/note_cover.dart';
import 'package:butterfly/widgets/feel.dart';

import 'dart:async';
import 'dart:math' as math;

import 'package:butterfly/services/page_code.dart';
import 'package:butterfly/views/page_code.dart';
import 'package:butterfly/views/scanner.dart';
import 'package:butterfly/widgets/look.dart';
import 'package:butterfly/actions/shortcuts.dart';
import 'package:butterfly/api/file_system.dart';
import 'package:butterfly/api/open.dart';
import 'package:butterfly/cubits/settings.dart';
import 'package:butterfly/dialogs/connections.dart';
import 'package:butterfly/dialogs/choose_notebook.dart';
import 'package:butterfly/dialogs/file_system/move.dart';
import 'package:butterfly/dialogs/learn_notes.dart';
import 'package:butterfly/dialogs/new_notebook.dart';
import 'package:butterfly/dialogs/quick_note.dart';
import 'package:butterfly/dialogs/shortcuts.dart';
import 'package:butterfly/helpers/device_role.dart';
import 'package:butterfly/dialogs/versions.dart';
import 'package:butterfly/main.dart';
import 'package:butterfly/models/defaults.dart';
import 'package:butterfly/models/paper.dart';
import 'package:butterfly/renderers/renderer.dart';
import 'package:butterfly/dialogs/tutorial.dart';
import 'package:butterfly/dialogs/welcome.dart';
import 'package:butterfly/services/day_page.dart';
import 'package:butterfly/services/drive_sync.dart';
import 'package:butterfly/services/note_index.dart';
import 'package:butterfly/services/note_map.dart';
import 'package:butterfly/views/home/found.dart';
import 'package:butterfly/views/home/note_map.dart';
import 'package:butterfly/views/main.dart';
import 'package:butterfly/services/favorites.dart';
import 'package:butterfly/services/import.dart';
import 'package:butterfly/services/logger.dart';
import 'package:butterfly/services/google_tasks.dart';
import 'package:butterfly/services/day_log.dart';
import 'package:butterfly/services/own_events.dart';
import 'package:butterfly/services/own_tasks.dart';
import 'package:butterfly/views/home/calendar.dart';
import 'package:butterfly/services/page_effects.dart';
import 'package:butterfly/services/obsidian_sync.dart';
import 'package:butterfly/services/quick_note.dart';
import 'package:butterfly/views/home/learn.dart';
import 'package:butterfly/views/reader.dart';
import 'package:butterfly/views/home/day.dart';
import 'package:butterfly/views/home/fan.dart';
import 'package:butterfly/views/home/shelf.dart';
import 'package:butterfly/views/home/tasks.dart';
import 'package:butterfly/dialogs/share_link.dart';
import 'package:butterfly/services/note_shares.dart';
import 'package:butterfly/services/trash.dart';
import 'package:butterfly/widgets/app_style.dart';
import 'package:butterfly/widgets/motion.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:flutter/foundation.dart' show compute, kIsWeb, mapEquals;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:lw_file_system/lw_file_system.dart';
import 'package:lw_sysapi/lw_sysapi.dart';
import 'package:material_ui/material_ui.dart';
import 'package:butterfly/dialogs/folder_look.dart';
import 'package:butterfly/dialogs/sidebar.dart';
import 'package:butterfly/dialogs/tags.dart';
import 'package:butterfly/models/kit.dart';
import 'package:butterfly/models/order.dart';
import 'package:butterfly/models/time_groups.dart';
import 'package:butterfly/services/folder_looks.dart';
import 'package:butterfly/services/tags.dart';
import 'package:butterfly/services/worlds.dart';
import 'package:butterfly/views/note_links.dart';
import 'package:butterfly/views/home/leaves.dart';
import 'package:butterfly/widgets/symbol.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:synchronized/synchronized.dart';

part 'phone.dart';

enum NotesSection {
  day('Tagesseite', PhosphorIconsLight.sunHorizon),
  all('Alle Notizen', PhosphorIconsLight.notebook),
  recent('Zuletzt bearbeitet', PhosphorIconsLight.clock),
  favorites('Favoriten', PhosphorIconsLight.heart),
  unsorted('Ungeordnet', PhosphorIconsLight.tray),
  highlighted('Hervorgehoben', PhosphorIconsLight.highlighterCircle),
  tasks('Aufgaben', PhosphorIconsLight.checkSquare),
  calendar('Kalender', PhosphorIconsLight.calendarBlank),
  map('Landkarte', PhosphorIconsLight.planet),
  folder('Ordner', PhosphorIconsLight.folder),
  stationery('Schreibwaren', PhosphorIconsLight.gridFour),
  trash('Papierkorb', PhosphorIconsLight.trash);

  final String label;
  final IconData icon;
  const NotesSection(this.label, this.icon);

  /// Whether it shows notebooks and nothing else.
  bool get hasBooks =>
      const {all, recent, favorites, unsorted, folder}.contains(this);

  bool get inEdition => switch (this) {
    tasks => AppPart.tasks.inEdition,
    calendar => AppPart.calendar.inEdition,
    map => AppPart.map.inEdition,
    _ => true,
  };

  /// Where the app can begin.
  static final starts = [
    for (final section in const [all, day, recent, favorites, tasks, calendar])
      if (section.inEdition) section,
  ];

  static NotesSection atStart(ButterflySettings settings) =>
      starts.firstWhere((e) => settings.hasFlag(e._flag), orElse: () => all);

  /// What can be ordered in the sidebar. The folders, the papers and the trash
  /// always stand below.
  static const _movable = [
    day,
    all,
    recent,
    favorites,
    unsorted,
    highlighted,
    tasks,
    calendar,
    map,
  ];

  /// The order of the sidebar and what is seen of it. A section that came with
  /// a newer version stands at the end.
  static List<(NotesSection, bool)> plan(Kit kit) => orderOf(
    kit.sections,
    [..._movable.where((e) => e.inEdition)],
    always: const {all},
    hiddenAtFirst: const {recent, unsorted, highlighted},
  );

  String get _flag => 'start_$name';

  Map<String, bool> choose() => {
    for (final section in starts)
      section._flag: section == this && section != all,
  };
}

typedef _Info = ({
  Uint8List? thumbnail,
  DateTime? updated,
  int pages,
  Color? edge,
});

const _Info _noInfo = (thumbnail: null, updated: null, pages: 1, edge: null);

/// Thick notebooks are read in the background, so that the start page never
/// stands still.
Future<T> _aside<T>(
  (Uint8List bytes, String? password) note,
  T Function((Uint8List, String?)) read,
) async => note.$1.length < 500000 ? read(note) : await compute(read, note);

_Info? _readInfo((Uint8List, String?) note) {
  final (bytes, password) = note;
  final data = NoteFile(bytes).display(password: password);
  return data == null
      ? null
      : (
          thumbnail: data.getThumbnail(),
          updated: data.getMetadata()?.updatedAt,
          pages: data.getAssets('$kPagesArchiveDirectory/').length,
          edge: null,
        );
}

bool _readHighlighted((Uint8List, String?) input) {
  final file = NoteFile(input.$1);
  final note = file.isEncrypted() ? null : file.load();
  return (note?.getPages(true) ?? const <String>[]).any(
    (name) =>
        note!
            .getPage(name)
            ?.content
            .whereType<PenElement>()
            .any((e) => PenRenderer(e).isHighlighter) ??
        false,
  );
}

/// The start screen: sections and folders on the left, notes on the right.
class NotesHome extends StatefulWidget {
  final ExternalStorage? remote;
  const NotesHome({super.key, this.remote});

  @override
  State<NotesHome> createState() => NotesHomeState();
}

class NotesHomeState extends State<NotesHome> {
  late DocumentFileSystem _system;

  /// Only the start of the app leads to the chosen section. Coming back from a
  /// notebook does not.
  static bool _started = false;

  /// Where a widget on the home screen wants to go.
  static final wanted = ValueNotifier<String?>(null);
  NotesSection _section = NotesSection.all;

  /// What lies over the section on a phone.
  _PhoneTab? _tab;
  bool _phone = false;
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
  final _highlighted = <String, Future<bool>>{};
  final _starOf = <String, Future<NoteStar>>{};
  final _cardIndex = CardIndex();
  final _index = NoteIndex();
  static final _noneLearned = Future.value(const <LearnedNote>[]);
  List<FileSystemFile<NoteFile>>? _learnedFiles;
  Future<List<LearnedNote>> _learned = _noneLearned;
  List<FileSystemFile<NoteFile>>? _sheetFiles;
  Future<Set<String>> _sheets = Future.value(const {});
  List<FileSystemFile<NoteFile>>? _starFiles;
  Future<List<NoteStar>> _stars = Future.value(const []);

  /// One notebook at a time. Several thick ones at once would fill the memory.
  final _reading = Lock();

  /// What is chosen to be moved or thrown away together, by path.
  final _picked = <String>{};
  String? _pickedLast;

  /// The one that the keyboard stands on.
  FileSystemFile<NoteFile>? _focused;
  final _find = ValueNotifier(0);
  ModalRoute<void>? _route;

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onKey);
    if (!_started) {
      _started = true;
      _section = NotesSection.atStart(context.read<SettingsCubit>().state);
    }
    wanted.addListener(_goWanted);
    _changes = context.read<DriveSync>().filesChanged.listen((_) => reload());
    _connect();
    unawaited(BookUse.load());
    unawaited(_loadRefused());
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!await Favorites.isWelcomeDone && mounted) await showWelcome(context);
      _goWanted();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _route = ModalRoute.of(context);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    wanted.removeListener(_goWanted);
    scheduleMicrotask(() => Worlds.folder.value = null);
    _find.dispose();
    _index.dispose();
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
    _highlighted.clear();
    _starOf.clear();
    reload();
  }

  /// The files and what the day page and the calendar show.
  void _reloadAll() {
    unawaited(reload());
    unawaited(context.read<Weather>().refresh());
    unawaited(context.read<GoogleCalendar>().refresh());
    unawaited(context.read<OtherCalendars>().refresh());
  }

  Future<void> reload() async {
    final run = ++_run;
    try {
      final root = await _system.getAsset(
        '',
        listLevel: allListLevel,
        readData: false,
      );
      var files = <FileSystemFile<NoteFile>>[];
      final folders = <FileSystemDirectory<NoteFile>>[];
      void collect(FileSystemDirectory<NoteFile> directory) {
        for (final asset in directory.assets) {
          if (asset is FileSystemDirectory<NoteFile>) {
            folders.add(asset);
            collect(asset);
          } else if (asset is FileSystemFile<NoteFile> &&
              !OwnEvents.isOurFile(asset.path) &&
              !DayLog.isOurFile(asset.path)) {
            files.add(asset);
          }
        }
      }

      if (root is FileSystemDirectory<NoteFile>) collect(root);
      files = await withDiskDates(files);
      if (!mounted || run != _run) return;
      folders.sort((a, b) => _compare(a.path, b.path));
      setState(() {
        _files = files;
        _picked.retainAll(files.map((e) => e.path));
        _folders = folders;
        _loading = false;
        _error = null;
        if (_search.isNotEmpty) unawaited(_readTags());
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

  Future<T> _read<T>(
    FileSystemFile<NoteFile> file,
    T empty,
    Future<T?> Function(NoteFile note) read,
  ) => _reading.synchronized(() async {
    if (!mounted) return empty;
    try {
      final asset = await _system.getAsset(file.path);
      final note = asset is FileSystemFile<NoteFile> ? asset.data : null;
      return note == null ? empty : await read(note) ?? empty;
    } catch (error, stackTrace) {
      talker.error('${file.path} ist nicht lesbar', error, stackTrace);
      return empty;
    }
  });

  Future<_Info> _infoOf(FileSystemFile<NoteFile> file) =>
      _infos.putIfAbsent(_keyOf(file), () {
        final remote = widget.remote;
        return _read<_Info>(file, _noInfo, (note) async {
          final info = await _aside((
            note.data,
            connectionNotePassword(remote, note),
          ), _readInfo);
          final picture = info?.thumbnail;
          if (info == null || picture == null || picture.isEmpty) return info;
          return (
            thumbnail: picture,
            updated: info.updated,
            pages: info.pages,
            edge: await edgeColor(picture),
          );
        });
      });

  Future<bool> _isHighlighted(FileSystemFile<NoteFile> file) =>
      _highlighted.putIfAbsent(
        _keyOf(file),
        () => _read(
          file,
          false,
          (note) => _aside((note.data, null), _readHighlighted),
        ),
      );

  /// Read once. What did not change since then stays known.
  Future<List<NoteStar>> _readStars() {
    if (!identical(_starFiles, _files)) {
      _starFiles = _files;
      _stars = Future.wait([
        for (final file in _files)
          _starOf.putIfAbsent(
            _keyOf(file),
            () => _read(
              file,
              NoteStar(path: _clean(file.path)),
              (note) => note.data.length < 500000
                  ? Future.value(readStar((_clean(file.path), note.data)))
                  : compute(readStar, (_clean(file.path), note.data)),
            ),
          ),
      ]);
    }
    return _stars;
  }

  /// The tags of each notebook, as soon as somebody searches.
  Map<String, List<String>> _tags = const {};

  void _searchFor(String value) {
    setState(() => _search = value);
    if (value.isNotEmpty) unawaited(_readTags());
  }

  Future<void> _readTags() async {
    final reading = _readStars();
    final stars = await reading;
    if (!mounted || !identical(reading, _stars)) return;
    final tags = {
      for (final star in stars)
        if (star.tags.isNotEmpty) star.path: star.tags,
    };
    if (!mapEquals(tags, _tags)) setState(() => _tags = tags);
  }

  /// The notebooks with cards. Those on a server are left alone, reading them
  /// all would take long.
  Future<List<LearnedNote>> _readLearned() {
    if (widget.remote != null) return _noneLearned;
    if (!identical(_learnedFiles, _files)) {
      _learnedFiles = _files;
      final files = {for (final file in _files) file.path: file};
      _learned = _cardIndex.read(
        [for (final e in _files) (path: e.path, version: _keyOf(e))],
        (path) => _read(
          files[path]!,
          const <int>[],
          (note) => _aside((note.data, null), readDueDays),
        ),
      );
    }
    return _learned;
  }

  bool get _showsDiary =>
      DayPart.plan(context.read<SettingsCubit>().state.kit)
          .any((e) => e.$1 == DayPart.diary && e.$2);

  /// Which days have a page of their own.
  Future<Set<String>> _readSheets() {
    if (!identical(_sheetFiles, _files)) {
      _sheetFiles = _files;
      final file = _files
          .where((e) => _clean(e.path) == '$dayNote.bfly')
          .firstOrNull;
      _sheets = file == null
          ? Future.value(const {})
          : _read(
              file,
              const <String>{},
              (note) async => {...?note.load()?.getPages()},
            );
    }
    return _sheets;
  }

  Future<void> _openOldSheet(DateTime day) => _perform(() async {
    ProjectPage.openAt('$dayNote.bfly', dayName(day));
    await openFile(
      context,
      false,
      AssetLocation(
        remote: widget.remote?.identifier ?? '',
        path: '$dayNote.bfly',
      ),
    );
  }, 'Die Seite konnte nicht geöffnet werden');

  /// Finds the page again that a sheet of paper was printed from.
  Future<void> _openPrinted() async {
    final code = await Navigator.of(context).push<PageCode>(
      MaterialPageRoute(builder: (_) => const ScannerPage(codeOnly: true)),
    );
    if (code == null || !mounted) return;
    await _perform(() async {
      if (!await openPageCode(context, code)) {
        _say('Das Notizbuch „${code.name}“ ist nicht auf diesem Gerät.');
      }
    }, 'Die Seite ließ sich nicht öffnen');
  }

  /// The sheet for today, with everything that is still to be done.
  Future<void> _openDayPage() => _perform(() async {
    final tasks = <DayTask>[
      for (final task in context.read<OwnTasks>().state.open)
        (title: task.title, due: task.due),
      for (final task in context.read<GoogleTasks>().state.tasks)
        (title: task.title, due: task.due),
      for (final task in context.read<ObsidianSync>().state.tasks)
        obsidianTask(task.text),
    ];
    final target = await prepareDayPage(
      _system,
      DateTime.now(),
      tasks,
      paper: Favorites.current.value.paper,
    );
    if (!mounted) return;
    ProjectPage.openAt(target.path, target.page);
    await openFile(
      context,
      false,
      AssetLocation(remote: widget.remote?.identifier ?? '', path: target.path),
    );
  }, 'Die Tagesseite konnte nicht angelegt werden');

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

  Future<void> _delete(FileSystemEntity<NoteFile> entity) =>
      _deleteAll([entity]);

  Future<void> _deleteAll(
    List<FileSystemEntity<NoteFile>> entities,
  ) => _perform(() async {
    for (final entity in entities) {
      await trashAsset(_system, entity.path);
    }
    final shared = widget.remote != null || !mounted
        ? 0
        : context.read<NoteShares>().countIn(entities.map((e) => e.path));
    _say(
      '${entities.length == 1 ? '„${entities.first.fileNameWithoutExtension}“ liegt im Papierkorb.' : '${entities.length} Notizbücher liegen im Papierkorb.'}'
      // Taking it back would need a new link, so nobody ends it unasked.
      '${shared == 0 ? '' : ' Geteilte Links bleiben offen, bis du sie unter „Abgleich und Verbindungen“ beendest.'}',
      widget.remote != null
          ? null
          : SnackBarAction(
              label: 'Rückgängig',
              onPressed: () => _perform(() async {
                final store = await openNoteStore();
                final trash = await store.trashEntries();
                for (final entity in entities) {
                  final path = _clean(entity.path);
                  await store.restore(trash.firstWhere((e) => e.path == path));
                }
              }, 'Wiederherstellen ging nicht'),
            ),
    );
  }, 'Verschieben in den Papierkorb ging nicht');

  Future<String?> _askName(String title, [String initial = '']) =>
      openDialog<String>(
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

  Future<void> _chooseCover(FileSystemFile<NoteFile> file) =>
      _perform(() async {
        final asset = await _system.getAsset(file.path);
        final note = asset is FileSystemFile<NoteFile> ? asset.data : null;
        if (!mounted) return;
        if (note == null || note.isEncrypted()) {
          return _say(
            'Dieses Notizbuch ist geschützt. Öffne es und wähle das '
            'Titelblatt dort.',
          );
        }
        final data = note.load();
        if (data == null) throw StateError('${file.path} ist nicht lesbar');
        final chosen = await showCoverDialog(context, data);
        if (chosen == null) return;
        await _system.updateFile(
          file.path,
          setCover(data, chosen.$1, chosen.$2).toFile(),
        );
      }, 'Das Titelblatt ließ sich nicht ändern');

  /// Changes what a notebook knows about itself, not its pages.
  Future<void> _changeExtra(
    FileSystemFile<NoteFile> file,
    Map<String, dynamic> Function(Map<String, dynamic> extra) change,
  ) async {
    final asset = await _system.getAsset(file.path);
    final note = asset is FileSystemFile<NoteFile> ? asset.data : null;
    if (note == null || note.isEncrypted()) {
      return _say('Dieses Notizbuch ist geschützt.');
    }
    final data = note.load();
    if (data == null) throw StateError('${file.path} ist nicht lesbar');
    final info = data.getInfo() ?? const DocumentInfo();
    await _system.updateFile(
      file.path,
      data.setInfo(info.copyWith(extra: change(info.extra))).toFile(),
    );
  }

  Future<void> _chooseTags(FileSystemFile<NoteFile> file) => _perform(() async {
    final stars = await _readStars();
    final star = stars.where((e) => e.path == _clean(file.path)).firstOrNull;
    if (!mounted) return;
    final tags = await showTagsDialog(
      context,
      name: file.fileNameWithoutExtension,
      own: [...?star?.tags.take(star.ownTags)],
      typed: [...?star?.tags.skip(star.ownTags)],
      known: uniqueTags([for (final star in stars) ...star.tags]),
    );
    if (tags == null) return;
    await _changeExtra(file, (extra) => withTags(extra, tags));
  }, 'Die Schlagwörter ließen sich nicht ändern');

  FileSystemFile<NoteFile>? _fileAt(String path) =>
      _files.where((e) => _clean(e.path) == path).firstOrNull;

  /// A line on the map stands in one of both notebooks. To part them, both are
  /// looked at.
  Future<void> _connectNotes(String from, String to, bool connect) =>
      _perform(() async {
        final a = _fileAt(from), b = _fileAt(to);
        if (a == null || b == null) return;
        if (connect) {
          await _changeExtra(a, (e) => withBonds(e, [...bondsIn(e), to]));
        } else {
          final stars = await _readStars();
          for (final (file, other) in [(a, to), (b, from)]) {
            final star = stars.where((e) => e.path == _clean(file.path)).first;
            bool isOther(String bond) =>
                resolveNoteLink(bond, stars.map((e) => e.path)) == other;
            if (!star.bonds.any(isOther)) continue;
            await _changeExtra(
              file,
              (e) => withBonds(e, bondsIn(e).where((bond) => !isOther(bond))),
            );
          }
        }
        _say(
          connect
              ? '„${a.fileNameWithoutExtension}“ und '
                    '„${b.fileNameWithoutExtension}“ sind verbunden.'
              : 'Die Verbindung ist gelöst.',
          SnackBarAction(
            label: 'Rückgängig',
            onPressed: () => _connectNotes(from, to, !connect),
          ),
        );
      }, 'Die Verbindung ließ sich nicht ändern');

  static const _refusedKey = 'landkarte_passt_nicht';
  Set<String> _refused = const {};

  Future<void> _loadRefused() async {
    final prefs = await SharedPreferences.getInstance();
    final refused = prefs.getStringList(_refusedKey);
    if (refused != null && mounted) setState(() => _refused = {...refused});
  }

  Future<void> _refuse(String pair) async {
    setState(() => _refused = {..._refused, pair});
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_refusedKey, _refused.toList());
  }

  Future<void> _move(FileSystemEntity<NoteFile> entity) => _moveAll([entity]);

  Future<void> _moveAll(List<FileSystemEntity<NoteFile>> entities) async {
    await openDialog(
      context: context,
      builder: (_) => FileSystemAssetMoveDialog(
        assets: [for (final entity in entities) entity.location],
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
    for (final file in await pickImportFiles()) {
      if (!mounted) return;
      await _importOne(await readImportFile(file));
    }
  }, 'Der Import ging nicht');

  /// Files that were dragged into the window.
  Future<void> _drop(SystemDropDetails details) => _perform(() async {
    final read = await details.readContents(maxBytes: 512 * 1024 * 1024);
    for (final (:name, :content) in read.contents) {
      final file = name ?? 'Import.${content.type.split('/').last}';
      final dot = file.lastIndexOf('.');
      if (dot <= 0 || !mounted) continue;
      await _importOne((
        content.data,
        file.substring(dot + 1).toLowerCase(),
        file.substring(0, dot),
      ));
    }
    if (read.errors.isNotEmpty) throw read.errors.first;
  }, 'Nicht alles ließ sich importieren');

  Future<void> _importOne((Uint8List, String, String) file) async {
    final (bytes, extension, name) = file;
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
          ask: true,
        );
    if (result == null) return;
    final note =
        result.file ?? (await withCover(await result.export())).toFile();
    await _system.createFileWithName(
      directory: _target,
      name: name,
      suffix: '.bfly',
      note,
    );
  }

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
      backgrounds: [Background.texture(texture: whiteboardPaper())],
    );
    if (!mounted) return;
    await openNewDocument(context, false, template: template, autoSave: false);
    if (mounted) await reload();
  }

  List<FileSystemFile<NoteFile>> get _visible {
    final starred = context.read<SettingsCubit>().state;
    final result = _files.where((file) {
      if (_search.isNotEmpty) {
        return _clean(file.path)
                .toLowerCase()
                .contains(_search.toLowerCase()) ||
            tagFits(_search, _tags[_clean(file.path)] ?? const []);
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

  List<FileSystemFile<NoteFile>> get _pickedFiles => [
    for (final file in _files)
      if (_picked.contains(file.path)) file,
  ];

  /// Whether the click was meant for choosing and not for opening.
  bool _pick(FileSystemFile<NoteFile> file) {
    final keys = HardwareKeyboard.instance;
    final range = keys.isShiftPressed;
    if (_picked.isEmpty &&
        !range &&
        !keys.isControlPressed &&
        !keys.isMetaPressed) {
      return false;
    }
    _togglePicked(file, range: range);
    return true;
  }

  void _togglePicked(FileSystemFile<NoteFile> file, {bool range = false}) {
    final shown = [for (final e in _visible) e.path];
    final from = shown.indexOf(_pickedLast ?? ''),
        to = shown.indexOf(file.path);
    setState(() {
      if (range && from >= 0 && to >= 0) {
        _picked.addAll(
          shown.sublist(math.min(from, to), math.max(from, to) + 1),
        );
      } else if (!_picked.remove(file.path)) {
        _picked.add(file.path);
      }
      _pickedLast = file.path;
    });
  }

  void _goWanted() {
    final place = wanted.value;
    if (place == null || !mounted) return;
    wanted.value = null;
    // Whatever is still open would hide where the person wants to go.
    if (_route?.isCurrent == false) {
      Navigator.of(context).popUntil((route) => route is! PopupRoute);
    }
    switch (place) {
      case 'neu':
        unawaited(_newNotebook());
      case 'suchen':
        _show(NotesSection.all);
        // The bar with the search may only be there after this.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _find.value++;
        });
      case 'tag':
        _show(NotesSection.day);
      case 'kalender':
        _show(NotesSection.calendar);
      case 'zuletzt':
        _show(NotesSection.recent);
      case 'schnell':
        unawaited(_quickNote());
      case 'foto':
        unawaited(_photoIntoNote());
    }
  }

  void _unpick() => setState(_picked.clear);

  /// Works wherever the focus is, but not below a dialog or another page.
  bool _onKey(KeyEvent event) {
    if (event is! KeyDownEvent || !mounted || _route?.isCurrent == false) {
      return false;
    }
    final focus = FocusManager.instance.primaryFocus?.context;
    final typing = focus?.findAncestorStateOfType<EditableTextState>() != null;
    final file = _focused;
    final action = <(ShortcutActivator, VoidCallback)>[
      (helpShortcut.defaultActivator, () => showShortcuts(context)),
      (keybinder.getActivator(newShortcut.id), _newNotebook),
      (HomeKeys.whiteboard, _newWhiteboard),
      (HomeKeys.find, () => _find.value++),
      (keybinder.getActivator(searchShortcut.id), () => _find.value++),
      (HomeKeys.import, _import),
      (HomeKeys.reload, _reloadAll),
      (HomeKeys.settings, () => openSettings(context)),
      (
        keybinder.getActivator(settingsShortcut.id),
        () => openSettings(context),
      ),
      if (!typing) ...[
        if (_section.hasBooks || _search.isNotEmpty)
          (
            HomeKeys.selectAll,
            () => setState(() => _picked.addAll(_visible.map((e) => e.path))),
          ),
        if (_picked.isNotEmpty) ...[
          (const SingleActivator(LogicalKeyboardKey.escape), _unpick),
          (HomeKeys.delete, _deletePicked),
        ] else if (file != null) ...[
          (HomeKeys.delete, () => _delete(file)),
          (HomeKeys.rename, () => _rename(file)),
          (
            const SingleActivator(LogicalKeyboardKey.contextMenu),
            () => _menuAtFocus(file),
          ),
          (
            const SingleActivator(LogicalKeyboardKey.f10, shift: true),
            () => _menuAtFocus(file),
          ),
        ],
      ],
    ].where((e) => e.$1.accepts(event, HardwareKeyboard.instance)).firstOrNull;
    action?.$2();
    return action != null;
  }

  void _menuAtFocus(FileSystemFile<NoteFile> file) {
    final box = FocusManager.instance.primaryFocus?.context?.findRenderObject();
    if (box is! RenderBox) return;
    unawaited(
      OriginMenu.openAt(
        context,
        box.localToGlobal(box.size.center(Offset.zero)),
        _menuOf(file).entries,
      ),
    );
  }

  Future<void> _deletePicked() {
    final files = _pickedFiles;
    _unpick();
    return _deleteAll(files);
  }

  Future<void> _movePicked() async {
    await _moveAll(_pickedFiles);
    if (mounted) _unpick();
  }

  /// What can be done with several at once. It comes up from below, so that
  /// nothing on the page moves.
  Widget _pickedBar() {
    final colors = ColorScheme.of(context);
    final shown = _picked.isNotEmpty;
    return Positioned(
      left: _side,
      right: _side,
      bottom: 20,
      child: IgnorePointer(
        ignoring: !shown,
        child: ExcludeFocus(
          excluding: !shown,
          child: AnimatedSlide(
            offset: Offset(0, shown ? 0 : 1.6),
            duration: motion(context, 280),
            curve: shown ? Curves.easeOutBack : Curves.easeInCubic,
            child: AnimatedOpacity(
              opacity: shown ? 1 : 0,
              duration: motion(context, 160),
              child: Center(
                child: Material(
                  color: colors.surfaceContainerHighest,
                  elevation: 6,
                  shadowColor: colors.primary.withValues(alpha: .4),
                  borderRadius: BorderRadius.circular(28),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 6, 6, 6),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Text(
                            '${_picked.length} ausgewählt',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 12),
                        for (final (label, icon, action) in [
                          (
                            'Verschieben',
                            PhosphorIconsLight.folderOpen,
                            _movePicked,
                          ),
                          (
                            'Papierkorb',
                            PhosphorIconsLight.trash,
                            _deletePicked,
                          ),
                        ])
                          if (_phone)
                            IconButton(
                              onPressed: action,
                              tooltip: label,
                              icon: PhosphorIcon(icon),
                            )
                          else
                            TextButton.icon(
                              onPressed: action,
                              icon: PhosphorIcon(icon),
                              label: Text(label),
                            ),
                        IconButton(
                          onPressed: _unpick,
                          tooltip: 'Auswahl aufheben',
                          icon: const PhosphorIcon(PhosphorIconsLight.x),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _show(NotesSection section, [String folder = '']) => setState(() {
    _picked.clear();
    _tab = null;
    _section = section;
    _folder = folder;
    Worlds.folder.value = folder;
  });

  Widget _entry(
    Object id,
    String label,
    IconData icon,
    bool selected,
    VoidCallback onTap, {
    int? count,
    double indent = 0,
    Color? tint,
    Widget? trailing,
  }) {
    final colors = ColorScheme.of(context);
    final color = selected ? colors.onPrimaryContainer : colors.onSurface;
    final entry = Padding(
      padding: EdgeInsets.only(left: 12 + indent, right: 12, bottom: 2),
      child: PillEntry(
        id: id,
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: SizedBox(
              height: 46,
              child: Row(
                children: [
                  const SizedBox(width: 12),
                  PhosphorIcon(icon, size: 22, color: tint ?? color),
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
      ),
    );
    if (id is! NotesSection) return entry;
    return GestureDetector(
      onSecondaryTap: () => showSidebarDialog(context),
      onLongPress: () => showSidebarDialog(context),
      child: entry,
    );
  }

  Widget _sidebar({double? width = 276}) {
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
    Widget section(NotesSection section, {int? count}) => _entry(
      section,
      section.label,
      section.icon,
      _section == section,
      () => _show(section),
      count: count ?? countOf(section),
    );
    // Material instead of a plain colour, so that touches are visible on it.
    final glass = Look.of(context)?.glass ?? false;
    return Material(
      color: colors.surfaceContainerLow.withValues(alpha: glass ? .45 : 1),
      child: SizedBox(
        width: width,
        child: SafeArea(
          right: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 12, 12),
                child: Row(
                  children: [
                    const AppLogo(size: 36),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: AlignmentDirectional.centerStart,
                        child: Text(
                          shortApplicationName,
                          style: TextTheme.of(context).titleLarge,
                        ),
                      ),
                    ),
                    const _ThemeSwitch(),
                    OriginMenu(
                      icon: PhosphorIconsLight.question,
                      tooltip: 'Hilfe',
                      constraints: _small,
                      entries: [
                        (
                          'Tutorial ansehen',
                          PhosphorIconsLight.playCircle,
                          () => showTutorial(context),
                        ),
                        (
                          'Einführung',
                          PhosphorIconsLight.magicWand,
                          () => showWelcome(context),
                        ),
                        if (!isWritingDevice)
                          (
                            'Tastenkürzel',
                            PhosphorIconsLight.keyboard,
                            () => showShortcuts(context),
                          ),
                      ],
                    ),
                    IconButton(
                      constraints: _small,
                      padding: EdgeInsets.zero,
                      icon: const PhosphorIcon(PhosphorIconsLight.gear),
                      tooltip: 'Einstellungen',
                      onPressed: () => openSettings(context),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: SingleChildScrollView(
                  child: PillGlide(
                    selected: _section == NotesSection.folder
                        ? _folder
                        : _section,
                    color: colors.primaryContainer,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final (e, shown) in NotesSection.plan(
                          context.watch<SettingsCubit>().state.kit,
                        ))
                          if (!shown ||
                              e == NotesSection.map && widget.remote != null)
                            const SizedBox.shrink()
                          else if (e != NotesSection.tasks)
                            section(e)
                          else
                            BlocBuilder<ObsidianSync, ObsidianState>(
                              builder: (context, state) => section(
                                e,
                                count:
                                    state.tasks.length +
                                    context
                                        .watch<OwnTasks>()
                                        .state
                                        .open
                                        .length +
                                    context
                                        .watch<GoogleTasks>()
                                        .state
                                        .tasks
                                        .length,
                              ),
                            ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(26, 10, 12, 0),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  'Ordner',
                                  style: TextStyle(
                                    color: colors.onSurfaceVariant,
                                  ),
                                ),
                              ),
                              IconButton(
                                icon: const PhosphorIcon(
                                  PhosphorIconsLight.folderPlus,
                                ),
                                tooltip: 'Neuer Ordner',
                                onPressed: _createFolder,
                              ),
                            ],
                          ),
                        ),
                        for (final folder in _folders)
                          _entry(
                            _clean(folder.path),
                            folder.fileName,
                            FolderLooks.of(_clean(folder.path)).symbol.icon,
                            _section == NotesSection.folder &&
                                _folder == _clean(folder.path),
                            () =>
                                _show(NotesSection.folder, _clean(folder.path)),
                            indent:
                                (_clean(folder.path).split('/').length - 1)
                                    .clamp(0, 6) *
                                16.0,
                            tint: FolderLooks.of(_clean(folder.path))
                                .color
                                ?.color,
                            trailing: _EntityMenu(
                              onLook: () async {
                                await showFolderLook(
                                  context,
                                  _clean(folder.path),
                                  folder.fileName,
                                );
                                if (mounted) setState(() {});
                              },
                              onNewFolder: () =>
                                  _createFolder(_clean(folder.path)),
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
                ),
              ),
              BlocBuilder<DriveSync, DriveState>(
                builder: (context, state) => ListTile(
                  contentPadding: const EdgeInsets.only(left: 24, right: 8),
                  leading: PhosphorIcon(driveIcon(state)),
                  title: Text(
                    driveLabel(state),
                    style: const TextStyle(fontSize: 14),
                  ),
                  subtitle:
                      state.status == DriveStatus.signedOut ||
                          state.lastSync == null
                      ? null
                      : Text(
                          '${savedAt(state.lastSync)}\n${state.email ?? ''}'
                              .trim(),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 12),
                        ),
                  trailing: state.status == DriveStatus.signedOut
                      ? null
                      : ProgressButton(
                          icon: PhosphorIconsLight.arrowsClockwise,
                          tooltip: 'Jetzt abgleichen',
                          busy: state.status == DriveStatus.syncing,
                          failed: state.status != DriveStatus.idle,
                          onPressed: context.read<DriveSync>().syncNow,
                        ),
                  onTap: () => openDialog(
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

  Widget _grid(
    List<Widget> children, {
    double ratio = .62,
    double widest = 210,
  }) => VelocityTilt(
    child: GridView.builder(
      padding: EdgeInsets.fromLTRB(_side, 8, _side, 28),
      gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: widest,
        mainAxisSpacing: _phone ? 16 : 24,
        crossAxisSpacing: _phone ? 16 : 24,
        childAspectRatio: ratio,
      ),
      itemCount: children.length,
      itemBuilder: (_, index) => Appear(
        index: index,
        child: TiltTile(child: children[index]),
      ),
    ),
  );

  Widget _empty(IconData icon, String message, [Widget? action]) => Center(
    child: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          PhosphorIcon(
            icon,
            size: 48,
            color: ColorScheme.of(context).onSurfaceVariant,
          ),
          const SizedBox(height: 12),
          Text(message, textAlign: TextAlign.center),
          if (action != null) ...[const SizedBox(height: 24), action],
        ],
      ),
    ),
  );

  Future<void> _open(FileSystemFile<NoteFile> file) async {
    unawaited(BookUse.opened(_clean(file.path)));
    await openFile(context, false, file.location);
    if (mounted) await reload();
  }

  Future<NoteData?> _load(FileSystemFile<NoteFile> file) => _read<NoteData?>(
    file,
    null,
    (note) async => note.isEncrypted() ? null : note.load(),
  );

  Future<void> _fanOut(FileSystemFile<NoteFile> file) => _perform(() async {
    final note = await _load(file);
    if (!mounted) return;
    if (note == null) {
      return _say('Dieses Notizbuch lässt sich nicht auffächern.');
    }
    final page = await showPageFan(
      context,
      note,
      file.fileNameWithoutExtension,
    );
    if (page == null || !mounted) return;
    ProjectPage.openAt(file.path, page);
    await _open(file);
  }, 'Die Seiten konnten nicht gezeigt werden');

  /// On the shelf it stands with its back visible.
  Widget _card(
    FileSystemFile<NoteFile> file, {
    BookView view = BookView.covers,
  }) {
    final settings = context.read<SettingsCubit>();
    final fan = PageEffect.fan.isOn(settings.state)
        ? () => unawaited(_fanOut(file))
        : null;
    return _NoteCard(
      path: _clean(file.path),
      view: view,
      material: ShelfMaterial.of(settings.state),
      onFan: fan,
      key: ValueKey(_keyOf(file)),
      name: file.fileNameWithoutExtension,
      folder: _section == NotesSection.folder ? '' : _parent(file.path),
      changed: file.lastModified,
      info: _infoOf(file),
      starred: settings.state.isStarred(file.location),
      onStar: () async {
        await settings.toggleStarred(file.location);
        if (mounted) setState(() {});
      },
      onTap: () => _open(file),
      menu: _menuOf(file),
      picked: _picked.contains(file.path),
      onPick: () => _pick(file),
      onFocus: (focused) {
        if (focused) {
          _focused = file;
        } else if (_focused?.path == file.path) {
          _focused = null;
        }
      },
    );
  }

  _EntityMenu _menuOf(FileSystemFile<NoteFile> file) {
    final settings = context.read<SettingsCubit>();
    return _EntityMenu(
      onSelect: () => _togglePicked(file),
      starred: settings.state.isStarred(file.location),
      onStar: () async {
        await settings.toggleStarred(file.location);
        if (mounted) setState(() {});
      },
      onFan: PageEffect.fan.isOn(settings.state)
          ? () => unawaited(_fanOut(file))
          : null,
      onRead: _phone ? () => unawaited(_readAsText(file)) : null,
      onLearn: _phone && AppPart.cards.isOn(settings.state)
          ? () => unawaited(_learnFrom([file.path]))
          : null,
      onCover: () => _chooseCover(file),
      onTags: () => _chooseTags(file),
      onRename: () => _rename(file),
      onMove: () => _move(file),
      onShare: widget.remote != null || kIsWeb
          ? null
          : () => showShareLinkDialog(context, file.path),
      onVersions: widget.remote != null || kIsWeb
          ? null
          : () async {
              await showVersionsDialog(context, file.path);
              if (mounted) await reload();
            },
      onDelete: () => _delete(file),
    );
  }

  Widget _notes() {
    final files = _visible;
    if (_search.isNotEmpty) {
      return FoundNotes(
        query: _search,
        // Those on a server would all have to be fetched first.
        files: widget.remote == null ? _files : const [],
        index: _index,
        read: (file) => _read<NoteFile?>(file, null, (note) async => note),
        names: [for (final file in files) _card(file, view: BookView.tiles)],
        onOpen: (file, page) {
          ProjectPage.openAt(file.path, page);
          unawaited(_open(file));
        },
      );
    }
    if (_section == NotesSection.highlighted) {
      return FutureBuilder(
        future: Future.wait([for (final file in files) _isHighlighted(file)]),
        builder: (context, snapshot) {
          final infos = snapshot.data;
          if (infos == null || infos.length != files.length) {
            return const Loading();
          }
          final marked = [
            for (final (index, file) in files.indexed)
              if (infos[index]) file,
          ];
          return marked.isEmpty
              ? _empty(
                  PhosphorIconsLight.highlighterCircle,
                  'Notizen, in denen du etwas mit dem Marker\n'
                  'hervorhebst, erscheinen hier.',
                )
              : _books(marked);
        },
      );
    }
    if (files.isEmpty) {
      return _empty(
        PhosphorIconsLight.notebook,
        _section == NotesSection.favorites
            ? 'Tippe auf das Herz eines Notizbuchs,\ndann findest du es hier wieder.'
            : 'Hier ist Platz für deine Gedanken.',
        _section == NotesSection.favorites
            ? null
            : FilledButton.icon(
                style: FilledButton.styleFrom(
                  minimumSize: const Size(240, 60),
                  textStyle: TextTheme.of(context).titleMedium,
                ),
                onPressed: _newNotebook,
                icon: const PhosphorIcon(PhosphorIconsLight.plus),
                label: Text(
                  _files.isEmpty ? 'Erstes Notizbuch' : 'Neues Notizbuch',
                ),
              ),
      );
    }
    return _books(files);
  }

  CoverSize get _coverSize => CoverSize.of(context.read<SettingsCubit>().state);

  BookView get _view => BookView.of(context.read<SettingsCubit>().state);

  /// Rows of books on boards that go from one side to the other.
  Widget _books(List<FileSystemFile<NoteFile>> files) {
    final view = _view;
    if (view == BookView.time) return _timeline(files);
    if (view == BookView.leaves) return _leaves(files);
    final books = [for (final file in files) _card(file, view: view)];
    final size = CoverSize.of(context.read<SettingsCubit>().state);
    if (view == BookView.covers) return _grid(books, widest: size.width);
    if (view == BookView.tiles) {
      return GridView.builder(
        padding: EdgeInsets.fromLTRB(_side, 8, _side, 28),
        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 360,
          mainAxisExtent: 80,
          mainAxisSpacing: 12,
          crossAxisSpacing: 12,
        ),
        itemCount: books.length,
        itemBuilder: (_, index) => Appear(index: index, child: books[index]),
      );
    }
    if (view == BookView.list) {
      return ListView.builder(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
        itemCount: books.length,
        itemBuilder: (_, index) => Appear(index: index, child: books[index]),
      );
    }
    final material = ShelfMaterial.of(context.read<SettingsCubit>().state);
    return LayoutBuilder(
      builder: (context, box) {
        final widest = size.width + 6;
        final columns = math.max(1, (box.maxWidth / widest).ceil());
        final empty = -books.length % columns;
        return GridView.builder(
          padding: const EdgeInsets.only(bottom: 28),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            mainAxisSpacing: 18,
            childAspectRatio: .66,
          ),
          itemCount: books.length + empty,
          itemBuilder: (_, index) => index < books.length
              ? Appear(index: index, child: books[index])
              // The board goes on where no book stands yet.
              : Column(
                  children: [
                    Expanded(child: ShelfPlace(material: material)),
                    const SizedBox(height: _NoteCard.labels),
                  ],
                ),
        );
      },
    );
  }

  /// Days and months below each other, the newest above. The line at the side
  /// leads through all of them.
  Widget _timeline(List<FileSystemFile<NoteFile>> files) {
    final colors = ColorScheme.of(context);
    final old = DateTime(1970);
    final sorted = [
      ...files,
    ]..sort((a, b) => (b.lastModified ?? old).compareTo(a.lastModified ?? old));
    final groups = inTime(sorted, (e) => e.lastModified, DateTime.now());
    final size = CoverSize.of(context.read<SettingsCubit>().state);
    return CustomScrollView(
      slivers: [
        for (final (title, files) in groups) ...[
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(28, 4, 28, 4),
              child: Row(
                children: [
                  Container(
                    width: 12,
                    height: 12,
                    decoration: BoxDecoration(
                      color: colors.primary,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Text(
                      title,
                      style: TextTheme.of(context).titleMedium,
                    ),
                  ),
                ],
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.only(left: 33, right: 28),
            sliver: DecoratedSliver(
              decoration: BoxDecoration(
                border: Border(
                  left: BorderSide(color: colors.outlineVariant, width: 2),
                ),
              ),
              sliver: SliverPadding(
                padding: const EdgeInsets.fromLTRB(23, 8, 0, 24),
                sliver: SliverGrid.builder(
                  gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: size.width,
                    mainAxisSpacing: 24,
                    crossAxisSpacing: 24,
                    childAspectRatio: .62,
                  ),
                  itemCount: files.length,
                  itemBuilder: (_, i) => Appear(
                    index: i,
                    child: _card(files[i], view: .time),
                  ),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }

  /// Every notebook with its pages in a row.
  Widget _leaves(List<FileSystemFile<NoteFile>> files) => ListView.builder(
    padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
    itemCount: files.length,
    itemExtent: 268,
    itemBuilder: (_, index) {
      final file = files[index];
      return Column(
        key: ValueKey(file.path),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _card(file, view: BookView.leaves),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 4, 8, 20),
              child: Leaves(
                version: _keyOf(file),
                read: () => _load(file),
                onOpen: (page) {
                  ProjectPage.openAt(file.path, page);
                  unawaited(_open(file));
                },
              ),
            ),
          ),
        ],
      );
    },
  );

  Iterable<FileSystemFile<NoteFile>> _starred() {
    final settings = context.read<SettingsCubit>().state;
    return _files.where((e) => settings.isStarred(e.location)).take(12);
  }

  Iterable<FileSystemFile<NoteFile>> _latest(int count) =>
      (_files.where((e) => e.lastModified != null).toList()
            ..sort((a, b) => b.lastModified!.compareTo(a.lastModified!)))
          .take(count);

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
            leading: PhosphorIcon(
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
                const SizedBox(width: 8),
                HoldToConfirm(
                  icon: PhosphorIconsLight.trash,
                  label: 'Endgültig löschen',
                  onConfirmed: () => _deleteForever(entry),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Future<void> _deleteForever(TrashEntry entry) => _perform(() async {
    await (await openNoteStore()).deleteForever(entry);
  }, 'Löschen ging nicht');

  Widget _viewMenu() => OriginMenu(
    icon: _view.icon,
    tooltip: 'Ansicht',
    entries: [
      for (final view in BookView.values)
        (
          view.label,
          view.icon,
          () => view.choose(context.read<SettingsCubit>()),
        ),
      if (_view.hasSize) ...[
        if (_coverSize.larger case final size?)
          (
            'Größere Titelblätter',
            PhosphorIconsLight.magnifyingGlassPlus,
            () => size.choose(context.read<SettingsCubit>()),
          ),
        if (_coverSize.smaller case final size?)
          (
            'Kleinere Titelblätter',
            PhosphorIconsLight.magnifyingGlassMinus,
            () => size.choose(context.read<SettingsCubit>()),
          ),
      ],
    ],
  );

  void _cover(_PhoneTab tab) => setState(() {
    _picked.clear();
    _tab = tab;
  });

  /// Held upright or beside another app, the buttons get a row of their own.
  Widget _titleBar(String title, double width) {
    final text = Text(
      title,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextTheme.of(context).headlineMedium,
    );
    final labels = width >= 440;
    final actions = [
      SearchExpand(
        width: math.min(220, math.max(120, width - 210)),
        call: _find,
        onChanged: _searchFor,
      ),
      // Where no books are shown there is nothing to choose.
      if (!const {
        NotesSection.tasks,
        NotesSection.calendar,
        NotesSection.map,
        NotesSection.stationery,
        NotesSection.trash,
        NotesSection.day,
      }.contains(_section))
        _viewMenu(),
      IconButton(
        icon: const PhosphorIcon(PhosphorIconsLight.arrowClockwise),
        tooltip: 'Aktualisieren',
        onPressed: _reloadAll,
      ),
      IconButton(
        icon: const PhosphorIcon(PhosphorIconsLight.downloadSimple),
        tooltip: 'Dateien importieren',
        onPressed: _import,
      ),
      IconButton(
        icon: const PhosphorIcon(PhosphorIconsLight.qrCode),
        tooltip: 'Seite eines Ausdrucks öffnen',
        onPressed: _openPrinted,
      ),
      if (labels) ...[
        if (width >= 540) ...[
          const SizedBox(width: 8),
          OutlinedButton.icon(
            onPressed: _newWhiteboard,
            icon: const PhosphorIcon(PhosphorIconsLight.graph),
            label: const Text('Whiteboard'),
          ),
        ] else
          IconButton(
            icon: const PhosphorIcon(PhosphorIconsLight.graph),
            tooltip: 'Whiteboard',
            onPressed: _newWhiteboard,
          ),
        const SizedBox(width: 8),
        FilledButton.icon(
          onPressed: _newNotebook,
          icon: const PhosphorIcon(PhosphorIconsLight.plus),
          label: const Text('Notizbuch'),
        ),
      ] else ...[
        IconButton(
          icon: const PhosphorIcon(PhosphorIconsLight.graph),
          tooltip: 'Whiteboard',
          onPressed: _newWhiteboard,
        ),
        IconButton.filled(
          icon: const PhosphorIcon(PhosphorIconsLight.plus),
          tooltip: 'Notizbuch',
          onPressed: _newNotebook,
        ),
      ],
    ];
    if (width >= 700) {
      return Row(
        children: [
          Expanded(child: text),
          ...actions,
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        text,
        const SizedBox(height: 8),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          // Seven of them must fit beside the sidebar of a small tablet.
          child: IconButtonTheme(
            data: IconButtonThemeData(
              style: IconButton.styleFrom(
                visualDensity: const VisualDensity(horizontal: -2),
              ),
            ),
            child: Row(children: actions),
          ),
        ),
      ],
    );
  }

  /// The chosen section below the title.
  Widget _content() => SystemDropTarget(
    showFeedback: true,
    onDrop: _drop,
    child: Stack(
      children: [
        Positioned.fill(
          child: SkeletonHandoff(
            ready: !_loading,
            skeleton: _grid([
              for (var i = 0; i < 8; i++)
                const Padding(
                  padding: EdgeInsets.only(bottom: 46),
                  child: Skeleton(radius: 8),
                ),
            ]),
            child: _error != null
                ? _empty(
                    PhosphorIconsLight.warning,
                    'Die Notizen konnten nicht gelesen werden.\n$_error',
                  )
                : _search.isNotEmpty
                ? _notes()
                : switch (_section) {
                    NotesSection.trash => _trashList(),
                    NotesSection.tasks => const TasksView(),
                    NotesSection.calendar => const CalendarView(),
                    NotesSection.day => DayView(
                      onTasks: () => _show(NotesSection.tasks),
                      onCalendar: () => _show(NotesSection.calendar),
                      onSheet: _openDayPage,
                      recent: [for (final file in _latest(6)) _card(file)],
                      sheets: _showsDiary ? _readSheets() : null,
                      onOldSheet: _openOldSheet,
                      learned: _readLearned(),
                      onLearn: (path) async {
                        if (_phone) return _learnFrom([path]);
                        ProjectPage.learnFrom(path);
                        await openFile(
                          context,
                          false,
                          AssetLocation.local(path),
                        );
                        if (mounted) await reload();
                      },
                      favorites: [for (final file in _starred()) _card(file)],
                    ),
                    NotesSection.stationery => _stationery(),
                    NotesSection.map => NoteMap(
                      stars: _readStars(),
                      pictureOf: (path) async {
                        final file = _fileAt(path);
                        return file == null
                            ? null
                            : (await _infoOf(file)).thumbnail;
                      },
                      onConnect: _connectNotes,
                      onTags: (path) {
                        final file = _fileAt(path);
                        if (file != null) _chooseTags(file);
                      },
                      refused: _refused,
                      onRefuse: _refuse,
                      onOpen: (path) async {
                        await openFile(
                          context,
                          false,
                          AssetLocation.local(path),
                        );
                        if (mounted) await reload();
                      },
                    ),
                    _ => _notes(),
                  },
          ),
        ),
        _pickedBar(),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    _phone = isPhone(context);
    // The switches for these change what the cards below are made of.
    context.select<SettingsCubit, (BookView, ShelfMaterial, bool)>(
      (e) => (
        BookView.of(e.state),
        ShelfMaterial.of(e.state),
        PageEffect.fan.isOn(e.state),
      ),
    );
    final title = _section == NotesSection.folder
        ? _folder.replaceAll('/', ' › ')
        : _section.label;
    if (_phone) return _phoneHome(title);
    return GlassGround(
      child: Row(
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
                    child: LayoutBuilder(
                      builder: (context, constraints) =>
                          _titleBar(title, constraints.maxWidth),
                    ),
                  ),
                  Expanded(child: _content()),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

const _small = BoxConstraints.tightFor(width: 36, height: 40);

/// Light or dark. The new colours spread from here over the whole window.
class _ThemeSwitch extends StatelessWidget {
  const _ThemeSwitch();

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return IconButton(
      constraints: _small,
      padding: EdgeInsets.zero,
      icon: PhosphorIcon(
        dark ? PhosphorIconsLight.sun : PhosphorIconsLight.moon,
      ),
      tooltip: dark ? 'Hell' : 'Dunkel',
      onPressed: () => ThemeReveal.from(
        context,
        () => context.read<SettingsCubit>().changeTheme(
          dark ? ThemeMode.light : ThemeMode.dark,
          context,
        ),
      ),
    );
  }
}

String _date(DateTime time) =>
    DateFormat('d.M.y, HH:mm').format(time.toLocal());

class _EntityMenu extends StatelessWidget {
  final VoidCallback onRename, onMove, onDelete;
  final VoidCallback? onStar,
      onNewFolder,
      onVersions,
      onShare,
      onFan,
      onCover,
      onTags,
      onSelect,
      onLook,
      onRead,
      onLearn;
  final bool starred;
  const _EntityMenu({
    required this.onRename,
    required this.onMove,
    required this.onDelete,
    this.onStar,
    this.onNewFolder,
    this.onVersions,
    this.onShare,
    this.onFan,
    this.onCover,
    this.onTags,
    this.onSelect,
    this.onLook,
    this.onRead,
    this.onLearn,
    this.starred = false,
  });

  @override
  Widget build(BuildContext context) => OriginMenu(
    tooltip: 'Mehr',
    icon: PhosphorIconsLight.dotsThreeVertical,
    entries: entries,
  );

  List<(String, IconData, VoidCallback)> get entries => [
    if (onNewFolder != null)
      ('Unterordner', PhosphorIconsLight.folderPlus, onNewFolder!),
    if (onRead != null)
      ('Als Text lesen', PhosphorIconsLight.bookOpenText, onRead!),
    if (onLearn != null)
      ('Karteikarten lernen', PhosphorIconsLight.cards, onLearn!),
    if (onStar != null)
      (
        starred ? 'Kein Favorit mehr' : 'Zu den Favoriten',
        PhosphorIconsLight.heart,
        onStar!,
      ),
    if (onFan != null) ('Seiten auffächern', PhosphorIconsLight.cards, onFan!),
    if (onCover != null) ('Titelblatt', PhosphorIconsLight.image, onCover!),
    if (onTags != null) ('Schlagwörter', PhosphorIconsLight.hash, onTags!),
    if (onLook != null)
      ('Farbe und Symbol', PhosphorIconsLight.palette, onLook!),
    ('Umbenennen', PhosphorIconsLight.pencilSimple, onRename),
    ('Verschieben', PhosphorIconsLight.folderOpen, onMove),
    if (onShare != null) ('Als Link teilen', PhosphorIconsLight.link, onShare!),
    if (onVersions != null)
      (
        'Ältere Fassungen',
        PhosphorIconsLight.clockCounterClockwise,
        onVersions!,
      ),
    if (onSelect != null)
      ('Auswählen', PhosphorIconsLight.checkCircle, onSelect!),
    ('In den Papierkorb', PhosphorIconsLight.trash, onDelete),
  ];
}

class _NoteCard extends StatelessWidget {
  /// Height of the name and the date below a book.
  static const labels = 54.0;

  final String name, folder, path;
  final DateTime? changed;
  final Future<_Info> info;
  final bool starred;
  final BookView view;
  final ShelfMaterial material;
  final VoidCallback onTap, onStar;
  final VoidCallback? onFan;
  final _EntityMenu menu;
  final bool picked;
  final bool Function() onPick;
  final ValueChanged<bool> onFocus;
  const _NoteCard({
    super.key,
    required this.name,
    required this.path,
    required this.folder,
    required this.changed,
    required this.info,
    required this.starred,
    required this.onTap,
    required this.onStar,
    required this.menu,
    required this.picked,
    required this.onPick,
    required this.onFocus,
    this.onFan,
    this.view = BookView.covers,
    this.material = ShelfMaterial.slate,
  });

  void _open() {
    if (!onPick()) onTap();
  }

  bool get shelf => view == BookView.shelf;

  Widget _framed(Widget book) =>
      shelf ? ShelfPlace(material: material, child: book) : book;

  Widget _cover(BuildContext context, AsyncSnapshot<_Info> snapshot) {
    final colors = ColorScheme.of(context);
    final image = snapshot.data?.thumbnail;
    final worn = context.select<SettingsCubit, bool>(
      (e) => PageEffect.wear.isOn(e.state),
    );
    return Material(
      color: colors.surfaceContainerHigh,
      clipBehavior: worn ? Clip.none : Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: view.isRow
            ? BorderRadius.circular(4)
            : shelf
            ? const BorderRadius.horizontal(right: Radius.circular(4))
            : BorderRadius.circular(8),
        side: BorderSide(color: colors.outlineVariant),
      ),
      child: Stack(
        fit: StackFit.expand,
        clipBehavior: Clip.none,
        children: [
          SkeletonHandoff(
            ready: snapshot.connectionState == ConnectionState.done,
            skeleton: const Skeleton(),
            child: image == null || image.isEmpty
                ? const SizedBox.expand()
                : Image.memory(
                    image,
                    fit: BoxFit.cover,
                    gaplessPlayback: true,
                    errorBuilder: (_, _, _) => const SizedBox.expand(),
                  ),
          ),
          if (worn)
            WearMarks(
              wear: BookUse.wearOf(path, snapshot.data?.pages ?? 1),
              name: path,
            ),
          Material(
            type: MaterialType.transparency,
            child: Builder(builder: (cover) => InkWell(onTap: () => _open())),
          ),
          if (!view.isRow)
            Positioned(
              top: 2,
              right: 2,
              child: LiquidHeart(filled: starred, onPressed: onStar),
            ),
        ],
      ),
    );
  }

  Widget _book(BuildContext context, AsyncSnapshot<_Info> snapshot) {
    final deep =
        context.select<SettingsCubit, bool>(
          (e) => PageEffect.depth.isOn(e.state),
        ) &&
        motion(context, 1) != Duration.zero;
    final cover = _cover(context, snapshot);
    if (view.isRow) return cover;
    if (shelf) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10),
        // The back of the book is not a part of the cover.
        child: GestureDetector(
          onTap: () => _open(),
          child: ShelfBook(
            cover: cover,
            title: name,
            pages: snapshot.data?.pages ?? 1,
            color:
                snapshot.data?.edge ??
                ColorScheme.of(context).surfaceContainerHighest,
            leans: deep,
          ),
        ),
      );
    }
    final pressed = Press(depth: .03, child: cover);
    return deep
        ? DepthCover(radius: BorderRadius.circular(8), child: pressed)
        : pressed;
  }

  @override
  Widget build(BuildContext context) => Focus(
    canRequestFocus: false,
    skipTraversal: true,
    onFocusChange: onFocus,
    child: GestureDetector(
      onSecondaryTapUp: (e) =>
          OriginMenu.openAt(context, e.globalPosition, menu.entries),
      onLongPressStart: (e) {
        unawaited(HapticFeedback.selectionClick());
        unawaited(OriginMenu.openAt(context, e.globalPosition, menu.entries));
      },
      child: Stack(
        clipBehavior: Clip.none,
        fit: view.isRow ? StackFit.loose : StackFit.expand,
        children: [_content(context), _mark(context)],
      ),
    ),
  );

  /// Says that this one is chosen.
  Widget _mark(BuildContext context) {
    final colors = ColorScheme.of(context);
    // A little outside, so that it does not touch the cover and the name.
    final out = view.isRow ? 0.0 : 7.0;
    return Positioned(
      left: -out,
      right: -out,
      top: -out,
      bottom: -out / 2,
      child: IgnorePointer(
        child: AnimatedOpacity(
          opacity: picked ? 1 : 0,
          duration: motion(context, 140),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: colors.primary.withValues(alpha: .12),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: colors.primary, width: 2),
            ),
            child: Align(
              alignment: view.isRow ? Alignment.centerLeft : Alignment.topLeft,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: AnimatedScale(
                  scale: picked ? 1 : .4,
                  duration: motion(context, 260),
                  curve: Curves.easeOutBack,
                  // The ring keeps it visible on light covers, too.
                  child: CircleAvatar(
                    radius: 14,
                    backgroundColor: colors.surface,
                    child: CircleAvatar(
                      radius: 12,
                      backgroundColor: colors.primary,
                      child: PhosphorIcon(
                        PhosphorIconsLight.check,
                        size: 16,
                        color: colors.onPrimary,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _content(BuildContext context) {
    final colors = ColorScheme.of(context);
    final book = FutureBuilder(future: info, builder: _book);
    final label = Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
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
                style: TextStyle(fontSize: 12, color: colors.onSurfaceVariant),
              ),
            ],
          ),
        ),
        if (!view.isRow) menu,
      ],
    );
    if (view.isRow) {
      return FutureBuilder(
        future: info,
        builder: (context, snapshot) => Material(
          type: view == BookView.tiles
              ? MaterialType.canvas
              : MaterialType.transparency,
          color: view == BookView.tiles ? colors.surfaceContainer : null,
          borderRadius: view == BookView.tiles
              ? BorderRadius.circular(12)
              : null,
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => _open(),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 7, 0, 7),
              child: Row(
                children: [
                  // Its pages stand right below.
                  if (view != BookView.leaves) ...[
                    SizedBox(
                      width: 38,
                      height: 52,
                      child: IgnorePointer(child: _book(context, snapshot)),
                    ),
                    const SizedBox(width: 16),
                  ],
                  Expanded(child: label),
                  LiquidHeart(
                    filled: starred,
                    onPressed: onStar,
                    color: colors.onSurfaceVariant,
                  ),
                  menu,
                ],
              ),
            ),
          ),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: _framed(
            onFan == null
                ? book
                : SpreadDetector(onSpread: onFan!, child: book),
          ),
        ),
        if (shelf) ...[
          SizedBox(
            height: labels,
            child: Padding(
              // On one edge with the headline above.
              padding: const EdgeInsets.fromLTRB(28, 0, 4, 0),
              child: label,
            ),
          ),
        ] else ...[
          const SizedBox(height: 6),
          label,
        ],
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
        child: Press(
          depth: .03,
          child: Material(
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
              side: BorderSide(color: ColorScheme.of(context).outlineVariant),
            ),
            child: Stack(
              fit: StackFit.expand,
              children: [
                PaperImage(paper),
                Material(
                  type: MaterialType.transparency,
                  child: InkWell(onTap: onTap),
                ),
              ],
            ),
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
