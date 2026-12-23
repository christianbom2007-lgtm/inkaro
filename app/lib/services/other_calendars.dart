import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:butterfly/services/drive_sync.dart';
import 'package:butterfly/services/ics.dart';
import 'package:butterfly/services/logger.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A calendar that somebody else keeps: a timetable, holidays, a team.
class OtherCalendar {
  final String id, name;
  final int color;

  /// Comes from a link and is asked for again. Otherwise it was a file.
  final bool linked, shown;
  final DateTime? fetched;
  final IcsCalendar? content;
  final String? message;
  const OtherCalendar({
    required this.id,
    required this.name,
    required this.color,
    this.linked = false,
    this.shown = true,
    this.fetched,
    this.content,
    this.message,
  });

  static OtherCalendar? read(Object? json) => switch (json) {
    {'id': final String id, 'name': final String name, 'color': final int color}
        when RegExp(r'^[0-9a-f]{8}$').hasMatch(id) =>
      OtherCalendar(
        id: id,
        name: name,
        color: color & 0xFFFFFF,
        linked: json['linked'] == true,
        shown: json['shown'] != false,
        fetched: DateTime.tryParse('${json['fetched'] ?? ''}'),
      ),
    _ => null,
  };

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'color': color,
    'linked': linked,
    'shown': shown,
    if (fetched != null) 'fetched': fetched!.toIso8601String(),
  };

  OtherCalendar copyWith({
    String? name,
    int? color,
    bool? shown,
    DateTime? fetched,
    IcsCalendar? content,
    String? Function()? message,
  }) => OtherCalendar(
    id: id,
    name: name ?? this.name,
    color: color ?? this.color,
    linked: linked,
    shown: shown ?? this.shown,
    fetched: fetched ?? this.fetched,
    content: content ?? this.content,
    message: message == null ? this.message : message(),
  );
}

/// Calendars from a file or a link. They are only read.
///
/// Such a link often opens the calendar for everybody who knows it. It is kept
/// like a password and never written into the log.
class OtherCalendars extends Cubit<List<OtherCalendar>> {
  static const _list = 'andere_kalender', maxCalendars = 20;
  static const colors = [0x33B679, 0xF6BF26, 0xF4511E, 0x8E63CE, 0x039BE5];

  final SecretStore secrets;
  final http.Client client;
  final Future<Directory> Function() folder;
  final DateTime Function() now;
  Future<void>? _loading;

  OtherCalendars({
    required this.secrets,
    required this.client,
    Future<Directory> Function()? folder,
    this.now = DateTime.now,
  }) : folder = folder ?? getApplicationSupportDirectory,
       super(const []);

  static String _secret(String id) => 'kalender_link_$id';
  Future<File> _file(String id) async =>
      File(p.join((await folder()).path, 'kalender_$id.ics'));

