import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:butterfly/services/google_auth.dart';
import 'package:butterfly/services/logger.dart';
import 'package:butterfly/services/note_merge.dart';
import 'package:butterfly/services/trash.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:crypto/crypto.dart' show md5;
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:notiz_sync/notiz_sync.dart';

/// Where the notes are kept besides this device.
enum SyncTarget {
  google('Google Drive'),
  nextcloud('Nextcloud'),
  webdav('WebDAV-Server'),
  folder('Ordner');

  final String label;
  const SyncTarget(this.label);
}

enum DriveStatus { signedOut, idle, syncing, offline, signInAgain, problem }

class DriveState {
  final DriveStatus status;
  final SyncTarget service;

  /// The account, the server or the folder.
  final String? email;
  final DateTime? lastSync;

  /// What went wrong or needs a decision, in words for the person.
  final String? message;

  /// Many files are gone. They are only deleted on the other side if the
  /// person confirms it.
  final bool needsConfirmation;
  const DriveState(
    this.status, {
    this.service = SyncTarget.google,
    this.email,
    this.lastSync,
    this.message,
    this.needsConfirmation = false,
  });
}

/// What a look into the backup found.
class BackupCheck {
  /// Notes on this device, and how many of them are just the same out there.
  final int notes, safe;

  /// Notes that are missing or older on the other side.
  final List<String> missing;

  /// Notes that were fetched on trial, and those that did not open.
  final List<String> tried, broken;
  const BackupCheck({
    required this.notes,
    required this.safe,
    this.missing = const [],
    this.tried = const [],
    this.broken = const [],
  });

  bool get isGood => missing.isEmpty && broken.isEmpty;
}

/// Where the sign-in is kept: the key store of Windows or Android.
abstract interface class SecretStore {
  Future<String?> read(String key);
  Future<void> write(String key, String? value);
}

class _KeyStore implements SecretStore {
  static const _storage = FlutterSecureStorage();
  @override
  Future<String?> read(String key) => _storage.read(key: 'inkaro.$key');
  @override
  Future<void> write(String key, String? value) => value == null
      ? _storage.delete(key: 'inkaro.$key')
      : _storage.write(key: 'inkaro.$key', value: value);
}

/// Keeps the notes and one cloud or folder equal while the app runs: every few
/// seconds while somebody uses it, more rarely while it only lies there, when
/// it comes back to the front or goes away, and whenever the person asks.
class DriveSync extends Cubit<DriveState> with WidgetsBindingObserver {
  final SecretStore secrets;
  final http.Client client;
  final Duration interval;

  /// How often to look while nobody touches the app and nothing arrives.
  final Duration restingInterval;
  final Future<LocalStore> Function() openStore;
  final RemoteStore Function(Future<String> Function({bool refresh}) token)?
  createRemote;

  /// Called after files on this device were changed by a sync.
  final _filesChanged = StreamController<void>.broadcast();
  Stream<void> get filesChanged => _filesChanged.stream;

  static final _open = <String, int>{};

  /// Marks a note as open in the editor, so that it is not replaced meanwhile.
  static void opened(String path) =>
      _open.update(_clean(path), (e) => e + 1, ifAbsent: () => 1);
  static void closed(String path) {
    final count = (_open[_clean(path)] ?? 0) - 1;
    count > 0 ? _open[_clean(path)] = count : _open.remove(_clean(path));
  }

  static bool isOpen(String path) => _open.containsKey(_clean(path));

  static bool get anyOpen => _open.isNotEmpty;

  static String _clean(String path) =>
      path.split('/').where((e) => e.isNotEmpty).join('/');

  String? _account;
  SyncTarget _service = SyncTarget.google;
  GoogleClient _client = GoogleClient.builtIn;
  GoogleAuth? _auth;
  SyncEngine? _engine;
  Timer? _timer;
  bool _busy = false, _paused = false, _started = false;
  Future<void>? _running;
  int _failures = 0;
  final _sinceUse = Stopwatch()..start(), _sinceLook = Stopwatch();

  DriveSync({
    SecretStore? secrets,
    http.Client? client,
    this.interval = const Duration(seconds: 5),
    Duration? restingInterval,
    this.openStore = openNoteStore,
    this.createRemote,
  }) : restingInterval =
           restingInterval ??
           Duration(seconds: Platform.isAndroid || Platform.isIOS ? 30 : 10),
       secrets = secrets ?? _KeyStore(),
       client = client ?? http.Client(),
       super(const DriveState(DriveStatus.signedOut));

  GoogleClient get googleClient => _client;

