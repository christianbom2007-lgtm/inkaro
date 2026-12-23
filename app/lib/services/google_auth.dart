import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:butterfly/services/logger.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;
import 'package:notiz_sync/notiz_sync.dart';

/// Identifies this app to Google. Made once in the person's own Google Cloud
/// project, as a client of the type "Desktop app".
class GoogleClient {
  final String id, secret;
  const GoogleClient(this.id, this.secret);

  static const builtIn = GoogleClient(
    String.fromEnvironment('GOOGLE_CLIENT_ID'),
    String.fromEnvironment('GOOGLE_CLIENT_SECRET'),
  );

  bool get isValid => id.endsWith('.apps.googleusercontent.com');
}

class GoogleAccount {
  final String email, refreshToken;

  /// What the person has allowed. Known right after signing in only.
  final Set<String> granted;
  const GoogleAccount(this.email, this.refreshToken, [this.granted = const {}]);
}

/// The person closed the sign-in page or said no.
class SignInCancelled implements Exception {
  final String reason;
  const SignInCancelled(this.reason);
  @override
  String toString() => 'Anmeldung abgebrochen: $reason';
}

/// Waits until the app is in front again. Android takes the internet away from
/// apps in the background, and that is where this one is while the person signs
/// in with the browser.
Future<void> _untilInFront() async {
  if (!Platform.isAndroid && !Platform.isIOS) return;
  // Next to the browser on a split screen it is visible and has a network.
  bool visible() => switch (WidgetsBinding.instance.lifecycleState) {
    null || AppLifecycleState.resumed || AppLifecycleState.inactive => true,
    _ => false,
  };
  if (visible()) return;
  final back = Completer<void>();
  final listener = AppLifecycleListener(
    onStateChange: (_) {
      if (visible() && !back.isCompleted) back.complete();
    },
  );
  await back.future;
  listener.dispose();
}

/// Asks Android not to stop this app while the browser is in front. A stopped
/// app cannot answer the browser, which then waits forever.
Future<void> _stayAwake(bool awake) async {
  if (!Platform.isAndroid) return;
  try {
    await const MethodChannel('linwood.dev/butterfly')
        .invokeMethod<void>('stayAwake', awake);
  } catch (error, stackTrace) {
    talker.warning('Google', error, stackTrace);
  }
}

/// Signs in with Google in the browser and gets access to the files that this
/// app itself puts into Google Drive, and to no others.
class GoogleAuth {
  static const driveScope = 'https://www.googleapis.com/auth/drive.file';
  static const tasksScope = 'https://www.googleapis.com/auth/tasks';
  static const calendarScope =
      'https://www.googleapis.com/auth/calendar.readonly';

  /// Only calendars that this app itself made, and no others.
  static const ownCalendarScope =
      'https://www.googleapis.com/auth/calendar.app.created';

  /// What the person is asked to allow, several separated by spaces. Each
  /// feature asks for itself, so that nobody has to open more than they use.
  final String access;
  String get scope => '$access email';

  final GoogleClient googleClient;
  final http.Client client;
  final Uri authorizeUrl, tokenUrl;
  final DateTime Function() now;
  final Future<void> Function() untilInFront;
  final Future<void> Function(bool awake) stayAwake;

  /// How long to wait before asking again while there is no connection.
  final Duration retryAfter;

  String? _accessToken;
  DateTime? _expires;
  Future<String>? _refreshing;

  GoogleAuth({
    required this.googleClient,
    required this.client,
    this.access = driveScope,
    Uri? authorizeUrl,
    Uri? tokenUrl,
    this.now = DateTime.now,
    this.untilInFront = _untilInFront,
    this.stayAwake = _stayAwake,
    this.retryAfter = const Duration(seconds: 1),
  }) : authorizeUrl =
           authorizeUrl ??
           Uri.https('accounts.google.com', '/o/oauth2/v2/auth'),
       tokenUrl = tokenUrl ?? Uri.https('oauth2.googleapis.com', '/token');

  static String _random() {
    final random = Random.secure();
    return base64Url
        .encode(List.generate(48, (_) => random.nextInt(256)))
        .replaceAll('=', '');
  }

  /// Opens the sign-in page through [open] and waits for Google's answer on an
  /// address that only this device can reach.
  Future<GoogleAccount> signIn(
    Future<bool> Function(Uri url) open, {
    Duration timeout = const Duration(minutes: 15),
    Future<void>? cancelled,
  }) async {
    final verifier = _random(), state = _random();
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    try {
      await stayAwake(true);
      final redirect = 'http://127.0.0.1:${server.port}';
      // While Android holds the app still, an answer may already be waiting
      // when the time is up. It gets a moment to arrive.
      Never late() => throw const SignInCancelled('Zeit abgelaufen');
      final answer = _waitForCode(server, state);
      final code = Future.any([
        answer,
        Future<void>.delayed(timeout)
            .then((_) => answer.timeout(const Duration(seconds: 5))),
        if (cancelled != null)
          cancelled.then<String>(
            (_) => throw const SignInCancelled('Du hast abgebrochen'),
          ),
      ]).onError<TimeoutException>((_, _) => late());
      // A failure to open the browser is reported first.
      code.ignore();
      final opened = await open(
        authorizeUrl.replace(
          queryParameters: {
            'client_id': googleClient.id,
            'redirect_uri': redirect,
            'response_type': 'code',
            'scope': scope,
            'code_challenge': base64Url
                .encode(sha256.convert(ascii.encode(verifier)).bytes)
                .replaceAll('=', ''),
            'code_challenge_method': 'S256',
            'state': state,
            'access_type': 'offline',
            'prompt': 'consent',
          },
        ),
      );
      if (!opened) {
        throw const SignInCancelled('Der Browser ließ sich nicht öffnen');
      }
      final json = await _redeem({
        'code': await code,
        'code_verifier': verifier,
        'redirect_uri': redirect,
        'grant_type': 'authorization_code',
      });
      final refresh = json['refresh_token'];
      if (refresh is! String) {
        throw const RemoteAuthException('Google gab keinen dauerhaften Zugang');
      }
      final granted = (json['scope'] as String? ?? scope).split(' ').toSet();
      // One of several is enough. Google shows a tick box for each of them.
      if (!access.split(' ').any(granted.contains)) {
        throw const SignInCancelled(
          'Auf der Google-Seite fehlte das Häkchen beim Zugriff. Melde dich noch einmal an und setze es.',
        );
      }
      return GoogleAccount(_emailOf(json['id_token']), refresh, granted);
    } finally {
      await stayAwake(false);
      await server.close(force: true);
    }
  }

