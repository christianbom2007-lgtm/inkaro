import 'dart:convert';
import 'dart:math';
import 'dart:ui';

import 'package:butterfly/bloc/document_bloc.dart';
import 'package:butterfly/services/jump_back.dart';
import 'package:butterfly/services/page_strip.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';

/// A place in a notebook with a name, in the order of the pages.
///
/// It is kept as a waypoint of its page. So it moves along when pages are
/// reordered, and it is part of the sync.
class Chapter {
  final String page;

  /// Counted from the front, as in the bar below the page.
  final int number;
  final Waypoint waypoint;
  final Rect? sheet;

  /// Proposed by Claude. The notebook itself does not hold it.
  final bool proposed;

  const Chapter(
    this.page,
    this.number,
    this.waypoint,
    this.sheet, {
    this.proposed = false,
  });

  String get name => waypoint.name ?? '';
  bool get sub => waypoint.sub;
  double get y => waypoint.position.y;

  /// How far down the sheet it lies, from 0 to 1.
  double get share => switch (sheet) {
    final sheet? => ((y - sheet.top) / sheet.height).clamp(0, 1),
    null => 0,
  };
}

List<Chapter> _chaptersOf(
  String id,
  int number,
  DocumentPage page,
  Iterable<ChapterLine> proposals,
) {
  final sheet = sheetOf(page);
  final own = [
    for (final e in page.waypoints)
      if (e.name?.isNotEmpty ?? false) Chapter(id, number, e, sheet),
  ];
  final proposed =
      [
        for (final line in proposals)
          Chapter(id, number, waypointFor(line, sheet), sheet, proposed: true),
      ].where(
        // Taken over and given another name, it is still the same place.
        (e) => !own.any(
          (o) =>
              o.name == e.name ||
              (o.share - e.share).abs() < .015 && sheet != null,
        ),
      );
  return [...own, ...proposed].sortedBy<num>((e) => e.y);
}

Waypoint waypointFor(ChapterLine line, Rect? sheet) => Waypoint(
  line.name,
  sheet == null
      ? const Point(0, 0)
      : Point(sheet.left, sheet.top + line.share * sheet.height),
  null,
  line.sub,
);

/// [current] is newer than what the note holds of the open page.
List<Chapter> chaptersIn(
  NoteData data,
  String currentName,
  DocumentPage current, [
  List<ChapterLine> proposals = const [],
]) {
  final pages = data.getPagesWithNames();
  final byPage = proposals.groupListsBy((e) => pageOf(e, pages));
  return [
    for (final (index, (_, id)) in pages.indexed)
      if (id == currentName)
        ..._chaptersOf(id, index + 1, current, byPage[index] ?? const [])
      else if (data.getRawPage(id) case final raw?
          when byPage.containsKey(index) || _mayHaveChapters(raw))
        if (_withoutInk(raw) case final page?)
          ..._chaptersOf(id, index + 1, page, byPage[index] ?? const []),
  ];
}

/// The index of the page that [line] means, null if there is none. The name
/// counts more than the number, which changes when a page is added in front.
int? pageOf(ChapterLine line, List<(String, String)> pages) {
  final index = line.page == null
      ? line.number - 1
      : pages.indexWhere((e) => e.$1 == line.page);
  return index >= 0 && index < pages.length ? index : null;
}

/// Everything about a page but its content, which takes the longest to read.
DocumentPage? _withoutInk(Uint8List raw) {
  try {
    final json = jsonDecode(utf8.decode(raw)) as Map<String, dynamic>;
    return DocumentPage.fromJson({...json, 'layers': const <dynamic>[]});
  } catch (_) {
    return null;
  }
}

final _start = '"waypoints":['.codeUnits;

/// A page full of ink takes long to decode. Most have no chapter at all, and
/// that can be seen without it.
bool _mayHaveChapters(Uint8List raw) {
  // Quotes inside a text are escaped, so only a real key looks like this.
  for (var i = raw.length - _start.length - 1; i >= 0; i--) {
    if (raw[i] != 0x22 || raw[i + 1] != 0x77) continue;
    var length = 2;
    while (length < _start.length && raw[i + length] == _start[length]) {
      length++;
    }
    if (length == _start.length) return raw[i + length] != 0x5D;
  }
  // Written by something that puts spaces between, so look inside.
  return true;
}

Future<List<Chapter>> loadChapters(
  DocumentLoadSuccess state, [
  List<ChapterLine> proposals = const [],
]) {
  final size = state.data.archive.fold(0, (sum, file) => sum + file.size);
  final question = (state.data, state.pageName, state.page, proposals);
  return size < 200000
      ? SynchronousFuture(_load(question))
      : compute(_load, question);
}

List<Chapter> _load((NoteData, String, DocumentPage, List<ChapterLine>) e) =>
    chaptersIn(e.$1, e.$2, e.$3, e.$4);

