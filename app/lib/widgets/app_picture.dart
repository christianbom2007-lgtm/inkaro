import 'package:butterfly/models/kit.dart';
import 'package:butterfly/widgets/look.dart';
import 'package:butterfly/widgets/symbol.dart';
import 'package:material_ui/material_ui.dart';

/// A small app in which every part can be tapped to change its colour.
class AppPicture extends StatelessWidget {
  final ColorScheme colors;
  final Kit kit;
  final ValueChanged<Part>? onPart;
  const AppPicture({
    super.key,
    required this.colors,
    required this.kit,
    this.onPart,
  });

  @override
  Widget build(BuildContext context) {
    final bar = barScheme(colors, kit);
    final round = BorderRadius.circular(kit.radius.clamp(0, 24));
    Widget part(Part part, Widget child) => onPart == null
        ? child
        : Semantics(
            button: true,
            label: 'Farbe ändern: ${part.label}',
            excludeSemantics: true,
            onTap: () => onPart!(part),
            child: MouseRegion(
              cursor: SystemMouseCursors.click,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => onPart!(part),
                child: child,
              ),
            ),
          );
    Widget symbol(IconData icon, {bool chosen = false}) => part(
      chosen ? Part.mark : Part.symbol,
      Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: chosen ? bar.primaryContainer : null,
          borderRadius: BorderRadius.circular(12),
        ),
        child: PhosphorIcon(
          icon,
          size: 22,
          color: chosen ? bar.onPrimaryContainer : bar.onSurface,
          style: kit.symbols,
        ),
      ),
    );
    final texts = TextTheme.of(context);
    return part(
      Part.ground,
      Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: colors.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: ColorScheme.of(context).outlineVariant),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 16,
          children: [
            part(
              Part.bar,
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: bar.surfaceContainerLow,
                  borderRadius: round,
                  border: Border.all(color: bar.outlineVariant),
                ),
                child: Wrap(
                  alignment: WrapAlignment.center,
                  children: [
                    symbol(PhosphorIconsLight.pen, chosen: true),
                    symbol(PhosphorIconsLight.highlighter),
                    symbol(PhosphorIconsLight.eraser),
                    symbol(PhosphorIconsLight.lasso),
                    symbol(PhosphorIconsLight.image),
                    symbol(PhosphorIconsLight.magnifyingGlass),
                  ],
                ),
              ),
            ),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: part(
                Part.panel,
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: colors.surfaceContainer,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      part(
                        Part.ink,
                        Text(
                          'Vorlesung am Montag',
                          style: texts.titleMedium?.copyWith(
                            color: colors.onSurface,
                          ),
                        ),
                      ),
                      Text(
                        '12 Seiten, heute geändert',
                        style: texts.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                      part(
                        Part.line,
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          child: Container(
                            height: 2,
                            color: colors.outlineVariant,
                          ),
                        ),
                      ),
                      Align(
                        alignment: Alignment.centerRight,
                        child: part(
                          Part.accent,
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 20,
                              vertical: 10,
                            ),
                            decoration: BoxDecoration(
                              color: colors.primaryContainer,
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Text(
                              'Öffnen',
                              style: texts.labelLarge?.copyWith(
                                color: colors.onPrimaryContainer,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
