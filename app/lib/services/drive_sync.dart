import 'dart:async';
import 'dart:io';

import 'package:butterfly/services/google_auth.dart';
import 'package:butterfly/services/logger.dart';
import 'package:butterfly/services/trash.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:notiz_sync/notiz_sync.dart';

enum DriveStatus { signedOut, idle, syncing, offline, signInAgain, problem }

class DriveState {
  final DriveStatus status;
  final String? email;
  final DateTime? lastSync;

  /// What went wrong or needs a decision, in words for the person.
  final String? message;

  /// Many files are gone. They are only deleted on the other side if the
  /// person confirms it.
  final bool needsConfirmation;
  const DriveState(
    this.status, {
    this.email,
    this.lastSync,
    this.message,
    this.needsConfirmation = false,
  });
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

/// Keeps the notes and Google Drive equal while the app runs: every few
/// seconds, when the app comes back to the front, after a note is closed, and
/// whenever the person asks for it.
class DriveSync extends Cubit<DriveState> with WidgetsBindingObserver {
  final SecretStore secrets;
  final http.Client client;
  final Duration interval;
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

  static String _clean(String path) =>
      path.split('/').where((e) => e.isNotEmpty).join('/');

  GoogleAccount? _account;
  GoogleClient _client = GoogleClient.builtIn;
  GoogleAuth? _auth;
  SyncEngine? _engine;
  Timer? _timer;
  bool _busy = false, _paused = false;
  int _failures = 0;

  DriveSync({
    SecretStore? secrets,
    http.Client? client,
    this.interval = const Duration(seconds: 5),
    this.openStore = openNoteStore,
    this.createRemote,
  }) : secrets = secrets ?? _KeyStore(),
       client = client ?? http.Client(),
       super(const DriveState(DriveStatus.signedOut));

  GoogleClient get googleClient => _client;

  Future<void> start() async {
    WidgetsBinding.instance.addObserver(this);
    try {
      final id = await secrets.read('client'),
          token = await secrets.read('token'),
          email = await secrets.read('email');
      if (id != null) {
        _client = GoogleClient(id, await secrets.read('secret') ?? '');
      }
      if (token == null) return;
      await _connect(GoogleAccount(email ?? 'Google-Konto', token));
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

  Future<void> signIn(Future<bool> Function(Uri url) open) async {
    final auth = GoogleAuth(googleClient: _client, client: client);
    final account = await auth.signIn(open);
    await secrets.write('token', account.refreshToken);
    await secrets.write('email', account.email);
    _auth = auth;
    await _connect(account);
  }

  /// Stops syncing. Notes stay on this device and in Google Drive.
  Future<void> signOut() async {
    _timer?.cancel();
    _account = null;
    _engine = null;
    await secrets.write('token', null);
    await secrets.write('email', null);
    emit(const DriveState(DriveStatus.signedOut));
  }

  Future<void> _connect(GoogleAccount account) async {
    final auth = _auth ??= GoogleAuth(googleClient: _client, client: client);
    _account = account;
    Future<String> token({bool refresh = false}) =>
        auth.token(account, refresh: refresh);
    _engine = SyncEngine(
      local: await openStore(),
      remote:
          createRemote?.call(token) ??
          DriveRemote(client: client, token: token, rootName: 'Inkaro'),
      account: account.email,
      deviceName: Platform.isAndroid ? 'Tablet' : 'PC',
      isOpen: isOpen,
    );
    _failures = 0;
    unawaited(syncNow());
  }

  void _schedule() {
    _timer?.cancel();
    if (_engine == null || _paused || isClosed) return;
    // Ask less often while there is no connection.
    final factor = 1 << _failures.clamp(0, 5);
    _timer = Timer(interval * factor, () => _run(false));
  }

  /// The button "sync now".
  Future<void> syncNow({bool allowMassDeletion = false}) =>
      _run(true, allowMassDeletion: allowMassDeletion);

  Future<void> _run(bool full, {bool allowMassDeletion = false}) async {
    final engine = _engine, account = _account;
    if (engine == null || account == null || _busy) return;
    _busy = true;
    _timer?.cancel();
    final before = state;
    if (full) _emit(DriveStatus.syncing);
    try {
      final report = full
          ? await engine.sync(allowMassDeletion: allowMassDeletion)
          : await engine.syncIfNeeded();
      _failures = 0;
      if (engine != _engine) return;
      for (final MapEntry(:key, :value) in report.problems.entries) {
        talker.warning('Abgleich von $key: $value');
      }
      if (report.changed) {
        talker.info(
          'Abgleich: ${report.uploaded} hoch, ${report.downloaded} geladen, '
          '${report.moved} verschoben, ${report.trashed} in den Papierkorb',
        );
        _filesChanged.add(null);
      }
      final message = [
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
      if (_failures == 1) talker.warning('Google Drive: $error');
      _emit(DriveStatus.offline, lastSync: before.lastSync);
    } on RemoteAuthException catch (error) {
      _failures = 5;
      talker.warning('Google-Anmeldung: $error');
      _emit(
        DriveStatus.signInAgain,
        lastSync: before.lastSync,
        message: 'Bitte melde dich neu bei Google an.',
      );
    } on MassDeletionException catch (error) {
      _failures = 5;
      talker.warning('$error');
      _emit(
        DriveStatus.problem,
        lastSync: before.lastSync,
        message: '$error',
        needsConfirmation: true,
      );
    } catch (error, stackTrace) {
      _failures++;
      talker.error('Abgleich fehlgeschlagen', error, stackTrace);
      _emit(
        DriveStatus.problem,
        lastSync: before.lastSync,
        message: 'Der Abgleich ging nicht. Es wird erneut versucht.',
      );
    } finally {
      _busy = false;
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
        email: _account?.email,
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
        unawaited(_run(false));
      case AppLifecycleState.paused:
        // Bring the last strokes to safety before the system stops the app.
        _paused = true;
        unawaited(_run(false));
      default:
    }
  }

  @override
  Future<void> close() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    _filesChanged.close();
    return super.close();
  }
}
