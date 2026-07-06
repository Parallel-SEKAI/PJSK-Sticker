import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Android manifest declares network policy and URL schemes', () {
    final manifest = File(
      'android/app/src/main/AndroidManifest.xml',
    ).readAsStringSync();

    expect(
      manifest,
      contains('android.permission.INTERNET'),
      reason: 'Android network requests require INTERNET in the release manifest.',
    );
    expect(
      manifest,
      contains('android:networkSecurityConfig="@xml/network_security_config"'),
    );
    expect(manifest, contains('android:usesCleartextTraffic="true"'));

    for (final scheme in <String>['http', 'https', 'mqqapi']) {
      expect(manifest, contains('android:scheme="$scheme"'));
    }
  });

  test('Android network security config permits user-provided font URLs', () {
    final config = File(
      'android/app/src/main/res/xml/network_security_config.xml',
    ).readAsStringSync();

    expect(config, contains('cleartextTrafficPermitted="true"'));
    expect(config, contains('<certificates src="system"'));
  });
}
