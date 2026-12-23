import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Gradle only notices a missing resource after minutes. This is the same check
/// in a moment.
void main() {
  test('jeder Verweis in den Android-Dateien führt irgendwohin', () {
    final main = Directory('android/app/src/main');
    final known = <String>{};
    final wanted = <(String, String)>[];
    for (final file in main.listSync(recursive: true).whereType<File>()) {
      final path = file.path.replaceAll(r'\', '/');
      final folder = RegExp(r'/res/([a-z]+)[^/]*/([^/.]+)').firstMatch(path);
      if (folder != null && folder[1] != 'values') {
        known.add('${folder[1]}/${folder[2]}');
      }
      if (!path.endsWith('.xml') && !path.endsWith('.java')) continue;
      final text = file.readAsStringSync();
      if (path.contains('/res/values')) {
        for (final e in RegExp(
          r'<([a-z-]+)(?: type="([a-z]+)")? name="([^"]+)"',
        ).allMatches(text)) {
          known.add('${e[1] == 'item' ? e[2] : e[1]}/${e[3]}');
        }
      }
      for (final e in RegExp(r'@\+id/(\w+)').allMatches(text)) {
        known.add('id/${e[1]}');
      }
      final link = path.endsWith('.java')
          ? RegExp(r'(?<!android\.)\bR\.([a-z]+)\.(\w+)')
          : RegExp(r'"@([a-z]+)/([\w.]+)"');
      for (final e in link.allMatches(text)) {
        wanted.add(('${e[1]}/${e[2]}', path.split('/').last));
      }
    }
    expect(wanted, isNotEmpty);
    expect([
      for (final (name, file) in wanted)
        if (!known.contains(name)) '$file: $name',
    ], isEmpty);
  });

  test('Widgets bestehen nur aus dem, was ein Startbildschirm erlaubt', () {
    const allowed = {
      'FrameLayout',
      'LinearLayout',
      'RelativeLayout',
      'GridLayout',
      'TextView',
      'ImageView',
      'ImageButton',
      'Button',
      'ProgressBar',
      'ListView',
      'GridView',
      'ViewFlipper',
      'TextClock',
      'Chronometer',
      'include',
      'merge',
    };
    final java = Directory('android/app/src/main/java')
        .listSync(recursive: true)
        .whereType<File>()
        .map((e) => e.readAsStringSync())
        .join();
    final layouts = {
      for (final e in RegExp(
        r'new RemoteViews\([^;]*?R\.layout\.(\w+)',
      ).allMatches(java))
        e[1]!,
      for (final file in Directory('android/app/src/main/res/xml').listSync())
        if (file is File)
          ?RegExp('initialLayout="@layout/(\\w+)"')
              .firstMatch(file.readAsStringSync())?[1],
    };
    expect(layouts.length, greaterThan(5));
    for (final name in layouts) {
      final text = File('android/app/src/main/res/layout/$name.xml')
          .readAsStringSync();
      final used = RegExp(r'<([A-Za-z.]+)').allMatches(text).map((e) => e[1]!);
      expect(used.toSet().difference(allowed), isEmpty, reason: name);
    }
  });
}
