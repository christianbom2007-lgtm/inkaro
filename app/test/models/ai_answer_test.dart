import 'package:butterfly/models/ai_answer.dart';
import 'package:flutter_test/flutter_test.dart';

const _whole = '''
Klar, hier ist alles:

```markdown
# MARKIERUNGEN
- Seite 3: "Der Bestand wird zu Herstellkosten bewertet."
- S. 4: „Nur ein Teil“ (wichtig)

# LERNZETTEL
## Bewertung
Ein **Bestand** ist *immer* zu prüfen,
auch am Jahresende.
- erstens
  - darunter
1. Zahl
| Begriff | Bedeutung |
|---|---|
| Lager | Ort |

# KARTEIKARTEN
F: Was ist ein Bestand?
A: Was im Lager liegt.
- auch Halbfertiges

F: Wann?
A: Am 31.12.
```
''';

void main() {
  test('die ganze Antwort', () {
    final answer = AiAnswer.parse(_whole);
    expect(
      [for (final e in answer.marks) (e.page, e.quote)],
      [
        (3, 'Der Bestand wird zu Herstellkosten bewertet.'),
        (4, 'Nur ein Teil'),
      ],
    );
    expect(
      [for (final e in answer.sheet) (e.heading, e.depth, e.bullet, e.text)],
      [
        (2, null, '', 'Bewertung'),
        (0, null, '', 'Ein Bestand ist immer zu prüfen, auch am Jahresende.'),
        (0, 0, '•', 'erstens'),
        (0, 1, '•', 'darunter'),
        (0, 0, '1.', 'Zahl'),
        (0, 0, '', 'Begriff  |  Bedeutung'),
        (0, 0, '', 'Lager  |  Ort'),
      ],
    );
    final spans = answer.sheet[1].spans;
    expect(spans.where((e) => e.bold).single.text, 'Bestand');
    expect(spans.where((e) => e.italic).single.text, 'immer');
    expect(
      [for (final e in answer.cards) (e.question, e.answer)],
      [
        ('Was ist ein Bestand?', 'Was im Lager liegt.\n- auch Halbfertiges'),
        ('Wann?', 'Am 31.12.'),
      ],
    );
  });

  test('ohne Zeichen aus dem Chat kopiert', () {
    final answer = AiAnswer.parse(
      'Markierungen:\nSeite 2: "Ein Satz"\n\n**Karteikarten**\n'
      '**Frage 1:** Wer?\n**Antwort:** Er\n\n---\n'
      '2. **Frage:** Wo?\n   **Antwort:** Dort\n',
    );
    expect(answer.marks.single.quote, 'Ein Satz');
    expect(
      [for (final e in answer.cards) (e.question, e.answer)],
      [('Wer?', 'Er'), ('Wo?', 'Dort')],
    );
  });

  test('ohne Überschriften zählt die Form der Zeilen', () {
    expect(AiAnswer.parse('F: a?\nA: b').cards.single.answer, 'b');
    expect(AiAnswer.parse('- Seite 1: "abc def"').marks.single.page, 1);
    expect(AiAnswer.parse('Nur ein Text.').sheet.single.text, 'Nur ein Text.');
    expect(AiAnswer.parse(' \n').isEmpty, isTrue);
  });

  test('dieselbe Frage kommt nur einmal', () {
    final answer = AiAnswer.parse('F: Wer?\nA: x\n\nF: wer\nA: y');
    expect(answer.cards, hasLength(1));
  });

  test('Formeln werden lesbar, Preise bleiben', () {
    expect(
      plainMath(r'$x^2 + \frac{a+b}{2} \leq \sqrt{n}$'),
      'x² + (a+b)/2 ≤ √n',
    );
    expect(plainMath(r'\(\alpha_{12} \cdot 3\)'), 'α₁₂ · 3');
    expect(plainMath(r'$e^{-kt}$'), 'e^(-kt)');
    expect(plainMath(r'$90^\circ$'), '90°');
    expect(plainMath(r'kostet 5$ oder 10$'), r'kostet 5$ oder 10$');
    expect(plainMath(r'von $5 bis $10'), r'von $5 bis $10');
  });

  test('der Prompt nennt nur, was gewünscht ist', () {
    final prompt = aiPrompt(
      tasks: {AiTask.cards},
      title: 'Mathe',
      text: 'Code:\n```\nx\n```',
    );
    expect(isAiPrompt(prompt), isTrue);
    expect(prompt, contains('# KARTEIKARTEN'));
    expect(prompt, isNot(contains('# LERNZETTEL')));
    // The notes must not end their own block.
    expect(prompt, endsWith('````'));
    final attached = aiPrompt(tasks: {...AiTask.values}, title: 'Mathe');
    expect(attached, contains('hängen als PDF an'));
  });
}
