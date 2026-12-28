import 'package:butterfly/widgets/symbol.dart';
import 'package:material_ui/material_ui.dart';

/// Where new pages go. Without a [path] it is the notebook called [name],
/// which is created if there is none.
typedef PagesTarget = ({String name, String? path});

String notebookName(String path) =>
    path.split('/').last.replaceFirst(RegExp(r'\.bfly$'), '');

String _folder(String path) {
  final parts = path.split('/').where((e) => e.isNotEmpty).toList();
  return parts.sublist(0, parts.length - 1).join(' › ');
}

/// Asks for a notebook in [paths], which start with the latest one.
Future<PagesTarget?> chooseNotebook(
  BuildContext context, {
  required String title,
  required List<String> paths,

  /// Offered above all others, even if there is none of this name yet.
  required String usual,
}) => showModalBottomSheet<PagesTarget>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  builder: (_) => _NotebookSheet(title: title, paths: paths, usual: usual),
);

class _NotebookSheet extends StatefulWidget {
  final String title, usual;
  final List<String> paths;
  const _NotebookSheet({
    required this.title,
    required this.paths,
    required this.usual,
  });

  @override
  State<_NotebookSheet> createState() => _NotebookSheetState();
}

class _NotebookSheetState extends State<_NotebookSheet> {
  String _search = '';

  @override
  Widget build(BuildContext context) {
    final typed = _search.trim();
    bool fits(String text) => text.toLowerCase().contains(typed.toLowerCase());
    final found = [
      for (final path in widget.paths)
        if (notebookName(path) != widget.usual && fits(path)) path,
    ];
    final usual = widget.paths
        .where((e) => notebookName(e) == widget.usual)
        .firstOrNull;
    // Signs that no file may have in its name.
    final fresh = typed.replaceAll(RegExp(r'[\\/:*?"<>|]'), '-');
    final isNew =
        fresh.isNotEmpty &&
        !widget.paths.any(
          (e) => notebookName(e).toLowerCase() == fresh.toLowerCase(),
        );
    void choose(String name, [String? path]) =>
        Navigator.pop(context, (name: name, path: path));
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: DraggableScrollableSheet(
        expand: false,
        initialChildSize: .7,
        maxChildSize: .95,
        builder: (context, scroll) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
              child: Text(
                widget.title,
                style: TextTheme.of(context).titleLarge,
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: TextField(
                onChanged: (value) => setState(() => _search = value),
                decoration: const InputDecoration(
                  prefixIcon: PhosphorIcon(PhosphorIconsLight.magnifyingGlass),
                  hintText: 'Suchen oder neuer Name',
                ),
              ),
            ),
            Expanded(
              child: ListView(
                controller: scroll,
                children: [
                  if (isNew)
                    ListTile(
                      leading: const PhosphorIcon(PhosphorIconsLight.plus),
                      title: Text('Neues Notizbuch „$fresh“'),
                      onTap: () => choose(fresh),
                    ),
                  if (fits(widget.usual))
                    ListTile(
                      leading: const PhosphorIcon(PhosphorIconsLight.tray),
                      title: Text(widget.usual),
                      subtitle: const Text('Sammelt alles, was schnell geht'),
                      onTap: () => choose(widget.usual, usual),
                    ),
                  for (final path in found)
                    ListTile(
                      leading: const PhosphorIcon(PhosphorIconsLight.notebook),
                      title: Text(notebookName(path)),
                      subtitle: switch (_folder(path)) {
                        '' => null,
                        final folder => Text(folder),
                      },
                      onTap: () => choose(notebookName(path), path),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
