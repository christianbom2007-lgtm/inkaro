import 'dart:async';

import 'package:butterfly/dialogs/choose_notebook.dart';
import 'package:butterfly/services/logger.dart';
import 'package:butterfly/services/quick_note.dart';
import 'package:butterfly/widgets/feel.dart';
import 'package:butterfly/widgets/symbol.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// An empty page and the keyboard, nothing else to decide first.
class QuickNotePage extends StatefulWidget {
  /// The notebooks to choose from, the latest one first.
  final List<String> paths;

  /// Throws if it did not work. The text stays then.
  final Future<void> Function(String text, PagesTarget target) onSave;
  const QuickNotePage({super.key, required this.paths, required this.onSave});

  @override
  State<QuickNotePage> createState() => _QuickNotePageState();
}

class _QuickNotePageState extends State<QuickNotePage> {
  final _text = TextEditingController();
  late final AppLifecycleListener _life;
  Timer? _timer;
  bool _saving = false;
  late PagesTarget _target = (
    name: quickNote,
    path: widget.paths.where((e) => notebookName(e) == quickNote).firstOrNull,
  );

  @override
  void initState() {
    super.initState();
    _life = AppLifecycleListener(onInactive: () => unawaited(_keep()));
    unawaited(_restore());
  }

  @override
  void dispose() {
    _timer?.cancel();
    _life.dispose();
    _text.dispose();
    super.dispose();
  }

  Future<void> _restore() async {
    final prefs = await SharedPreferences.getInstance();
    final draft = prefs.getString(quickDraftKey) ?? '';
    // Somebody may have been faster than the device.
    if (mounted && draft.isNotEmpty && _text.text.isEmpty) {
      setState(() => _text.text = draft);
    }
  }

  Future<void> _keep() async {
    _timer?.cancel();
    if (_saving) return;
    final text = _text.text;
    final prefs = await SharedPreferences.getInstance();
    await (text.trim().isEmpty
        ? prefs.remove(quickDraftKey)
        : prefs.setString(quickDraftKey, text));
  }

  void _typed(String _) {
    setState(() {});
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 600), _keep);
  }

  Future<void> _choose() async {
    final target = await chooseNotebook(
      context,
      title: 'Wohin damit?',
      paths: widget.paths,
      usual: quickNote,
    );
    if (target != null && mounted) setState(() => _target = target);
  }

  Future<void> _save() async {
    final text = _text.text.trim();
    if (text.isEmpty || _saving) return;
    _timer?.cancel();
    setState(() => _saving = true);
    try {
      await widget.onSave(text, _target);
      await (await SharedPreferences.getInstance()).remove(quickDraftKey);
      if (mounted) Navigator.pop(context);
    } catch (error, stackTrace) {
      talker.error('Schnellnotiz', error, stackTrace);
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          persist: false,
          content: Text(
            'In „${_target.name}“ ließ sich nichts ablegen. Dein Text ist '
            'noch da. Wähl ein anderes Notizbuch.',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final empty = _text.text.trim().isEmpty;
    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) unawaited(_keep());
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Schnellnotiz'),
          actions: [
            SaysWhy(
              reason: empty ? 'Schreib erst etwas auf.' : null,
              child: FilledButton(
                onPressed: empty || _saving ? null : _save,
                child: const Text('Ablegen'),
              ),
            ),
            const SizedBox(width: 12),
          ],
        ),
        body: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: TextField(
                  controller: _text,
                  autofocus: true,
                  expands: true,
                  maxLines: null,
                  readOnly: _saving,
                  textAlignVertical: TextAlignVertical.top,
                  textCapitalization: TextCapitalization.sentences,
                  keyboardType: TextInputType.multiline,
                  style: TextTheme.of(context).bodyLarge
                      ?.copyWith(fontSize: 18, height: 1.45),
                  onChanged: _typed,
                  decoration: const InputDecoration(
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    filled: false,
                    contentPadding: EdgeInsets.fromLTRB(20, 12, 20, 12),
                    hintText: 'Was willst du festhalten?',
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: ActionChip(
                    avatar: const PhosphorIcon(PhosphorIconsLight.notebook),
                    label: Text('Kommt in „${_target.name}“'),
                    onPressed: _saving ? null : _choose,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
