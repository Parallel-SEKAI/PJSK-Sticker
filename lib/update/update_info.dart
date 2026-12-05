import 'package:pub_semver/pub_semver.dart';

class UpdateInfo {
  UpdateInfo({
    required this.tagName,
    required this.semanticVersion,
    required this.isPrerelease,
    required this.publishedAt,
    required this.releaseNotes,
    required this.htmlUrl,
  });

  final String tagName;
  final Version semanticVersion;
  final bool isPrerelease;
  final DateTime? publishedAt;
  final String releaseNotes;
  final Uri htmlUrl;

  String get version => semanticVersion.toString();
}

/// Outcome of a single update check.
///
/// A sealed hierarchy so every caller must handle all four outcomes instead of
/// guessing what a `null` return value meant.
sealed class UpdateCheckResult {
  const UpdateCheckResult();
}

/// A newer release than the running build was found.
final class UpdateAvailable extends UpdateCheckResult {
  const UpdateAvailable(this.updateInfo);

  final UpdateInfo updateInfo;
}

/// The running build is already the newest eligible release.
final class UpdateCurrent extends UpdateCheckResult {
  const UpdateCurrent();
}

/// A newer release exists, but the user asked to skip this exact version.
final class UpdateIgnored extends UpdateCheckResult {
  const UpdateIgnored(this.updateInfo);

  final UpdateInfo updateInfo;
}

/// The check could not be completed (network, HTTP or payload problem).
final class UpdateCheckFailed extends UpdateCheckResult {
  const UpdateCheckFailed(this.error, this.stackTrace);

  final Object error;
  final StackTrace stackTrace;
}
