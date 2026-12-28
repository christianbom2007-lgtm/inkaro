import 'package:butterfly/services/folder_looks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    FolderLooks.load(await SharedPreferences.getInstance());
  });

  test('Farbe und Symbol bleiben und gehen mit dem Ordner mit', () async {
    const maths = (
      color: FolderColor.red,
      symbol: FolderSymbol.maths,
      world: 'welt:forest',
    );
    await FolderLooks.put('Uni/Mathe', maths);
    await FolderLooks.put('Unikat', (
      color: FolderColor.blue,
      symbol: FolderSymbol.folder,
      world: null,
    ));
    await FolderLooks.moved('/Uni', '/Studium/Uni');
    FolderLooks.load(await SharedPreferences.getInstance());
    expect(FolderLooks.of('Studium/Uni/Mathe'), maths);
    expect(FolderLooks.of('Uni/Mathe'), FolderLooks.usual);
    // A notebook inside takes the closest world, one beside it none.
    expect(
      FolderLooks.worldAt('Studium/Uni/Mathe/Analysis/Heft.bfly'),
      'welt:forest',
    );
    expect(FolderLooks.worldAt('Studium/Uni/Heft.bfly'), isNull);
    expect(FolderLooks.worldAt(null), isNull);
    // It only begins the same way.
    expect(FolderLooks.of('Unikat').color, FolderColor.blue);
    await FolderLooks.put('Unikat', FolderLooks.usual);
    expect(FolderLooks.all.value.keys, ['Studium/Uni/Mathe']);
  });

  test('Unlesbares zählt als nicht gesetzt', () {
    for (final junk in ['', '{', '[]', '{"a":7}']) {
      expect(FolderLooks.read(junk), isEmpty);
    }
    expect(
      FolderLooks.read(
        '{"a":{"color":"grell","symbol":"x","world":"welt:?"}}',
      )['a'],
      FolderLooks.usual,
    );
  });
}