/// The chapter that [y] on page [number] belongs to, -1 before the first one.
int chapterAt(List<Chapter> chapters, int number, double y) => chapters
    .lastIndexWhere((e) => e.number < number || e.number == number && e.y <= y);

/// Room between a chapter and the bars above it.
const _air = 24.0;

/// The height on the page that a new chapter gets: where the view begins.
double topOfView(DocumentBloc bloc, DocumentPage page) {
  final camera = bloc.transformCubit.state;
  final top = bloc.transformCubit.strip?.insets.top ?? 0;
  final y = camera.position.dy + (top + _air) / camera.size;
  final sheet = sheetOf(page);
  return sheet == null ? y : y.clamp(sheet.top, sheet.bottom);
}

void jumpToChapter(DocumentBloc bloc, Chapter chapter) {
  final transform = bloc.transformCubit;
  final strip = transform.strip, sheet = chapter.sheet;
  final camera = transform.state;
  final size = chapter.waypoint.scale ?? camera.size;
  final x = strip != null && sheet != null && !strip.viewport.isEmpty
      ? strip.topOf(sheet, size).dx
      : chapter.waypoint.position.x;
  rememberJump(bloc);
  bloc.add(
    PageChanged(
      chapter.page,
      position: Point(x, chapter.y - ((strip?.insets.top ?? 0) + _air) / size),
      zoom: size,
    ),
  );
}

/// Events find a waypoint by its name, so a page has each name only once.
String freeName(DocumentPage page, String wish, {String? except}) {
  final taken = {
    for (final e in page.waypoints)
      if (e.name != except) e.name,
  };
  var name = wish;
  for (var i = 2; taken.contains(name); i++) {
    name = '$wish ($i)';
  }
  return name;
}

/// A line of a list of chapters, such as "Seite 4, 30 %: Kontraposition".
/// [page] is the name of the page, if the line has it in brackets behind the
/// number.
typedef ChapterLine = ({
  int number,
  String? page,
  double share,
  String name,
  bool sub,
});

final _line = RegExp(
  r'^(\s{2,}|\s*[-–•*]\s+)?\s*(?:Seite\s+|S\.\s*)?(\d{1,5})'
  r'(?:\s*\[([^\]]+)\])?(?:\s*[,(]\s*(\d{1,3})\s*%\s*\)?)?\s*[:.)]?\s+(\S.*)$',
  caseSensitive: false,
);

/// Reads a list of chapters. Lines that are none are left out.
List<ChapterLine> parseChapters(String text) {
  final lines = [
    for (final line in text.split('\n'))
      if (_line.firstMatch(line.trimRight()) case final match?)
        (
          number: int.parse(match[2]!),
          page: match[3],
          share: min(100, int.parse(match[4] ?? '0')) / 100,
          name: match[5]!.trim(),
          sub: match[1] != null,
        ),
  ];
  // A bullet in front of every line says nothing.
  return lines.any((e) => !e.sub)
      ? lines
      : [
          for (final e in lines)
            (
              number: e.number,
              page: e.page,
              share: e.share,
              name: e.name,
              sub: false,
            ),
        ];
}

String writeChapters(Iterable<Chapter> chapters) => [
  for (final e in chapters)
    '${e.sub ? '- ' : ''}Seite ${e.number}, ${(e.share * 100).round()} %: '
        '${e.name}',
].join('\n');

/// Which of [lines] can be added: the page exists and has no such chapter yet.
List<ChapterLine> newChapters(
  Iterable<ChapterLine> lines,
  List<Chapter> known,
  List<(String, String)> pages,
) {
  final taken = {
    for (final e in known)
      if (!e.proposed) (e.number - 1, e.name),
  };
  return [
    for (final e in lines)
      if (pageOf(e, pages) case final page? when taken.add((page, e.name))) e,
  ];
}

/// Adds them one after the other, because every page has to be read and
/// written. Stops when the notebook is closed.
Future<void> addChapters(
  DocumentBloc bloc,
  List<ChapterLine> lines, {
  void Function(int done)? onProgress,
}) async {
  final start = bloc.state;
  if (start is! DocumentLoadSuccess) return;
  final pages = start.data.getPagesWithNames();
  for (final (done, line) in lines.indexed) {
    final state = bloc.state;
    if (bloc.isClosed || state is! DocumentLoadSuccess) return;
    final index = pageOf(line, pages);
    if (index == null) continue;
    final id = pages[index].$2;
    final page = id == state.pageName ? state.page : state.data.getPage(id);
    if (page != null) {
      final written = bloc.stream.first.timeout(
        const Duration(seconds: 10),
        onTimeout: () => bloc.state,
      );
      bloc.add(
        WaypointCreated(
          waypointFor(
            line,
            sheetOf(page),
          ).copyWith(name: freeName(page, line.name)),
          pageName: id,
        ),
      );
      await written;
    }
    onProgress?.call(done + 1);
  }
}