  Future<void> start() async {
    _started = true;
    WidgetsBinding.instance.addObserver(this);
    GestureBinding.instance.pointerRouter.addGlobalRoute(_used);
    HardwareKeyboard.instance.addHandler(_typed);
    try {
      final id = await secrets.read('client'),
          token = await secrets.read('token'),
          email = await secrets.read('email');
      if (id != null) {
        _client = GoogleClient(id, await secrets.read('secret') ?? '');
      }
      final service = SyncTarget.values
          .asNameMap()[await secrets.read('service') ?? ''];
      if (service != null && service != SyncTarget.google) {
        final place = jsonDecode(await secrets.read('place') ?? '{}') as Map;
        return service == SyncTarget.folder
            ? await _useFolder(
                Directory(place['path'] as String),
                place['mark'] as String,
              )
            : await _useServer(
                service,
                Uri.parse(place['url'] as String),
                place['user'] as String,
                place['password'] as String,
              );
      }
      if (token == null) return;
      await _useGoogle(GoogleAccount(email ?? 'Google-Konto', token));
    } catch (error, stackTrace) {
      talker.error('Anmeldung nicht lesbar', error, stackTrace);
      emit(
        DriveState(
          DriveStatus.problem,
          message: 'Die gespeicherte Anmeldung ist nicht lesbar.',
        ),
      );
    }
  }

  Future<void> setClient(GoogleClient client) async {
    await secrets.write('client', client.id);
    await secrets.write('secret', client.secret);
    _client = client;
    _auth = null;
  }

  Future<void> signIn(
    Future<bool> Function(Uri url) open, {
    Future<void>? cancelled,
  }) async {
    final auth = GoogleAuth(googleClient: _client, client: client);
    final account = await auth.signIn(open, cancelled: cancelled);
    await _forgetPlace();
    await secrets.write('token', account.refreshToken);
    await secrets.write('email', account.email);
    _auth = auth;
    await _useGoogle(account);
  }

  /// Opens the browser, where the Nextcloud asks for the permission.
  Future<void> signInNextcloud(
    Uri server,
    Future<bool> Function(Uri url) open, {
    bool Function()? cancelled,
  }) async {
    final login = await NextcloudLogin(client)
        .signIn(server, open, cancelled: cancelled);
    await connectServer(
      login.files,
      login.user,
      login.password,
      service: SyncTarget.nextcloud,
    );
  }

  Future<void> connectServer(
    Uri folder,
    String user,
    String password, {
    SyncTarget service = SyncTarget.webdav,
  }) async {
    // Refuses servers on which two devices could overwrite each other.
    await WebDavRemote(
      client: client,
      root: folder,
      user: user,
      password: password,
    ).connect();
    await _remember(service, {
      'url': '$folder',
      'user': user,
      'password': password,
    });
    await _useServer(service, folder, user, password);
  }

  /// Uses a folder on another drive, in the home network or of another cloud
  /// program such as OneDrive or Dropbox.
  Future<void> connectFolder(Directory chosen) async {
    final store = await openStore();
    final place = await FolderRemote.connect(chosen, store.root);
    await _remember(SyncTarget.folder, {
      'path': place.folder.path,
      'mark': place.mark,
    });
    await _useFolder(place.folder, place.mark);
  }

  Future<void> _remember(SyncTarget service, Map<String, String> place) async {
    await secrets.write('token', null);
    await secrets.write('email', null);
    await secrets.write('place', jsonEncode(place));
    await secrets.write('service', service.name);
  }

  Future<void> _forgetPlace() async {
    await secrets.write('service', null);
    await secrets.write('place', null);
  }

  /// Stops syncing. Notes stay on this device and where they were synced to.
  Future<void> signOut() async {
    _timer?.cancel();
    _account = null;
    _engine = null;
    _remote = null;
    await _forgetPlace();
    await secrets.write('token', null);
    await secrets.write('email', null);
    emit(const DriveState(DriveStatus.signedOut));
  }

  Future<void> _useGoogle(GoogleAccount account) async {
    final auth = _auth ??= GoogleAuth(googleClient: _client, client: client);
    Future<String> token({bool refresh = false}) =>
        auth.token(account, refresh: refresh);
    _pdfs = DriveRemote(
      client: client,
      token: token,
      rootName: 'Inkaro PDF',
      mark: 'inkaropdf',
    );
    _shares = DriveRemote(
      client: client,
      token: token,
      rootName: 'Inkaro geteilt',
      mark: 'inkarolink',
    );
    final store = await openStore();
    await _connect(
      SyncTarget.google,
      account.email,
      account.email,
      createRemote?.call(token) ??
          DriveRemote(
            client: client,
            token: token,
            rootName: 'Inkaro',
            workFolder: Directory('${store.data.path}/Abgleich'),
          ),
    );
  }

  /// The second folder in Google Drive, with a PDF of every notebook. Null for
  /// other services and while nobody is signed in.
  DriveRemote? pdfRemote() => _engine == null ? null : _pdfs;
  DriveRemote? _pdfs;

