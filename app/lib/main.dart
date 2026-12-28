import 'dart:async';

import 'package:butterfly/models/defaults.dart';
import 'package:butterfly/services/own_pictures.dart';
import 'package:butterfly/dialogs/design.dart';
import 'package:butterfly/models/design.dart';
import 'package:butterfly/services/pen_button.dart';
import 'package:butterfly/widgets/feel.dart';

import 'dart:io';

import 'package:args/args.dart';
import 'package:butterfly/renderers/renderer.dart';
import 'package:butterfly/services/page_code.dart';
import 'package:butterfly/services/page_effects.dart';
import 'package:butterfly/views/home/place.dart';
import 'package:butterfly/views/page_code.dart';
import 'package:butterfly/widgets/look.dart';
import 'package:butterfly/widgets/focus_ring.dart';
import 'package:butterfly/widgets/motion.dart';
import 'package:butterfly/services/favorites.dart';
import 'package:butterfly/services/folder_looks.dart';
import 'package:butterfly/services/open_tabs.dart';
import 'package:butterfly/services/usage.dart';
import 'package:butterfly/services/worlds.dart';
import 'package:butterfly/services/claude_chapters.dart';
import 'package:butterfly/services/drive_sync.dart';
import 'package:butterfly/services/google_calendar.dart';
import 'package:butterfly/services/google_mirror.dart';
import 'package:butterfly/services/google_tasks.dart';
import 'package:butterfly/services/weather.dart';
import 'package:butterfly/services/other_calendars.dart';
import 'package:butterfly/services/day_log.dart';
import 'package:butterfly/services/own_events.dart';
import 'package:butterfly/services/own_tasks.dart';
import 'package:butterfly/services/note_shares.dart';
import 'package:butterfly/services/pdf_copies.dart';
import 'package:butterfly/services/task_widget.dart';
import 'package:butterfly/services/obsidian_sync.dart';
import 'package:butterfly/api/device_memory.dart';
import 'package:butterfly/api/close.dart';
import 'package:butterfly/api/file_system.dart';
import 'package:butterfly/api/intent.dart';
import 'package:butterfly/services/sync.dart';
import 'package:butterfly/services/backup.dart';
import 'package:butterfly/settings/connection.dart';
import 'package:dynamic_color/dynamic_color.dart';
import 'package:flutter/scheduler.dart' show timeDilation;
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:butterfly/src/generated/i18n/app_localizations.dart';
import 'package:flutter_web_plugins/url_strategy.dart';
import 'package:go_router/go_router.dart';
import 'package:lw_file_system/lw_file_system.dart';
import 'package:lw_sysapi/lw_sysapi.dart';
import 'package:material_leap/material_leap.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:settings_leap/settings_leap.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:window_manager/window_manager.dart';
import 'package:flutter_localized_locales/flutter_localized_locales.dart';
import 'package:keybinder/keybinder.dart';
import 'package:talker_flutter/talker_flutter.dart';

import 'cubits/settings.dart';
import 'embed/embedding.dart';
import 'settings/home.dart';
import 'setup.dart' if (dart.library.js_interop) 'setup_web.dart';
import 'theme.dart';
import 'views/error.dart';
import 'views/home/page.dart';
import 'views/main.dart';
import 'services/app_symbol.dart';
import 'services/logger.dart';
import 'services/font.dart';

