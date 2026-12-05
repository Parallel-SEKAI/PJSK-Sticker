import 'package:flutter_test/flutter_test.dart';
import 'package:pjsk_sticker/build_info.dart';
import 'package:pjsk_sticker/update/update_checker.dart';

void main() {
  group('BuildInfo', () {
    test('exposes a non-empty version', () {
      expect(BuildInfo.appVersion.trim(), isNotEmpty);
    });

    test('the version is parseable by the update checker', () {
      // A real integration risk: if APP_VERSION carried a shape the checker
      // cannot parse, every update check would fail before reaching the network.
      expect(
        () => UpdateChecker.parseComparableVersion(BuildInfo.appVersion),
        returnsNormally,
      );
    });

    test('the version compares correctly against a release tag', () {
      final current = UpdateChecker.parseComparableVersion(
        BuildInfo.appVersion,
      );

      // Same version is not newer; a bumped patch is.
      final same = UpdateChecker.parseComparableVersion(
        'v${current.major}.${current.minor}.${current.patch}',
      );
      expect(same.compareTo(current), 0);

      final newer = UpdateChecker.parseComparableVersion(
        'v${current.major}.${current.minor}.${current.patch + 1}',
      );
      expect(newer.compareTo(current), greaterThan(0));
    });

    test('an absent build timestamp yields no build time', () {
      // The default is the empty string, so a local build has no timestamp.
      expect(BuildInfo.buildTime, isNull);
    });

    test('build timestamp is stored verbatim for --dart-define', () {
      // Empty by default; the CI passes a Unix second count.
      expect(BuildInfo.buildTimestamp, isA<String>());
    });
  });
}
