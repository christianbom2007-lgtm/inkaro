import 'package:butterfly/cubits/settings.dart';
import 'package:butterfly/widgets/symbol.dart';

/// What makes this app its own. Whoever builds another app from it needs no
/// other place: `tools/eigene_fassung.py` writes this file and everything on
/// Windows and Android that belongs to it.
abstract final class Edition {
  static const name = 'Inkaro';

  /// The look on the first start: empty for the usual blue, a colour like
  /// `#2E8B57`, or a world of colours like `welt:ink`.
  static const design = '';

  /// Whether `images/logo.png` is shown as it is instead of the crystal that
  /// takes on the main colour.
  static const ownLogo = false;

  /// What this edition leaves out. Nobody can switch it on again.
  static const without = <AppPart>{};
}

/// A part of the app that can be left out without anything else missing it.
/// What was made with it before stays in the notebooks.
enum AppPart {
  calculator(
    'Taschenrechner',
    'Über dem Blatt rechnen',
    PhosphorIconsLight.calculator,
  ),
  cards(
    'Karteikarten',
    'Aus Klebeband und Auswahl lernen',
    PhosphorIconsLight.cards,
  ),
  ai(
    'KI-Hilfe',
    'Prompt kopieren, Antwort einfügen',
    PhosphorIconsLight.sparkle,
  ),
  talk(
    'Vortrag',
    'Seiten auf dem Beamer zeigen',
    PhosphorIconsLight.monitorPlay,
  ),
  graph(
    'Funktionsgraphen',
    'Schaubilder aus einer Formel',
    PhosphorIconsLight.function,
  ),
  code('Code', 'Kleine Programme auf dem Blatt', PhosphorIconsLight.code),
  mindmap(
    'Mindmaps',
    'Gedanken als Baum ordnen',
    PhosphorIconsLight.treeStructure,
  ),
  diagram(
    'ER-Modelle',
    'Entitäten, Beziehungen und Attribute',
    PhosphorIconsLight.database,
  ),
  drawing(
    'Zeichnen',
    'Pinsel, Hilfslinien, Füllen und Verwischen',
    PhosphorIconsLight.paintBrush,
  ),
  tasks('Aufgaben', '', PhosphorIconsLight.checkSquare, onlyEdition: true),
  calendar('Kalender', '', PhosphorIconsLight.calendarBlank, onlyEdition: true),
  map('Landkarte', '', PhosphorIconsLight.planet, onlyEdition: true);

  final String label, hint;
  final PhosphorIconData icon;

  /// On the start page everybody orders and hides the parts already, so these
  /// only matter for a whole edition.
  final bool onlyEdition;
  const AppPart(this.label, this.hint, this.icon, {this.onlyEdition = false});

  String get flag => 'ohne_$name';

  bool get inEdition => !Edition.without.contains(this);

  bool isOn(ButterflySettings settings) => inEdition && !settings.hasFlag(flag);

  /// What somebody can choose from.
  static List<AppPart> get choices => [
    for (final part in values)
      if (part.inEdition && !part.onlyEdition) part,
  ];
}