  /// The folder with the notes, if it lies in Google Drive.
  DriveRemote? googleRemote() => switch (_remote) {
    final DriveRemote remote when _engine != null => remote,
    _ => null,
  };

  /// The third folder in Google Drive, with what others can open by a link.
  DriveRemote? shareRemote() => _engine == null ? null : _shares;
  DriveRemote? _shares;

  Future<void> _useServer(
    SyncTarget service,
    Uri folder,
    String user,
    String password,
  ) async {
    final store = await openStore();
    await _connect(
      service,
      '$user auf ${folder.host}',
      '$user $folder',
      WebDavRemote(
        client: client,
        root: folder,
        user: user,
        password: password,
        cache: File('${store.data.path}/webdav.json'),
      ),
    );
  }

  Future<void> _useFolder(Directory folder, String mark) => _connect(
    SyncTarget.folder,
    folder.path,
    'Ordner $mark',
    FolderRemote(folder, mark),
  );

  Future<void> _connect(
    SyncTarget service,
    String name,
    String account,
    RemoteStore remote,
  ) async {
    _timer?.cancel();
    // Two engines must never work on the notes at the same time.
    _engine = null;
    await _running;
    _remote = remote;
    final store = await openStore();
    if (service != SyncTarget.google) _pdfs = _shares = null;
    _service = service;
    _account = name;
    _engine = SyncEngine(
      local: store,
      remote: remote,
      account: account,
      deviceName: Platform.isAndroid ? 'Tablet' : 'PC',
      isOpen: isOpen,
      merge: mergeNotes,
    );
    _failures = 0;
    unawaited(syncNow());
  }

  bool get _resting => _sinceUse.elapsed > const Duration(minutes: 1);

  void _schedule() {
    _timer?.cancel();
    if (_engine == null || _paused || isClosed) return;
    // Ask less often while there is no connection.
    final factor = 1 << _failures.clamp(0, 5);
    final pause = interval * factor;
    _timer = Timer(
      _resting && restingInterval > pause ? restingInterval : pause,
      () => _run(false),
    );
  }

  /// The first touch after a rest looks at once for what is new.
  void _used(PointerEvent event) {
    if (event is! PointerDownEvent && event is! PointerScrollEvent) return;
    _wake();
  }

  bool _typed(KeyEvent event) {
    _wake();
    return false;
  }

  void _wake() {
    final rested = _resting;
    _sinceUse.reset();
    if (rested && !_paused && _failures == 0 && _sinceLook.elapsed > interval) {
      unawaited(_run(false));
    }
  }

  /// The button "sync now".
  Future<void> syncNow({bool allowMassDeletion = false}) =>
      _run(true, allowMassDeletion: allowMassDeletion);

  RemoteStore? _remote;

  /// Looks whether every note is really on the other side, and fetches a few to
  /// open them. Changes nothing. Null if nobody is signed in.
  Future<BackupCheck?> checkBackup({int samples = 3}) async {
    // First everything that still waits.
    await _running;
    await syncNow();
    await _running;
    final remote = _remote;
    if (remote == null || _engine == null || _busy) return null;
    final check = Completer<void>();
    _busy = true;
    _running = check.future;
    _timer?.cancel();
    try {
      final store = await openStore();
      final here = {
        for (final MapEntry(:key, :value) in (await store.list()).files.entries)
          // An open note is written to every few seconds.
          if (!isOpen(key)) key: value,
      };
      final there = {
        for (final file in (await remote.list()).files) file.path: file,
      };
      final missing = [
        for (final MapEntry(:key, :value) in here.entries)
          if (there[key]?.md5 != value) key,
      ];
      final notes = [
        for (final path in here.keys)
          if (path.toLowerCase().endsWith('.bfly') && !missing.contains(path))
            path,
      ]..shuffle();
      final tried = <String>[], broken = <String>[];
      for (final path in notes.take(samples)) {
        final bytes = await remote.download(there[path]!.id);
        final whole = '${md5.convert(bytes)}' == here[path];
        tried.add(path);
        if (!whole || !await compute(_opens, bytes)) broken.add(path);
      }
      return BackupCheck(
        notes: here.length,
        safe: here.length - missing.length,
        missing: missing,
        tried: tried,
        broken: broken,
      );
    } finally {
      _busy = false;
      check.complete();
      // The look may have swallowed the news of another device.
      unawaited(syncNow());
    }
  }

  static bool _opens(Uint8List bytes) {
    try {
      final file = NoteFile(bytes);
      return file.isEncrypted() || (file.load()?.isValid ?? false);
    } catch (_) {
      return false;
    }
  }

  Future<void> _run(
    bool full, {
    bool allowMassDeletion = false,
    bool now = false,
  }) {
    if (_busy) return Future.value();
    return _running = _runOnce(full, allowMassDeletion, now);
  }

