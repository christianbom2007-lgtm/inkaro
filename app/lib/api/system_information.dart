import 'dart:io';

import 'package:butterfly/api/device_memory.dart';
import 'package:butterfly/main.dart'
    show getCurrentVersion, shortApplicationName;
import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart';

class SystemInformation {
  static final _plugin = DeviceInfoPlugin();

  final String? version;
  final String platform;
  final String details;

  const SystemInformation._(this.version, this.platform, this.details);

  factory SystemInformation(
    String? version,
    BaseDeviceInfo? device,
    int? ramMiB,
  ) {
    final (platform, lines) = _describeDevice(device);
    return SystemInformation._(
      version,
      platform,
      [
        'Platform: $platform',
        ...lines,
        if (ramMiB != null) 'RAM: $ramMiB MiB',
      ].join('\n'),
    );
  }

  String get text => [
    if (version != null) '$shortApplicationName $version',
    details,
  ].join('\n');

  static Future<SystemInformation> read() async {
    String? version;
    BaseDeviceInfo? device;
    try {
      version = await getCurrentVersion();
    } catch (_) {
      // Reporting must still work when a platform plugin fails.
    }
    try {
      device = await _plugin.deviceInfo;
    } catch (_) {
      // Fall back to the platform name.
    }
    return SystemInformation(version, device, DeviceMemory.physicalRamMiB);
  }

  // Only include public model and platform details, never the raw plugin data.
  static (String, List<String>) _describeDevice(BaseDeviceInfo? device) =>
      switch (device) {
        AndroidDeviceInfo d => (
          'Android',
          [
            'OS: Android ${d.version.release} (API ${d.version.sdkInt})',
            'Device: ${d.manufacturer} ${d.model}',
          ],
        ),
        IosDeviceInfo d => (
          'iOS',
          [
            'OS: ${d.systemName} ${d.systemVersion}',
            'Device: ${d.modelName} (${d.utsname.machine})',
          ],
        ),
        MacOsDeviceInfo d => (
          'MacOS',
          [
            'OS: macOS ${d.majorVersion}.${d.minorVersion}.${d.patchVersion}',
            'Device: ${d.model} (${d.arch})',
          ],
        ),
        WindowsDeviceInfo d => (
          'Windows',
          [
            'OS: ${d.productName} ${d.displayVersion} (build ${d.buildNumber})',
            'Logical processors: ${d.numberOfCores}',
          ],
        ),
        LinuxDeviceInfo d => (
          'Linux',
          [
            'OS: ${d.prettyName}',
            'Logical processors: ${Platform.numberOfProcessors}',
          ],
        ),
        WebBrowserInfo d => (
          'Web',
          [
            'Browser: ${d.browserName.name}',
            if (d.platform != null) 'Browser platform: ${d.platform}',
          ],
        ),
        _ when kIsWeb => ('Web', <String>[]),
        _ => (
          switch (defaultTargetPlatform) {
            TargetPlatform.android => 'Android',
            TargetPlatform.iOS => 'iOS',
            TargetPlatform.macOS => 'MacOS',
            TargetPlatform.windows => 'Windows',
            TargetPlatform.linux => 'Linux',
            TargetPlatform.fuchsia => 'Fuchsia',
          },
          <String>[],
        ),
      };
}

/// Opens a new issue that already holds [report].
Uri bugReportUri(String report, {String comment = ''}) =>
    Uri.https('github.com', '/christianbom2007-lgtm/inkaro/issues/new', {
      'body': [
        'Was ist passiert?',
        '',
        _excerpt(comment.trim(), 2000),
        '',
        '```',
        _excerpt(report, 4500),
        '```',
      ].join('\n'),
    });

/// Longer addresses are refused by GitHub, and there has to be room for its
/// sign-in. What counts is the length within the address.
String _excerpt(String text, int budget) {
  final result = StringBuffer();
  for (final rune in text.runes) {
    final character = String.fromCharCode(rune);
    budget -= Uri.encodeQueryComponent(character).length;
    if (budget < 0) return '$result…';
    result.write(character);
  }
  return result.toString();
}