  /// The network may need a moment after the app came back to the front.
  Future<Map<String, dynamic>> _redeem(Map<String, String> fields) async {
    for (var attempt = 1; ; attempt++) {
      await untilInFront();
      try {
        return await _request(fields);
      } on RemoteUnavailableException {
        if (attempt == 6) rethrow;
        await Future<void>.delayed(retryAfter * attempt);
      }
    }
  }

  /// Browsers follow this link into the app. It carries no address, so the app
  /// comes to the front just as it was left.
  static const _back =
      'intent:#Intent;action=de.inkaro.app.ZURUECK;package=de.inkaro.app;end';

  static String _page(bool allowed) {
    final mobile = Platform.isAndroid;
    final text = !allowed
        ? 'Nicht angemeldet.'
        : mobile
        ? 'Fast fertig. Geh jetzt zurück zu Inkaro, '
              'dort wird die Anmeldung abgeschlossen.'
        : 'Angemeldet. Du kannst zu Inkaro zurückgehen.';
    return '<!doctype html><html lang="de"><meta charset="utf-8">'
        '<meta name="viewport" content="width=device-width">'
        '<title>Inkaro</title><body style="font:20px sans-serif;'
        'background:#14161b;color:#fff;display:grid;place-items:center;'
        'height:90vh;text-align:center;padding:0 24px"><div><p>$text</p>'
        '${mobile ? '<p><a href="$_back" style="display:inline-block;'
                  'margin-top:16px;padding:16px 28px;border-radius:28px;'
                  'background:#2f5fd0;color:#fff;text-decoration:none">'
                  'Zurück zu Inkaro</a></p>' : ''}'
        '</div>';
  }

  Future<String> _waitForCode(HttpServer server, String state) async {
    await for (final request in server) {
      final query = request.uri.queryParameters;
      final fits = query['state'] == state;
      final code = query['code'], error = query['error'];
      final done = fits && (code != null || error != null);
      request.response
        ..statusCode = done ? 200 : 404
        ..headers.contentType = ContentType.html
        ..write(done ? _page(code != null) : '');
      await request.response.close();
      if (!done) continue;
      if (code != null) return code;
      throw SignInCancelled(
        error == 'access_denied' ? 'Zugriff abgelehnt' : error!,
      );
    }
    throw const SignInCancelled('Verbindung geschlossen');
  }

  Future<Map<String, dynamic>> _request(Map<String, String> fields) async {
    final http.Response response;
    try {
      response = await client
          .post(
            tokenUrl,
            body: {
              ...fields,
              'client_id': googleClient.id,
              if (googleClient.secret.isNotEmpty)
                'client_secret': googleClient.secret,
            },
          )
          .timeout(const Duration(seconds: 30));
    } catch (error, stackTrace) {
      talker.warning('Google', error, stackTrace);
      throw const RemoteUnavailableException(
        'Google ist nicht erreichbar. Prüfe die Internetverbindung.',
      );
    }
    Map<String, dynamic> json;
    try {
      json = jsonDecode(response.body) as Map<String, dynamic>;
    } catch (_) {
      json = {};
    }
    if (response.statusCode >= 500 || response.statusCode == 429) {
      throw RemoteUnavailableException('Google meldet ${response.statusCode}');
    }
    if (response.statusCode != 200) {
      throw RemoteAuthException(
        '${json['error'] ?? response.statusCode} '
        '${json['error_description'] ?? ''}',
      );
    }
    final access = json['access_token'];
    if (access is! String) {
      // The sign-in page of a public network answered instead of Google.
      throw const RemoteUnavailableException(
        'Statt Google hat etwas anderes geantwortet. Prüfe das WLAN.',
      );
    }
    _accessToken = access;
    final seconds = (json['expires_in'] as num?)?.toInt() ?? 3600;
    _expires = now().add(Duration(seconds: seconds - 120));
    return json;
  }

  /// A valid access token. [refresh] forces a new one.
  Future<String> token(GoogleAccount account, {bool refresh = false}) async {
    final current = _accessToken, expires = _expires;
    if (!refresh &&
        current != null &&
        expires != null &&
        now().isBefore(expires)) {
      return current;
    }
    return _refreshing ??= _request({
      'refresh_token': account.refreshToken,
      'grant_type': 'refresh_token',
    }).then((_) => _accessToken!).whenComplete(() => _refreshing = null);
  }

  static String _emailOf(Object? idToken) {
    try {
      final payload = (idToken as String).split('.')[1];
      final json = jsonDecode(
        utf8.decode(base64Url.decode(base64Url.normalize(payload))),
      );
      return json['email'] as String;
    } catch (_) {
      return 'Google-Konto';
    }
  }
}
