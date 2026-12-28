part of 'notes.dart';

/// Pages of the phone that are no section of their own.
enum _PhoneTab { learn, more }

/// The start page on a phone: one thing at a time and everything important
/// within reach of the thumb.
extension _PhoneHome on NotesHomeState {
  double get _side => _phone ? 16 : 28;

  bool get _hasCards => AppPart.cards.isOn(context.read<SettingsCubit>().state);

  /// Today, notebooks, new, learning or the calendar, and all the rest.
  int get _place => switch (_tab) {
    _PhoneTab.learn => 3,
    _PhoneTab.more => 4,
    null => switch (_section) {
      NotesSection.day => 0,
      NotesSection.calendar when !_hasCards => 3,
      final section when section.hasBooks => 1,
      _ => 4,
    },
  };

  void _go(int place) {
    switch (place) {
      case 0:
        _show(NotesSection.day);
      case 1:
        _show(NotesSection.all);
      case 2:
        unawaited(_create());
      case 3 when _hasCards:
        _cover(_PhoneTab.learn);
      case 3:
        _show(NotesSection.calendar);
      case _:
        _cover(_PhoneTab.more);
    }
  }

  List<(String, IconData, IconData)> get _places => [
    ('Heute', PhosphorIconsLight.sunHorizon, PhosphorIconsFill.sunHorizon),
    ('Notizen', PhosphorIconsLight.notebook, PhosphorIconsFill.notebook),
    ('Neu', PhosphorIconsLight.plus, PhosphorIconsLight.plus),
    if (_hasCards)
      ('Lernen', PhosphorIconsLight.cards, PhosphorIconsFill.cards)
    else
      (
        'Kalender',
        PhosphorIconsLight.calendarBlank,
        PhosphorIconsFill.calendarBlank,
      ),
    ('Mehr', PhosphorIconsLight.list, PhosphorIconsFill.list),
  ];

