import 'dart:async';
import 'dart:convert';
import 'dart:io' show HttpException;

import 'package:http/http.dart' as http;
import 'package:notiz_sync/notiz_sync.dart';

typedef GoogleToken = Future<String> Function({bool refresh});

/// A service that nobody has switched on in the Google project of the app.
class GoogleApiOff extends HttpException {
  /// The page where the owner of the project does that.
  final Uri page;
  const GoogleApiOff(super.message, this.page);
}

/// One question to a Google service. A token that ran out is renewed once.
/// [service] is the name under which the API is found in the Google project.
Future<Map<String, dynamic>> askGoogle(
  http.Client client,
  GoogleToken token,
  String service,
  String method,
  Uri uri, {
  Object? body,
}) async {
  for (var attempt = 0; ; attempt++) {
    final request = http.Request(
      method,
      uri,
    )..headers['authorization'] = 'Bearer ${await token(refresh: attempt > 0)}';
    if (body != null) {
      request
        ..headers['content-type'] = 'application/json; charset=utf-8'
        ..body = jsonEncode(body);
    }
    final http.Response response;
    try {
      response = await http.Response.fromStream(await client.send(request))
          .timeout(const Duration(seconds: 30));
    } catch (error) {
      throw RemoteUnavailableException('Google nicht erreichbar: $error');
    }
    if (response.statusCode == 401 && attempt == 0) continue;
    if (response.statusCode == 401) {
      throw const RemoteAuthException('Anmeldung abgelaufen');
    }
    if (response.statusCode == 403 &&
        (response.body.contains('accessNotConfigured') ||
            response.body.contains('SERVICE_DISABLED'))) {
      final host = uri.host == 'www.googleapis.com'
          ? '${uri.pathSegments.first}-json.googleapis.com'
          : uri.host;
      // Google names the project in its answer. Only the number is taken.
      final project = RegExp(r'project[ =]+(\d+)').firstMatch(response.body);
      throw GoogleApiOff(
        'Im Google-Projekt ist die „$service API“ noch nicht eingeschaltet.',
        Uri.https('console.cloud.google.com', '/apis/library/$host', {
          'project': ?project?.group(1),
        }),
      );
    }
    if (response.statusCode >= 300) {
      throw GoogleRefusal(service, response.statusCode);
    }
    if (response.body.isEmpty) return const {};
    return jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
  }
}

/// Google was there, but did not do it.
class GoogleRefusal extends RemoteUnavailableException {
  final int status;
  GoogleRefusal(String service, this.status) : super('$service meldet $status');
}

/// All entries of an answer that comes in parts.
Future<List<Map<String, dynamic>>> allPages(
  Future<Map<String, dynamic>> Function(String? page) ask,
) async {
  final result = <Map<String, dynamic>>[];
  String? page;
  do {
    final json = await ask(page);
    result.addAll(
      (json['items'] as List? ?? const []).cast<Map<String, dynamic>>(),
    );
    page = json['nextPageToken'] as String?;
  } while (page != null);
  return result;
}
