import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// Outcome of a save request, so the UI can tell "saved", "user cancelled" and
/// "nothing happened" apart instead of always claiming success.
enum StickerSaveStatus { saved, cancelled, unavailable }

/// Result of [StickerImageSaveService.savePng].
@immutable
class StickerSaveResult {
  const StickerSaveResult(this.status, {this.location});

  const StickerSaveResult.saved(this.location) : status = StickerSaveStatus.saved;
  const StickerSaveResult.cancelled()
    : status = StickerSaveStatus.cancelled,
      location = null;
  const StickerSaveResult.unavailable()
    : status = StickerSaveStatus.unavailable,
      location = null;

  final StickerSaveStatus status;

  /// Where the image ended up, when the platform reports a path.
  final String? location;

  bool get isSaved => status == StickerSaveStatus.saved;
}

/// Raised when the platform refuses the write for a reason the user must fix.
class StickerSaveException implements Exception {
  const StickerSaveException(this.message);

  final String message;

  @override
  String toString() => 'StickerSaveException: $message';
}

/// Saves rendered PNG bytes on every supported platform.
///
/// The Android path uses a `MediaStore` channel so images land in the shared
/// Pictures collection without the legacy external-storage permission; other
/// platforms write into their app documents directory and hand the file to the
/// share sheet.
class StickerImageSaveService {
  const StickerImageSaveService({
    @visibleForTesting MethodChannel? channel,
    @visibleForTesting bool? forceAndroid,
    // A private field cannot be a named parameter, so it is assigned here.
  }) : _channelOverride = channel,
       _forceAndroid = forceAndroid; // ignore: prefer_initializing_formals

  static const MethodChannel _defaultChannel = MethodChannel(
    'org.parallel_sekai.pjsk_sticker/media_store',
  );

  static const String _albumName = 'PJSK Sticker';

  final MethodChannel? _channelOverride;
  final bool? _forceAndroid;

  MethodChannel get _channel => _channelOverride ?? _defaultChannel;

  bool get _isAndroid => _forceAndroid ?? Platform.isAndroid;

  /// Saves [pngBytes] under a timestamped name.
  ///
  /// Throws [StickerSaveException] when the platform reports a failure.
  Future<StickerSaveResult> savePng({
    required Uint8List pngBytes,
    required String fileName,
    String? shareText,
  }) async {
    if (_isAndroid) {
      return _saveWithMediaStore(pngBytes, fileName);
    }
    return _saveToDocumentsAndShare(pngBytes, fileName, shareText);
  }

  Future<StickerSaveResult> _saveWithMediaStore(
    Uint8List pngBytes,
    String fileName,
  ) async {
    try {
      final String? path = await _channel.invokeMethod<String>('saveImage', {
        'bytes': pngBytes,
        'fileName': fileName,
        'albumName': _albumName,
      });
      if (path == null) return const StickerSaveResult.unavailable();
      return StickerSaveResult.saved(path);
    } on PlatformException catch (error) {
      if (error.code == 'cancelled') return const StickerSaveResult.cancelled();
      throw StickerSaveException(error.message ?? error.code);
    } on MissingPluginException {
      throw const StickerSaveException(
        'MediaStore channel is not available on this build.',
      );
    }
  }

  Future<StickerSaveResult> _saveToDocumentsAndShare(
    Uint8List pngBytes,
    String fileName,
    String? shareText,
  ) async {
    final directory = await getApplicationDocumentsDirectory();
    final exportDirectory = Directory('${directory.path}/exports');
    if (!exportDirectory.existsSync()) {
      await exportDirectory.create(recursive: true);
    }
    final file = File('${exportDirectory.path}/$fileName');
    await file.writeAsBytes(pngBytes, flush: true);

    // Desktop and iOS expose the result through the share sheet; the caller
    // still learns the real path so a "saved" message is honest.
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path, mimeType: 'image/png')],
        text: shareText,
      ),
    );
    return StickerSaveResult.saved(file.path);
  }
}