Future<void> main([List<String> args = const []]) async {
  WidgetsFlutterBinding.ensureInitialized();
  initLogger();
  await Future.wait([rotatePersistedLogs(), DeviceMemory.initialize()]);
  talker.info('App started');
  usePathUrlStrategy();

  final prefs = await SharedPreferences.getInstance();
  Favorites.load(prefs);
  FolderLooks.load(prefs);
  Worlds.load(prefs);
  Usage.load(prefs);
  OpenTabs.load(prefs);
  final settingsCubit = SettingsCubit(prefs)..followClock();
  unawaited(OwnPicture.loadAll());
  await connectionEncryptionPasswordStorage.preload(
    settingsCubit.state.connections,
  );
  await setup(nativeTitleBar: settingsCubit.state.nativeTitleBar);
  var initialLocation = '/';
  final argParser = ArgParser();
  argParser.addOption('path', abbr: 'p');
  final result = argParser.parse(args);
  Object? initialExtra;
  if (result.arguments.isNotEmpty && !kIsWeb) {
    var path = result.arguments[0].replaceAll('\\', '/');
    final file = File(path);
    if (await file.exists()) {
      final directory = Directory(await getButterflyDocumentsDirectory());
      // Test if file is in directory
      if (file.path.startsWith(directory.path)) {
        // Relative path
        initialLocation = Uri(
          pathSegments: [
            '',
            'local',
            ...file.path.replaceFirst(directory.path, '').split('/').sublist(1),
          ],
        ).toString();
      } else {
        initialLocation = Uri(
          pathSegments: ['', 'native'],
          queryParameters: {'path': file.path},
        ).toString();
      }
    }
  }
  if (initialLocation == '/') {
    final settings = settingsCubit.state;
    switch (settings.onStartup) {
      case .openHomeScreen:
        break;
      case .openLastNote:
        final lastNote = settings.history.firstOrNull;
        if (lastNote == null) break;
        initialLocation = Uri(
          path: '/new',
          queryParameters: {'remote': lastNote.remote, 'path': lastNote.path},
        ).toString();
      case .openNewNote:
        initialLocation = '/new';
    }
  }

  final clipboardManager = await SysAPI.getClipboardManager();
  overrideButterflyDirectory = result['path'];
  unawaited(PenButton.instance.start());
  runApp(
    MultiRepositoryProvider(
      providers: [
        RepositoryProvider<ClipboardManager>(
          create: (context) => clipboardManager,
        ),
      ],
      child: ButterflyApp(
        settingsCubit: settingsCubit,
        initialLocation: initialLocation,
        initialExtra: initialExtra,
        fullScreen: await isFullScreen(),
      ),
    ),
  );
}

const kUnsupportedLanguages = [];

List<Locale> getLocales() => AppLocalizations.supportedLocales;

class ButterflyApp extends StatelessWidget {
  final String initialLocation;
  final SettingsCubit settingsCubit;
  final Object? initialExtra;
  final bool fullScreen;
  final bool debugShowCheckedModeBanner;

  ButterflyApp({
    super.key,
    required this.settingsCubit,
    this.fullScreen = false,
    this.initialLocation = '/',
    this.initialExtra,
    this.debugShowCheckedModeBanner = true,
  });

