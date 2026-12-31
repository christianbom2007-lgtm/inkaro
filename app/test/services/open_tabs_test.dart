import 'package:butterfly/cubits/settings.dart';
import 'package:butterfly/services/open_tabs.dart';
import 'package:butterfly/services/trash.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lw_file_system/lw_file_system.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late SharedPreferences prefs;
  AssetLocation note(String path) => .local(path);
  List<String> names() => [for (final e in OpenTabs.list.value) e.path];

  setUp(() async {
    trashOnDisk = false;
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    OpenTabs.load(prefs);
  });

  test('every notebook has one tab, also after a restart', () async {
    await OpenTabs.opened(note('Uni/Mathe.bfly'));
    await OpenTabs.opened(note('BWL.bfly'));
    await OpenTabs.opened(note('/Uni/Mathe.bfly'));
    expect(names(), ['Uni/Mathe.bfly', 'BWL.bfly']);
    OpenTabs.load(prefs);
    expect(names(), ['Uni/Mathe.bfly', 'BWL.bfly']);
    expect(OpenTabs.nameOf(OpenTabs.list.value.first), 'Mathe');
    expect(OpenTabs.folderOf(OpenTabs.list.value.first), 'Uni');
  });

  test('imports and files from elsewhere get no tab', () async {
    await OpenTabs.opened(note('Skript.pdf'));
    await OpenTabs.opened(note(''));
    await OpenTabs.opened(
      const AssetLocation(path: '/tmp/Fremd.bfly', absolute: true),
    );
    expect(names(), isEmpty);
  });

  test('the one unused for the longest time makes room', () async {
    for (var i = 0; i < OpenTabs.most; i++) {
      await OpenTabs.opened(note('$i.bfly'));
    }
    await OpenTabs.opened(note('0.bfly'));
    await OpenTabs.opened(note('neu.bfly'));
    expect(names(), hasLength(OpenTabs.most));
    expect(names(), contains('0.bfly'));
    expect(names(), isNot(contains('1.bfly')));
    expect(names().last, 'neu.bfly');
  });

  test('tabs follow renamed notebooks and folders', () async {
    final settings = SettingsCubit(prefs);
    addTearDown(settings.close);
    await OpenTabs.opened(note('Uni/Mathe.bfly'));
    await OpenTabs.opened(note('Unikat.bfly'));
    await settings.moveAssetReferences(
      note('Uni'),
      note('Studium'),
      directory: true,
    );
    expect(names(), ['Studium/Mathe.bfly', 'Unikat.bfly']);
    await settings.moveAssetReferences(note('Unikat.bfly'), note('BWL.bfly'));
    expect(names().last, endsWith('BWL.bfly'));
    expect(names(), hasLength(2));
  });

  test('what is deleted has no tab, its namesakes keep theirs', () async {
    for (final path in ['Uni/A.bfly', 'Uni/B.bfly', 'Uni2.bfly']) {
      await OpenTabs.opened(note(path));
    }
    await OpenTabs.removed(note('Uni'));
    expect(names(), ['Uni2.bfly']);
  });

  test('something unreadable leaves no tabs', () async {
    await prefs.setString('inkaro_tabs', '{"path": 3}');
    OpenTabs.load(prefs);
    expect(names(), isEmpty);
  });
}