  Future<void> start() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final json = jsonDecode(prefs.getString(_list) ?? '[]');
      final result = <OtherCalendar>[];
      for (final entry in json is List ? json : const []) {
        final calendar = OtherCalendar.read(entry);
        if (calendar == null) continue;
        IcsCalendar? content;
        try {
          final file = await _file(calendar.id);
          if (await file.exists()) {
            content = await _parse(await file.readAsBytes());
          }
        } catch (error) {
          talker.warning('Kalender ${calendar.id} nicht lesbar');
        }
        result.add(calendar.copyWith(content: content));
      }
      if (isClosed) return;
      emit(result);
      await refresh(const Duration(hours: 6));
    } catch (error, stackTrace) {
      talker.warning('Andere Kalender', error, stackTrace);
    }
  }

  static Future<IcsCalendar> _parse(Uint8List bytes) =>
      bytes.length < 60000 || kIsWeb
      ? Future(() => IcsCalendar.parse(bytes))
      : compute(IcsCalendar.parse, bytes);

  Future<void> _save(List<OtherCalendar> calendars) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_list, jsonEncode(calendars));
    if (!isClosed) emit(calendars);
  }

  /// The address in a form that may be asked: only encrypted, without a name
  /// and a password in it. Null if it is none.
  static Uri? checkLink(String text) {
    final uri = Uri.tryParse(text.trim());
    if (uri == null || uri.host.isEmpty || uri.userInfo.isNotEmpty) return null;
    return switch (uri.scheme.toLowerCase()) {
      'https' => uri,
      'webcal' || 'webcals' || 'http' => uri.replace(
        scheme: 'https',
        // Not the one that belongs to the old scheme.
        port: uri.hasPort && uri.port != 80 ? uri.port : 443,
      ),
      _ => null,
    };
  }

  /// Follows other addresses itself, so that each of them is checked too.
  Future<Uint8List> _fetch(Uri link) async {
    var address = link;
    for (var i = 0; i < 6; i++) {
      final request = http.Request('GET', address)..followRedirects = false;
      final response = await client
          .send(request)
          .timeout(const Duration(seconds: 20));
      if (response.isRedirect || response.statusCode ~/ 100 == 3) {
        unawaited(response.stream.listen(null).cancel());
        final next = address.resolve(response.headers['location'] ?? '');
        if (!next.isScheme('https')) {
          throw const FormatException(
            'Der Link führt zu keiner sicheren Seite.',
          );
        }
        address = next;
        continue;
      }
      if (response.statusCode != 200) {
        unawaited(response.stream.listen(null).cancel());
        throw FormatException(
          'Die Seite antwortet mit ${response.statusCode}. Stimmt der Link noch?',
        );
      }
      final bytes = BytesBuilder(copy: false);
      await for (final part in response.stream.timeout(
        const Duration(seconds: 20),
      )) {
        bytes.add(part);
        if (bytes.length > IcsCalendar.maxBytes) {
          throw const FormatException('Der Kalender ist zu groß.');
        }
      }
      return bytes.takeBytes();
    }
    throw const FormatException('Der Link führt im Kreis.');
  }

  static String _reason(Object error) => error is FormatException
      ? error.message
      : 'Der Kalender ist gerade nicht erreichbar.';

  /// Null if it worked, otherwise what went wrong in words for the person.
  Future<String?> addLink(String text) async {
    final link = checkLink(text);
    if (link == null) return 'Das ist kein Link zu einem Kalender.';
    try {
      return await _add(await _fetch(link), link: link);
    } catch (error) {
      return _reason(error);
    }
  }

  Future<String?> addFile(Uint8List bytes, String name) async {
    try {
      return await _add(bytes, name: name);
    } catch (error) {
      return _reason(error);
    }
  }

  Future<String?> _add(Uint8List bytes, {Uri? link, String name = ''}) async {
    if (state.length >= maxCalendars) {
      return 'Mehr als $maxCalendars Kalender gehen nicht.';
    }
    final content = await _parse(bytes);
    final random = Random.secure();
    final id = [
      for (var i = 0; i < 4; i++)
        random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ].join();
    if (link != null) await secrets.write(_secret(id), '$link');
    await (await _file(id)).writeAsBytes(bytes, flush: true);
    await _save([
      ...state,
      OtherCalendar(
        id: id,
        name: content.name.isNotEmpty
            ? content.name
            : name.isNotEmpty
            ? name
            : link?.host ?? 'Kalender',
        color: colors[state.length % colors.length],
        linked: link != null,
        fetched: now(),
        content: content,
      ),
    ]);
    return null;
  }

  Future<void> change(OtherCalendar calendar) =>
      _save([for (final e in state) e.id == calendar.id ? calendar : e]);

  Future<void> remove(String id) async {
    await secrets.write(_secret(id), null);
    final file = await _file(id);
    if (await file.exists()) await file.delete();
    await _save(state.where((e) => e.id != id).toList());
  }

  /// Asks for the linked ones again that are older than [age].
  Future<void> refresh([Duration age = Duration.zero]) =>
      _loading ??= _refresh(age).whenComplete(() => _loading = null);

  Future<void> _refresh(Duration age) async {
    for (final calendar in [...state]) {
      final fetched = calendar.fetched;
      if (!calendar.linked ||
          fetched != null && now().difference(fetched).abs() < age) {
        continue;
      }
      IcsCalendar? content;
      String? message;
      try {
        final link = checkLink(await secrets.read(_secret(calendar.id)) ?? '');
        if (link == null) {
          throw const FormatException(
            'Der Link fehlt. Füge den Kalender noch einmal hinzu.',
          );
        }
        final bytes = await _fetch(link);
        content = await _parse(bytes);
        await (await _file(calendar.id)).writeAsBytes(bytes, flush: true);
      } catch (error) {
        message = _reason(error);
      }
      if (isClosed) return;
      // It may have been renamed or taken away meanwhile.
      final current = state.where((e) => e.id == calendar.id).firstOrNull;
      if (current == null) continue;
      await change(
        current.copyWith(
          content: content,
          fetched: content == null ? null : now(),
          message: () => message,
        ),
      );
    }
  }
}