  late final GoRouter _router = .new(
    initialLocation: initialLocation,
    initialExtra: initialExtra,
    restorationScopeId: 'router',
    observers: [TalkerRouteObserver(talker), GlassObserver()],
    errorBuilder: (context, state) =>
        ErrorPage(message: state.error.toString()),
    routes: [
      GoRoute(
        name: 'home',
        path: '/',
        builder: (context, state) {
          return const HomePage();
        },
        routes: [
          GoRoute(
            path: 'settings',
            builder: (context, state) => const SettingsPage(),
          ),
          for (final id in settingsTree.pageIds)
            GoRoute(
              path: 'settings/${settingsLeapPagePath(id)}',
              builder: (context, state) => SettingsDetailsPage(
                id: id,
                focusedId: state.extra is String ? state.extra as String : null,
              ),
            ),
          GoRoute(
            path: 'settings/connections/:id',
            name: 'connection',
            builder: (context, state) =>
                ConnectionSettingsPage(remote: state.pathParameters['id']!),
          ),
          GoRoute(
            name: 'new',
            path: 'new',
            onExit: kIsWeb ? ProjectPage.onExit : null,
            builder: (context, state) {
              final defaultRemote = context
                  .read<SettingsCubit>()
                  .state
                  .defaultRemote;
              return ProjectPage(
                data: state.extra,
                initialDirectory: state.uri.queryParameters['directory'],
                isNewDocument:
                    state.extra != null ||
                    (state.uri.queryParameters['path']?.isEmpty ?? true),
                location: AssetLocation(
                  remote: state.uri.queryParameters['remote'] ?? defaultRemote,
                  path: state.uri.queryParameters['path'] ?? '',
                ),
              );
            },
          ),
          GoRoute(
            path: 'blatt',
            builder: (context, state) => PageCodeRoute(
              code: PageCode.fromQuery(state.uri.queryParameters),
            ),
          ),
          GoRoute(
            path: 'start/:place',
            builder: (context, state) =>
                PlaceRoute(place: state.pathParameters['place'] ?? ''),
          ),
          GoRoute(
            path: 'design',
            builder: (context, state) => DesignRoute(
              design: Design.parseCode(state.uri.queryParameters['d']),
            ),
          ),
          GoRoute(
            name: 'connect',
            path: 'connect',
            builder: (context, state) {
              final url = state.uri.queryParameters['url'];
              final options = state.extra;
              return ProjectPage(
                data: options is CollaborationSettings ? null : options,
                uri: url,
                collaborationSettings: options is CollaborationSettings
                    ? options
                    : null,
              );
            },
          ),
          GoRoute(
            name: 'local',
            path: 'local/:path(.*)',
            onExit: kIsWeb ? ProjectPage.onExit : null,
            builder: (context, state) {
              final path = state.pathParameters['path'];
              return ProjectPage(
                data: state.extra,
                type: state.uri.queryParameters['type'] ?? '',
                location: AssetLocation.local(path ?? ''),
              );
            },
          ),
          GoRoute(
            name: 'remote',
            path: 'remote/:remote/:path(.*)',
            onExit: kIsWeb ? ProjectPage.onExit : null,
            builder: (context, state) {
              final remote = Uri.decodeComponent(
                state.pathParameters['remote'] ?? '',
              );
              final path = state.pathParameters['path'];
              return ProjectPage(
                data: state.extra,
                type: state.uri.queryParameters['type'] ?? '',
                location: AssetLocation(remote: remote, path: path ?? ''),
              );
            },
          ),
          GoRoute(
            path: 'native',
            name: 'native',
            builder: (context, state) {
              return ProjectPage(
                location: AssetLocation.local(
                  state.uri.queryParameters['path'] ?? '',
                ),
                absolute: true,
                type: state.uri.queryParameters['type'] ?? '',
                data: state.extra,
              );
            },
          ),
          GoRoute(
            path: 'native/:path(.*)',
            name: 'native-path',
            builder: (context, state) {
              final path = state.pathParameters['path'] ?? '';
              return ProjectPage(
                location: AssetLocation.local(
                  path.startsWith('/') ? path : '/$path',
                ),
                absolute: true,
              );
            },
          ),
        ],
      ),
      GoRoute(
        name: 'embed',
        path: '/embed',
        builder: (context, state) {
          return ProjectPage(
            embedding: Embedding.fromQuery(state.uri.queryParameters),
            data: state.extra,
          );
        },
      ),
      GoRoute(
        path: '/intent',
        builder: (context, state) {
          return FutureBuilder<(String, Uint8List)?>(
            future: !kIsWeb && Platform.isAndroid ? getImportIntent() : null,
            builder: (context, snapshot) {
              if (snapshot.connectionState == .done) {
                final type = snapshot.data?.$1;
                final data = snapshot.data?.$2;
                return ProjectPage(
                  location: AssetLocation.local(
                    state.pathParameters['path'] ?? '',
                  ),
                  type: type ?? '',
                  data: data,
                );
              }
              return const Loading();
            },
          );
        },
      ),
    ],
  );

