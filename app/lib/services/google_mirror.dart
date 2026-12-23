import 'dart:async';
import 'dart:convert';

import 'package:butterfly/models/own_event.dart';
import 'package:butterfly/models/repeat.dart';
import 'package:butterfly/services/drive_sync.dart';
import 'package:butterfly/services/google_api.dart';
import 'package:butterfly/services/google_auth.dart';
import 'package:butterfly/services/logger.dart';
import 'package:butterfly/services/own_events.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:http/http.dart' as http;
import 'package:notiz_sync/notiz_sync.dart';
import 'package:shared_preferences/shared_preferences.dart';

class MirrorState {
  final bool on, busy;
  final String? message;
  const MirrorState({this.on = false, this.busy = false, this.message});
}

/// Shows the own events in Google Calendar as well, in a calendar of their own
/// called "Inkaro". The app gets access to this one calendar and to no other.
/// It only writes: what is changed there does not come back.
class GoogleMirror extends Cubit<MirrorState> {
  static const _token = 'spiegel_token', _done = 'spiegel_stand';

  /// All devices of a person share one calendar. Its name travels with the
  /// events.
  static const calendarKey = 'google-kalender';

  final OwnEvents own;
  final SecretStore secrets;
  final http.Client client;
  final GoogleClient Function() googleClient;

  /// How long to wait for further changes.
  final Duration pause;

  GoogleToken? _access;
  StreamSubscription<void>? _listening;
  Timer? _soon;
  Future<void>? _running;
  bool _again = false;

  GoogleMirror({
    required this.own,
    required this.secrets,
    required this.client,
    required this.googleClient,
    this.pause = const Duration(seconds: 3),
  }) : super(const MirrorState());

  Future<void> start() async {
    try {
      final token = await secrets.read(_token);
      if (token == null || isClosed) return;
      _connect(GoogleAccount('', token));
    } catch (error, stackTrace) {
      talker.warning('Google Kalender', error, stackTrace);
    }
  }

  void _connect(GoogleAccount account) {
    final auth = GoogleAuth(
      googleClient: googleClient(),
      client: client,
      access: GoogleAuth.ownCalendarScope,
    );
    _access = ({bool refresh = false}) => auth.token(account, refresh: refresh);
    emit(const MirrorState(on: true));
    unawaited(_listening?.cancel());
    _listening = own.stream.listen((_) {
      _soon?.cancel();
      _soon = Timer(pause, () => unawaited(sync()));
    });
    unawaited(sync());
  }

  Future<void> signIn(
    Future<bool> Function(Uri url) open, {
    Future<void>? cancelled,
  }) async {
    final account = await GoogleAuth(
      googleClient: googleClient(),
      client: client,
      access: GoogleAuth.ownCalendarScope,
    ).signIn(open, cancelled: cancelled);
    await secrets.write(_token, account.refreshToken);
    _connect(account);
  }

  /// The calendar stays at Google as it is.
  Future<void> turnOff([String? message]) async {
    _access = null;
    _soon?.cancel();
    await _listening?.cancel();
    _listening = null;
    await secrets.write(_token, null);
    if (!isClosed) emit(MirrorState(message: message));
  }

  @override
  Future<void> close() async {
    _soon?.cancel();
    await _listening?.cancel();
    return super.close();
  }

  Future<void> sync() async {
    if (_access == null) return;
    if (_running != null) {
      _again = true;
      return _running;
    }
    _running = _sync().whenComplete(() => _running = null);
    await _running;
    if (_again && !isClosed) {
      _again = false;
      await sync();
    }
  }

  Future<Map<String, dynamic>> _ask(
    String method,
    List<String> path, [
    Object? body,
  ]) => askGoogle(
    client,
    _access!,
    'Google Calendar',
    method,
    Uri(
      scheme: 'https',
      host: 'www.googleapis.com',
      pathSegments: ['calendar', 'v3', 'calendars', ...path],
    ),
    body: body,
  );

