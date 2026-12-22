import 'dart:convert';
import 'dart:io';

import 'package:butterfly/services/google_auth.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:notiz_sync/notiz_sync.dart';

const _client = GoogleClient('x.apps.googleusercontent.com', 'geheim');

/// The browser: follows the redirect with [answer] added.
Future<bool> _browse(Uri url, Map<String, String> answer) async {
  final target = Uri.parse(url.queryParameters['redirect_uri']!);
  final client = HttpClient();
  final request = await client.getUrl(
    target.replace(
      queryParameters: {'state': url.queryParameters['state']!, ...answer},
    ),
  );
  await (await request.close()).drain<void>();
  client.close();
  return true;
}

http.Response _json(Object body, [int status = 200]) =>
    http.Response(jsonEncode(body), status);

void main() {
  test('Anmeldung, Token und Erneuerung', () async {
    late String challenge;
    var refreshes = 0;
    var time = DateTime(2027);
    final auth = GoogleAuth(
      googleClient: _client,
      now: () => time,
      client: MockClient((request) async {
        final fields = request.bodyFields;
        if (fields['grant_type'] == 'refresh_token') {
          expect(fields['refresh_token'], 'dauerhaft');
          return _json({
            'access_token': 'neu${++refreshes}',
            'expires_in': 3600,
          });
        }
        expect(fields['code'], 'abc');
        expect(
          base64Url
              .encode(
                sha256.convert(ascii.encode(fields['code_verifier']!)).bytes,
              )
              .replaceAll('=', ''),
          challenge,
        );
        final email = base64Url.encode(utf8.encode('{"email":"a@b.de"}'));
        return _json({
          'access_token': 'erstes',
          'refresh_token': 'dauerhaft',
          'expires_in': 3600,
          'scope': 'https://www.googleapis.com/auth/drive.file email',
          'id_token': 'x.$email.y',
        });
      }),
    );
    final account = await auth.signIn((url) {
      challenge = url.queryParameters['code_challenge']!;
      return _browse(url, {'code': 'abc'});
    });
    expect(account.email, 'a@b.de');
    expect(await auth.token(account), 'erstes');
    time = time.add(const Duration(hours: 1));
    expect(await Future.wait([auth.token(account), auth.token(account)]), [
      'neu1',
      'neu1',
    ]);
    expect(await auth.token(account, refresh: true), 'neu2');
  });

  test('wartet auf die App im Vordergrund und auf das Netz', () async {
    // So war es auf dem Tablet: Im Hintergrund findet Android den Server nicht.
    var inFront = false, asked = 0;
    final auth = GoogleAuth(
      googleClient: _client,
      retryAfter: Duration.zero,
      untilInFront: () async {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        inFront = true;
      },
      client: MockClient((request) async {
        expect(inFront, isTrue);
        if (++asked < 3) throw const SocketException('Failed host lookup');
        return _json({'access_token': 'a', 'refresh_token': 'r'});
      }),
    );
    final account = await auth.signIn((url) => _browse(url, {'code': 'abc'}));
    expect(account.refreshToken, 'r');
    expect(asked, 3);
  });

  test('die App bleibt genau während der Anmeldung wach', () async {
    final awake = <bool>[];
    final auth = GoogleAuth(
      googleClient: _client,
      stayAwake: (value) async => awake.add(value),
      client: MockClient((_) async => _json({'error': 'invalid_grant'}, 400)),
    );
    await expectLater(
      auth.signIn((url) {
        expect(awake, [true]);
        return _browse(url, {'code': 'abc'});
      }),
      throwsA(isA<RemoteAuthException>()),
    );
    expect(awake, [true, false]);
    await expectLater(
      auth.signIn((_) async => false),
      throwsA(isA<SignInCancelled>()),
    );
    expect(awake, [true, false, true, false]);
  });

  test('Abbrechen beendet das Warten, danach geht es von vorn', () async {
    final auth = GoogleAuth(
      googleClient: _client,
      client: MockClient(
        (_) async => _json({'access_token': 'a', 'refresh_token': 'r'}),
      ),
    );
    await expectLater(
      auth.signIn((_) async => true, cancelled: Future.value()),
      throwsA(isA<SignInCancelled>()),
    );
    final account = await auth.signIn((url) => _browse(url, {'code': 'abc'}));
    expect(account.refreshToken, 'r');
  });

  test('die Anmeldeseite eines WLANs gilt nicht als Google', () async {
    final auth = GoogleAuth(
      googleClient: _client,
      retryAfter: Duration.zero,
      client: MockClient((_) async => http.Response('<html>Hotspot', 200)),
    );
    await expectLater(
      auth.signIn((url) => _browse(url, {'code': 'abc'})),
      throwsA(isA<RemoteUnavailableException>()),
    );
  });

  test('eine fremde Antwort wird ignoriert, Ablehnung gemeldet', () async {
    final auth = GoogleAuth(
      googleClient: _client,
      client: MockClient((_) async => fail('kein Aufruf erwartet')),
    );
    await expectLater(
      auth.signIn((url) async {
        await _browse(url, {'code': 'falsch', 'state': 'fremd'});
        return _browse(url, {'error': 'access_denied'});
      }),
      throwsA(isA<SignInCancelled>()),
    );
  });

  test('widerrufener Zugang und fehlendes Netz sind verschieden', () async {
    const account = GoogleAccount('a', 'b');
    GoogleAuth auth(MockClientHandler handler) =>
        GoogleAuth(googleClient: _client, client: MockClient(handler));
    await expectLater(
      auth((_) async => _json({'error': 'invalid_grant'}, 400)).token(account),
      throwsA(isA<RemoteAuthException>()),
    );
    await expectLater(
      auth((_) async => throw const SocketException('weg')).token(account),
      throwsA(isA<RemoteUnavailableException>()),
    );
    await expectLater(
      auth((_) async => _json({}, 503)).token(account),
      throwsA(isA<RemoteUnavailableException>()),
    );
  });
}
