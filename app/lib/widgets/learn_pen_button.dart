import 'package:butterfly/services/pen_button.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

/// For pens whose button the app does not know: press it once and it does.
class LearnPenButton extends StatefulWidget {
  const LearnPenButton({super.key});

  @override
  State<LearnPenButton> createState() => _LearnPenButtonState();
}

class _LearnPenButtonState extends State<LearnPenButton> {
  int? _learning;
  String? _result;

  @override
  void dispose() {
    PenButton.instance.cancelLearning();
    super.dispose();
  }

  Future<void> _learn(int button) async {
    setState(() {
      _learning = button;
      _result = null;
    });
    final key = await PenButton.instance.learn(button);
    if (!mounted || _learning != button) return;
    setState(() {
      _learning = null;
      _result = key == null
          ? 'Es kam nichts an. Dann behält das Tablet den Knopf für sich: '
                'Schau in den Einstellungen des Tablets unter „Stift“ nach und '
                'schalte dort die eigene Funktion des Knopfs aus.'
          : 'Gelernt: ${key.device.isEmpty ? key.name : key.device}. '
                'Was der Knopf tut, stellst du darüber ein.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final texts = TextTheme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Column(
        crossAxisAlignment: .start,
        children: [
          Row(
            children: [
              const PhosphorIcon(PhosphorIconsLight.graduationCap),
              const SizedBox(width: 16),
              Expanded(
                child: Text('Stiftknopf anlernen', style: texts.bodyLarge),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'Reagiert der Knopf deines Stifts nicht? Wähle, welcher es ist, und '
            'drücke ihn dann einmal.',
            style: texts.bodyMedium,
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final button in const [1, 2])
                FilledButton.tonal(
                  onPressed: _learning == null ? () => _learn(button) : null,
                  child: Text(
                    _learning == button
                        ? 'Jetzt am Stift drücken'
                        : button == 1
                        ? 'Ersten Knopf'
                        : 'Zweiten Knopf',
                  ),
                ),
              ValueListenableBuilder(
                valueListenable: PenButton.instance.keys,
                builder: (context, keys, _) => keys.isEmpty
                    ? const SizedBox.shrink()
                    : TextButton(
                        onPressed: () async {
                          await PenButton.instance.forget();
                          if (mounted) setState(() => _result = null);
                        },
                        child: const Text('Gelerntes vergessen'),
                      ),
              ),
            ],
          ),
          if (_result case final result?)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Semantics(liveRegion: true, child: Text(result)),
            ),
        ],
      ),
    );
  }
}
