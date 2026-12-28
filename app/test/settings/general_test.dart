import 'package:butterfly/api/system_information.dart';
import 'package:butterfly/cubits/settings.dart';
import 'package:butterfly/settings/home.dart';
import 'package:butterfly/src/generated/i18n/app_localizations.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_leap/material_leap.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('only selected system details reach the GitHub form', () {
    final device = LinuxDeviceInfo(
      name: 'Fedora Linux',
      id: 'fedora',
      prettyName: 'Fedora Linux 43 (Workstation Edition)',
      machineId: 'private-id',
    );
    final info = SystemInformation('2.6.0+212', device, 8192);
    final uri = bugReportUri(info.text, comment: 'Stürzt ab');
    expect(info.details, contains('Fedora Linux 43 (Workstation Edition)'));
    expect(info.details, contains('8192 MiB'));
    expect(info.text, isNot(contains('private-id')));
    expect(uri.host, 'github.com');
    expect(uri.path, '/christianbom2007-lgtm/inkaro/issues/new');
    expect(uri.queryParameters['body'], contains(info.details));
    expect(uri.queryParameters['body'], contains('Stürzt ab'));
    expect(
      bugReportUri('ü\n' * 20000, comment: 'ä' * 20000).toString().length,
      lessThan(8000),
    );
  });

  test('erkennt die Nummer des neuesten Baus', () {
    expect(parseBuildNumber('Inkaro, Bau 12'), 12);
    expect(parseBuildNumber('Inkaro'), isNull);
  });

  testWidgets('General copies the same details shown before reporting', (
    tester,
  ) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('dev.fluttercommunity.plus/device_info'),
      (call) async => throw PlatformException(code: 'unavailable'),
    );
    PackageInfo.setMockInitialValues(
      appName: 'Butterfly',
      packageName: 'butterfly',
      version: '2.6.0',
      buildNumber: '212',
      buildSignature: '',
    );
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
    final cubit = SettingsCubit(await SharedPreferences.getInstance());
    addTearDown(cubit.close);
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') copied = call.arguments['text'];
        return null;
      },
    );
    await tester.pumpWidget(
      BlocProvider.value(
        value: cubit,
        child: MaterialApp(
          localizationsDelegates: const [
            ...AppLocalizations.localizationsDelegates,
            LeapLocalizations.delegate,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: const SettingsDetailsPage(id: 'general', inView: true),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Copy system information'));
    await tester.pumpAndSettle();
    expect(copied, contains('2.6.0'));
    await tester.tap(find.text('Report a bug'));
    // The protocols lie on the disk.
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
    }
    await tester.pumpAndSettle();
    expect(
      tester.widget<SelectableText>(find.byType(SelectableText)).data,
      contains(copied),
    );
    final details = copied!;
    await tester.enterText(find.byType(TextField), 'Der Stift hakt');
    await tester.tap(find.text('Bericht kopieren'));
    await tester.pump();
    expect(copied, startsWith('Der Stift hakt'));
    expect(copied, contains(details));
    expect(find.text('Kopiert'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    await tester.tap(find.text('Schließen'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
  });
}
