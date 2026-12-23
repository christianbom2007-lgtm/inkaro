import 'dart:io';
import 'dart:ui' show ImageByteFormat;

import 'package:butterfly/dialogs/code.dart';
import 'package:butterfly/models/cover.dart';
import 'package:butterfly/services/code_note.dart';
import 'package:butterfly/services/run/runner.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:xml/xml.dart';

Future<RunResult> _run(
  CodeLanguage language,
  String source, [
  Duration limit = const Duration(seconds: 20),
]) => CodeRun(language, source, limit: limit).result;

void main() {
  // What the real Python and the real Node say to the same programs.
  for (final file in Directory('test/fixtures/run').listSync()) {
    if (file.path.endsWith('.txt')) continue;
    test('wie das Original: ${file.uri.pathSegments.last}', () async {
      final result = await _run(
        file.path.endsWith('.py') ? .python : .javascript,
        File(file.path).readAsStringSync(),
      );
      expect(result.problem, isNull);
      expect(result.output, File('${file.path}.txt').readAsStringSync());
    });
  }

  test('nennt die Zeile eines Fehlers', () async {
    var result = await _run(.python, 'print("a")\n\nprint(b)\n');
    expect(result.output, 'a\n');
    expect(result.line, 3);
    expect(result.problem, "NameError: name 'b' is not defined");
    result = await _run(.javascript, 'console.log("a")\n\nlet x = ;');
    expect((result.output, result.line), ('', 3));
    result = await _run(.python, 'if True:\nprint(1)');
    expect(result.line, 2);
    result = await _run(.javascript, 'const a = null;\na.b;');
    expect(
      result.problem,
      "TypeError: Cannot read properties of null (reading 'b')",
    );
  });

  test('eine Schleife ohne Ende hört auf, was sie sagte, bleibt', () async {
    const limit = Duration(seconds: 1);
    for (final (language, source) in [
      (CodeLanguage.python, 'print("los")\nwhile True:\n    pass'),
      (CodeLanguage.javascript, 'console.log("los");\nwhile (true) {}'),
      (CodeLanguage.javascript, 'console.log("los");\nfor (;;);'),
      (CodeLanguage.python, 'print("los")\nx = [i for i in iter(int, 1)]'),
    ]) {
      final watch = Stopwatch()..start();
      final result = await _run(language, source, limit);
      expect(result.problem, isNotNull, reason: source);
      expect(watch.elapsedMilliseconds, lessThan(4000));
    }
  });

  test('nichts wird zu groß', () async {
    for (final (language, source) in [
      (CodeLanguage.python, 'a = "x"\nwhile True:\n    a += a'),
      (CodeLanguage.python, 'a = [0] * 10**12'),
      (CodeLanguage.python, 'a = [1]\nwhile True:\n    a.append(a[:])'),
      (CodeLanguage.python, 'print(10**10**10)'),
      (CodeLanguage.python, 'while True:\n    print("viel " * 100)'),
      (CodeLanguage.python, 'def f():\n    return f()\nf()'),
      (CodeLanguage.python, 'print(f"{1:>999999999}")'),
      (CodeLanguage.python, 'print("a".ljust(10**12))'),
      (CodeLanguage.python, 'print(1 << 10**10)'),
      (CodeLanguage.javascript, 'let a = "x"; while (true) a += a'),
      (CodeLanguage.javascript, 'const a = []; a[1e9] = 1'),
      (CodeLanguage.javascript, 'const a = []; while (true) a.push({})'),
      (CodeLanguage.javascript, 'new Array(1e9)'),
      (CodeLanguage.javascript, '"a".padEnd(1e12)'),
      (CodeLanguage.javascript, 'const f = () => f(); f()'),
      (CodeLanguage.javascript, 'setInterval(() => console.log(1), 1)'),
      (CodeLanguage.javascript, 'console.log(10n ** 10n ** 10n)'),
    ]) {
      final result = await _run(language, source);
      expect(result.problem, isNotNull, reason: source);
      expect(result.output.length, lessThan(50000), reason: source);
    }
  });

  test('es gibt keinen Weg nach draußen', () async {
    for (final source in [
      'import os',
      'import sys',
      'import subprocess',
      'from socket import socket',
      'open("/etc/passwd")',
      'eval("1")',
      'exec("1")',
      '__import__("os")',
      'print(().__class__.__bases__)',
      '(lambda: 0).__globals__',
      'print.__self__',
    ]) {
      expect((await _run(.python, source)).problem, isNotNull, reason: source);
    }
    for (final source in [
      'require("fs")',
      'import fs from "fs"',
      'fetch("https://example.com")',
      'process.exit()',
      'document.cookie',
      'eval("1")',
      'new Function("return 1")()',
      '(() => 1).constructor("return 1")()',
      'import("fs")',
    ]) {
      expect(
        (await _run(.javascript, source)).problem,
        isNotNull,
        reason: source,
      );
    }
  });

  test('kaputte Programme sagen, was ihnen fehlt', () async {
    final sources = [
      for (final file in Directory('test/fixtures/run').listSync())
        if (!file.path.endsWith('.txt')) file.path,
    ];
    for (final path in sources) {
      final text = File(path).readAsStringSync();
      // Cut off anywhere, a program is wrong but must not break anything.
      for (var i = 1; i < 14; i++) {
        final result = await _run(
          path.endsWith('.py') ? .python : .javascript,
          text.substring(0, text.length * i ~/ 14),
        );
        expect(
          result.problem,
          isNot(contains('kleine Interpreter')),
          reason: '$path $i',
        );
      }
    }
  });

  test('das Bild zeigt alles, was getippt wurde, als Text', () {
    for (final source in [
      '',
      '<script>alert(1)</script>',
      'print("&lt; 漢字 😀")',
      '\t\tx = 1\u0000\u0007',
      'x' * 500,
      '\n\n\n',
    ]) {
      final picture = CodeNote(
        language: .javascript,
        source: source,
        output: source,
        problem: source,
      ).toSvg(dark: true);
      expect(() => XmlDocument.parse(picture.svg), returnsNormally);
      expect(picture.svg, isNot(contains('<script')));
      expect(picture.width, lessThan(900));
      expect(picture.height, greaterThan(20));
    }
  });

  test('gespeicherte Werte werden geprüft', () {
    const note = CodeNote(
      language: .javascript,
      source: 'a',
      output: 'b',
      problem: 'c',
    );
    expect(CodeNote.fromJson(note.toJson())!.toJson(), note.toJson());
    for (final junk in [
      null,
      7,
      {'q': 7},
      {'l': 'py'},
      {'q': 'x' * 30000},
    ]) {
      expect(CodeNote.fromJson(junk), isNull);
    }
  });

  testWidgets('schreiben, ausführen, übernehmen', (tester) async {
    tester.view
      ..physicalSize = const Size(1000, 1000)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final folder = Platform.environment['BILDER'];
    if (folder != null) {
      for (final (family, file) in [
        ('RobotoMono', 'RobotoMono-Variable'),
        ('Roboto', 'Roboto-Variable'),
      ]) {
        final loader = FontLoader(family)
          ..addFont(rootBundle.load('fonts/$file.ttf'));
        await tester.runAsync(loader.load);
      }
    }
    CodeNote? result;
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark().copyWith(platform: TargetPlatform.windows),
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => result = await showDialog<CodeNote>(
              context: context,
              builder: (_) => const RepaintBoundary(
                key: ValueKey('bild'),
                child: CodeDialog(start: CodeNote()),
              ),
            ),
            child: const Text('auf'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('auf'));
    await tester.pump(const Duration(seconds: 1));
    final done = find.widgetWithText(FilledButton, 'Auf das Blatt legen');
    expect(tester.widget<FilledButton>(done).onPressed, isNull);
    await tester.tap(find.text('Funktion'));
    await tester.pump(const Duration(seconds: 1));
    Future<void> settle() async {
      for (var i = 0; i < 60; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 40));
        if (find.text('Anhalten').evaluate().isEmpty) break;
      }
      await tester.pump(const Duration(seconds: 1));
    }

    await tester.tap(find.text('Ausführen'));
    await tester.pump();
    await settle();
    expect(find.textContaining('7! = 5040'), findsOneWidget);
    if (folder != null) {
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(const ValueKey('bild')),
      );
      await tester.runAsync(() async {
        final image = await boundary.toImage();
        final data = await image.toByteData(format: ImageByteFormat.png);
        await File('$folder/code.png').writeAsBytes(data!.buffer.asUint8List());
      });
    }

    // A new line keeps the indent, one deeper after a colon.
    await tester.enterText(find.byType(TextField), 'if True:');
    final field = tester.widget<TextField>(find.byType(TextField));
    final typed = field.inputFormatters!.single.formatEditUpdate(
      const TextEditingValue(
        text: 'if True:',
        selection: TextSelection.collapsed(offset: 8),
      ),
      const TextEditingValue(
        text: 'if True:\n',
        selection: TextSelection.collapsed(offset: 9),
      ),
    );
    expect(typed.text, 'if True:\n    ');
    await tester.enterText(find.byType(TextField), 'print("a")\nprint(b)');
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('von vor der letzten Änderung'), findsOneWidget);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    await settle();
    expect(find.textContaining('Zeile 2: NameError'), findsOneWidget);
    await tester.tap(done);
    await tester.pump(const Duration(seconds: 1));
    expect(result?.output, 'a\n');
    expect(result?.problem, startsWith('Zeile 2'));
    expect(tester.takeException(), isNull);
    if (folder != null) {
      await tester.runAsync(() async {
        for (final dark in [true, false]) {
          final picture = const CodeNote(
            source:
                'def primzahlen(bis):\n'
                '    """Alle Primzahlen bis zu einer Grenze."""\n'
                '    treffer = []\n'
                '    for n in range(2, bis + 1):\n'
                '        if all(n % p for p in treffer):  # kein Teiler\n'
                '            treffer.append(n)\n'
                '    return treffer\n\n'
                'print(primzahlen(30))\n'
                'print(primzahlen("x"))',
            output: '[2, 3, 5, 7, 11, 13, 17, 19, 23, 29]\n',
            problem:
                'Zeile 4: TypeError: can only concatenate str (not "int") '
                'to str',
          ).toSvg(dark: dark);
          await File('$folder/code_${dark ? 'dunkel' : 'hell'}.png')
              .writeAsBytes(await renderSvg(picture.svg, 1200));
        }
      });
    }
  });
}