  // This widget is the root of your application.
  @override
  Widget build(BuildContext context) {
    return DynamicColorBuilder(
      builder: (lightDynamic, darkDynamic) => MultiBlocProvider(
        providers: [
          BlocProvider(
            create: (context) {
              if (!kIsWeb && isWindow) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (!context.mounted) return;
                  settingsCubit.setTheme(context);
                  final window = WindowManager.instance.getCurrent();
                  window?.show();
                  window?.dispose();
                });
              }
              _applySymbol(settingsCubit.state);
              _applyTempo(settingsCubit.state);
              return settingsCubit;
            },
          ),
          BlocProvider(
            create: (context) {
              final cubit = WindowCubit(fullScreen: fullScreen);
              if (!fullScreen &&
                  !kIsWeb &&
                  context.read<SettingsCubit>().state.startInFullScreen) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (!cubit.isClosed) cubit.changeFullScreen(true);
                });
              }
              return cubit;
            },
          ),
        ],
        child: _buildApp(lightDynamic, darkDynamic),
      ),
    );
  }

  Widget _buildApp(ColorScheme? lightDynamic, ColorScheme? darkDynamic) {
    final virtualWindowFrameBuilder = VirtualWindowFrameInit();
    return BlocConsumer<SettingsCubit, ButterflySettings>(
      listenWhen: (previous, current) =>
          previous.design != current.design ||
          previous.hasFlag(Worlds.seasonFlag) !=
              current.hasFlag(Worlds.seasonFlag) ||
          previous.theme != current.theme ||
          previous.kitData != current.kitData,
      listener: (context, state) {
        _applySymbol(state);
        _applyTempo(state);
      },
      buildWhen: (previous, current) =>
          previous.theme != current.theme ||
          previous.appFont != current.appFont ||
          previous.localeTag != current.localeTag ||
          previous.design != current.design ||
          previous.density != current.density ||
          previous.highContrast != current.highContrast ||
          previous.hasFlag(glassFlag) != current.hasFlag(glassFlag) ||
          previous.kitData != current.kitData ||
          previous.showsEverything != current.showsEverything ||
          previous.glassStrength != current.glassStrength,
      // Some folders bring their own colours along.
      builder: (context, state) => ListenableBuilder(
        listenable: Worlds.changes,
        builder: (context, _) => MaterialApp.router(
          debugShowCheckedModeBanner: debugShowCheckedModeBanner,
          // Much of the app is only there in German. Without a choice a mix of
          // two languages would show.
          locale: state.locale ?? const Locale('de'),
          title: applicationName,
          restorationScopeId: 'app',
          routeInformationProvider: _router.routeInformationProvider,
          routeInformationParser: _router.routeInformationParser,
          routerDelegate: _router.routerDelegate,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            LocaleNamesLocalizationsDelegate(),
            LeapLocalizations.delegate,
            KeybinderLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          builder: (context, child) {
            if (!kIsWeb && isWindow && !state.nativeTitleBar) {
              child = virtualWindowFrameBuilder(context, child);
            }
            child = MultiBlocProvider(
              providers: [
                BlocProvider(lazy: false, create: (_) => DriveSync()..start()),
                BlocProvider(
                  lazy: false,
                  create: (_) => ObsidianSync()..start(),
                ),
                BlocProvider(
                  lazy: false,
                  create: (context) => GoogleTasks(
                    secrets: context.read<DriveSync>().secrets,
                    client: context.read<DriveSync>().client,
                    googleClient: () => context.read<DriveSync>().googleClient,
                  )..start(),
                ),
                BlocProvider(
                  create: (context) => GoogleCalendar(
                    secrets: context.read<DriveSync>().secrets,
                    client: context.read<DriveSync>().client,
                    googleClient: () => context.read<DriveSync>().googleClient,
                  )..start(),
                ),
                BlocProvider(
                  create: (context) =>
                      Weather(client: context.read<DriveSync>().client)
                        ..start(),
                ),
                BlocProvider(lazy: false, create: (_) => OwnTasks()..load()),
                BlocProvider(
                  create: (context) =>
                      OwnEvents()
                        ..start(context.read<DriveSync>().filesChanged),
                ),
                BlocProvider(
                  create: (context) =>
                      DayLog()..start(context.read<DriveSync>().filesChanged),
                ),
                BlocProvider(
                  lazy: false,
                  create: (context) => GoogleMirror(
                    own: context.read<OwnEvents>(),
                    secrets: context.read<DriveSync>().secrets,
                    client: context.read<DriveSync>().client,
                    googleClient: () => context.read<DriveSync>().googleClient,
                  )..start(),
                ),
                BlocProvider(
                  create: (context) => OtherCalendars(
                    secrets: context.read<DriveSync>().secrets,
                    client: context.read<DriveSync>().client,
                  )..start(),
                ),
                BlocProvider(
                  lazy: false,
                  create: (context) =>
                      PdfCopies(context.read<DriveSync>())..start(),
                ),
                BlocProvider(
                  lazy: false,
                  create: (context) =>
                      ClaudeChapters(context.read<DriveSync>())..start(),
                ),
                BlocProvider(
                  lazy: false,
                  create: (context) =>
                      NoteShares(context.read<DriveSync>())..start(),
                ),
              ],
              child: TaskWidgetLink(child: child ?? Container()),
            );
            PenRenderer.hidesSecrets = PageEffect.secret.isOn(state);
            DocumentDefaults.shortBar = !state.showsEverything;
            return RepositoryProvider(
              create: ButterflyFileSystem.build,
              dispose: (fileSystem) => fileSystem.dispose(),
              child: RepositoryProvider(
                create: (context) =>
                    FontService(context.read<ButterflyFileSystem>()),
                child: RepositoryProvider(
                  create: (context) =>
                      SyncService(context, context.read<ButterflyFileSystem>()),
                  dispose: (service) => service.dispose(),
                  lazy: false,
                  child: RepositoryProvider(
                    create: (context) =>
                        BackupService(context.read<ButterflyFileSystem>()),
                    dispose: (service) => service.dispose(),
                    lazy: false,
                    child: _WindowCloseGuard(
                      child: Look(
                        accent: accentInUse(
                          Worlds.designOf(state),
                          state.kit,
                          Theme.of(context).brightness == Brightness.dark,
                        ),
                        glass: state.hasFlag(glassFlag),
                        strength: state.glassStrength,
                        kit: state.kit,
                        child: ThemeReveal(
                          child: FocusRing(
                            child: TapOrigin(child: GlassTheme(child: child)),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
          supportedLocales: getLocales(),
          themeMode: state.theme,
          theme: getThemeData(
            Worlds.designOf(state),
            false,
            state.density.toFlutter(),
            null,
            state.highContrast,
            state.appFont,
            state.kit,
          ),
          darkTheme: getThemeData(
            Worlds.designOf(state),
            true,
            state.density.toFlutter(),
            null,
            state.highContrast,
            state.appFont,
            state.kit,
          ),
        ),
      ),
    );
  }
}

/// The colour the symbol of the app was last made for.
Color? _symbolOf;

void _applySymbol(ButterflySettings state) {
  final dark = switch (state.theme) {
    ThemeMode.dark => true,
    ThemeMode.light => false,
    ThemeMode.system =>
      WidgetsBinding.instance.platformDispatcher.platformBrightness ==
          Brightness.dark,
  };
  final accent = accentInUse(Worlds.usualDesign(state), state.kit, dark);
  if (_symbolOf == accent) return;
  _symbolOf = accent;
  applyAppSymbol(accent);
}

/// Every animation runs on the same clock, so this one knob is enough.
void _applyTempo(ButterflySettings state) {
  final pace = 1 / state.kit.tempo;
  if (timeDilation != pace) timeDilation = pace;
}

class _WindowCloseGuard extends StatefulWidget {
  final Widget child;

  const _WindowCloseGuard({required this.child});

  @override
  State<_WindowCloseGuard> createState() => _WindowCloseGuardState();
}

class _WindowCloseGuardState extends State<_WindowCloseGuard> {
  late final CloseSubscription _closeSubscription;

  @override
  void initState() {
    super.initState();
    _closeSubscription = onPreventClose(context, () => null);
  }

  @override
  void dispose() {
    _closeSubscription.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

// `appFlavor` is supplied by Flutter's --flavor option on every supported
// platform. Keep the Dart define fallback for older invocation scripts.
const flavor = appFlavor ?? String.fromEnvironment('flavor');
const isNightly =
    flavor == 'nightly' || flavor == 'dev' || flavor == 'development';
const shortApplicationName = isNightly ? 'Inkaro Test' : 'Inkaro';
const applicationName = shortApplicationName;
const logoAsset = isNightly ? 'images/nightly.png' : 'images/logo.png';

const applicationMinorVersion = '2.6';

Future<String> getCurrentVersion() async {
  const envVersion = String.fromEnvironment('version');
  if (envVersion.isNotEmpty) return envVersion;
  final info = await PackageInfo.fromPlatform();
  return info.version;
}
