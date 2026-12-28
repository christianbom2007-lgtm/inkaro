import 'package:butterfly/cubits/settings.dart';
import 'package:butterfly/models/defaults.dart';
import 'package:butterfly/models/kit.dart';
import 'package:butterfly/services/usage.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tearDown(() {
    Usage.now = DateTime.now;
    DocumentDefaults.shortBar = false;
  });

  test('erst nach vier Wochen wird Aufräumen angeboten', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    Usage.load(prefs);
    const settings = ButterflySettings(flags: [everythingFlag]);
    var time = DateTime(2026, 3, 1);
    Usage.now = () => time;
    for (var day = 0; day < 27; day++) {
      time = DateTime(2026, 3, 1 + day);
      Usage.open();
      Usage.press(Usage.ofButton(TitleButton.import));
    }
    expect(Usage.unused(settings), isEmpty);
    time = DateTime(2026, 3, 31);
    await pumpEventQueue();
    // It is still known after a start.
    Usage.load(prefs);
    expect(Usage.unused(settings), [
      for (final button in TitleButton.values)
        if (button != TitleButton.import) button,
    ]);
    Usage.answered();
    expect(Usage.unused(settings), isEmpty);
  });

  test('neu startet einfach, wer die App schon hat, behält alles', () async {
    SharedPreferences.setMockInitialValues({});
    final fresh = SettingsCubit(await SharedPreferences.getInstance());
    expect(fresh.state.showsEverything, isFalse);
    expect(fresh.state.titleButtons, [TitleButton.import, TitleButton.scan]);
    SharedPreferences.setMockInitialValues({
      'flags': ['glas'],
      'glass_seen': true,
    });
    final old = SettingsCubit(await SharedPreferences.getInstance());
    expect(old.state.showsEverything, isTrue);
    expect(old.state.titleButtons, TitleButton.values);
    // Who then chooses simple keeps it.
    await old.removeFlag(everythingFlag);
    final again = SettingsCubit(await SharedPreferences.getInstance());
    expect(again.state.showsEverything, isFalse);
  });

  test('die kurze Leiste', () {
    DocumentDefaults.shortBar = true;
    final tools = DocumentDefaults.createTools();
    expect(tools.whereType<PenTool>(), hasLength(2));
    for (final kept in [
      tools.whereType<EraserTool>(),
      tools.whereType<SelectTool>(),
      tools.whereType<LabelTool>(),
      tools.whereType<UndoTool>(),
      tools.whereType<RedoTool>(),
    ]) {
      expect(kept, hasLength(1));
    }
    expect(tools.whereType<LaserTool>(), isEmpty);
  });
}
