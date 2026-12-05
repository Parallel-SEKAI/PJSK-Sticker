import 'package:flutter/foundation.dart';
import 'package:pjsk_sticker/sticker.dart';

/// A fully parsed configuration, ready to be applied to the editor.
///
/// Parsing happens before anything is committed, so a malformed payload cannot
/// leave the document half-updated.
@immutable
class StickerConfigPayload {
  const StickerConfigPayload({
    required this.character,
    required this.selectedSticker,
    required this.layers,
  });

  final String character;
  final int selectedSticker;
  final List<TextLayer> layers;
}

/// Raised when a shared config cannot be understood.
class ConfigParseException implements Exception {
  const ConfigParseException(this.message);

  final String message;

  @override
  String toString() => 'ConfigParseException: $message';
}