  Future<void> _sync() async {
    if (!own.state.loaded) await own.load();
    if (isClosed || _access == null) return;
    emit(MirrorState(on: true, busy: true, message: state.message));
    String? message;
    final prefs = await SharedPreferences.getInstance();
    var done = <String, dynamic>{};
    try {
      final stored = jsonDecode(prefs.getString(_done) ?? '{}');
      if (stored is Map<String, dynamic>) done = stored;
    } on FormatException {
      // Then everything is sent once more, which changes nothing.
    }
    try {
      var calendar = own.state.notes[calendarKey]?.path;
      if (calendar == null) {
        final made = await _ask('POST', const [], {
          'summary': 'Inkaro',
          'description': 'Termine aus Inkaro. Änderungen bitte dort machen.',
          'timeZone': zoneName(),
        });
        calendar = made['id'] as String;
        await own.link(calendarKey, calendar);
      }
      if (done['calendar'] != calendar) done = {'calendar': calendar};
      final sent = {...?(done['events'] as Map<String, dynamic>?)};
      done['events'] = sent;
      for (final event in [...own.state.all.values]) {
        if (_access == null) return;
        if (sent[event.id] == event.changed) continue;
        // What never got there does not have to be taken away.
        if (!event.deleted || sent.containsKey(event.id)) {
          await _send(calendar, event);
        }
        sent[event.id] = event.changed;
      }
    } on _CalendarGone {
      await prefs.remove(_done);
      await own.link(calendarKey, null);
      return turnOff('Der Kalender „Inkaro“ wurde bei Google gelöscht.');
    } on RemoteAuthException {
      message = 'Bitte schalte den Kalender „Inkaro“ neu ein.';
    } catch (error, stackTrace) {
      talker.warning('Google Kalender', error, stackTrace);
      message = error is GoogleApiOff
          ? error.message
          : 'Google Kalender ist gerade nicht erreichbar.';
    }
    await prefs.setString(_done, jsonEncode(done));
    if (!isClosed && _access != null) {
      emit(MirrorState(on: true, message: message));
    }
  }

  Future<void> _send(String calendar, OwnEvent event) async {
    final id = idFor(event.id);
    final path = [calendar, 'events', id];
    if (event.deleted) {
      try {
        await _ask('DELETE', path);
      } on GoogleRefusal catch (error) {
        if (error.status != 404 && error.status != 410) rethrow;
      }
      return;
    }
    final body = eventBody(event, zoneName());
    try {
      await _ask('PUT', path, body);
    } on GoogleRefusal catch (error) {
      if (error.status != 404) rethrow;
      try {
        await _ask('POST', [calendar, 'events'], {...body, 'id': id});
      } on GoogleRefusal catch (error) {
        // Neither the event nor the calendar is there.
        if (error.status == 404) throw const _CalendarGone();
        rethrow;
      }
    }
  }

  /// Google only allows the letters up to v and digits.
  static String idFor(String id) => RegExp(r'^[0-9a-v]{5,80}$').hasMatch(id)
      ? id
      : sha1.convert(utf8.encode(id)).toString();

  static Map<String, dynamic> eventBody(OwnEvent event, String zone) {
    final end = event.start.add(Duration(minutes: event.minutes));
    String date(DateTime day) => day.toIso8601String().substring(0, 10);
    Map<String, dynamic> time(DateTime time) => event.allDay
        ? {'date': date(time)}
        : {
            'dateTime': time.toIso8601String().substring(0, 19),
            'timeZone': zone,
          };
    final repeat = event.repeat;
    // The end of a rule has to be a moment, for whole days only a day.
    final until = repeat?.until;
    final rule = repeat == null || until == null
        ? repeat?.toRule()
        : repeat.toRule().replaceFirst(
            RegExp('UNTIL=[0-9TZ]+'),
            'UNTIL=${event.allDay ? dayKey(until) : icsTime(until.toUtc())}',
          );
    return {
      'summary': event.title,
      'location': event.place,
      'description': event.notes,
      'status': 'confirmed',
      'start': time(event.start),
      'end': time(end),
      'recurrence': [
        if (rule != null) 'RRULE:$rule',
        for (final day in event.skipped)
          event.allDay
              ? 'EXDATE;VALUE=DATE:$day'
              : 'EXDATE;TZID=$zone:$day${wallText(event.start).substring(8)}',
      ],
    };
  }

  /// A name for the time zone of this device. Dart only knows how far away it
  /// is, so a place with the same clocks in winter and summer is taken.
  static String zoneName([DateTime Function(int year, int month)? at]) {
    final year = DateTime.now().year;
    Duration offset(int month) =>
        (at?.call(year, month) ?? DateTime(year, month)).timeZoneOffset;
    final winter = offset(1).inMinutes, summer = offset(7).inMinutes;
    final known = const {
      (0, 60): 'Europe/London',
      (60, 120): 'Europe/Berlin',
      (120, 180): 'Europe/Athens',
      (-300, -240): 'America/New_York',
      (-360, -300): 'America/Chicago',
      (-420, -360): 'America/Denver',
      (-480, -420): 'America/Los_Angeles',
      (660, 600): 'Australia/Sydney',
      (330, 330): 'Asia/Kolkata',
    }[(winter, summer)];
    if (known != null) return known;
    if (winter == 0 && summer == 0 || winter % 60 != 0) return 'Etc/UTC';
    // The sign is the other way round in these names.
    final hours = winter ~/ 60;
    return 'Etc/GMT${hours > 0 ? '-' : '+'}${hours.abs()}';
  }
}

class _CalendarGone implements Exception {
  const _CalendarGone();
}
