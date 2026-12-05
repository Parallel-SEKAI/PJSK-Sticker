import 'package:pjsk_sticker/editor/sticker_draft.dart';

/// Raised when persisting the editor document fails.
///
/// The editor reports this to the user instead of silently pretending the
/// document was saved.
class PreferenceSaveException implements Exception {
  PreferenceSaveException(this.failedKeys);

  /// Preference keys whose write returned `false`.
  final List<String> failedKeys;

  @override
  String toString() =>
      'PreferenceSaveException: failed to persist ${failedKeys.join(', ')}';
}

/// Immutable-ish editor document used for persistence and rendering.
typedef EditorSnapshot = StickerDraft;
