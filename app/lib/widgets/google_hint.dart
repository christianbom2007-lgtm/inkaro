import 'package:material_ui/material_ui.dart';

/// Google warns of every app that it has not looked at itself. Without a word
/// about it, that page looks like the end of the way.
class GoogleWarningHint extends StatelessWidget {
  const GoogleWarningHint({super.key});

  @override
  Widget build(BuildContext context) => Text(
    'Steht dort „Google hat diese App nicht überprüft“? Dann auf „Erweitert“ '
    'und „Weiter zu Inkaro“. Steht dort „Zugriff blockiert“, fehlt dein Konto '
    'noch unter den Testnutzern des Google-Projekts.',
    style: TextTheme.of(context).bodySmall
        ?.copyWith(color: ColorScheme.of(context).onSurfaceVariant),
  );
}
