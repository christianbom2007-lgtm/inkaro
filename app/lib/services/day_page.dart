import 'dart:math';

import 'package:butterfly/models/defaults.dart';
import 'package:butterfly/models/paper.dart';
import 'package:butterfly/services/task_text.dart';
import 'package:butterfly/views/note_links.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:butterfly_api/butterfly_text.dart' as text;
import 'package:dart_leap/dart_leap.dart';
import 'package:intl/intl.dart';
import 'package:lw_file_system/lw_file_system.dart';

typedef DayTask = ({String title, DateTime? due});

const dayNote = 'Tagesseiten';

/// The name of the page for [day]. It is the same on every device.
String dayName(DateTime day) => DateFormat('dd.MM.yyyy').format(day);

final _obsidianDue = RegExp(r'\s*📅\s*(\d{4}-\d{2}-\d{2})');

/// Obsidian writes the day into the text of the task.
DayTask obsidianTask(String text) => (
  title: text.replaceAll(_obsidianDue, '').trim(),
  due: DateTime.tryParse(_obsidianDue.firstMatch(text)?.group(1) ?? ''),
);

/// What still has to be done on [day]: everything late and due, then what has
/// no date. The rest can wait for its own day.
List<DayTask> tasksFor(DateTime day, Iterable<DayTask> tasks) {
  final today = dayOf(day);
  final due = [
    for (final task in tasks)
      if (task.due case final date? when !dayOf(date).isAfter(today)) task,
  ]..sort((a, b) => a.due!.compareTo(b.due!));
  return [...due, ...tasks.where((e) => e.due == null)];
}

/// A line of text at [x] and [y] in millimetres.
PadElement writeOnPage(
  String value,
  double x,
  double y,
  double size,
  SRGBColor color, {
  required double width,
}) => PadElement.text(
  id: createUniqueId(),
  position: Point(x * unitsPerMm, y * unitsPerMm),
  constraint: ElementConstraint(size: width * unitsPerMm),
  foreground: color,
  area: text.TextArea(
    paragraph: text.TextParagraph(
      textSpans: [
        text.InlineSpan.text(
          text: value,
          property: text.SpanProperty.defined(size: size, color: color),
        ),
      ],
    ),
  ),
);

/// The colours for text on [paper]: strong, quiet and coloured.
({SRGBColor ink, SRGBColor soft, SRGBColor accent}) inksFor(Paper paper) => (
  ink: SRGBColor(paper.dark ? 0xFFE8EAF0 : 0xFF1F2126),
  soft: SRGBColor(paper.dark ? 0xFF9BA3B4 : 0xFF6B7280),
  accent: const SRGBColor(0xFF4C7DFF),
);

/// A sheet with the date and the open tasks, each with a box to tick by hand.
DocumentPage buildDayPage(DateTime day, List<DayTask> tasks, Paper paper) {
  const mm = unitsPerMm;
  final framed = paper.marginLeft != null || paper.marginRight != null;
  final left = (paper.marginLeft ?? 10) + 5;
  final right = paper.widthMm - (paper.marginRight ?? 10) - 5;
  final top = framed ? 17.5 : 15.0;
  final (:ink, :soft, :accent) = inksFor(paper);
  const late = SRGBColor(0xFFE0605A);

  PadElement write(
    String value,
    double x,
    double y,
    double size,
    SRGBColor color,
  ) => writeOnPage(value, x, y, size, color, width: right - x);

  final today = dayOf(day);
  final [weekday, date] = longDay(day).split(', ');
  // Not more than half of the sheet. It is there to be written on.
  const row = 10.0;
  final room = max(3, ((paper.heightMm * .5 - top - 30) / row).floor());
  final shown = tasks.length > room ? tasks.take(room - 1) : tasks;
  return DocumentPage(
    backgrounds: [paper.toBackground()],
    areas: [paper.toArea(dayName(day))],
    layers: [
      DocumentLayer(
        id: createUniqueId(),
        content: [
          write(weekday, left, top + 1, 40, accent),
          write('$date ${day.year}', left, top + 15.5, 18, soft),
          for (final (index, task) in shown.indexed) ...[
            PadElement.shape(
              id: createUniqueId(),
              firstPosition: Point(left * mm, (top + 30 + index * row) * mm),
              secondPosition: Point(
                (left + 5) * mm,
                (top + 35 + index * row) * mm,
              ),
              property: ShapeProperty(
                shape: const RectangleShape(
                  topLeftCornerRadius: 3,
                  topRightCornerRadius: 3,
                  bottomLeftCornerRadius: 3,
                  bottomRightCornerRadius: 3,
                ),
                strokeWidth: 1.6,
                paint: ElementPaint.solid(
                  color: task.due != null && dayOf(task.due!).isBefore(today)
                      ? late
                      : accent,
                ),
              ),
            ),
            write(
              task.title.replaceAll('\n', ' '),
              left + 8,
              top + 29.6 + index * row,
              16,
              ink,
            ),
          ],
          if (shown.length < tasks.length)
            write(
              'und ${tasks.length - shown.length} weitere',
              left + 8,
              top + 29.6 + shown.length * row,
              14,
              soft,
            ),
        ],
      ),
    ],
  );
}

/// Finds or adds the page of [day] and tells where it is.
Future<({String path, String page})> prepareDayPage(
  TypedDirectoryFileSystem<NoteFile> system,
  DateTime day,
  List<DayTask> tasks, {
  required Paper paper,
}) => preparePage(
  system,
  note: dayNote,
  name: dayName(day),
  paper: paper,
  build: () => buildDayPage(day, tasksFor(day, tasks), paper),
);

/// Finds or adds the page [name] in a notebook. That is the one at [path], or
/// the one called [note], which is created if there is none.
Future<({String path, String page})> preparePage(
  TypedDirectoryFileSystem<NoteFile> system, {
  required String note,
  String? path,
  required String name,
  required Paper paper,
  required DocumentPage Function() build,
}) async => (
  path: await changeNotebook(
    system,
    note: note,
    path: path,
    paper: paper,
    change: (data) => data.resolvePageId(name) == null
        ? data.addPage(build(), name, addNumber: false).$1
        : data,
  ),
  page: name,
);

/// Changes the notebook at [path] or the one called [note]. If there is none,
/// it starts with the pages that [change] adds. Returns where it lies.
Future<String> changeNotebook(
  TypedDirectoryFileSystem<NoteFile> system, {
  required String note,
  String? path,
  required Paper paper,
  required NoteData Function(NoteData data) change,
}) async {
  final known = resolveNoteLink(path ?? '$note.bfly', await noteFiles(system));
  if (known == null) {
    final template = await DocumentDefaults.createPaperTemplate(paper);
    final created = template.createDocument(
      name: note,
      createdAt: DateTime.now(),
    );
    final first = created.getPages(true).first;
    final file = await system.createFileWithName(
      name: note,
      suffix: '.bfly',
      change(created).removePage(first).toFile(),
    );
    return file.pathWithoutLeadingSlash;
  }
  final asset = await system.getAsset(known);
  final file = asset is FileSystemFile<NoteFile> ? asset.data : null;
  final data = file == null || file.isEncrypted() ? null : file.load();
  if (data == null) {
    throw StateError('Das Notizbuch „$known“ ist nicht lesbar.');
  }
  final changed = change(data);
  if (!identical(changed, data)) {
    await system.updateFile(known, changed.toFile());
  }
  return known;
}