  Widget _placeIcon(int index, {required bool selected}) {
    final (_, light, fill) = _places[index];
    if (index != 2) return PhosphorIcon(selected ? fill : light);
    // The one that does something instead of leading somewhere.
    final colors = ColorScheme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.primary,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        child: PhosphorIcon(light, color: colors.onPrimary),
      ),
    );
  }

  Widget _phoneHome(String title) {
    final size = MediaQuery.sizeOf(context);
    final lying = size.width > size.height;
    final place = _place;
    final page = switch (_tab) {
      _PhoneTab.more => _sidebar(width: null),
      _PhoneTab.learn => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _phoneTitle('Lernen'),
          Expanded(
            child: LearnView(
              notes: _readLearned(),
              today: DateTime.now(),
              onLearn: _learnFrom,
            ),
          ),
        ],
      ),
      null => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _phoneTitle(title, actions: _phoneActions()),
          if (_section.hasBooks) _folderRow(),
          Expanded(
            child: _section.hasBooks || _section == NotesSection.day
                ? RefreshIndicator(
                    onRefresh: () async {
                      _reloadAll();
                      await reload();
                    },
                    child: _content(),
                  )
                : _content(),
          ),
        ],
      ),
    };
    final body = SafeArea(
      bottom: lying,
      child: KeyedSubtree(key: ValueKey(_tab), child: page),
    );
    return PopScope(
      // Back leads to the notebooks first, and only then out of the app.
      canPop: _tab == null && _section == NotesSection.all && _picked.isEmpty,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_picked.isNotEmpty) return _unpick();
        place == 4 && _tab == null
            ? _cover(_PhoneTab.more)
            : _show(NotesSection.all);
      },
      child: GlassGround(
        child: Scaffold(
          backgroundColor: Colors.transparent,
          body: !lying
              ? body
              : Row(
                  children: [
                    SafeArea(
                      right: false,
                      child: SingleChildScrollView(
                        child: IntrinsicHeight(
                          child: NavigationRail(
                            backgroundColor: Colors.transparent,
                            minWidth: 72,
                            selectedIndex: place,
                            onDestinationSelected: _go,
                            destinations: [
                              for (final (index, e) in _places.indexed)
                                NavigationRailDestination(
                                  icon: Tooltip(
                                    message: e.$1,
                                    child: _placeIcon(index, selected: false),
                                  ),
                                  selectedIcon: _placeIcon(
                                    index,
                                    selected: true,
                                  ),
                                  label: Text(e.$1),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    Expanded(child: body),
                  ],
                ),
          bottomNavigationBar: lying
              ? null
              : NavigationBar(
                  selectedIndex: place,
                  onDestinationSelected: _go,
                  destinations: [
                    for (final (index, e) in _places.indexed)
                      NavigationDestination(
                        icon: _placeIcon(index, selected: false),
                        selectedIcon: _placeIcon(index, selected: true),
                        label: e.$1,
                      ),
                  ],
                ),
        ),
      ),
    );
  }

  Widget _phoneTitle(String title, {List<Widget> actions = const []}) =>
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 8, 6),
        child: SizedBox(
          height: 48,
          child: Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextTheme.of(context).headlineSmall,
                ),
              ),
              ...actions,
            ],
          ),
        ),
      );

  List<Widget> _phoneActions() => [
    if (_section.hasBooks) ...[
      SearchExpand(
        width: math.min(220, MediaQuery.sizeOf(context).width * .5),
        call: _find,
        onChanged: _searchFor,
      ),
      _viewMenu(),
    ],
  ];

  /// All folders in one row, so that nobody has to leave the notebooks.
  Widget _folderRow() {
    Widget chip(
      String label,
      IconData icon,
      bool selected,
      VoidCallback onTap, [
      Color? tint,
    ]) => ChoiceChip(
      label: Text(label),
      avatar: PhosphorIcon(icon, size: 18, color: selected ? null : tint),
      showCheckmark: false,
      selected: selected,
      onSelected: (_) => onTap(),
    );
    return SizedBox(
      height: 48,
      child: SideFade(
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          children: [
            for (final chip in [
              for (final section in const [
                NotesSection.all,
                NotesSection.recent,
                NotesSection.favorites,
              ])
                chip(
                  section == NotesSection.all ? 'Alle' : section.label,
                  section.icon,
                  _section == section,
                  () => _show(section),
                ),
              for (final folder in _folders)
                chip(
                  NotesHomeState._clean(folder.path).replaceAll('/', ' › '),
                  FolderLooks.of(NotesHomeState._clean(folder.path))
                      .symbol
                      .icon,
                  _section == NotesSection.folder &&
                      _folder == NotesHomeState._clean(folder.path),
                  () => _show(
                    NotesSection.folder,
                    NotesHomeState._clean(folder.path),
                  ),
                  FolderLooks.of(NotesHomeState._clean(folder.path))
                      .color
                      ?.color,
                ),
            ])
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Center(child: chip),
              ),
          ],
        ),
      ),
    );
  }

  /// Everything that begins something new.
  Future<void> _create() async {
    final action = await showModalBottomSheet<VoidCallback>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final (title, hint, icon, action) in [
                (
                  'Schnellnotiz',
                  'Tippen und ablegen, fertig',
                  PhosphorIconsLight.noteBlank,
                  _quickNote,
                ),
                (
                  'Foto ins Notizbuch',
                  'Tafel oder Blatt aufnehmen, gerade ziehen, einsortieren',
                  PhosphorIconsLight.camera,
                  _photoIntoNote,
                ),
                (
                  'Notizbuch',
                  'Mit Titelblatt und Papier',
                  PhosphorIconsLight.notebook,
                  _newNotebook,
                ),
                (
                  'Whiteboard',
                  'Fläche ohne Rand',
                  PhosphorIconsLight.graph,
                  _newWhiteboard,
                ),
                (
                  'Datei importieren',
                  'PDF, Word, PowerPoint und mehr',
                  PhosphorIconsLight.downloadSimple,
                  _import,
                ),
                (
                  'Ausdruck öffnen',
                  'QR-Code auf dem Papier scannen',
                  PhosphorIconsLight.qrCode,
                  _openPrinted,
                ),
              ])
                ListTile(
                  leading: PhosphorIcon(
                    icon,
                    color: ColorScheme.of(context).primary,
                  ),
                  title: Text(title),
                  subtitle: Text(hint),
                  onTap: () => Navigator.pop(context, () => action()),
                ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
    if (mounted) action?.call();
  }

  List<String> get _latestPaths => [
    for (final file in _latest(_files.length)) NotesHomeState._clean(file.path),
    // Files on a server may come without a date.
    for (final file in _files)
      if (file.lastModified == null) NotesHomeState._clean(file.path),
  ];

  void _saidWhere(String text, ({String path, String page}) place) => _say(
    text,
    SnackBarAction(
      label: 'Öffnen',
      onPressed: () => unawaited(_openPage(place.path, place.page)),
    ),
  );

  Future<void> _openPage(String path, String page) => _perform(() async {
    ProjectPage.openAt(path, page);
    await openFile(
      context,
      false,
      AssetLocation(remote: widget.remote?.identifier ?? '', path: path),
    );
  }, 'Die Seite konnte nicht geöffnet werden');

  Future<void> _quickNote() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => QuickNotePage(
          paths: _latestPaths,
          onSave: (text, target) async {
            final name = quickName(DateTime.now());
            final paper = quickPaper(Favorites.current.value.paper.dark);
            final pages = buildQuickPages(text, name, paper);
            final place = await addPagesTo(
              _system,
              pages,
              note: target.name,
              path: target.path,
              paper: paper,
              nameOf: (_) => name,
            );
            _saidWhere('In „${target.name}“ abgelegt', place);
          },
        ),
      ),
    );
    if (mounted) await reload();
  }

  Future<void> _photoIntoNote() async {
    final result = await Navigator.of(context).push<ScanResult>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => const ScannerPage(pagesOnly: true),
      ),
    );
    if (result == null || result.sheets.isEmpty) return;
    final time = quickName(DateTime.now());
    // The photos are lost with the choice, so it is asked until it is clear.
    while (mounted) {
      final target = await chooseNotebook(
        context,
        title: result.sheets.length == 1
            ? 'Wohin mit dem Foto?'
            : 'Wohin mit den ${result.sheets.length} Fotos?',
        paths: _latestPaths,
        usual: 'Fotos',
      );
      if (!mounted) return;
      if (target == null) {
        if (await _throwAway()) return;
        continue;
      }
      try {
        final name = 'Foto $time';
        final place = await addPagesTo(
          _system,
          [for (final sheet in result.sheets) sheet.toPage(name)],
          note: target.name,
          path: target.path,
          paper: Favorites.current.value.paper,
          nameOf: (_) => name,
        );
        _saidWhere(
          result.sheets.length == 1
              ? 'Foto liegt in „${target.name}“'
              : '${result.sheets.length} Fotos liegen in „${target.name}“',
          place,
        );
        if (mounted) await reload();
        return;
      } catch (error, stackTrace) {
        talker.error('Foto ablegen', error, stackTrace);
        _say(
          'In „${target.name}“ ließ sich nichts ablegen. Wähl ein anderes '
          'Notizbuch.',
        );
      }
    }
  }

  Future<bool> _throwAway() async =>
      await openDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Fotos verwerfen?'),
          content: const Text('Sie liegen noch in keinem Notizbuch.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Verwerfen'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Notizbuch wählen'),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> _learnFrom(List<String> paths) => _perform(
    () => learnNotes(context, _system, [
      for (final path in paths) (path: path, name: notebookName(path)),
    ]),
    'Die Karteikarten ließen sich nicht öffnen oder speichern',
  );

  Future<void> _readAsText(FileSystemFile<NoteFile> file) => _perform(() async {
    final note = await _load(file);
    if (!mounted) return;
    if (note == null) {
      return _say('Dieses Notizbuch ist geschützt. Öffne es zum Lesen.');
    }
    final page = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (context) => ReaderPage(
          note: note,
          title: file.fileNameWithoutExtension,
          onOpen: (page) => Navigator.pop(context, page),
        ),
      ),
    );
    if (page != null && mounted) {
      await _openPage(NotesHomeState._clean(file.path), page);
    }
  }, 'Das Notizbuch ließ sich nicht lesen');
}
