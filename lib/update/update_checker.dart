import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:pjsk_sticker/build_info.dart';
import 'package:pjsk_sticker/update/update_info.dart';
import 'package:pub_semver/pub_semver.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Whether [uri] points at a release tag page of this project on GitHub.
///
/// Only `https://github.com/Parallel-SEKAI/PJSK-Sticker/releases/tag/<tag>` is
/// accepted:
/// - the scheme must be `https` (compared case-insensitively, as URI schemes
///   are case-insensitive and Dart lowercases them anyway);
/// - the host must be `github.com` (case-insensitive, and no user info);
/// - the path must be exactly `/<owner>/<repo>/releases/tag/<tag>`. Owner and
///   repo are compared case-insensitively because GitHub treats them that way,
///   while the `releases`/`tag` route segments are case-sensitive like the real
///   GitHub routes;
/// - the tag must be non-empty.
///
/// Query strings, fragments and a trailing slash after the tag are ignored, so
/// `.../releases/tag/v1.0.0/?from=share` still counts.
bool isProjectReleaseUri(Uri uri) {
  if (uri.scheme.toLowerCase() != 'https') return false;
  if (uri.host.toLowerCase() != 'github.com') return false;
  if (uri.userInfo.isNotEmpty) return false;
  // Port 443 is the https default; an explicit one is harmless, anything else
  // would not be github.com.
  if (uri.hasPort && uri.port != 443) return false;

  final List<String> segments = List<String>.of(uri.pathSegments);
  while (segments.isNotEmpty && segments.last.isEmpty) {
    segments.removeLast();
  }
  if (segments.length != 5) return false;
  if (segments[0].toLowerCase() != 'parallel-sekai') return false;
  if (segments[1].toLowerCase() != 'pjsk-sticker') return false;
  if (segments[2] != 'releases') return false;
  if (segments[3] != 'tag') return false;
  return segments[4].trim().isNotEmpty;
}

class UpdateChecker {
  UpdateChecker({
    http.Client? client,
    http.Client Function()? clientFactory,
    Future<SharedPreferences> Function()? prefsProvider,
    String Function()? currentVersionProvider,
    Duration requestTimeout = const Duration(seconds: 10),
    // Private fields cannot be named parameters, so they are assigned here.
  }) : _client = client, // ignore: prefer_initializing_formals
       _clientFactory = clientFactory ?? http.Client.new,
       _prefsProvider = prefsProvider ?? SharedPreferences.getInstance,
       _currentVersionProvider =
           currentVersionProvider ?? (() => BuildInfo.appVersion),
       _requestTimeout = requestTimeout; // ignore: prefer_initializing_formals

  static final Uri _releasesUri = Uri.parse(
    'https://api.github.com/repos/Parallel-SEKAI/PJSK-Sticker'
    '/releases?per_page=20',
  );
  static const String _ignoredVersionKey = 'ignored_update_version';

  final http.Client? _client;
  final http.Client Function() _clientFactory;
  final Future<SharedPreferences> Function() _prefsProvider;
  final String Function() _currentVersionProvider;
  final Duration _requestTimeout;

  Future<UpdateCheckResult> checkForUpdate({required bool manual}) async {
    try {
      final current = parseComparableVersion(_currentVersionProvider());
      final releases = await _fetchReleases(manual: manual);
      UpdateInfo? latest;
      var validEntries = 0;
      for (final item in releases) {
        if (item is Map<String, dynamic> && item['draft'] == true) {
          validEntries++;
          continue;
        }
        final release = _parseRelease(item);
        if (release == null) continue;
        validEntries++;
        if ((!current.isPreRelease && release.isPrerelease) ||
            release.semanticVersion <= current) {
          continue;
        }
        if (latest == null ||
            release.semanticVersion > latest.semanticVersion) {
          latest = release;
        }
      }

      if (releases.isNotEmpty && validEntries == 0) {
        throw const FormatException('No valid releases in the response');
      }
      if (latest == null) return const UpdateCurrent();
      // The ignored version is reported for manual checks too, so the UI can
      // tell the user why no update prompt appeared instead of silently doing
      // nothing. Callers decide how to present it.
      if ((await _readIgnoredVersion()) == latest.version) {
        return UpdateIgnored(latest);
      }
      return UpdateAvailable(latest);
    } catch (error, stackTrace) {
      return UpdateCheckFailed(error, stackTrace);
    }
  }

  Future<List<dynamic>> _fetchReleases({required bool manual}) async {
    // An injected client belongs to the caller and is never closed here; a
    // per-check client is ours and is closed even when the request times out.
    final client = _client ?? _clientFactory();
    try {
      final response = await client
          .get(
            _releasesUri,
            headers: {
              'Accept': 'application/vnd.github+json',
              'User-Agent': 'PJSK-Sticker-App',
              if (manual) 'Cache-Control': 'no-cache',
            },
          )
          .timeout(_requestTimeout);
      if (response.statusCode != 200) {
        throw http.ClientException('Unexpected HTTP ${response.statusCode}');
      }
      final payload = jsonDecode(utf8.decode(response.bodyBytes));
      if (payload is! List<dynamic>) {
        throw const FormatException('Invalid releases payload');
      }
      return payload;
    } finally {
      if (_client == null) client.close();
    }
  }

  static UpdateInfo? _parseRelease(Object? item) {
    if (item is! Map<String, dynamic>) return null;
    final tag = item['tag_name'];
    final url = item['html_url'];
    final draft = item['draft'];
    final prerelease = item['prerelease'];
    if (tag is! String ||
        url is! String ||
        (draft != null && draft is! bool) ||
        (prerelease != null && prerelease is! bool)) {
      return null;
    }
    final uri = Uri.tryParse(url);
    if (uri == null || !isProjectReleaseUri(uri)) return null;
    final Version version;
    try {
      version = parseComparableVersion(tag);
    } on FormatException {
      return null;
    }
    final published = item['published_at'];
    final notes = item['body'];
    return UpdateInfo(
      tagName: tag,
      semanticVersion: version,
      isPrerelease: prerelease == true || version.isPreRelease,
      publishedAt:
          published is String ? DateTime.tryParse(published)?.toUtc() : null,
      releaseNotes: notes is String ? notes.trim() : '',
      htmlUrl: uri,
    );
  }

  Future<void> ignoreVersion(String version) async {
    final prefs = await _prefsProvider();
    final normalized = parseComparableVersion(version).toString();
    if (!await prefs.setString(_ignoredVersionKey, normalized)) {
      throw StateError('Could not persist ignored update version');
    }
  }

  Future<String?> _readIgnoredVersion() async {
    final prefs = await _prefsProvider();
    final ignored = prefs.get(_ignoredVersionKey);
    if (ignored is! String) return null;
    try {
      return parseComparableVersion(ignored).toString();
    } on FormatException {
      return null;
    }
  }

  @visibleForTesting
  static Version parseComparableVersion(String rawVersion) {
    final trimmed = rawVersion.trim();
    final withoutPrefix =
        trimmed.startsWith('v') || trimmed.startsWith('V')
            ? trimmed.substring(1)
            : trimmed;
    return Version.parse(withoutPrefix.split('+').first);
  }
}
