import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pjsk_sticker/update/update_checker.dart';
import 'package:pjsk_sticker/update/update_info.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Builds a GitHub releases payload entry.
Map<String, dynamic> _release({
  required String tag,
  String? htmlUrl,
  bool draft = false,
  bool prerelease = false,
  String body = 'notes',
  String? publishedAt = '2026-01-02T03:04:05Z',
}) => {
  'tag_name': tag,
  'html_url':
      htmlUrl ??
      'https://github.com/Parallel-SEKAI/PJSK-Sticker/releases/tag/$tag',
  'draft': draft,
  'prerelease': prerelease,
  'body': body,
  'published_at': publishedAt,
};

/// A checker wired to a fake GitHub response.
///
/// [onRequest] records whether the client was used and can inspect headers.
UpdateChecker _checker(
  Object? payload, {
  String currentVersion = '1.0.0',
  int statusCode = 200,
  Duration delay = Duration.zero,
  Duration timeout = const Duration(seconds: 10),
  void Function(http.Request request)? onRequest,
  http.Client? injectedClient,
}) {
  final client =
      injectedClient ??
      MockClient((request) async {
        onRequest?.call(request);
        if (delay > Duration.zero) await Future<void>.delayed(delay);
        return http.Response(
          payload is String ? payload : jsonEncode(payload),
          statusCode,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });
  return UpdateChecker(
    client: client,
    currentVersionProvider: () => currentVersion,
    requestTimeout: timeout,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('parseComparableVersion', () {
    test('accepts a plain version', () {
      expect(
        UpdateChecker.parseComparableVersion('1.2.3').toString(),
        '1.2.3',
      );
    });

    test('strips a v prefix in either case', () {
      expect(
        UpdateChecker.parseComparableVersion('v1.2.3').toString(),
        '1.2.3',
      );
      expect(
        UpdateChecker.parseComparableVersion('V1.2.3').toString(),
        '1.2.3',
      );
    });

    test('drops build metadata so versions stay comparable', () {
      expect(
        UpdateChecker.parseComparableVersion('1.2.3+45').toString(),
        '1.2.3',
      );
    });

    test('keeps a prerelease suffix', () {
      final version = UpdateChecker.parseComparableVersion('1.2.3-beta.1');
      expect(version.isPreRelease, isTrue);
      expect(version.toString(), '1.2.3-beta.1');
    });

    test('trims surrounding whitespace', () {
      expect(
        UpdateChecker.parseComparableVersion('  1.2.3  ').toString(),
        '1.2.3',
      );
    });

    test('rejects garbage instead of silently returning something', () {
      expect(
        () => UpdateChecker.parseComparableVersion('not-a-version'),
        throwsA(isA<FormatException>()),
      );
      expect(
        () => UpdateChecker.parseComparableVersion(''),
        throwsA(isA<FormatException>()),
      );
    });
  });

  group('isProjectReleaseUri', () {
    test('accepts a canonical release tag URL', () {
      expect(
        isProjectReleaseUri(
          Uri.parse(
            'https://github.com/Parallel-SEKAI/PJSK-Sticker/releases/tag/v1.0.0',
          ),
        ),
        isTrue,
      );
    });

    test('accepts a trailing slash, query and fragment', () {
      expect(
        isProjectReleaseUri(
          Uri.parse(
            'https://github.com/Parallel-SEKAI/PJSK-Sticker/releases/tag/v1.0.0/?from=share#notes',
          ),
        ),
        isTrue,
      );
    });

    test('treats owner and repo case-insensitively', () {
      expect(
        isProjectReleaseUri(
          Uri.parse(
            'https://github.com/parallel-sekai/pjsk-sticker/releases/tag/v1.0.0',
          ),
        ),
        isTrue,
      );
    });

    test('rejects other hosts and schemes', () {
      for (final url in [
        'http://github.com/Parallel-SEKAI/PJSK-Sticker/releases/tag/v1.0.0',
        'https://evil.example.com/Parallel-SEKAI/PJSK-Sticker/releases/tag/v1',
        'https://gist.github.com/Parallel-SEKAI/PJSK-Sticker/releases/tag/v1',
      ]) {
        expect(isProjectReleaseUri(Uri.parse(url)), isFalse, reason: url);
      }
    });

    test('rejects credential-bearing URLs', () {
      expect(
        isProjectReleaseUri(
          Uri.parse(
            'https://user:pass@github.com/Parallel-SEKAI/PJSK-Sticker/releases/tag/v1',
          ),
        ),
        isFalse,
      );
    });

    test('rejects another repository', () {
      expect(
        isProjectReleaseUri(
          Uri.parse('https://github.com/other/repo/releases/tag/v1.0.0'),
        ),
        isFalse,
      );
    });

    test('rejects wrong route segments and an empty tag', () {
      for (final url in [
        'https://github.com/Parallel-SEKAI/PJSK-Sticker/releases/',
        'https://github.com/Parallel-SEKAI/PJSK-Sticker/releases/tag/',
        'https://github.com/Parallel-SEKAI/PJSK-Sticker/releases/tag',
        'https://github.com/Parallel-SEKAI/PJSK-Sticker/blob/main/README',
      ]) {
        expect(isProjectReleaseUri(Uri.parse(url)), isFalse, reason: url);
      }
    });

    test('rejects a non-default port', () {
      expect(
        isProjectReleaseUri(
          Uri.parse(
            'https://github.com:8443/Parallel-SEKAI/PJSK-Sticker/releases/tag/v1',
          ),
        ),
        isFalse,
      );
    });
  });

  group('checkForUpdate', () {
    test('reports a newer stable release', () async {
      final result = await _checker([
        _release(tag: 'v1.1.0'),
      ]).checkForUpdate(manual: false);

      expect(result, isA<UpdateAvailable>());
      expect((result as UpdateAvailable).updateInfo.version, '1.1.0');
    });

    test('reports current when the newest release matches the build', () async {
      final result = await _checker([
        _release(tag: 'v1.0.0'),
      ]).checkForUpdate(manual: false);

      expect(result, isA<UpdateCurrent>());
    });

    test('reports current for an empty release list', () async {
      final result = await _checker(<Object>[]).checkForUpdate(manual: false);
      expect(result, isA<UpdateCurrent>());
    });

    test('picks the highest version, not the first entry', () async {
      final result = await _checker([
        _release(tag: 'v1.1.0'),
        _release(tag: 'v1.10.0'),
        _release(tag: 'v1.2.0'),
      ]).checkForUpdate(manual: false);

      expect((result as UpdateAvailable).updateInfo.version, '1.10.0');
    });

    test('skips draft releases', () async {
      final result = await _checker([
        _release(tag: 'v9.9.9', draft: true),
        _release(tag: 'v1.1.0'),
      ]).checkForUpdate(manual: false);

      expect((result as UpdateAvailable).updateInfo.version, '1.1.0');
    });

    test('skips prereleases when the build is stable', () async {
      final result = await _checker([
        _release(tag: 'v2.0.0-beta.1', prerelease: true),
        _release(tag: 'v1.1.0'),
      ]).checkForUpdate(manual: false);

      expect((result as UpdateAvailable).updateInfo.version, '1.1.0');
    });

    test('allows prereleases when the build is itself a prerelease', () async {
      final result = await _checker(
        [_release(tag: 'v2.0.0-beta.1', prerelease: true)],
        currentVersion: '1.0.0-alpha.1',
      ).checkForUpdate(manual: false);

      expect((result as UpdateAvailable).updateInfo.version, '2.0.0-beta.1');
    });

    test('does not offer an older release than the build', () async {
      final result = await _checker(
        [_release(tag: 'v0.9.0')],
        currentVersion: '1.0.0',
      ).checkForUpdate(manual: false);

      expect(result, isA<UpdateCurrent>());
    });

    test('skips a release whose tag is not a version', () async {
      final result = await _checker([
        _release(tag: 'nightly'),
        _release(tag: 'v1.1.0'),
      ]).checkForUpdate(manual: false);

      expect((result as UpdateAvailable).updateInfo.version, '1.1.0');
    });

    test('skips a release whose link is not a project release page', () async {
      final result = await _checker([
        _release(tag: 'v9.9.9', htmlUrl: 'https://evil.example.com/v9.9.9'),
        _release(tag: 'v1.1.0'),
      ]).checkForUpdate(manual: false);

      expect((result as UpdateAvailable).updateInfo.version, '1.1.0');
    });

    test('ignores a release the user already skipped', () async {
      SharedPreferences.setMockInitialValues({
        'ignored_update_version': '1.1.0',
      });

      final result = await _checker([
        _release(tag: 'v1.1.0'),
      ]).checkForUpdate(manual: false);

      expect(result, isA<UpdateIgnored>());
    });

    test('a manual check reports the ignored version so the UI can explain it',
        () async {
      SharedPreferences.setMockInitialValues({
        'ignored_update_version': '1.1.0',
      });

      // Manual checks surface UpdateIgnored rather than pretending there is no
      // update: the settings page turns it into "this version is ignored".
      final result = await _checker([
        _release(tag: 'v1.1.0'),
      ]).checkForUpdate(manual: true);

      expect(result, isA<UpdateIgnored>());
      expect((result as UpdateIgnored).updateInfo.version, '1.1.0');
    });

    test('an ignored older version does not block a newer one', () async {
      SharedPreferences.setMockInitialValues({
        'ignored_update_version': '1.1.0',
      });

      final result = await _checker([
        _release(tag: 'v1.1.0'),
        _release(tag: 'v1.2.0'),
      ]).checkForUpdate(manual: false);

      expect((result as UpdateAvailable).updateInfo.version, '1.2.0');
    });

    test('a corrupt ignored-version entry is ignored, not fatal', () async {
      SharedPreferences.setMockInitialValues({
        'ignored_update_version': 'garbage',
      });

      final result = await _checker([
        _release(tag: 'v1.1.0'),
      ]).checkForUpdate(manual: false);

      expect(result, isA<UpdateAvailable>());
    });

    test('reports failure on a non-200 response', () async {
      final result = await _checker(
        '{}',
        statusCode: 500,
      ).checkForUpdate(manual: false);

      expect(result, isA<UpdateCheckFailed>());
    });

    test('reports failure when the payload is not a list', () async {
      final result = await _checker({
        'message': 'Not Found',
      }).checkForUpdate(manual: false);

      expect(result, isA<UpdateCheckFailed>());
    });

    test('reports failure when no entry is usable', () async {
      final result = await _checker([
        {'tag_name': 42},
        {'html_url': 'https://github.com/Parallel-SEKAI/PJSK-Sticker'},
      ]).checkForUpdate(manual: false);

      expect(result, isA<UpdateCheckFailed>());
    });

    test('reports failure when the request times out', () async {
      final result = await _checker(
        [_release(tag: 'v1.1.0')],
        delay: const Duration(seconds: 2),
        timeout: const Duration(milliseconds: 50),
      ).checkForUpdate(manual: false);

      expect(result, isA<UpdateCheckFailed>());
    });

    test('a default check does not send a cache-busting header', () async {
      http.Request? seen;
      await _checker(
        [_release(tag: 'v1.1.0')],
        onRequest: (request) => seen = request,
      ).checkForUpdate(manual: false);

      expect(seen?.headers['Cache-Control'], isNull);
      expect(seen?.headers['Accept'], 'application/vnd.github+json');
      expect(seen?.headers['User-Agent'], isNotEmpty);
    });

    test('a manual check asks intermediaries to revalidate', () async {
      http.Request? seen;
      await _checker(
        [_release(tag: 'v1.1.0')],
        onRequest: (request) => seen = request,
      ).checkForUpdate(manual: true);

      expect(seen?.headers['Cache-Control'], 'no-cache');
    });

    test('parses release notes and publication date', () async {
      final result = await _checker([
        _release(tag: 'v1.1.0', body: '  fixed things  '),
      ]).checkForUpdate(manual: false);

      final info = (result as UpdateAvailable).updateInfo;
      expect(info.releaseNotes, 'fixed things');
      expect(info.publishedAt, DateTime.utc(2026, 1, 2, 3, 4, 5));
      expect(info.tagName, 'v1.1.0');
    });

    test('tolerates a missing publication date and notes', () async {
      final result = await _checker([
        _release(tag: 'v1.1.0', publishedAt: null, body: ''),
      ]).checkForUpdate(manual: false);

      final info = (result as UpdateAvailable).updateInfo;
      expect(info.publishedAt, isNull);
      expect(info.releaseNotes, isEmpty);
    });

    test('does not close a caller-supplied client', () async {
      // A closed client would make the second call fail; both must work.
      final client = MockClient(
        (request) async => http.Response(
          jsonEncode([_release(tag: 'v1.1.0')]),
          200,
        ),
      );
      final checker = UpdateChecker(
        client: client,
        currentVersionProvider: () => '1.0.0',
      );

      expect(
        await checker.checkForUpdate(manual: false),
        isA<UpdateAvailable>(),
      );
      expect(
        await checker.checkForUpdate(manual: false),
        isA<UpdateAvailable>(),
      );
      client.close();
    });
  });

  group('ignoreVersion', () {
    test('persists the normalized version', () async {
      final checker = _checker(<Object>[]);
      await checker.ignoreVersion('v1.2.3+build');

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('ignored_update_version'), '1.2.3');
    });

    test('rejects an unparseable version', () async {
      final checker = _checker(<Object>[]);
      await expectLater(
        checker.ignoreVersion('nonsense'),
        throwsA(isA<FormatException>()),
      );
    });
  });
}