  Future<void> _runOnce(bool full, bool allowMassDeletion, bool now) async {
    final engine = _engine, account = _account;
    if (engine == null || account == null || _busy) return;
    _busy = true;
    _timer?.cancel();
    final before = state;
    if (full) _emit(DriveStatus.syncing);
    try {
      final report = full
          ? await engine.sync(allowMassDeletion: allowMassDeletion)
          : await engine.syncIfNeeded(now: now);
      _failures = 0;
      if (engine != _engine) return;
      for (final MapEntry(:key, :value) in report.problems.entries) {
        talker.warning('Abgleich von $key: $value');
      }
      if (report.changed) {
        // Somebody is at work on the other device. Stay close.
        if (report.downloaded + report.moved + report.trashed > 0) {
          _sinceUse.reset();
        }
        talker.info(
          'Abgleich: ${report.uploaded} hoch, ${report.downloaded} geladen, '
          '${report.moved} verschoben, ${report.trashed} in den Papierkorb',
        );
        _filesChanged.add(null);
      }
      for (final path in report.merged) {
        talker.info('Zwei Fassungen zusammengeführt: $path');
      }
      final message = [
        if (report.merged.isNotEmpty)
          'Auf zwei Geräten geändert und zusammengeführt: '
              '${report.merged.join(', ')}',
        if (report.conflicts.isNotEmpty)
          'Auf zwei Geräten gleichzeitig geändert, beide Fassungen sind da: '
              '${report.conflicts.join(', ')}',
        if (report.problems.isNotEmpty)
          'Noch nicht abgeglichen: ${report.problems.keys.join(', ')}',
        if (report.waiting.isNotEmpty)
          'Neuere Fassung wartet, bis du die Notiz schließt: '
              '${report.waiting.join(', ')}',
      ].join('\n');
      _emit(
        report.problems.isEmpty ? DriveStatus.idle : DriveStatus.problem,
        lastSync: DateTime.now(),
        message: message.isEmpty ? null : message,
      );
    } on RemoteUnavailableException catch (error) {
      _failures++;
      if (engine != _engine) return;
      if (_failures == 1) talker.warning('${_service.label}: $error');
      _emit(DriveStatus.offline, lastSync: before.lastSync);
    } on RemoteAuthException catch (error) {
      if (engine != _engine) return;
      _failures = 5;
      talker.warning('Anmeldung bei ${_service.label}: $error');
      _emit(
        DriveStatus.signInAgain,
        lastSync: before.lastSync,
        message: _service == SyncTarget.google
            ? 'Bitte melde dich neu bei Google an und setze dabei das Häkchen '
                  'beim Zugriff auf Google Drive.'
            : '$error',
      );
    } on MassDeletionException catch (error) {
      if (engine != _engine) return;
      _failures = 5;
      talker.warning('$error');
      _emit(
        DriveStatus.problem,
        lastSync: before.lastSync,
        message: '$error',
        needsConfirmation: true,
      );
    } catch (error, stackTrace) {
      if (engine != _engine) return;
      _failures++;
      talker.error('Abgleich fehlgeschlagen', error, stackTrace);
      _emit(
        DriveStatus.problem,
        lastSync: before.lastSync,
        message: switch (error) {
          HttpException(:final message) => '$message Es wird erneut versucht.',
          _ => 'Der Abgleich ging nicht. Es wird erneut versucht.',
        },
      );
    } finally {
      _busy = false;
      _sinceLook
        ..reset()
        ..start();
      _schedule();
    }
  }

  void _emit(
    DriveStatus status, {
    DateTime? lastSync,
    String? message,
    bool needsConfirmation = false,
  }) {
    if (isClosed || _account == null) return;
    emit(
      DriveState(
        status,
        service: _service,
        email: _account,
        lastSync: lastSync ?? state.lastSync,
        message: message,
        needsConfirmation: needsConfirmation,
      ),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.resumed:
        _paused = false;
        _failures = 0;
        _sinceUse.reset();
        unawaited(_run(false));
      case AppLifecycleState.paused:
        // Bring the last strokes to safety before the system stops the app.
        _paused = true;
        unawaited(_lastLook());
      default:
    }
  }

  Future<void> _lastLook() async {
    // The open note is saved at the same moment. Send that state too.
    await _running;
    await Future<void>.delayed(const Duration(milliseconds: 500));
    if (_paused && !isClosed) await _run(false, now: true);
  }

  @override
  Future<void> close() {
    if (_started) {
      WidgetsBinding.instance.removeObserver(this);
      GestureBinding.instance.pointerRouter.removeGlobalRoute(_used);
      HardwareKeyboard.instance.removeHandler(_typed);
    }
    _timer?.cancel();
    _filesChanged.close();
    return super.close();
  }
}
