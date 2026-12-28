import 'package:butterfly/services/logger.dart';
import 'package:intl/intl.dart';
import 'package:talker_flutter/talker_flutter.dart' show TalkerData;

/// Takes everything out of a report that could tell what somebody writes, how
/// their notebooks are called or who they are. When in doubt it takes too much.
class ReportCleaner {
  final RegExp? _names;

  /// [paths] are all notebooks. Their names and folders are looked for.
  ReportCleaner([Iterable<String> paths = const []]) : _names = _pattern(paths);

  static RegExp? _pattern(Iterable<String> paths) {
    final names = {
      for (final path in paths)
        for (final part in path.split('/'))
          part.replaceFirst(RegExp(r'\.\w+$'), '').trim(),
    }.where((e) => e.length > 1).toList();
    if (names.isEmpty) return null;
    // The longest first, or a part of a long name would be left.
    names.sort((a, b) => b.length.compareTo(a.length));
    return RegExp(
      '(?<![\\p{L}\\d])(?:${names.map(RegExp.escape).join('|')})(?![\\p{L}\\d])',
      caseSensitive: false,
      unicode: true,
    );
  }

  static final _rules = <(RegExp, String)>[
    (RegExp(r'\b[a-z][a-z0-9+.-]*://\S+', caseSensitive: false), '<Adresse>'),
    (RegExp(r'\S+@\S+'), '<Konto>'),
    // Data that somebody tried to read.
    (RegExp(r'[{\[].*'), '<Inhalt>'),
    (RegExp('„[^“\n]*“?|"[^"\n]*"?|»[^«\n]*«?|`[^`\n]*`?'), '<…>'),
    (
      RegExp(
        r'[^\n:;,()<>]*\.(?:t?bfly|pdf|md|png|jpe?g|webp|svg|docx?|pptx?|xlsx?|'
        r'od[tps]|rtf|csv|txt|json|ics|zip|one|xopp|ipynb|heic|gif|tiff?)\b',
        caseSensitive: false,
      ),
      ' <Datei>',
    ),
    // Names with spaces end where the sentence goes on.
    (RegExp(r'(?:\b[A-Za-z]:)?(?:[\\/][^\\/\n:;,()<>]+){2,}'), '<Pfad>'),
    (RegExp(r'[^\s<>]+[\\/][^\s<>]+'), '<Pfad>'),
    (
      RegExp(
        r'\b[\w-]+(?:\.[\w-]+){2,}\b|'
        r'\b[\w-]+\.(?:de|at|ch|com|net|org|io|eu|cloud|local|lan|box)\b',
        caseSensitive: false,
      ),
      '<Adresse>',
    ),
    (RegExp(r'\b(?=[\w-]*\d)[\w-]{20,}'), '<Kennung>'),
  ];

  /// The kinds of data in a message of Dart say nothing about a person.
  static final _quoted = RegExp("type '[^'\n]*'|'[^'\n]*'?");

  String line(String text) {
    var result = text;
    if (_names case final names?) result = result.replaceAll(names, '<Name>');
    result = result.replaceAllMapped(
      _quoted,
      (e) => e[0]!.startsWith('type') ? e[0]! : '<…>',
    );
    for (final (pattern, instead) in _rules) {
      result = result.replaceAll(pattern, instead);
    }
    result = result.replaceAll(RegExp(r'[ \t]+'), ' ').trim();
    return result.length > 240 ? '${result.substring(0, 240)}…' : result;
  }

  static final _error = RegExp(r'^\w*(?:Exception|Error)\b');

  /// Only what Inkaro itself or an error says first. The lines after it often
  /// quote the data where something went wrong.
  String message(String text) {
    final lines = text.trim().split('\n');
    return [
      line(lines.first),
      for (final other in lines.skip(1))
        if (_error.hasMatch(other)) line(other),
    ].where((e) => e.isNotEmpty).join('\n');
  }

  static final _frame = RegExp(r'^#\d+\s+');

  /// The places in the program, without the folders of whoever built it.
  static List<String> trace(String text, [int most = 12]) => [
    for (final line in text.split('\n'))
      if (_frame.hasMatch(line))
        line.contains('(package:') || line.contains('(dart:')
            ? line.trim()
            : line.split(' (').first.trim(),
  ].take(most).toList();
}

/// The last warnings and errors, the newest first. The same one is only
/// written once.
List<String> describeLogs(
  Iterable<TalkerData> logs,
  ReportCleaner cleaner, {
  int most = 15,
}) {
  final seen = <String, ({DateTime time, String text, int count})>{};
  final sorted = [
    for (final log in logs)
      if (log.logLevel == .warning ||
          log.logLevel == .error ||
          log.logLevel == .critical ||
          log.exception != null ||
          log.error != null)
        log,
  ]..sort((a, b) => b.time.compareTo(a.time));
  for (final log in sorted) {
    final full = [
      ?log.message,
      ?log.exception?.toString(),
      ?log.error?.toString(),
    ].join('\n');
    final said = cleaner.message(
      [
        log.message ?? '',
        for (final thrown in [?log.exception, ?log.error])
          '${thrown.runtimeType}: ${thrown.toString().split('\n').first}',
      ].join('\n'),
    );
    final text = [
      said,
      for (final frame in ReportCleaner.trace(
        log.stackTrace?.toString() ?? full,
      ))
        '  $frame',
    ].join('\n');
    if (text.isEmpty) continue;
    final old = seen[text];
    if (old == null && seen.length == most) break;
    seen[text] = (
      time: old?.time ?? log.time,
      text: text,
      count: (old?.count ?? 0) + 1,
    );
  }
  final clock = DateFormat('d.M. HH:mm:ss');
  return [
    for (final (:time, :text, :count) in seen.values)
      '${clock.format(time)}${count > 1 ? ' ($count-mal)' : ''} $text',
  ];
}

/// What this start and the one before it wrote down. A crash is only found
/// in the older one.
Future<List<TalkerData>> recentLogs() async {
  final last = (await getArchivedLogs()).firstOrNull;
  return [
    ...talker.history,
    if (last != null) ...await loadArchivedLogFile(last),
  ];
}

String buildReport({
  required DateTime time,
  required String system,
  required List<String> state,
  String? message,
  StackTrace? stackTrace,
  required List<String> logs,
  required ReportCleaner cleaner,
}) => [
  'Problembericht vom ${DateFormat('d.M.y, HH:mm').format(time)}',
  system,
  state.join('\n'),
  if (message != null && message.trim().isNotEmpty || stackTrace != null)
    [
      'Fehler: ${cleaner.message(message ?? '')}',
      if (stackTrace != null) ...ReportCleaner.trace('$stackTrace'),
    ].join('\n'),
  logs.isEmpty
      ? 'Keine Warnungen oder Fehler im Protokoll'
      : 'Letzte Warnungen und Fehler:\n${logs.join('\n')}',
].join('\n\n');
