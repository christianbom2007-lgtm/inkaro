import 'dart:async';
import 'dart:convert';
import 'dart:io' show HttpException;

import 'package:http/http.dart' as http;
import 'package:notiz_sync/notiz_sync.dart';

typedef GoogleToken = Future<String> Function({bool refresh});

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
      throw HttpException(
        'Im Google-Projekt ist die „$service API“ noch nicht eingeschaltet.',
      );
    }
    if (response.statusCode >= 300) {
      throw RemoteUnavailableException(
        '$service meldet ${response.statusCode}',
      );
    }
    if (response.body.isEmpty) return const {};
    return jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
  }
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
