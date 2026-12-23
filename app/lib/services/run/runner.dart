import 'dart:async';
import 'dart:isolate';

import 'package:butterfly/services/run/javascript.dart';
import 'package:butterfly/services/run/limits.dart';
import 'package:butterfly/services/run/python.dart';

enum CodeLanguage(final String label, final String extension) {
  python('Python', 'py'),
  javascript('JavaScript', 'js'),
}

/// What a program has said, and why it ended early if it did.
class RunResult(final String output, [final String? problem, final int? line]) {
  bool get isEmpty => output.isEmpty && problem == null;
}

/// A program that runs in a room of its own, away from the app. It ends by
/// itself after [limit], or with [stop].
class CodeRun {
  final Duration limit;
  final _done = Completer<RunResult>();
  final _said = StringBuffer();
  final _port = ReceivePort();
  final void Function(String output)? onOutput;
  Isolate? _isolate;
  Timer? _timer;

  CodeRun(
    CodeLanguage language,
    String source, {
    this.limit = const Duration(seconds: 5),
    this.onOutput,
  }) {
    _port.listen((message) {
      switch (message) {
        case final String text:
          _said.write(text);
          onOutput?.call('$_said');
        case (final String? problem, final int? line):
          _end(problem, line);
        // The two texts of an error nobody caught.
        case List():
          _end('Das Programm ist abgebrochen.');
      }
    });
    _start(language, source);
  }

  Future<RunResult> get result => _done.future;

  Future<void> _start(CodeLanguage language, String source) async {
    final Isolate isolate;
    try {
      isolate = await Isolate.spawn(
        _work,
        (_port.sendPort, language, source),
        onError: _port.sendPort,
        debugName: 'Programm',
      );
    } on Object {
      _end('Das Programm ließ sich nicht starten.');
      return;
    }
    if (_done.isCompleted) return isolate.kill(priority: Isolate.immediate);
    _isolate = isolate;
    _timer = Timer(
      limit,
      () => _end(
        'Nach ${limit.inSeconds} Sekunden angehalten. '
        'Vielleicht läuft eine Schleife ohne Ende.',
      ),
    );
  }

  void stop() => _end('Angehalten.');

  void _end(String? problem, [int? line]) {
    if (_done.isCompleted) return;
    _timer?.cancel();
    _isolate?.kill(priority: Isolate.immediate);
    _port.close();
    _done.complete(RunResult('$_said', problem, line));
  }
}

void _work((SendPort, CodeLanguage, String) task) {
  final (port, language, source) = task;
  final waiting = StringBuffer();
  final clock = Stopwatch()..start();
  void send() {
    if (waiting.isEmpty) return;
    port.send('$waiting');
    waiting.clear();
    clock.reset();
  }

  final limits = Limits((text) {
    waiting.write(text);
    if (waiting.length > 4000 || clock.elapsedMilliseconds > 60) send();
  });
  String? problem;
  int? line;
  try {
    switch (language) {
      case CodeLanguage.python:
        Python(limits).run(source);
      case CodeLanguage.javascript:
        Js(limits).run(source);
    }
  } on Halt catch (halt) {
    problem = halt.message;
    line = halt.line;
  } on StackOverflowError {
    problem = 'Die Funktion ruft sich zu oft selbst auf.';
  } on OutOfMemoryError {
    problem = 'Das Programm braucht zu viel Speicher.';
  } on Object {
    // A mistake of the interpreter itself. What was said so far still counts.
    problem = 'Das kann dieser kleine Interpreter nicht ausführen.';
  }
  send();
  port.send((problem, line));
}
